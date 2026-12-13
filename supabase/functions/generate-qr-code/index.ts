import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { signQRPayload, buildSignablePayload } from '../_shared/qr-signing.ts';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

interface GenerateQRRequest {
  entityType: 'table' | 'room';
  entityId: string;
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response(null, { headers: corsHeaders });
  }

  try {
    const supabaseClient = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_ANON_KEY') ?? '',
      {
        global: {
          headers: { Authorization: req.headers.get('Authorization')! },
        },
      }
    );

    const {
      data: { user },
      error: authError,
    } = await supabaseClient.auth.getUser();

    if (authError || !user) {
      return new Response(JSON.stringify({ error: 'Unauthorized' }), {
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
        status: 401,
      });
    }

    const { entityType, entityId }: GenerateQRRequest = await req.json();

    if (!entityType || !entityId) {
      return new Response(
        JSON.stringify({ error: 'Missing required fields: entityType, entityId' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
      );
    }

    const { data: profile, error: profileError } = await supabaseClient
      .from('profiles')
      .select('restaurant_id')
      .eq('id', user.id)
      .single();

    if (profileError || !profile?.restaurant_id) {
      return new Response(
        JSON.stringify({ error: 'Restaurant not found for user' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 404 }
      );
    }

    const restaurantId = profile.restaurant_id;

    // Verify entity exists and belongs to restaurant (tables: restaurant_tables, rooms: rooms)
    const tableName = entityType === 'table' ? 'restaurant_tables' : 'rooms';
    const { data: entity, error: entityError } = await supabaseClient
      .from(tableName)
      .select('id, name')
      .eq('id', entityId)
      .eq('restaurant_id', restaurantId)
      .single();

    if (entityError || !entity) {
      return new Response(
        JSON.stringify({ error: `${entityType} not found or doesn't belong to your restaurant` }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 404 }
      );
    }

    const token = crypto.randomUUID();
    const timestamp = Date.now();

    const signableData = buildSignablePayload({
      restaurantId,
      entityType,
      entityId,
      entityName: entity.name,
      token,
      timestamp,
    });

    let sig = '';
    try {
      sig = await signQRPayload(signableData);
    } catch (signErr) {
      console.warn('Could not sign QR token (QR_SIGNING_SECRET missing?):', signErr);
    }

    const qrCodeData = JSON.stringify({
      restaurantId,
      entityType,
      entityId,
      entityName: entity.name,
      token,
      timestamp,
      ...(sig ? { sig } : {}),
    });

    const origin =
      req.headers.get('origin') ||
      req.headers.get('referer')?.split('/').slice(0, 3).join('/') ||
      'http://localhost:5173';
    const isLocalhost = origin.includes('localhost') || origin.includes('127.0.0.1');
    const supabaseUrl = Deno.env.get('SUPABASE_URL') || '';
    const isProductionDB = !supabaseUrl.includes('localhost') && !supabaseUrl.includes('127.0.0.1');

    if (isLocalhost && isProductionDB) {
      console.warn('⚠️  WARNING: Generating QR with localhost URL on PRODUCTION database!');
    }

    const baseUrl = Deno.env.get('APP_URL') || origin;

    const { data: restData } = await supabaseClient
      .from('restaurants')
      .select('slug')
      .eq('id', restaurantId)
      .maybeSingle();

    const restaurantIdentifier = restData?.slug || restaurantId;
    const cleanQrUrl = `${baseUrl}/qr/${encodeURIComponent(restaurantIdentifier)}/${encodeURIComponent(entity.name)}`;
    const qrUrl = cleanQrUrl;
    const scanUrl = `${qrUrl}?src=qr`;
    const nfcUrl = `${qrUrl}?src=nfc`;

    const { data: qrCode, error: qrError } = await supabaseClient
      .from('qr_codes')
      .upsert(
        {
          restaurant_id: restaurantId,
          entity_type: entityType,
          entity_id: entityId,
          qr_code_data: qrCodeData,
          qr_code_url: qrUrl,
          is_active: true,
          updated_at: new Date().toISOString(),
        },
        {
          onConflict: 'entity_type,entity_id',
        }
      )
      .select()
      .single();

    if (qrError) {
      console.error('Error saving QR code:', qrError);
      return new Response(
        JSON.stringify({ error: 'Failed to save QR code', details: qrError.message }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
      );
    }

    return new Response(
      JSON.stringify({
        success: true,
        qrCode: {
          id: qrCode.id,
          entityType: qrCode.entity_type,
          entityId: qrCode.entity_id,
          qrCodeUrl: qrCode.qr_code_url,
          scanUrl,
          nfcUrl,
          qrScanCount: qrCode.qr_scan_count ?? 0,
          nfcTapCount: qrCode.nfc_tap_count ?? 0,
        },
      }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200 }
    );
  } catch (error: any) {
    console.error('Error in generate-qr-code function:', error);
    return new Response(
      JSON.stringify({ error: 'Internal server error', details: error?.message }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
    );
  }
});
