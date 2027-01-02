import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { decode } from 'https://deno.land/std@0.168.0/encoding/base64.ts';
import { verifyQRSignature, buildSignablePayload } from '../_shared/qr-signing.ts';
import {
  checkRateLimit,
  createRateLimitResponse,
  getRequestIdentifier,
  RATE_LIMITS,
} from '../_shared/rate-limit.ts';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
};

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response(null, { headers: corsHeaders });
  }

  // Rate limiting — prevent menu scraping
  const identifier = getRequestIdentifier(req);
  const rateLimitResult = checkRateLimit(identifier, RATE_LIMITS.STANDARD);
  if (!rateLimitResult.allowed) {
    return createRateLimitResponse(rateLimitResult, corsHeaders);
  }

  try {
    // Use service role internally and explicitly select ONLY public-safe columns
    const supabaseClient = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? Deno.env.get('SUPABASE_ANON_KEY') ?? ''
    );

    const url = new URL(req.url);
    let bodyParams: Record<string, string | undefined> = {};
    if (req.method === 'POST') {
      try {
        bodyParams = await req.json();
      } catch {
        // Ignore empty/invalid JSON when params are in query string
      }
    }

    const qrToken = url.searchParams.get('token') || bodyParams.token;
    const slugParam = url.searchParams.get('slug') || bodyParams.slug;
    const restaurantIdParam = url.searchParams.get('restaurantId') || bodyParams.restaurantId;
    const entityTypeParam = url.searchParams.get('entityType') || bodyParams.entityType;
    const entityIdParam = url.searchParams.get('entityId') || bodyParams.entityId;
    const entityNameParam = url.searchParams.get('entityName') || bodyParams.entityName;

    let restaurantId: string | null = null;
    let entityType: string | null = entityTypeParam || null;
    let entityId: string | null = entityIdParam || null;
    let entityName: string = entityNameParam || '';
    let qrCodeId: string | null = null;

    if (qrToken) {
      let qrData: Record<string, any>;
      try {
        const decodedBytes = decode(qrToken);
        const decodedString = new TextDecoder().decode(decodedBytes);
        qrData = JSON.parse(decodedString);
      } catch {
        return new Response(
          JSON.stringify({ error: 'Invalid QR token' }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
        );
      }

      const {
        restaurantId: tokenRestId,
        entityType: tokenEntityType,
        entityId: tokenEntityId,
        entityName: tokenEntityName,
        token,
        timestamp,
        sig,
      } = qrData;

      if (sig) {
        const signablePayload = buildSignablePayload({
          restaurantId: tokenRestId,
          entityType: tokenEntityType,
          entityId: tokenEntityId,
          entityName: tokenEntityName,
          token,
          timestamp,
        });
        const signatureValid = await verifyQRSignature(signablePayload, sig);
        if (!signatureValid) {
          return new Response(
            JSON.stringify({ error: 'Invalid QR code signature. Please regenerate your QR code.' }),
            { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 403 }
          );
        }
      }

      const { data: qrRecord } = await supabaseClient
        .from('qr_codes')
        .select('id, is_active')
        .eq('entity_type', tokenEntityType)
        .eq('entity_id', tokenEntityId)
        .eq('restaurant_id', tokenRestId)
        .eq('is_active', true)
        .maybeSingle();

      if (!qrRecord) {
        return new Response(
          JSON.stringify({ error: 'Invalid or deactivated QR code. Please scan a valid QR code.' }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 403 }
        );
      }

      restaurantId = tokenRestId;
      entityType = tokenEntityType;
      entityId = tokenEntityId;
      entityName = tokenEntityName || '';
      qrCodeId = qrRecord.id;
    } else if (restaurantIdParam || slugParam) {
      if (restaurantIdParam && UUID_REGEX.test(restaurantIdParam)) {
        restaurantId = restaurantIdParam;
      } else {
        const lookupKey = (slugParam || restaurantIdParam || '').trim();
        const query = supabaseClient
          .from('restaurants')
          .select('id');
        const { data: restLookup } = await (UUID_REGEX.test(lookupKey)
          ? query.eq('id', lookupKey)
          : query.eq('slug', lookupKey)
        ).maybeSingle();

        restaurantId = restLookup?.id ?? null;
      }
    } else {
      return new Response(
        JSON.stringify({ error: 'Missing QR token, restaurantId, or slug' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
      );
    }

    if (!restaurantId) {
      return new Response(
        JSON.stringify({ error: 'Restaurant not found' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 404 }
      );
    }

    // Fetch public restaurant profile fields
    const { data: restaurant, error: restaurantError } = await supabaseClient
      .from('restaurants')
      .select(
        'id, name, slug, logo_url, description, phone, whatsapp_phone_number, address, website, current_location_link, operating_hours, weekly_schedule, social_media, cuisine_types, rating, total_reviews, qr_ordering_enabled, qr_service_charge_percent, qr_payment_required'
      )
      .eq('id', restaurantId)
      .single();

    if (restaurantError || !restaurant) {
      return new Response(
        JSON.stringify({ error: 'Restaurant not found' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 404 }
      );
    }

    // Resolve entity when clean URL params (slug + entityName / entityId) were used
    if (!qrToken && (entityId || entityName)) {
      const normalizedTarget = entityName.trim().toLowerCase().replace(/\s+/g, '');
      const tryResolveTable = async () => {
        const { data: tables } = await supabaseClient
          .from('restaurant_tables')
          .select('id, name')
          .eq('restaurant_id', restaurantId);
        return (tables || []).find(
          (t) =>
            (entityId && t.id === entityId) ||
            (normalizedTarget &&
              (t.name.toLowerCase() === entityName.trim().toLowerCase() ||
                t.name.toLowerCase().replace(/\s+/g, '') === normalizedTarget ||
                t.id === entityName.trim()))
        );
      };
      const tryResolveRoom = async () => {
        const { data: rooms } = await supabaseClient
          .from('rooms')
          .select('id, name')
          .eq('restaurant_id', restaurantId);
        return (rooms || []).find(
          (r) =>
            (entityId && r.id === entityId) ||
            (normalizedTarget &&
              (r.name.toLowerCase() === entityName.trim().toLowerCase() ||
                r.name.toLowerCase().replace(/\s+/g, '') === normalizedTarget ||
                r.id === entityName.trim()))
        );
      };

      if (entityType === 'room') {
        const matchedRoom = await tryResolveRoom();
        if (matchedRoom) {
          entityId = matchedRoom.id;
          entityName = matchedRoom.name;
        }
      } else {
        const matchedTable = await tryResolveTable();
        if (matchedTable) {
          entityType = 'table';
          entityId = matchedTable.id;
          entityName = matchedTable.name;
        } else if (!entityType) {
          const matchedRoom = await tryResolveRoom();
          if (matchedRoom) {
            entityType = 'room';
            entityId = matchedRoom.id;
            entityName = matchedRoom.name;
          }
        }
      }

      if (entityType && entityId) {
        const { data: qrRec } = await supabaseClient
          .from('qr_codes')
          .select('id, is_active')
          .eq('restaurant_id', restaurantId)
          .eq('entity_type', entityType)
          .eq('entity_id', entityId)
          .eq('is_active', true)
          .maybeSingle();
        qrCodeId = qrRec?.id ?? null;
      }
    } else if (entityType && entityId && !entityName) {
      // Fetch entity display name if not in token
      if (entityType === 'table') {
        const { data: tbl } = await supabaseClient
          .from('restaurant_tables')
          .select('id, name')
          .eq('id', entityId)
          .maybeSingle();
        entityName = tbl?.name || '';
      } else {
        const { data: rm } = await supabaseClient
          .from('rooms')
          .select('id, name')
          .eq('id', entityId)
          .maybeSingle();
        entityName = rm?.name || '';
      }
    }

    // Fetch public venue_config & timezone from restaurant_settings
    const { data: settingsRow } = await supabaseClient
      .from('restaurant_settings')
      .select('venue_config, timezone')
      .eq('restaurant_id', restaurantId)
      .maybeSingle();

    // Fetch payment settings (UPI details)
    const { data: paymentSettings } = await supabaseClient
      .from('payment_settings')
      .select('upi_id, upi_name, is_active')
      .eq('restaurant_id', restaurantId)
      .eq('is_active', true)
      .maybeSingle();

    // Fetch scheduled categories
    const { data: categoryRows } = await supabaseClient
      .from('categories')
      .select('id, name, menu_type, active_start_time, active_end_time')
      .eq('restaurant_id', restaurantId)
      .order('name');

    // Fetch active menu items with dietary & multi-language fields
    const { data: menuItems, error: menuError } = await supabaseClient
      .from('menu_items')
      .select(
        'id, name, description, price, category, image_url, is_available, is_veg, is_special, dietary_tags, translations'
      )
      .eq('restaurant_id', restaurantId)
      .eq('is_available', true)
      .order('category')
      .order('name');

    if (menuError) {
      console.error('Error fetching menu items:', menuError);
      return new Response(
        JSON.stringify({ error: 'Failed to fetch menu items' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
      );
    }

    // Fetch active menu item variants (real sizes/prices configured in DB)
    const variantsByItem = new Map<string, Array<{
      id: string;
      menu_item_id: string;
      name: string;
      price: number;
      is_available: boolean;
      sort_order: number | null;
    }>>();
    const { data: variantRows, error: variantErr } = await supabaseClient
      .from('menu_item_variants')
      .select('id, menu_item_id, name, price, is_available, sort_order')
      .eq('restaurant_id', restaurantId)
      .eq('is_available', true)
      .order('sort_order', { ascending: true });

    if (variantErr) {
      console.error('Failed to fetch menu_item_variants:', variantErr);
      return new Response(
        JSON.stringify({ error: 'Failed to fetch menu item variants' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
      );
    }

    for (const v of variantRows || []) {
      const list = variantsByItem.get(v.menu_item_id) || [];
      list.push({
        id: v.id,
        menu_item_id: v.menu_item_id,
        name: v.name,
        price: Number(v.price) || 0,
        is_available: v.is_available !== false,
        sort_order: v.sort_order ?? null,
      });
      variantsByItem.set(v.menu_item_id, list);
    }

    const enrichedMenuItems = (menuItems || []).map((item) => ({
      ...item,
      variants: variantsByItem.get(item.id) || [],
    }));

    const categoryNames = [...new Set(enrichedMenuItems.map((item) => item.category))];
    const normalizedCategories = (categoryRows || []).map((cat) => ({
      id: cat.id,
      name: cat.name,
      menu_type: cat.menu_type || 'all_day',
      active_start_time: cat.active_start_time || null,
      active_end_time: cat.active_end_time || null,
    }));

    return new Response(
      JSON.stringify({
        success: true,
        restaurant: {
          id: restaurant.id,
          name: restaurant.name,
          slug: restaurant.slug,
          logo_url: restaurant.logo_url,
          description: restaurant.description,
          phone: restaurant.phone,
          whatsapp_phone_number: restaurant.whatsapp_phone_number,
          address: restaurant.address,
          website: restaurant.website,
          current_location_link: restaurant.current_location_link,
          operating_hours: restaurant.operating_hours,
          weekly_schedule: restaurant.weekly_schedule,
          social_media: restaurant.social_media,
          cuisine_types: restaurant.cuisine_types,
          rating: restaurant.rating,
          total_reviews: restaurant.total_reviews,
          qr_ordering_enabled: !!restaurant.qr_ordering_enabled,
          qr_service_charge_percent: restaurant.qr_service_charge_percent || 0,
          qr_payment_required: !!restaurant.qr_payment_required,
          payment_required: !!restaurant.qr_payment_required,
        },
        venue_config: settingsRow?.venue_config || {},
        timezone: settingsRow?.timezone || null,
        entity: entityId
          ? {
              type: entityType || 'table',
              id: entityId,
              name: entityName,
              qr_code_id: qrCodeId,
            }
          : null,
        payment: {
          upi_id: paymentSettings?.upi_id || null,
          upi_name: paymentSettings?.upi_name || null,
          is_available: !!paymentSettings?.upi_id,
        },
        categories: normalizedCategories,
        menu: {
          categories: categoryNames,
          categoryDetails: normalizedCategories,
          items: enrichedMenuItems,
        },
      }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200 }
    );
  } catch (error) {
    console.error('Error in customer-menu-api function:', error);
    return new Response(
      JSON.stringify({ error: 'Internal server error' }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
    );
  }
});
