import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

// Smart variable resolver: maps template name → ordered list of variable names
// When variables arrive as a named object { customer_name: "X" }, this mapping
// ensures they are converted to the correct positional order for {{1}}, {{2}}, etc.
const TEMPLATE_VAR_MAPS: Record<string, string[]> = {
  "invoice_with_contact": ["customer_name", "restaurant_name", "amount", "order_date", "contact_number"],
  "invoice_with_review": ["customer_name", "restaurant_name", "amount", "order_date", "contact_number", "instagram_url"],
  "invoice_with_review_only": ["customer_name", "restaurant_name", "amount", "order_date", "contact_number"],
  "invoice_with_instagram": ["customer_name", "restaurant_name", "amount", "order_date", "instagram_url"],
  "loyalty_points_earned_notification": ["customer_name", "restaurant_name", "order_date", "amount", "discount_code", "contact_number"],
  "subscription_confirmation": ["customer_name", "restaurant_name"],
  "subscription_special_offer": ["customer_name", "amount"],
  "order_completed": ["customer_name", "restaurant_name", "order_number", "status_label", "contact_number", "amount"],
  "order_preparing": ["customer_name", "restaurant_name", "order_number", "status_label", "contact_number", "amount"],
  "order_ready": ["customer_name", "restaurant_name", "order_number", "status_label", "contact_number", "amount"],
  "qr_order_created": ["customer_name", "restaurant_name", "amount"],
  "points_expiry_warning": ["customer_name", "restaurant_name", "loyalty_points", "days_before", "promo_code"],
  "welcome_message": ["customer_name", "restaurant_name"],
  "reservation_confirmed": ["customer_name", "restaurant_name", "order_date"],
  "reservation_reminder": ["customer_name", "restaurant_name", "order_date"],
  "hello_world": [],
};

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const body = await req.json();
    const {
      restaurantId,
      phoneNumber,
      customerName,
      restaurantName,
      templateName,
      amount,
      billDate,
      googleReviewUrl,
      billUrl,
      variables,
      buttons,
      customerId,
      campaignId,
      messageType,
    } = body;

    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const supabaseKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(supabaseUrl, supabaseKey);

    // Read global platform config from platform_config table (key = 'whatsapp')
    let provider = "meta_cloud";
    let metaConfig: any = {};

    const { data: platformConfig } = await supabase
      .from("platform_config")
      .select("value")
      .eq("key", "whatsapp")
      .maybeSingle();

    if (platformConfig?.value) {
      const cfg = platformConfig.value as any;
      provider = cfg.provider || "meta_cloud";
      metaConfig = cfg.meta_config || {};
    }

    // Look up the template's language from DB (if available)
    let templateLanguage = "en"; // default
    const usedTemplateName = templateName || "invoice_with_review";

    if (restaurantId) {
      const { data: templateDef } = await supabase
        .from("whatsapp_templates")
        .select("language")
        .eq("name", usedTemplateName)
        .eq("restaurant_id", restaurantId)
        .maybeSingle();

      if (templateDef?.language) {
        templateLanguage = templateDef.language;
      }
    }

    // Determine message cost
    let templateCategory = "UTILITY";
    if (restaurantId) {
      const { data: catData } = await supabase
        .from("whatsapp_templates")
        .select("category")
        .eq("name", usedTemplateName)
        .eq("restaurant_id", restaurantId)
        .maybeSingle();
      if (catData?.category) {
        templateCategory = catData.category.toUpperCase();
      }
    }
    const messageCost = templateCategory === "MARKETING" ? 0.93 : 0.20;

    // Pre-flight wallet balance check (non-blocking, just for early exit)
    // The actual atomic deduction happens after successful send via RPC
    if (restaurantId) {
      const { data: wallet } = await supabase
        .from("restaurant_wallets")
        .select("balance")
        .eq("restaurant_id", restaurantId)
        .single();
      
      const currentBalance = wallet?.balance || 0;
      if (currentBalance < messageCost) {
        return new Response(
          JSON.stringify({ success: false, error: `Insufficient wallet balance. Cost: ₹${messageCost}, Balance: ₹${currentBalance}. Please recharge your wallet.` }),
          { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }
    }

    // Master Logger: atomic wallet deduction + comprehensive log to whatsapp_campaign_sends
    const logWhatsAppSend = async (
      tplName: string,
      status: "sent" | "failed",
      msgProvider: string,
      msgId?: string,
      failReason?: string,
      shouldDeductWallet = false
    ) => {
      if (!restaurantId) return;

      if (shouldDeductWallet && status === "sent") {
        const { error: rpcError } = await supabase.rpc("adjust_wallet_balance", {
          p_restaurant_id: restaurantId,
          p_amount: -messageCost,
          p_type: "deduction",
          p_description: `WhatsApp Message (${tplName}) to ${phoneNumber}`,
        });
        if (rpcError) {
          console.error("[unified] Wallet deduction failed:", rpcError.message);
        }
      }

      try {
        await supabase.from("whatsapp_campaign_sends").insert({
          campaign_id: campaignId || null,
          restaurant_id: restaurantId,
          restaurant_name: restaurantName || null,
          customer_id: customerId || null,
          customer_phone: phoneNumber,
          customer_name: customerName || "Customer",
          template_name: tplName,
          status: status,
          msg91_request_id: msgId || null,
          message_id: msgId || null,
          provider: msgProvider,
          message_type: messageType || (campaignId ? "marketing" : "transactional"),
          failure_reason: failReason || null,
          sent_at: status === "sent" ? new Date().toISOString() : null,
          metadata: {
            variables: variables || {},
            amount: amount || null,
            restaurantName: restaurantName || null,
            error: failReason || null,
          },
        });
      } catch (logErr) {
        console.error("[unified] Failed to log to whatsapp_campaign_sends:", logErr);
      }
    };

    console.log(`[unified] provider=${provider}, template=${usedTemplateName}, lang=${templateLanguage}, phone=${phoneNumber}, hasToken=${!!metaConfig.access_token}, phoneId=${metaConfig.phone_number_id}, cost=${messageCost}`);

    // --- META CLOUD API PATH ---
    if (provider === "meta_cloud" || provider === "meta") {
      let phoneNumberId = metaConfig.phone_number_id || Deno.env.get("WHATSAPP_PHONE_NUMBER_ID");
      const accessToken = metaConfig.access_token || Deno.env.get("WHATSAPP_ACCESS_TOKEN");

      // Check if restaurant has custom WhatsApp Phone Number ID assigned
      if (restaurantId) {
        const { data: restData } = await supabase
          .from("restaurants")
          .select("whatsapp_phone_number_id")
          .eq("id", restaurantId)
          .maybeSingle();

        if (restData?.whatsapp_phone_number_id && restData.whatsapp_phone_number_id.trim()) {
          phoneNumberId = restData.whatsapp_phone_number_id.trim();
          console.log(`[unified] Using restaurant-specific WhatsApp Phone Number ID: ${phoneNumberId} for restaurant: ${restaurantId}`);
        }
      }

      if (!phoneNumberId || !accessToken) {
        return new Response(
          JSON.stringify({ success: false, error: "Meta Cloud API credentials not configured. Set them in Platform Admin > WhatsApp." }),
          { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      // Smart variable resolution:
      // 1. If variables is an array of { position, value } → use directly (from new campaign hook)
      // 2. If variables is an object with positional keys ("1", "2", ...) → sort by key and use values
      // 3. If variables is a named object { customer_name: "X" } → use template mapping to order
      // 4. Fallback: legacy positional defaults
      let bodyParams: any[] = [];

      if (variables) {
        const varKeys = Object.keys(variables);
        const allNumericKeys = varKeys.length > 0 && varKeys.every(k => /^\d+$/.test(k));

        if (allNumericKeys) {
          // Positional templates (e.g. {{1}}, {{2}})
          const positionalValues = varKeys
            .sort((a, b) => parseInt(a) - parseInt(b))
            .map(k => String(variables[k] || "-"));
          bodyParams = positionalValues.map((val) => ({ type: "text", text: val }));
        } else {
          // Named variable templates (e.g. {{customer_name}}, {{amount}})
          // Meta Cloud API REQUIRES 'parameter_name' field for templates created
          // with Type=Name. Without it Meta returns (#100) 'Parameter name is missing or empty'.
          // Use TEMPLATE_VAR_MAPS to ensure correct ordering.
          const varOrder = TEMPLATE_VAR_MAPS[usedTemplateName];
          if (varOrder && varOrder.length > 0) {
            bodyParams = varOrder.map(key => ({
              type: "text",
              parameter_name: key,
              text: String(variables[key] ?? "-")
            }));
            // Append any additional variables in variables not already mapped
            const extraKeys = Object.keys(variables).filter(k => {
              if (varOrder.includes(k)) return false;
              if (!/^[a-z0-9_]+$/.test(k)) return false;
              const val = variables[k];
              return val !== null && val !== undefined && typeof val !== "object";
            });
            for (const key of extraKeys) {
              bodyParams.push({
                type: "text",
                parameter_name: key,
                text: String(variables[key] ?? "-")
              });
            }
          } else {
            // No map found — fall back to insertion order with parameter_name
            bodyParams = Object.keys(variables).map(key => ({
              type: "text",
              parameter_name: key,
              text: String(variables[key] || "-")
            }));
          }
        }
      } else {
        // No variables provided — use legacy positional defaults
        const positionalValues = [
          customerName || "Customer",
          restaurantName || "Restaurant",
          amount || "-",
          billDate || new Date().toLocaleDateString("en-IN"),
          googleReviewUrl || "-",
        ];
        bodyParams = positionalValues.map((val) => ({ type: "text", text: val }));
      }

      console.log(`[unified] Resolved ${bodyParams.length} body parameters for template ${usedTemplateName}`);

      const metaComponents: any[] = bodyParams.length > 0
        ? [{ type: "body", parameters: bodyParams }]
        : [];

      // 2 URL buttons: View Bill (index 0) + Instagram (index 1)
      // Google Review is in body as {{5}} — tappable link
      if (buttons && buttons.length > 0) {
        // Take only first 2 buttons (Meta hard limit for URL type)
        buttons.slice(0, 2).forEach((btn: any, idx: number) => {
          const urlValue = btn.value || "";
          if (urlValue) {
            metaComponents.push({
              type: "button",
              sub_type: "url",
              index: idx,
              parameters: [{ type: "text", text: String(urlValue) }],
            });
          }
        });
      } else if (billUrl) {
        // Backward compat: single billUrl as button 0
        metaComponents.push({
          type: "button",
          sub_type: "url",
          index: 0,
          parameters: [{ type: "text", text: String(billUrl) }],
        });
      }

      // Clean phone number for Meta Cloud
      let cleanPhoneMeta = phoneNumber.replace(/[\+\-\s]/g, "");
      if (cleanPhoneMeta.length === 10) {
        cleanPhoneMeta = "91" + cleanPhoneMeta;
      }

      // Helper: build Meta payload for a given language code
      const buildMetaPayload = (langCode: string, componentsToUse = metaComponents) => ({
        messaging_product: "whatsapp",
        to: cleanPhoneMeta,
        type: "template",
        template: {
          name: usedTemplateName,
          language: { code: langCode },
          components: componentsToUse.length > 0 ? componentsToUse : undefined,
        },
      });

      // Helper: send to Meta Cloud API
      const sendToMeta = async (langCode: string, componentsToUse = metaComponents) => {
        const payload = buildMetaPayload(langCode, componentsToUse);
        console.log(`[meta] Sending with lang=${langCode}:`, JSON.stringify(payload));
        const res = await fetch(
          `https://graph.facebook.com/v23.0/${phoneNumberId}/messages`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${accessToken}`,
              "Content-Type": "application/json",
            },
            body: JSON.stringify(payload),
          }
        );
        const data = await res.json();
        return { res, data };
      };

      // Attempt 1: use the resolved language from DB
      let { res: metaRes, data: metaData } = await sendToMeta(templateLanguage);

      // If 132001 (template not found in translation), auto-retry with alternate language
      // This permanently handles en vs en_US mismatch regardless of how template was created
      if (!metaRes.ok && metaData?.error?.code === 132001) {
        const ALT_LANGS: Record<string, string> = { en: "en_US", en_US: "en" };
        const altLang = ALT_LANGS[templateLanguage];
        if (altLang) {
          console.log(`[meta] Template not found with lang=${templateLanguage}, retrying with lang=${altLang}`);
          const retry = await sendToMeta(altLang);
          metaRes = retry.res;
          metaData = retry.data;

          // If retry succeeded, update DB so future calls use the correct language directly
          if (metaRes.ok && restaurantId) {
            console.log(`[meta] Retry succeeded. Updating DB language to: ${altLang}`);
            await supabase
              .from("whatsapp_templates")
              .update({ language: altLang })
              .eq("name", usedTemplateName)
              .eq("restaurant_id", restaurantId);
          }
        }
      }

      // If 132000 (number of parameters does not match expected number of params),
      // parse expected count from Meta's error details and auto-adjust bodyParams!
      if (!metaRes.ok && metaData?.error?.code === 132000) {
        const details = metaData?.error?.error_data?.details || metaData?.error?.message || "";
        const match = details.match(/expected number of params \((\d+)\)/i);
        if (match && match[1]) {
          const expectedCount = parseInt(match[1], 10);
          console.log(`[meta] Param count mismatch (code 132000): currently ${bodyParams.length}, Meta expects ${expectedCount}.`);
          let adjustedParams = [...bodyParams];
          if (adjustedParams.length > expectedCount) {
            adjustedParams = adjustedParams.slice(0, expectedCount);
          } else {
            // Stop padding missing values with invented "-" placeholders
            adjustedParams = [];
          }

          if (adjustedParams.length === expectedCount) {
            const adjustedComponents = metaComponents.map((c: any) => {
              if (c.type === "body") {
                return { ...c, parameters: adjustedParams };
              }
              return c;
            });

            console.log(`[meta] Retrying with truncated ${adjustedParams.length} parameters...`);
            let retry = await sendToMeta(templateLanguage, adjustedComponents);
            if (retry.res.ok) {
              metaRes = retry.res;
              metaData = retry.data;
              console.log(`[meta] Auto-adjust retry succeeded!`);
            } else {
              // Also try positional format (without parameter_name) if template was created positionally
              console.log(`[meta] Named retry failed, trying pure positional params...`);
              const posParams = adjustedParams.map((p: any) => ({
                type: "text",
                text: p.text || "-",
              }));
              const posComponents = adjustedComponents.map((c: any) => {
                if (c.type === "body") {
                  return { ...c, parameters: posParams };
                }
                return c;
              });
              const posRetry = await sendToMeta(templateLanguage, posComponents);
              if (posRetry.res.ok) {
                metaRes = posRetry.res;
                metaData = posRetry.data;
                console.log(`[meta] Positional retry succeeded!`);
              }
              // On failure, preserve original Meta error in metaData
            }
          }
        }
      }

      if (!metaRes.ok) {
        console.error("[meta] Error:", JSON.stringify(metaData));
        await logWhatsAppSend(
          usedTemplateName,
          "failed",
          "meta_cloud",
          undefined,
          metaData?.error?.message || "Meta API error",
          false
        );
        return new Response(
          JSON.stringify({
            success: false,
            error: metaData.error?.message || "Meta API error",
            details: metaData,
            template: usedTemplateName,
            variableCount: bodyParams.length,
            language: templateLanguage,
          }),
          { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      // Master Logger: atomic deduction + log
      await logWhatsAppSend(
        usedTemplateName,
        "sent",
        "meta_cloud",
        metaData?.messages?.[0]?.id,
        undefined,
        true
      );

      return new Response(
        JSON.stringify({ success: true, provider: "meta_cloud", data: metaData }),
        { headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    await logWhatsAppSend(
      usedTemplateName,
      "failed",
      provider,
      undefined,
      `Unsupported WhatsApp provider "${provider}". Only meta_cloud is active (MSG91 removed).`,
      false
    );
    return new Response(
      JSON.stringify({
        success: false,
        error: `Unsupported WhatsApp provider "${provider}". Configure meta_cloud.`,
      }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  } catch (error) {
    console.error("[unified] Error:", error);
    return new Response(
      JSON.stringify({ success: false, error: error.message }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});
