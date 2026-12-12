import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

interface NotifyBillCancelPayload {
  restaurantId: string;
  eventType?: "bill_cancel_attempt" | "cash_variance";
  attemptStatus?: "approved" | "denied";
  staffName: string;
  billNumber?: string;
  customerName?: string;
  billAmount: number;
  paymentMethod?: string;
  reason?: string;
  timestamp?: string;
  // Optional cash variance fields
  shiftLabel?: string;
  expectedCash?: number;
  actualCash?: number;
  variance?: number;
  cancelledCashBillsCount?: number;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY")!;
    const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

    const authHeader = req.headers.get("Authorization") || "";
    const token = authHeader.replace(/^Bearer\s+/i, "").trim();
    if (!token) {
      return new Response(
        JSON.stringify({ success: false, error: "Unauthorized" }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const userClient = createClient(supabaseUrl, supabaseAnonKey, {
      global: { headers: { Authorization: `Bearer ${token}` } },
    });

    const {
      data: { user },
      error: userError,
    } = await userClient.auth.getUser(token);

    if (userError || !user?.id) {
      return new Response(
        JSON.stringify({ success: false, error: "Unauthorized" }),
        {
          status: 401,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const payload: NotifyBillCancelPayload = await req.json();
    const { restaurantId } = payload;

    if (!restaurantId) {
      return new Response(
        JSON.stringify({ success: false, error: "Missing restaurantId" }),
        {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const [
      { data: isAdminData },
      { data: accessibleRestaurants },
      { data: profileData },
    ] = await Promise.all([
      userClient.rpc("is_platform_admin"),
      userClient.rpc("get_user_accessible_restaurants", { p_user_id: user.id }),
      userClient
        .from("profiles")
        .select("restaurant_id")
        .eq("id", user.id)
        .maybeSingle(),
    ]);

    const hasAccess =
      Boolean(isAdminData) ||
      profileData?.restaurant_id === restaurantId ||
      (Array.isArray(accessibleRestaurants) &&
        accessibleRestaurants.includes(restaurantId));

    if (!hasAccess) {
      return new Response(
        JSON.stringify({ success: false, error: "Forbidden" }),
        {
          status: 403,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const supabase = createClient(supabaseUrl, supabaseServiceKey);

    // Check settings + fetch restaurant owner phone
    const [{ data: settings }, { data: restaurant }] = await Promise.all([
      supabase
        .from("restaurant_settings")
        .select("alert_owner_on_cancel")
        .eq("restaurant_id", restaurantId)
        .maybeSingle(),
      supabase
        .from("restaurants")
        .select("name, owner_phone, phone")
        .eq("id", restaurantId)
        .maybeSingle(),
    ]);

    if (
      payload.eventType !== "cash_variance" &&
      settings?.alert_owner_on_cancel === false
    ) {
      return new Response(
        JSON.stringify({ success: true, skipped: "alerts_disabled" }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const ownerPhone = restaurant?.owner_phone || restaurant?.phone || null;
    if (!ownerPhone) {
      return new Response(
        JSON.stringify({
          success: true,
          whatsappSent: false,
          reason: "no_owner_phone",
        }),
        {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        },
      );
    }

    const restaurantName = restaurant?.name || "Restaurant";
    const timeStr = payload.timestamp
      ? new Date(payload.timestamp).toLocaleString("en-IN", {
          timeZone: "Asia/Kolkata",
        })
      : new Date().toLocaleString("en-IN", { timeZone: "Asia/Kolkata" });

    let message = "";
    if (payload.eventType === "cash_variance") {
      const v = Number(payload.variance || 0);
      const label = v > 0 ? "EXCESS CASH" : "CASH SHORT";
      message = [
        `🚨 *SHIFT-END ${label} ALERT* (${restaurantName})`,
        `Staff: ${payload.staffName}`,
        `Shift: ${payload.shiftLabel || "Full Day"}`,
        `Expected Cash: ₹${Number(payload.expectedCash || 0).toFixed(2)}`,
        `Drawer Cash: ₹${Number(payload.actualCash || 0).toFixed(2)}`,
        `Difference: ${v >= 0 ? "+" : "-"}₹${Math.abs(v).toFixed(2)}`,
        `Cancelled Cash Bills Today: ${payload.cancelledCashBillsCount || 0}`,
        `Time: ${timeStr}`,
      ].join("\n");
    } else if (payload.attemptStatus === "denied") {
      const billLabel =
        payload.billNumber || payload.customerName || "Unknown Bill";
      message = [
        `🚨 *ACCESS DENIED: BILL CANCEL ATTEMPT* (${restaurantName})`,
        `Who: ${payload.staffName}`,
        `Bill: ${billLabel}`,
        `Amount: ₹${Number(payload.billAmount || 0).toFixed(2)} (${(
          payload.paymentMethod || "UNPAID"
        ).toUpperCase()})`,
        `Reason: ${payload.reason || "Not provided"}`,
        `Time: ${timeStr}`,
        `Action: Blocked — Invalid Manager PIN`,
      ].join("\n");
    } else {
      const billLabel =
        payload.billNumber || payload.customerName || "Unknown Bill";
      message = [
        `⚠️ *BILL CANCELLED (PIN APPROVED)* (${restaurantName})`,
        `Who: ${payload.staffName}`,
        `Bill: ${billLabel}`,
        `Amount: ₹${Number(payload.billAmount || 0).toFixed(2)} (${(
          payload.paymentMethod || "UNPAID"
        ).toUpperCase()})`,
        `Reason: ${payload.reason || "Not provided"}`,
        `Time: ${timeStr}`,
      ].join("\n");
    }

    // Attempt WhatsApp delivery via configured provider (non-fatal if unconfigured)
    let whatsappSent = false;
    try {
      const waResp = await fetch(
        `${supabaseUrl}/functions/v1/send-whatsapp-cloud`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${supabaseServiceKey}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({
            phone: ownerPhone,
            message,
            restaurantId,
            messageType: "text",
          }),
        },
      );
      if (waResp.ok) {
        const waJson = await waResp.json().catch(() => ({}));
        whatsappSent = Boolean(waJson?.success);
      }
    } catch (waErr) {
      console.warn("[notify-bill-cancel] WhatsApp cloud send skipped:", waErr);
    }

    if (!whatsappSent) {
      try {
        const twilioResp = await fetch(
          `${supabaseUrl}/functions/v1/send-whatsapp`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${supabaseServiceKey}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify({
              phone: ownerPhone,
              message,
              restaurantId,
              recipientType: "owner",
            }),
          },
        );
        if (twilioResp.ok) {
          whatsappSent = true;
        }
      } catch (twilioErr) {
        console.warn("[notify-bill-cancel] Twilio WhatsApp skipped:", twilioErr);
      }
    }

    return new Response(
      JSON.stringify({ success: true, whatsappSent }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err: any) {
    console.error("[notify-bill-cancel] Error:", err);
    return new Response(
      JSON.stringify({ success: false, error: err?.message || "Unknown error" }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  }
});
