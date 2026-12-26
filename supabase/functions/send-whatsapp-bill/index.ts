
import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  resolveMetaCredentials,
  sendMetaWhatsAppMessage,
} from "../_shared/whatsapp-meta.ts";

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

interface WhatsAppBillRequest {
  billingId: string;
  phoneNumber: string;
  restaurantName: string;
  customerName: string;
  total: number;
  roomName: string;
  checkoutDate: string;
  restaurantId?: string;
}

serve(async (req) => {
  console.log(`${req.method} request received at ${new Date().toISOString()}`);

  // Handle CORS preflight
  if (req.method === 'OPTIONS') {
    return new Response(null, {
      headers: corsHeaders,
      status: 204,
    });
  }

  try {
    const requestBody = await req.json() as WhatsAppBillRequest;
    const { billingId, phoneNumber, restaurantName, customerName, total, roomName, checkoutDate, restaurantId } = requestBody;
    
    console.log("Processing WhatsApp bill request:", {
      billingId,
      phoneNumber: phoneNumber ? `${phoneNumber.substring(0, 3)}***` : 'Missing',
      restaurantName,
      customerName,
      total,
      roomName,
      checkoutDate
    });
    
    // Validate required fields
    if (!billingId || !phoneNumber) {
      console.error("Missing required fields:", { billingId: !!billingId, phoneNumber: !!phoneNumber });
      return new Response(
        JSON.stringify({ 
          success: false,
          error: 'Missing required parameters: billingId and phoneNumber are required' 
        }),
        { 
          headers: { ...corsHeaders, 'Content-Type': 'application/json' }, 
          status: 400 
        }
      );
    }

    // Initialize Supabase client
    const supabaseUrl = Deno.env.get('SUPABASE_URL');
    const supabaseServiceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
    
    if (!supabaseUrl || !supabaseServiceKey) {
      throw new Error("Missing Supabase configuration");
    }

    const supabase = createClient(supabaseUrl, supabaseServiceKey);

    // Create bill message
    const formattedAmount = total ? 
      new Intl.NumberFormat('en-IN', { 
        style: 'currency', 
        currency: 'INR' 
      }).format(total) : 
      "Amount not specified";

    const billMessage = `🏨 *${restaurantName || "Hotel"}*

Dear ${customerName || "Valued Guest"},

Thank you for staying with us! Here's your bill summary:

🏠 *Room:* ${roomName || "N/A"}
📅 *Checkout:* ${checkoutDate || "N/A"}  
💰 *Total Amount:* ${formattedAmount}

We hope you had a wonderful stay and look forward to welcoming you again soon!

Best regards,
${restaurantName || "Hotel"} Team`;

    console.log("Bill message prepared. Character count:", billMessage.length);

    // Send WhatsApp message via Meta Cloud API
    let sendResult: { success: boolean; messageId?: string; error?: string } | null = null;
    let sendStatus = 'failed';
    let errorMessage: string | null = null;

    const creds = await resolveMetaCredentials(supabase, restaurantId);
    if (!creds.phoneNumberId || !creds.accessToken) {
      errorMessage = 'Meta Cloud API credentials not configured';
      sendStatus = 'failed';
    } else {
      sendResult = await sendMetaWhatsAppMessage({
        phoneNumberId: creds.phoneNumberId,
        accessToken: creds.accessToken,
        to: phoneNumber,
        messageType: 'text',
        message: billMessage,
      });
      if (sendResult.success) {
        sendStatus = 'sent';
      } else {
        errorMessage = sendResult.error || 'Meta API error';
        sendStatus = 'failed';
      }
    }

    // Update billing record & log to master table
    try {
      let resolvedRestaurantId = restaurantId;
      const { data: billData } = await supabase
        .from('room_billings')
        .select('restaurant_id')
        .eq('id', billingId)
        .maybeSingle();

      if (billData?.restaurant_id) {
        resolvedRestaurantId = billData.restaurant_id;
      }

      await supabase
        .from('room_billings')
        .update({ 
          whatsapp_sent: sendStatus === 'sent',
          updated_at: new Date().toISOString()
        })
        .eq('id', billingId);

      if (resolvedRestaurantId) {
        await supabase.from('whatsapp_campaign_sends').insert({
          restaurant_id: resolvedRestaurantId,
          restaurant_name: restaurantName || null,
          customer_phone: phoneNumber,
          customer_name: customerName || 'Guest',
          template_name: 'room_bill',
          provider: 'meta_cloud',
          message_type: 'bill',
          message_id: sendResult?.messageId || null,
          status: sendStatus,
          failure_reason: errorMessage || null,
          sent_at: sendStatus === 'sent' ? new Date().toISOString() : null,
          metadata: { billingId, roomName, total, checkoutDate },
        });
      }
    } catch (dbError) {
      console.error("Database error:", dbError);
    }

    // Return response
    const response = {
      success: sendStatus === 'sent',
      status: sendStatus,
      message: sendStatus === 'sent' 
        ? `✅ Bill sent successfully via WhatsApp to ${phoneNumber}` 
        : `❌ Failed to send bill: ${errorMessage}`,
      billingId,
      messageId: sendResult?.messageId,
      error: errorMessage
    };

    console.log("Request completed:", { 
      success: response.success, 
      status: sendStatus,
      phoneNumber: phoneNumber ? `${phoneNumber.substring(0, 3)}***` : 'Missing'
    });

    return new Response(
      JSON.stringify(response),
      { 
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
        status: sendStatus === 'sent' ? 200 : 500
      }
    );

  } catch (error) {
    console.error("❌ Unexpected error in send-whatsapp-bill function:", error);
    const errorMessage = error instanceof Error ? error.message : 'Unknown error'
    
    return new Response(
      JSON.stringify({ 
        success: false,
        error: "Internal server error",
        details: errorMessage 
      }),
      { 
        headers: { ...corsHeaders, 'Content-Type': 'application/json' }, 
        status: 500 
      }
    );
  }
});
