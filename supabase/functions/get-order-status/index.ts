import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(supabaseUrl, supabaseKey);

    const url = new URL(req.url);
    let orderId = url.searchParams.get("orderId") || "";
    if (!orderId && req.method === "POST") {
      try {
        const body = await req.json();
        orderId = body?.orderId || "";
      } catch {
        // ignore JSON parse error
      }
    }

    if (!orderId) {
      return new Response(
        JSON.stringify({ error: "Missing orderId" }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Fetch order using service role (bypasses RLS)
    const { data: order, error } = await supabase
      .from("orders")
      .select(
        "id, status, kitchen_status, total, restaurant_id, entity_name, order_type, created_at, customer_name, items, kitchen_items, payment_status, approved_at, rejected_reason, delivery_notes, qr_session_id"
      )
      .eq("id", orderId)
      .single();

    if (error || !order) {
      console.error("[get-order-status] Order query error:", JSON.stringify(error), "orderId:", orderId);
      return new Response(
        JSON.stringify({ success: false, error: "Order not found", detail: error?.message }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    // Fetch restaurant info separately
    let restaurantName = "Restaurant";
    let restaurantPhone = "";
    if (order.restaurant_id) {
      const { data: restaurant } = await supabase
        .from("restaurants")
        .select("name, phone")
        .eq("id", order.restaurant_id)
        .single();
      restaurantName = restaurant?.name || "Restaurant";
      restaurantPhone = restaurant?.phone || "";
    }

    // Return only safe, non-sensitive fields
    return new Response(
      JSON.stringify({
        success: true,
        order: {
          id: order.id,
          restaurant_id: order.restaurant_id,
          status: order.status,
          kitchen_status: order.kitchen_status,
          total: order.total,
          table_number: order.entity_name,
          order_type: order.order_type,
          created_at: order.created_at,
          customer_name: order.customer_name,
          items: order.items || [],
          kitchen_items: order.kitchen_items || null,
          payment_status: order.payment_status,
          approved_at: order.approved_at,
          rejected_reason: order.rejected_reason,
          notes: order.delivery_notes,
          qr_session_id: order.qr_session_id,
          restaurant_name: restaurantName,
          restaurant_phone: restaurantPhone,
        },
      }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  } catch (err: any) {
    console.error("[get-order-status] Error:", err);
    return new Response(
      JSON.stringify({ error: err?.message || "Internal server error" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});
