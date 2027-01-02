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

interface OrderItem {
  menuItemId: string;
  variantId?: string;
  variantName?: string;
  quantity: number;
  price?: number;
  modifiers?: string[];
  specialInstructions?: string;
}

interface SubmitOrderRequest {
  restaurantId: string;
  entityType: string;
  entityId: string;
  customerName: string;
  customerPhone: string;
  specialInstructions?: string;
  paymentPreference?: 'room_bill' | 'upi';
  sessionId?: string;
  items: OrderItem[];
  totalAmount?: number;
}

serve(async (req) => {
  if (req.method === 'OPTIONS') {
    return new Response(null, { headers: corsHeaders });
  }

  // Rate limiting — prevent DDoS / fake order flooding
  const identifier = getRequestIdentifier(req);
  const rateLimitResult = checkRateLimit(identifier, RATE_LIMITS.STANDARD);
  if (!rateLimitResult.allowed) {
    return createRateLimitResponse(rateLimitResult, corsHeaders);
  }

  try {
    const supabaseClient = createClient(
      Deno.env.get('SUPABASE_URL') ?? '',
      Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? ''
    );

    const requestBody: SubmitOrderRequest = await req.json();
    const {
      restaurantId,
      entityType,
      entityId,
      customerName,
      customerPhone,
      specialInstructions,
      paymentPreference,
      sessionId,
      items,
    } = requestBody;

    const effectivePaymentPref: 'room_bill' | 'upi' =
      entityType === 'room'
        ? paymentPreference === 'upi'
          ? 'upi'
          : 'room_bill'
        : 'upi';

    if (!restaurantId || !entityType || !entityId || !items || items.length === 0) {
      return new Response(
        JSON.stringify({
          error: 'Missing required fields: restaurantId, entityType, entityId, items',
        }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
      );
    }

    if (!customerName || !customerPhone) {
      return new Response(
        JSON.stringify({
          error: 'Customer name and phone are required',
        }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
      );
    }

    // Validate quantities
    for (const item of items) {
      if (!item.menuItemId || typeof item.quantity !== 'number' || item.quantity <= 0) {
        return new Response(
          JSON.stringify({ error: 'Each item must have a valid menuItemId and positive quantity' }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
        );
      }
    }

    // Validate the QR entity exists and is active — blocks table/room ID manipulation
    const { data: qrRecord } = await supabaseClient
      .from('qr_codes')
      .select('id, is_active')
      .eq('entity_type', entityType)
      .eq('entity_id', entityId)
      .eq('restaurant_id', restaurantId)
      .eq('is_active', true)
      .maybeSingle();

    if (!qrRecord) {
      return new Response(
        JSON.stringify({ error: 'Invalid or deactivated QR code' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 403 }
      );
    }

    // Get entity name for display
    let entityName = '';
    if (entityType === 'table') {
      const { data: table } = await supabaseClient
        .from('restaurant_tables')
        .select('name')
        .eq('id', entityId)
        .maybeSingle();
      entityName = table?.name || 'Unknown Table';
    } else {
      const { data: room } = await supabaseClient
        .from('rooms')
        .select('name')
        .eq('id', entityId)
        .maybeSingle();
      entityName = room?.name || 'Unknown Room';
    }

    // Fetch menu item details to build order items with names and AUTHORITATIVE prices
    const menuItemIds = items.map((item) => item.menuItemId);
    const { data: menuItems, error: menuFetchError } = await supabaseClient
      .from('menu_items')
      .select('id, name, price')
      .in('id', menuItemIds)
      .eq('restaurant_id', restaurantId);

    if (menuFetchError || !menuItems) {
      return new Response(
        JSON.stringify({ error: 'Failed to fetch menu item details' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
      );
    }

    // Normalize variantId once so fetching, validation, pricing, and persistence agree
    const normalizedItems: OrderItem[] = items.map((item) => ({
      ...item,
      variantId:
        typeof item.variantId === 'string'
          ? item.variantId.trim() || undefined
          : undefined,
    }));

    // Fetch authoritative variants whenever any item specifies variantId
    const variantIds = Array.from(
      new Set(
        normalizedItems
          .map((item) => item.variantId || '')
          .filter(Boolean)
      )
    );
    const variantMap = new Map<string, { id: string; menu_item_id: string; name: string; price: number }>();
    if (variantIds.length > 0) {
      const { data: variantRows, error: variantFetchErr } = await supabaseClient
        .from('menu_item_variants')
        .select('id, menu_item_id, name, price, is_available')
        .in('id', variantIds)
        .eq('restaurant_id', restaurantId)
        .eq('is_available', true);

      if (variantFetchErr) {
        return new Response(
          JSON.stringify({ error: 'Failed to verify item variant pricing' }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
        );
      }
      for (const v of variantRows || []) {
        variantMap.set(v.id, {
          id: v.id,
          menu_item_id: v.menu_item_id,
          name: v.name,
          price: Number(v.price) || 0,
        });
      }
    }

    for (const item of normalizedItems) {
      const menuItem = menuItems.find((mi) => mi.id === item.menuItemId);
      if (!menuItem) {
        return new Response(
          JSON.stringify({ error: `Invalid menu item: ${item.menuItemId}` }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
        );
      }
      if (item.variantId) {
        const variant = variantMap.get(item.variantId);
        if (!variant || variant.menu_item_id !== item.menuItemId) {
          return new Response(
            JSON.stringify({ error: `Invalid or unavailable variant for item: ${menuItem.name}` }),
            { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
          );
        }
      }
    }

    const resolveUnitPrice = (
      menuItem: { id: string; price: number },
      item: OrderItem,
    ) => {
      if (item.variantId) {
        const variant = variantMap.get(item.variantId)!;
        return variant.price;
      }
      const modExtra = calculateModifierExtra(menuItem.price, item.modifiers);
      return Number(menuItem.price) + modExtra;
    };

    const calculateModifierExtra = (basePrice: number, modifiers?: string[]) => {
      if (!modifiers || !Array.isArray(modifiers) || modifiers.length === 0) return 0;

      const uniqueModifiers = new Set(
        modifiers
          .filter((m): m is string => typeof m === 'string')
          .map((m) => m.trim())
      );

      let extra = 0;
      for (const mod of uniqueModifiers) {
        switch (mod) {
          case 'Portion: Full / Large':
            extra += Math.round(basePrice * 0.4);
            break;
          case '+ Extra Cheese':
            extra += 40;
            break;
          case '+ Extra Garlic Dip':
            extra += 25;
            break;
          case '+ Peri Peri Seasoning':
            extra += 20;
            break;
          case '+ Extra Butter':
            extra += 20;
            break;
          default:
            break;
        }
      }
      return extra;
    };

    const calculatedTotal = normalizedItems.reduce((sum, item) => {
      const menuItem = menuItems.find((mi) => mi.id === item.menuItemId)!;
      return sum + resolveUnitPrice(menuItem, item) * item.quantity;
    }, 0);

    const formattedItems = normalizedItems.map((item) => {
      const menuItem = menuItems.find((mi) => mi.id === item.menuItemId)!;
      const variant = item.variantId ? variantMap.get(item.variantId) : undefined;
      const unitPrice = resolveUnitPrice(menuItem, item);
      const variantText = variant ? ` (${variant.name})` : '';
      const modText =
        !variant && item.modifiers && item.modifiers.length > 0
          ? ` (${item.modifiers.join(', ')})`
          : '';
      return `${item.quantity}x ${menuItem.name}${variantText}${modText} @${unitPrice}`;
    });

    const orderItems = normalizedItems.map((item) => {
      const menuItem = menuItems.find((mi) => mi.id === item.menuItemId)!;
      const variant = item.variantId ? variantMap.get(item.variantId) : undefined;
      return {
        id: item.menuItemId,
        variant_id: variant?.id || null,
        variant_name: variant?.name || null,
        name: variant ? `${menuItem.name} (${variant.name})` : menuItem.name,
        quantity: item.quantity,
        price: resolveUnitPrice(menuItem, item),
        modifiers: variant ? [variant.name] : (item.modifiers || []),
        specialInstructions: item.specialInstructions || '',
      };
    });

    // Validate and establish customer_order_session when sessionId is provided
    let validSessionId: string | null = null;
    if (sessionId) {
      const isUuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(sessionId);
      if (!isUuid) {
        return new Response(
          JSON.stringify({ error: 'Invalid sessionId format: must be a valid UUID' }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
        );
      }

      const { data: existingSession, error: sessionFetchErr } = await supabaseClient
        .from('customer_order_sessions')
        .select('id, restaurant_id, entity_type, entity_id, payment_status')
        .eq('id', sessionId)
        .maybeSingle();

      if (sessionFetchErr) {
        console.error('Error verifying customer session:', sessionFetchErr);
        return new Response(
          JSON.stringify({ error: 'Failed to verify session', details: sessionFetchErr.message }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
        );
      }

      if (existingSession) {
        if (
          existingSession.restaurant_id !== restaurantId ||
          existingSession.entity_type !== entityType ||
          existingSession.entity_id !== entityId
        ) {
          return new Response(
            JSON.stringify({ error: 'Session ID belongs to another table or entity' }),
            { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 403 }
          );
        }

        if (
          existingSession.payment_status === 'completed' ||
          existingSession.payment_status === 'settled' ||
          existingSession.payment_status === 'paid'
        ) {
          return new Response(
            JSON.stringify({ error: 'Session has already been settled' }),
            { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 409 }
          );
        }

        validSessionId = existingSession.id;
      } else {
        const { error: sessionInsertErr } = await supabaseClient
          .from('customer_order_sessions')
          .insert({
            id: sessionId,
            qr_code_id: qrRecord.id,
            restaurant_id: restaurantId,
            entity_type: entityType,
            entity_id: entityId,
            session_token: sessionId,
            payment_status: 'pending',
          });

        if (sessionInsertErr) {
          if (sessionInsertErr.code === '23505') {
            const { data: concurrentSession, error: refetchErr } = await supabaseClient
              .from('customer_order_sessions')
              .select('id, restaurant_id, entity_type, entity_id, payment_status')
              .eq('id', sessionId)
              .maybeSingle();

            if (refetchErr || !concurrentSession) {
              return new Response(
                JSON.stringify({
                  error: 'Failed to retrieve concurrent session',
                  details: refetchErr?.message,
                }),
                { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
              );
            }

            if (
              concurrentSession.restaurant_id !== restaurantId ||
              concurrentSession.entity_type !== entityType ||
              concurrentSession.entity_id !== entityId
            ) {
              return new Response(
                JSON.stringify({ error: 'Session ID belongs to another table or entity' }),
                { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 403 }
              );
            }

            if (
              concurrentSession.payment_status === 'completed' ||
              concurrentSession.payment_status === 'settled' ||
              concurrentSession.payment_status === 'paid'
            ) {
              return new Response(
                JSON.stringify({ error: 'Session has already been settled' }),
                { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 409 }
              );
            }

            validSessionId = concurrentSession.id;
          } else {
            console.error('Failed to create customer order session:', sessionInsertErr);
            return new Response(
              JSON.stringify({
                error: 'Failed to establish order session',
                details: sessionInsertErr.message,
              }),
              { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
            );
          }
        } else {
          validSessionId = sessionId;
        }
      }
    }

    // For room service orders, link to active checked-in reservation when present (1 retry on transient error)
    let activeReservationId: string | null = null;
    if (entityType === 'room') {
      for (let attempt = 0; attempt < 2; attempt++) {
        const { data: activeRes, error: resErr } = await supabaseClient
          .from('reservations')
          .select('id')
          .eq('restaurant_id', restaurantId)
          .eq('room_id', entityId)
          .eq('status', 'checked_in')
          .order('start_time', { ascending: false })
          .limit(1)
          .maybeSingle();

        if (!resErr) {
          activeReservationId = activeRes?.id ?? null;
          break;
        }
        console.warn(`Active reservation lookup attempt ${attempt + 1} failed:`, resErr.message);
      }
    }

    // Globally enforce staff approval for ALL restaurants:
    // Insert order in pending_approval state and do NOT insert kitchen_orders yet.
    const { data: order, error: orderError } = await supabaseClient
      .from('orders')
      .insert({
        restaurant_id: restaurantId,
        customer_name: customerName,
        customer_phone: customerPhone,
        items: formattedItems,
        kitchen_items: orderItems,
        total: calculatedTotal,
        status: 'pending_approval',
        kitchen_status: 'pending_approval',
        source: 'qr',
        order_type: entityType === 'table' ? 'dine-in' : 'room_service',
        payment_status: 'pending',
        is_qr_order: true,
        delivery_notes: specialInstructions || null,
        table_id: entityType === 'table' ? entityId : null,
        room_id: entityType === 'room' ? entityId : null,
        reservation_id: activeReservationId,
        entity_name: entityName,
        qr_session_id: validSessionId || null,
      })
      .select()
      .single();

    if (orderError || !order) {
      console.error('Error creating order:', orderError);
      return new Response(
        JSON.stringify({
          error: 'Failed to create order',
          details: orderError?.message,
        }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
      );
    }

    // Keep room_food_orders folio ledger in sync for room service orders (idempotent retry)
    let folioLinked: boolean | undefined = entityType === 'room' ? false : undefined;
    if (entityType === 'room') {
      for (let attempt = 0; attempt < 2; attempt++) {
        if (attempt > 0) {
          const { data: existingLedger } = await supabaseClient
            .from('room_food_orders')
            .select('id')
            .eq('order_id', order.id)
            .limit(1)
            .maybeSingle();
          if (existingLedger?.id) {
            folioLinked = true;
            break;
          }
        }

        const { error: roomFoodErr } = await supabaseClient
          .from('room_food_orders')
          .insert({
            restaurant_id: restaurantId,
            room_id: entityId,
            order_id: order.id,
            customer_name: customerName,
            items: orderItems,
            total: calculatedTotal,
            status: 'pending',
          });

        if (!roomFoodErr || roomFoodErr.code === '23505') {
          folioLinked = true;
          break;
        }
        console.error(`room_food_orders insert attempt ${attempt + 1} failed:`, roomFoodErr);
      }
    }

    // Notify active restaurant staff via staff_notifications (type = 'qr_order_approval')
    const totalItemCount = items.reduce((sum, item) => sum + item.quantity, 0);
    try {
      const { data: activeStaff } = await supabaseClient
        .from('staff')
        .select('id, status')
        .eq('restaurant_id', restaurantId)
        .or('status.eq.active,status.is.null');

      if (activeStaff && activeStaff.length > 0) {
        const notifications = activeStaff.map((s) => ({
          restaurant_id: restaurantId,
          staff_id: s.id,
          title: `New QR Order (${entityName})`,
          message: `${customerName} placed ${totalItemCount} item(s) for ₹${calculatedTotal.toFixed(2)} — awaiting staff approval.`,
          type: 'qr_order_approval',
          reference_type: 'order',
          reference_id: order.id,
          is_read: false,
        }));

        const { error: notifErr } = await supabaseClient
          .from('staff_notifications')
          .insert(notifications);

        if (notifErr) {
          console.error('Error inserting staff_notifications:', notifErr);
        }
      }
    } catch (notifCatchErr) {
      console.error('Exception sending staff_notifications:', notifCatchErr);
    }

    // Fetch payment settings for UPI details
    const { data: paymentSettings } = await supabaseClient
      .from('payment_settings')
      .select('upi_id, upi_name')
      .eq('restaurant_id', restaurantId)
      .eq('is_active', true)
      .maybeSingle();

    let upiPaymentLink = null;
    if (paymentSettings?.upi_id) {
      const upiId = paymentSettings.upi_id;
      const businessName = paymentSettings.upi_name || 'Restaurant';
      const amount = calculatedTotal.toFixed(2);
      const orderRef = order.id.substring(0, 8).toUpperCase();

      upiPaymentLink = `upi://pay?pa=${encodeURIComponent(upiId)}&pn=${encodeURIComponent(businessName)}&am=${amount}&cu=INR&tn=Order%20${orderRef}`;
    }

    // Send WhatsApp notification
    try {
      const { data: restaurant } = await supabaseClient
        .from('restaurants')
        .select('name')
        .eq('id', restaurantId)
        .single();

      const restaurantNameStr = restaurant?.name || 'Our Restaurant';

      const whatsappPayload = {
        action: 'send_template',
        templateName: 'qr_order_created',
        recipientType: 'customer',
        customerPhone,
        restaurantId,
        orderId: order.id,
        templateParams: [
          customerName,
          restaurantNameStr,
          order.id.substring(0, 8).toUpperCase(),
          totalItemCount.toString(),
          `₹${calculatedTotal.toFixed(2)}`,
        ],
        buttonValues: [order.id],
      };

      await supabaseClient.functions.invoke('send-whatsapp-unified', {
        body: whatsappPayload,
      });
    } catch (waError) {
      console.error('Error sending WhatsApp notification:', waError);
    }

    const orderNumber = order.id.substring(0, 8).toUpperCase();

    return new Response(
      JSON.stringify({
        success: true,
        orderId: order.id,
        order_id: order.id,
        orderNumber,
        order_number: orderNumber,
        status: order.status,
        kitchen_status: order.kitchen_status,
        sessionId: validSessionId || undefined,
        folioLinked,
        reservationLinked: entityType === 'room' ? Boolean(activeReservationId) : undefined,
        message: 'Order submitted and awaiting staff approval.',
        payment: {
          required: !(entityType === 'room' && effectivePaymentPref === 'room_bill'),
          method:
            entityType === 'room' && effectivePaymentPref === 'room_bill'
              ? 'room_bill'
              : paymentSettings?.upi_id
                ? 'upi'
                : 'pending',
          upi: paymentSettings
            ? {
                id: paymentSettings.upi_id,
                name: paymentSettings.upi_name,
                paymentLink: upiPaymentLink,
                amount: calculatedTotal,
              }
            : null,
        },
      }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 201 }
    );
  } catch (error) {
    console.error('Error in submit-qr-order function:', error);
    return new Response(
      JSON.stringify({ error: 'Internal server error' }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
    );
  }
});
