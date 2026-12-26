
import { serve } from "https://deno.land/std@0.190.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.29.0";
import {
  checkRateLimit,
  createRateLimitResponse,
  RATE_LIMITS,
  getRequestIdentifier,
} from "../_shared/rate-limit.ts";
import {
  formatWhatsAppPhone,
  resolveMetaCredentials,
  sendMetaWhatsAppMessage,
} from "../_shared/whatsapp-meta.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
const supabaseServiceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
const supabaseAnonKey = Deno.env.get("SUPABASE_ANON_KEY") || "";
const supabase = createClient(supabaseUrl, supabaseServiceKey || supabaseAnonKey);

interface SendWhatsAppRequest {
  phone: string;
  message: string;
  billingId?: string;
  promotionId?: string;
  recipientId?: string;
  recipientType?: string;
  restaurantId?: string;
}

async function sendWhatsAppViaTwilio(to: string, message: string) {
  const accountSid = Deno.env.get("TWILIO_ACCOUNT_SID");
  const authToken = Deno.env.get("TWILIO_AUTH_TOKEN");
  const fromNumber = Deno.env.get("TWILIO_WHATSAPP_FROM");

  if (!accountSid || !authToken || !fromNumber) {
    throw new Error("Missing Twilio credentials. Please configure TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, and TWILIO_WHATSAPP_FROM in Supabase secrets.");
  }

  // Format phone number for WhatsApp
  const formattedTo = to.startsWith("whatsapp:") ? to : `whatsapp:${to}`;
  
  const url = `https://api.twilio.com/2010-04-01/Accounts/${accountSid}/Messages.json`;
  
  const body = new URLSearchParams({
    From: fromNumber,
    To: formattedTo,
    Body: message,
  });

  const response = await fetch(url, {
    method: "POST",
    headers: {
      "Authorization": `Basic ${btoa(`${accountSid}:${authToken}`)}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: body.toString(),
  });

  if (!response.ok) {
    const errorText = await response.text();
    throw new Error(`Twilio API error: ${response.status} ${errorText}`);
  }

  return await response.json();
}

serve(async (req) => {
  // Handle CORS preflight requests
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  // Rate limiting check - 100 messages per hour
  const authHeader = req.headers.get('authorization');
  const identifier = getRequestIdentifier(req, authHeader);
  const rateLimitResult = checkRateLimit(identifier, RATE_LIMITS.WHATSAPP);
  
  if (!rateLimitResult.allowed) {
    console.log(`WhatsApp rate limit exceeded for ${identifier}`);
    return createRateLimitResponse(rateLimitResult, corsHeaders);
  }

  try {
    const { phone, message, billingId, promotionId, recipientId, recipientType, restaurantId } = await req.json() as SendWhatsAppRequest;
    
    if (!phone || !message) {
      return new Response(
        JSON.stringify({ error: "Phone number and message are required" }),
        {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        }
      );
    }

    // Log the data we received
    console.log(`Sending WhatsApp message to ${phone}`);
    console.log(`Message content: ${message}`);
    console.log(`Additional parameters: billingId=${billingId}, promotionId=${promotionId}, recipientId=${recipientId}, recipientType=${recipientType}, restaurantId=${restaurantId}`);
    
    const formattedPhone = formatWhatsAppPhone(phone);

    let sendStatus = 'sent';
    let errorDetails: string | null = null;
    let metaResponse: Record<string, unknown> | null = null;

    const creds = await resolveMetaCredentials(supabase, restaurantId);
    if (!creds.phoneNumberId || !creds.accessToken) {
      sendStatus = 'error';
      errorDetails = 'Meta Cloud API credentials not configured (WHATSAPP_PHONE_NUMBER_ID / WHATSAPP_ACCESS_TOKEN)';
    } else {
      const result = await sendMetaWhatsAppMessage({
        phoneNumberId: creds.phoneNumberId,
        accessToken: creds.accessToken,
        to: formattedPhone,
        messageType: 'text',
        message,
      });
      if (result.success) {
        sendStatus = 'sent';
        metaResponse = { messageId: result.messageId, provider: 'meta_cloud' };
      } else {
        sendStatus = 'error';
        errorDetails = result.error || 'Meta WhatsApp send failed';
      }
    }
    
    // Update database records based on what type of message was sent
    try {
      if (billingId) {
        // Update room billing record
        const { error } = await supabase
          .from('room_billings')
          .update({ whatsapp_sent: true })
          .eq('id', billingId);
          
        if (error) {
          console.error("Error updating billing record:", error);
          if (!errorDetails) {
            errorDetails = error.message;
            sendStatus = 'error';
          }
        } else {
          console.log(`Successfully marked billing ${billingId} as sent via WhatsApp`);
        }
      }
      
      if (promotionId && recipientId) {
        // Record that a promotion was sent
        let restaurantId = null;
        
        // Get restaurant_id from promotion
        if (promotionId) {
          const { data: promotionData, error: promotionError } = await supabase
            .from('promotion_campaigns')
            .select('restaurant_id')
            .eq('id', promotionId)
            .single();
            
          if (promotionError) {
            console.error("Error getting promotion data:", promotionError);
          } else if (promotionData) {
            restaurantId = promotionData.restaurant_id;
          }
        }
        
        const { error } = await supabase
          .from('sent_promotions')
          .insert({
            promotion_id: promotionId,
            reservation_id: recipientType === 'reservation' ? recipientId : null,
            customer_phone: phone,
            sent_status: sendStatus,
            sent_method: 'whatsapp',
            restaurant_id: restaurantId,
            customer_name: "Guest"
          });
          
        if (error) {
          console.error("Error recording sent promotion:", error);
          if (!errorDetails) {
            errorDetails = error.message;
            sendStatus = 'error';
          }
        } else {
          console.log(`Successfully recorded sent promotion ${promotionId} to ${recipientId}`);
        }
      }
    } catch (dbError) {
      console.error("Database error:", dbError);
      if (!errorDetails) {
        errorDetails = dbError instanceof Error ? dbError.message : 'Unknown error';
        sendStatus = 'error';
      }
    }
    
    // Return success response
    return new Response(
      JSON.stringify({
        success: sendStatus === 'sent',
        phone: formattedPhone,
        status: sendStatus,
        error: errorDetails,
        metaResponse,
      }),
      {
        status: sendStatus === 'sent' ? 200 : 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      }
    );
    
  } catch (error) {
    console.error("Error processing request:", error);
    const errorMessage = error instanceof Error ? error.message : 'Unknown error'
    
    return new Response(
      JSON.stringify({ error: "Internal server error", details: errorMessage }),
      {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      }
    );
  }
});
