import { serve } from 'https://deno.land/std@0.168.0/http/server.ts';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

type ManageAction = 'accept' | 'reject' | 'mark_served' | 'cancel';

interface EditedOrderItem {
  menuItemId?: string;
  id?: string;
  name?: string;
  quantity: number;
  price?: number;
  modifiers?: string[];
  specialInstructions?: string;
}

interface ManageQROrderRequest {
  action: ManageAction;
  orderId: string;
  sessionId?: string;
  reason?: string;
  rejectedReason?: string;
  notes?: string;
  items?: EditedOrderItem[];
}

const UUID_REGEX = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

function calculateModifierExtra(basePrice: number, modifiers?: string[]): number {
  if (!modifiers || !Array.isArray(modifiers) || modifiers.length === 0) return 0;

  const uniqueModifiers = new Set(
    modifiers.filter((m): m is string => typeof m === 'string').map((m) => m.trim())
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
      case '+ Extra Butter':
        extra += 20;
        break;
      default:
        break;
    }
  }
  return extra;
}

function parseFormattedItemStrings(items: unknown[]): Array<{
  name: string;
  quantity: number;
  price: number;
  notes: string[];
}> {
  if (!Array.isArray(items)) return [];
  return items.map((entry) => {
    if (typeof entry === 'object' && entry !== null) {
      const obj = entry as Record<string, any>;
      const notes: string[] = Array.isArray(obj.notes)
        ? [...obj.notes]
        : Array.isArray(obj.modifiers)
          ? [...obj.modifiers]
          : [];
      if (obj.specialInstructions) {
        notes.push(`Note: ${obj.specialInstructions}`);
      }
      return {
        name: String(obj.name || obj.menuItemName || 'Item'),
        quantity: Number(obj.quantity) || 1,
        price: Number(obj.price) || 0,
        notes,
      };
    }

    const raw = String(entry || '').trim();
    const match = raw.match(/^(\d+)x\s+(.+?)(?:\s*\(([^)]+)\))?(?:\s*@([\d.]+))?$/);
    if (match) {
      const quantity = Number(match[1]) || 1;
      const name = match[2].trim();
      const modStr = match[3] ? match[3].split(',').map((s) => s.trim()).filter(Boolean) : [];
      const price = match[4] ? Number(match[4]) : 0;
      return { name, quantity, price, notes: modStr };
    }
    return { name: raw || 'Item', quantity: 1, price: 0, notes: [] };
  });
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

  try {
    const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
    const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
    const anonKey = Deno.env.get('SUPABASE_ANON_KEY') ?? '';

    const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey);

    const body: ManageQROrderRequest = await req.json();
    const { action, orderId, sessionId, reason, rejectedReason, notes, items } = body;

    if (!action || !['accept', 'reject', 'mark_served', 'cancel'].includes(action)) {
      return new Response(
        JSON.stringify({ error: 'Invalid action. Expected accept, reject, mark_served, or cancel.' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
      );
    }

    if (!orderId || !UUID_REGEX.test(orderId)) {
      return new Response(
        JSON.stringify({ error: 'Invalid or missing orderId' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
      );
    }

    // Fetch target order
    const { data: order, error: orderFetchError } = await supabaseAdmin
      .from('orders')
      .select('*')
      .eq('id', orderId)
      .maybeSingle();

    if (orderFetchError || !order) {
      return new Response(
        JSON.stringify({ error: 'Order not found' }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 404 }
      );
    }

    // Determine caller authentication & restaurant access
    const authHeader = req.headers.get('Authorization');
    let authUser: { id: string } | null = null;
    let isAuthorizedStaff = false;
    let staffDisplayName = 'QR Order';

    if (authHeader && authHeader.toLowerCase().startsWith('bearer ')) {
      const supabaseUser = createClient(supabaseUrl, anonKey, {
        global: { headers: { Authorization: authHeader } },
      });

      const {
        data: { user },
        error: authErr,
      } = await supabaseUser.auth.getUser();

      if (!authErr && user) {
        authUser = { id: user.id };

        const { data: profile } = await supabaseAdmin
          .from('profiles')
          .select('id, restaurant_id, first_name, last_name, role')
          .eq('id', user.id)
          .maybeSingle();

        if (profile?.first_name || profile?.last_name) {
          staffDisplayName = [profile.first_name, profile.last_name].filter(Boolean).join(' ').trim();
        }

        if (profile?.restaurant_id === order.restaurant_id) {
          isAuthorizedStaff = true;
        } else {
          const [{ data: accessibleIds }, { data: isAdmin }] = await Promise.all([
            supabaseUser.rpc('get_user_accessible_restaurants', { p_user_id: user.id }),
            supabaseUser.rpc('is_platform_admin'),
          ]);

          if (
            isAdmin === true ||
            (Array.isArray(accessibleIds) && accessibleIds.includes(order.restaurant_id))
          ) {
            isAuthorizedStaff = true;
          }
        }
      }
    }

    // Authorization check per action
    if (action === 'cancel') {
      if (!isAuthorizedStaff) {
        // Guest cancel path: must match sessionId and still be pending_approval
        if (authUser && !isAuthorizedStaff) {
          // Authenticated user from another restaurant cannot cancel unless matching guest sessionId
          if (!sessionId || order.qr_session_id !== sessionId) {
            return new Response(
              JSON.stringify({ error: 'Forbidden: you do not have permission to cancel this order' }),
              { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 403 }
            );
          }
        }
        if (!sessionId || !UUID_REGEX.test(sessionId) || order.qr_session_id !== sessionId) {
          return new Response(
            JSON.stringify({ error: 'Unauthorized: valid sessionId required to cancel order' }),
            { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 403 }
          );
        }
        if (order.status !== 'pending_approval') {
          return new Response(
            JSON.stringify({
              error: `Order cannot be cancelled by guest once status is '${order.status}'`,
            }),
            { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 409 }
          );
        }
      } else if (!['pending_approval', 'confirmed', 'pending'].includes(order.status)) {
        return new Response(
          JSON.stringify({
            error: `Order with status '${order.status}' cannot be cancelled here`,
          }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 409 }
        );
      }
    } else {
      // accept, reject, mark_served require authenticated restaurant staff
      if (!authUser) {
        return new Response(
          JSON.stringify({ error: 'Unauthorized' }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 401 }
        );
      }
      if (!isAuthorizedStaff) {
        return new Response(
          JSON.stringify({ error: 'Forbidden: user does not belong to this restaurant' }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 403 }
        );
      }
    }

    const nowIso = new Date().toISOString();

    if (action === 'accept') {
      if (order.status !== 'pending_approval') {
        return new Response(
          JSON.stringify({
            error: `Order cannot be accepted because current status is '${order.status}'`,
          }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 409 }
        );
      }

      let updatedFormattedItems: string[] | undefined;
      let updatedKitchenItemsJson: Array<Record<string, unknown>> | undefined;
      let updatedTotal: number | undefined;
      let kitchenOrderItems: Array<{
        name: string;
        quantity: number;
        price: number;
        notes: string[];
      }> = [];

      if (Array.isArray(items) && items.length > 0) {
        for (const item of items) {
          if (typeof item.quantity !== 'number' || item.quantity <= 0) {
            return new Response(
              JSON.stringify({ error: 'Each edited item must have a positive quantity' }),
              { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 400 }
            );
          }
        }

        const requestedIds = items
          .map((i) => i.menuItemId || i.id)
          .filter((id): id is string => typeof id === 'string' && UUID_REGEX.test(id));

        let dbMenuMap = new Map<string, { id: string; name: string; price: number }>();
        if (requestedIds.length > 0) {
          const { data: dbMenuItems } = await supabaseAdmin
            .from('menu_items')
            .select('id, name, price')
            .eq('restaurant_id', order.restaurant_id)
            .in('id', requestedIds);

          for (const mi of dbMenuItems || []) {
            dbMenuMap.set(mi.id, mi);
          }
        }

        updatedTotal = 0;
        updatedFormattedItems = [];
        updatedKitchenItemsJson = [];
        kitchenOrderItems = [];

        for (const item of items) {
          const lookupId = item.menuItemId || item.id;
          const dbItem = lookupId ? dbMenuMap.get(lookupId) : undefined;
          const itemName = dbItem?.name || item.name || 'Item';
          const basePrice = dbItem ? Number(dbItem.price) : Number(item.price || 0);
          const modifiers = Array.isArray(item.modifiers) ? item.modifiers : [];
          const modExtra = dbItem ? calculateModifierExtra(basePrice, modifiers) : 0;
          const unitPrice = basePrice + modExtra;

          updatedTotal += unitPrice * item.quantity;

          const modText = modifiers.length > 0 ? ` (${modifiers.join(', ')})` : '';
          updatedFormattedItems.push(`${item.quantity}x ${itemName}${modText} @${unitPrice}`);

          updatedKitchenItemsJson.push({
            id: lookupId || null,
            name: itemName,
            quantity: item.quantity,
            price: unitPrice,
            modifiers,
            specialInstructions: item.specialInstructions || '',
          });

          const itemNotes = [...modifiers];
          if (item.specialInstructions) {
            itemNotes.push(`Note: ${item.specialInstructions}`);
          }
          kitchenOrderItems.push({
            name: itemName,
            quantity: item.quantity,
            price: unitPrice,
            notes: itemNotes,
          });
        }
      } else if (Array.isArray(order.kitchen_items) && order.kitchen_items.length > 0) {
        kitchenOrderItems = parseFormattedItemStrings(order.kitchen_items);
      } else {
        kitchenOrderItems = parseFormattedItemStrings(order.items || []);
      }

      const orderUpdatePayload: Record<string, unknown> = {
        status: 'confirmed',
        kitchen_status: 'new',
        approved_by: authUser!.id,
        approved_at: nowIso,
        updated_at: nowIso,
      };

      if (updatedFormattedItems) {
        orderUpdatePayload.items = updatedFormattedItems;
        orderUpdatePayload.kitchen_items = updatedKitchenItemsJson;
        orderUpdatePayload.total = updatedTotal;
      }
      if (notes !== undefined) {
        orderUpdatePayload.delivery_notes = notes;
      }

      const { data: updatedOrder, error: updateErr } = await supabaseAdmin
        .from('orders')
        .update(orderUpdatePayload)
        .eq('id', order.id)
        .select()
        .single();

      if (updateErr || !updatedOrder) {
        console.error('Error updating order on accept:', updateErr);
        return new Response(
          JSON.stringify({ error: 'Failed to accept order', details: updateErr?.message }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
        );
      }

      // Insert into kitchen_orders now that staff has approved
      const { data: kitchenOrder, error: kitchenErr } = await supabaseAdmin
        .from('kitchen_orders')
        .insert({
          order_id: order.id,
          restaurant_id: order.restaurant_id,
          table_number: order.entity_name || 'QR',
          customer_name: order.customer_name,
          customer_phone: order.customer_phone,
          server_name: staffDisplayName,
          items: kitchenOrderItems,
          status: 'new',
          source: 'qr',
          order_type: order.order_type === 'room_service' ? 'room_service' : 'dine_in',
        })
        .select()
        .single();

      if (kitchenErr) {
        console.error('Error inserting kitchen_order on accept:', kitchenErr);
        return new Response(
          JSON.stringify({
            error: 'Order confirmed but failed to dispatch to kitchen',
            details: kitchenErr.message,
          }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
        );
      }

      if (order.table_id) {
        await supabaseAdmin
          .from('restaurant_tables')
          .update({ status: 'occupied' })
          .eq('id', order.table_id);
      }

      return new Response(
        JSON.stringify({
          success: true,
          order: updatedOrder,
          kitchenOrder,
          message: 'QR order accepted and sent to kitchen.',
        }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200 }
      );
    }

    if (action === 'reject') {
      if (order.status !== 'pending_approval') {
        return new Response(
          JSON.stringify({
            error: `Order cannot be rejected because current status is '${order.status}'`,
          }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 409 }
        );
      }

      const finalReason = (rejectedReason || reason || 'Rejected by staff').trim();
      const { data: updatedOrder, error: rejectErr } = await supabaseAdmin
        .from('orders')
        .update({
          status: 'cancelled',
          kitchen_status: 'cancelled',
          rejected_reason: finalReason,
          cancellation_reason: finalReason,
          cancelled_at: nowIso,
          cancelled_by: authUser!.id,
          updated_at: nowIso,
        })
        .eq('id', order.id)
        .select()
        .single();

      if (rejectErr || !updatedOrder) {
        return new Response(
          JSON.stringify({ error: 'Failed to reject order', details: rejectErr?.message }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
        );
      }

      return new Response(
        JSON.stringify({
          success: true,
          order: updatedOrder,
          message: 'QR order rejected.',
        }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200 }
      );
    }

    if (action === 'mark_served') {
      if (order.status === 'cancelled' || order.status === 'pending_approval') {
        return new Response(
          JSON.stringify({
            error: `Order with status '${order.status}' cannot be marked served`,
          }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 409 }
        );
      }

      const { data: updatedOrder, error: servedErr } = await supabaseAdmin
        .from('orders')
        .update({
          status: 'completed',
          kitchen_status: 'served',
          completed_at: nowIso,
          updated_at: nowIso,
        })
        .eq('id', order.id)
        .select()
        .single();

      if (servedErr || !updatedOrder) {
        return new Response(
          JSON.stringify({ error: 'Failed to mark order served', details: servedErr?.message }),
          { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
        );
      }

      await supabaseAdmin
        .from('kitchen_orders')
        .update({
          status: 'completed',
          completed_at: nowIso,
          bumped_at: nowIso,
          updated_at: nowIso,
        })
        .eq('order_id', order.id);

      return new Response(
        JSON.stringify({
          success: true,
          order: updatedOrder,
          message: 'Order marked as served.',
        }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200 }
      );
    }

    // action === 'cancel'
    const cancelReason = (
      reason ||
      rejectedReason ||
      (isAuthorizedStaff ? 'Cancelled by staff' : 'Cancelled by guest')
    ).trim();

    const { data: cancelledOrder, error: cancelErr } = await supabaseAdmin
      .from('orders')
      .update({
        status: 'cancelled',
        kitchen_status: 'cancelled',
        rejected_reason: cancelReason,
        cancellation_reason: cancelReason,
        cancelled_at: nowIso,
        cancelled_by: isAuthorizedStaff && authUser ? authUser.id : null,
        updated_at: nowIso,
      })
      .eq('id', order.id)
      .select()
      .single();

    if (cancelErr || !cancelledOrder) {
      return new Response(
        JSON.stringify({ error: 'Failed to cancel order', details: cancelErr?.message }),
        { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
      );
    }

    return new Response(
      JSON.stringify({
        success: true,
        order: cancelledOrder,
        message: 'Order cancelled.',
      }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 200 }
    );
  } catch (error: any) {
    console.error('Error in manage-qr-order function:', error);
    return new Response(
      JSON.stringify({ error: 'Internal server error', details: error?.message }),
      { headers: { ...corsHeaders, 'Content-Type': 'application/json' }, status: 500 }
    );
  }
});
