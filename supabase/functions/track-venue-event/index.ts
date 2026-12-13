import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import {
  checkRateLimit,
  createRateLimitResponse,
  getRequestIdentifier,
  RATE_LIMITS,
} from '../_shared/rate-limit.ts';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

interface TrackVenueEventRequest {
  restaurantId?: string;
  slug?: string;
  qrCodeId?: string;
  entityType?: string;
  entityId?: string;
  source?: string;
  eventType: string;
  target?: string;
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response(null, { headers: corsHeaders });
  }

  if (req.method !== 'POST') {
    return new Response(
      JSON.stringify({ error: 'Method not allowed' }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 405 }
    );
  }

  const identifier = getRequestIdentifier(req);
  const rateLimitResult = checkRateLimit(identifier, {
    ...RATE_LIMITS.STANDARD,
    keyPrefix: 'venue_evt',
  });
  if (!rateLimitResult.allowed) {
    return createRateLimitResponse(rateLimitResult, corsHeaders);
  }

  try {
    const supabaseAdmin = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
    );

    const body: TrackVenueEventRequest = await req.json();
    const {
      restaurantId: inputRestaurantId,
      slug,
      qrCodeId: inputQrCodeId,
      entityType,
      entityId,
      source: inputSource,
      eventType,
      target,
    } = body;

    if (!eventType || typeof eventType !== 'string' || eventType.trim().length === 0) {
      return new Response(
        JSON.stringify({ error: 'Missing required field: eventType' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
      );
    }

    const cleanEventType = eventType.trim().slice(0, 64);
    const cleanSource = inputSource
      ? String(inputSource).trim().toLowerCase().slice(0, 32)
      : cleanEventType === 'nfc_tap'
        ? 'nfc'
        : cleanEventType === 'qr_scan'
          ? 'qr'
          : 'microsite';

    let resolvedRestaurantId: string | null =
      inputRestaurantId && UUID_REGEX.test(inputRestaurantId) ? inputRestaurantId : null;
    let resolvedQrCodeId: string | null =
      inputQrCodeId && UUID_REGEX.test(inputQrCodeId) ? inputQrCodeId : null;

    if (resolvedQrCodeId && !resolvedRestaurantId) {
      const { data: qrRow } = await supabaseAdmin
        .from('qr_codes')
        .select('id, restaurant_id')
        .eq('id', resolvedQrCodeId)
        .maybeSingle();
      if (qrRow) {
        resolvedRestaurantId = qrRow.restaurant_id;
      } else {
        resolvedQrCodeId = null;
      }
    }

    if (!resolvedRestaurantId && slug) {
      const { data: restRow } = await supabaseAdmin
        .from('restaurants')
        .select('id')
        .eq('slug', slug.trim())
        .maybeSingle();
      resolvedRestaurantId = restRow?.id ?? null;
    }

    if (!resolvedRestaurantId) {
      return new Response(
        JSON.stringify({ error: 'Unable to resolve restaurantId from request' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
      );
    }

    // Verify restaurant exists
    const { data: restaurantExists } = await supabaseAdmin
      .from('restaurants')
      .select('id')
      .eq('id', resolvedRestaurantId)
      .maybeSingle();

    if (!restaurantExists) {
      return new Response(
        JSON.stringify({ error: 'Restaurant not found' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 404 }
      );
    }

    // Resolve qrCodeId from entity if not supplied directly
    if (!resolvedQrCodeId && entityType && entityId && UUID_REGEX.test(entityId)) {
      const { data: qrRec } = await supabaseAdmin
        .from('qr_codes')
        .select('id')
        .eq('restaurant_id', resolvedRestaurantId)
        .eq('entity_type', entityType.trim())
        .eq('entity_id', entityId)
        .maybeSingle();
      resolvedQrCodeId = qrRec?.id ?? null;
    }

    // Increment scan / NFC tap counters atomically when applicable
    const isScanOrTapEvent =
      cleanEventType === 'qr_scan' ||
      cleanEventType === 'nfc_tap' ||
      cleanEventType === 'scan' ||
      cleanEventType === 'tap' ||
      (cleanEventType === 'page_view' && (cleanSource === 'qr' || cleanSource === 'nfc'));

    if (resolvedQrCodeId && isScanOrTapEvent) {
      const counterType =
        cleanEventType === 'nfc_tap' || cleanSource === 'nfc' ? 'nfc' : 'qr';
      const { error: incErr } = await supabaseAdmin.rpc('increment_qr_code_counter', {
        p_qr_code_id: resolvedQrCodeId,
        p_source: counterType,
      });
      if (incErr) {
        console.error('Failed to increment qr_code counter:', incErr);
      }
    }

    const { data: eventRow, error: insertErr } = await supabaseAdmin
      .from('venue_analytics_events')
      .insert({
        restaurant_id: resolvedRestaurantId,
        qr_code_id: resolvedQrCodeId,
        entity_type: entityType ? String(entityType).trim().slice(0, 32) : null,
        entity_id: entityId && UUID_REGEX.test(entityId) ? entityId : null,
        source: cleanSource,
        event_type: cleanEventType,
        target: target ? String(target).trim().slice(0, 200) : null,
      })
      .select('id')
      .single();

    if (insertErr || !eventRow) {
      console.error('Failed to insert venue_analytics_events:', insertErr);
      return new Response(
        JSON.stringify({ error: 'Failed to record analytics event', details: insertErr?.message }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
      );
    }

    return new Response(
      JSON.stringify({
        success: true,
        eventId: eventRow.id,
        qrCodeId: resolvedQrCodeId,
      }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200 }
    );
  } catch (error: any) {
    console.error('Error in track-venue-event function:', error);
    return new Response(
      JSON.stringify({ error: 'Internal server error', details: error?.message }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
    );
  }
});
