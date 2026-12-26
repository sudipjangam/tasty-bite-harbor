import { SupabaseClient } from "jsr:@supabase/supabase-js@2";

export interface MetaCredentials {
  phoneNumberId: string;
  accessToken: string;
}

export function formatWhatsAppPhone(phone: string): string {
  let clean = phone.replace(/[\s\-\+\(\)]/g, "");
  if (clean.startsWith("0") && clean.length === 11) {
    clean = clean.substring(1);
  }
  if (clean.length === 10) {
    clean = `91${clean}`;
  }
  return clean;
}

export async function resolveMetaCredentials(
  supabase: SupabaseClient,
  restaurantId?: string | null,
): Promise<MetaCredentials> {
  let phoneNumberId = Deno.env.get("WHATSAPP_PHONE_NUMBER_ID") || "";
  let accessToken = Deno.env.get("WHATSAPP_ACCESS_TOKEN") || "";

  if (!phoneNumberId || !accessToken) {
    const { data: platformConfig } = await supabase
      .from("platform_config")
      .select("value")
      .eq("key", "whatsapp")
      .maybeSingle();

    const meta = (platformConfig?.value as Record<string, any> | null)?.meta_config;
    if (meta) {
      if (!phoneNumberId && meta.phone_number_id) {
        phoneNumberId = String(meta.phone_number_id);
      }
      if (!accessToken && meta.access_token) {
        accessToken = String(meta.access_token);
      }
    }
  }

  if (restaurantId) {
    const { data: restData } = await supabase
      .from("restaurants")
      .select("whatsapp_phone_number_id")
      .eq("id", restaurantId)
      .maybeSingle();
    if (restData?.whatsapp_phone_number_id?.trim()) {
      phoneNumberId = restData.whatsapp_phone_number_id.trim();
    }
  }

  return { phoneNumberId, accessToken };
}

export async function sendMetaWhatsAppMessage(opts: {
  phoneNumberId: string;
  accessToken: string;
  to: string;
  messageType?: "text" | "template";
  message?: string;
  templateName?: string;
  templateLanguage?: string;
}): Promise<{ success: boolean; messageId?: string; error?: string; code?: number }> {
  const formattedPhone = formatWhatsAppPhone(opts.to);
  const url = `https://graph.facebook.com/v23.0/${opts.phoneNumberId}/messages`;

  const body =
    opts.messageType === "template"
      ? {
          messaging_product: "whatsapp",
          recipient_type: "individual",
          to: formattedPhone,
          type: "template",
          template: {
            name: opts.templateName || "hello_world",
            language: { code: opts.templateLanguage || "en_US" },
          },
        }
      : {
          messaging_product: "whatsapp",
          recipient_type: "individual",
          to: formattedPhone,
          type: "text",
          text: { body: opts.message || "" },
        };

  try {
    const response = await fetch(url, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${opts.accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify(body),
    });

    const result = await response.json();
    if (!response.ok) {
      return {
        success: false,
        code: result?.error?.code,
        error: result?.error?.message || `Meta API error (${response.status})`,
      };
    }

    return {
      success: true,
      messageId: result?.messages?.[0]?.id,
    };
  } catch (err) {
    return {
      success: false,
      error: err instanceof Error ? err.message : "Network error",
    };
  }
}
