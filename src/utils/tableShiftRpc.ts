import { supabase } from "@/integrations/supabase/client";

export type TableShiftMode = "shift" | "merge" | "swap";
export type VacatedTableStatus = "available" | "dirty";

export interface ExecuteTableShiftParams {
  restaurantId: string;
  fromTableId: string;
  fromTableName: string;
  toTableId: string;
  toTableName: string;
  mode?: TableShiftMode;
  vacatedStatus?: VacatedTableStatus;
  kitchenOrderId?: string | null;
  reason?: string | null;
  staffName?: string | null;
}

export interface TableShiftResult {
  success: boolean;
  mode: TableShiftMode;
  fromTableId: string;
  fromTableName: string;
  toTableId: string;
  toTableName: string;
  vacatedStatus: VacatedTableStatus;
  offlineQueued?: boolean;
  shiftedOrdersCount: number;
  shiftedKitchenOrdersCount: number;
}

const ACTIVE_ORDER_STATUSES = [
  "pending",
  "confirmed",
  "preparing",
  "ready",
  "held",
  "pending_approval",
];

const ACTIVE_KITCHEN_STATUSES = [
  "new",
  "pending",
  "preparing",
  "cooking",
  "ready",
  "held",
];

const OCCUPIED_TABLE_STATUSES = new Set([
  "occupied",
  "seated",
  "served",
  "billed",
]);

/** Format a table name consistently as "Table <name>" unless already prefixed. */
export function formatTableLabel(name: string): string {
  const trimmed = (name || "").trim();
  if (!trimmed) return "Table";
  return /^table/i.test(trimmed) ? trimmed : `Table ${trimmed}`;
}

/** Return true if a stored customer/entity name is an auto-generated table placeholder. */
export function isAutoTableLabel(
  value: string | null | undefined,
  tableName: string,
): boolean {
  if (!value) return false;
  const norm = value.trim().toLowerCase();
  const raw = tableName.trim().toLowerCase();
  const labeled = formatTableLabel(tableName).toLowerCase();
  const bare = raw.replace(/^table\s+/, "");
  return (
    norm === raw ||
    norm === labeled ||
    norm === `table ${bare}` ||
    (/^\d+$/.test(bare) && norm === bare)
  );
}

/** Build the kitchen_orders.source string for the destination table while preserving QR origin. */
export function buildShiftedSource(
  toTableName: string,
  existingSource?: string | null,
): string {
  if (existingSource && existingSource.trim().toLowerCase() === "qr") {
    return "qr";
  }
  return `QSR-${formatTableLabel(toTableName)}`;
}

/** Append a shift/merge audit note without overwriting existing guest delivery notes. */
export function appendShiftNote(
  existingNotes: string | null | undefined,
  fromTableName: string,
  mode: TableShiftMode,
  reason?: string | null,
): string {
  const verb =
    mode === "merge"
      ? "Merged from"
      : mode === "swap"
        ? "Swapped with"
        : "Shifted from";
  const reasonSuffix = reason && reason.trim() ? ` (${reason.trim()})` : "";
  const entry = `[${verb} ${formatTableLabel(fromTableName)}${reasonSuffix}]`;
  const base = (existingNotes || "").trim();
  return base ? `${base}\n${entry}` : entry;
}

function matchesKitchenOrderToTable(
  ko: {
    id: string;
    order_id?: string | null;
    table_number?: string | null;
    source?: string | null;
  },
  tableName: string,
  linkedOrderIds: Set<string>,
  explicitKitchenOrderId?: string | null,
): boolean {
  if (explicitKitchenOrderId && ko.id === explicitKitchenOrderId) return true;
  if (ko.order_id && linkedOrderIds.has(ko.order_id)) return true;

  const raw = tableName.trim().toLowerCase();
  const labeled = formatTableLabel(tableName).toLowerCase();
  const bare = raw.replace(/^table\s+/, "");

  const tn = (ko.table_number || "").trim().toLowerCase();
  if (tn && (tn === raw || tn === labeled || tn === bare)) {
    return true;
  }

  const src = (ko.source || "").trim().toLowerCase();
  return (
    src === `qsr-${raw}` ||
    src === `qsr-${labeled}` ||
    src === `pos-${raw}` ||
    src === `pos-${labeled}`
  );
}

function matchesOrderToTable(
  order: {
    id: string;
    table_id?: string | null;
    entity_name?: string | null;
    customer_name?: string | null;
  },
  tableId: string,
  tableName: string,
  linkedKitchenOrderIds: Set<string>,
): boolean {
  if (order.table_id === tableId) return true;
  if (linkedKitchenOrderIds.has(order.id)) return true;
  if (!order.table_id) {
    if (isAutoTableLabel(order.entity_name, tableName)) return true;
    if (isAutoTableLabel(order.customer_name, tableName)) return true;
  }
  return false;
}

function isMissingShiftRpcError(error: { code?: string; message?: string } | null): boolean {
  if (!error) return false;
  if (error.code === "PGRST202" || error.code === "42883") return true;
  const msg = String(error.message || "").toLowerCase();
  return msg.includes("shift_table") && (msg.includes("could not find") || msg.includes("does not exist"));
}

function throwIfPostgrestError(
  error: { code?: string; message?: string } | null | undefined,
  context: string,
): void {
  if (!error) return;
  const raw = String(error.message || context);
  if (error.code === "42501" || raw.toLowerCase().includes("row-level security")) {
    throw new Error(`Permission denied during ${context}: ${raw}`);
  }
  throw new Error(raw);
}

async function updateTableStatusStrict(
  tableId: string,
  status: string,
  nowIso: string,
): Promise<void> {
  const { error } = await supabase
    .from("restaurant_tables")
    .update({ status, updated_at: nowIso })
    .eq("id", tableId);
  throwIfPostgrestError(error, "updating table status");
}

/**
 * Execute table shift/merge/swap online using atomic `shift_table` RPC first,
 * falling back cleanly to multi-table Supabase updates if the RPC migration has not yet been applied.
 */
export async function executeOnlineTableShift(
  params: ExecuteTableShiftParams,
): Promise<TableShiftResult> {
  const mode: TableShiftMode = params.mode || "shift";
  const vacatedStatus: VacatedTableStatus =
    params.vacatedStatus === "dirty" ? "dirty" : "available";

  if (params.fromTableId === params.toTableId) {
    throw new Error("Source and destination tables must be different.");
  }

  const { data: rpcData, error: rpcError } = await supabase.rpc(
    "shift_table" as never,
    {
      p_restaurant_id: params.restaurantId,
      p_from_table_id: params.fromTableId,
      p_to_table_id: params.toTableId,
      p_mode: mode,
      p_vacated_status: vacatedStatus,
      p_kitchen_order_id: params.kitchenOrderId || null,
      p_reason: params.reason || null,
    } as never,
  );

  if (!rpcError && rpcData) {
    const res = rpcData as Record<string, unknown>;
    return {
      success: true,
      mode: (res.mode as TableShiftMode) || mode,
      fromTableId: String(res.from_table_id || params.fromTableId),
      fromTableName: String(res.from_table_name || params.fromTableName),
      toTableId: String(res.to_table_id || params.toTableId),
      toTableName: String(res.to_table_name || params.toTableName),
      vacatedStatus,
      shiftedOrdersCount: Number(res.shifted_orders_count || 0),
      shiftedKitchenOrdersCount: Number(res.shifted_kitchen_orders_count || 0),
    };
  }

  if (rpcError && !isMissingShiftRpcError(rpcError)) {
    const msg = String(rpcError.message || "Failed to shift table");
    if (msg.includes("DESTINATION_TABLE_OCCUPIED")) {
      throw new Error(`${formatTableLabel(params.toTableName)} is already occupied.`);
    }
    throw new Error(msg);
  }

  return executeFallbackClientTableShift({ ...params, mode, vacatedStatus });
}

async function executeFallbackClientTableShift(
  params: Required<Pick<ExecuteTableShiftParams, "restaurantId" | "fromTableId" | "fromTableName" | "toTableId" | "toTableName">> &
    ExecuteTableShiftParams & { mode: TableShiftMode; vacatedStatus: VacatedTableStatus },
): Promise<TableShiftResult> {
  const nowIso = new Date().toISOString();
  const {
    restaurantId,
    fromTableId,
    fromTableName,
    toTableId,
    toTableName,
    mode,
    vacatedStatus,
    kitchenOrderId,
    reason,
    staffName,
  } = params;

  const { data: tableRows, error: tablesErr } = await supabase
    .from("restaurant_tables")
    .select("id, name, status")
    .eq("restaurant_id", restaurantId)
    .in("id", [fromTableId, toTableId]);

  if (tablesErr) throwIfPostgrestError(tablesErr, "loading tables");
  const fromRow = tableRows?.find((t) => t.id === fromTableId);
  const toRow = tableRows?.find((t) => t.id === toTableId);
  if (!fromRow || !toRow) {
    throw new Error("Source or destination table was not found.");
  }

  const [{ data: activeOrdersRaw, error: ordersErr }, { data: activeKitchenRaw, error: koErr }] =
    await Promise.all([
      supabase
        .from("orders")
        .select(
          "id, table_id, entity_name, customer_name, delivery_notes, items, kitchen_items, total, original_subtotal, discount_amount, status, payment_status, reservation_id, created_at",
        )
        .eq("restaurant_id", restaurantId)
        .in("status", ACTIVE_ORDER_STATUSES),
      supabase
        .from("kitchen_orders")
        .select(
          "id, order_id, table_number, source, customer_name, items, item_completion_status, status, created_at",
        )
        .eq("restaurant_id", restaurantId)
        .in("status", ACTIVE_KITCHEN_STATUSES),
    ]);

  if (ordersErr) throwIfPostgrestError(ordersErr, "loading active orders");
  if (koErr) throwIfPostgrestError(koErr, "loading active kitchen orders");

  const allOrders = (activeOrdersRaw || []).filter(
    (o) =>
      !(
        String(o.status || "").toLowerCase() === "pending" &&
        ["paid", "completed", "refunded"].includes(
          String((o as any).payment_status || "").toLowerCase(),
        )
      ),
  );
  const rawKitchen = activeKitchenRaw || [];

  // Exclude kitchen_orders whose parent order is already paid/completed/cancelled
  const activeOrderIds = new Set(allOrders.map((o) => o.id));
  const missingOrderIds = Array.from(
    new Set(
      rawKitchen
        .map((ko) => ko.order_id)
        .filter((oid): oid is string => Boolean(oid) && !activeOrderIds.has(oid)),
    ),
  );
  const closedLinkedOrderIds = new Set<string>();
  if (missingOrderIds.length > 0) {
    const { data: linkedRows } = await supabase
      .from("orders")
      .select("id, status, payment_status")
      .in("id", missingOrderIds);
    for (const lr of linkedRows || []) {
      const st = String(lr.status || "").toLowerCase();
      const pst = String((lr as any).payment_status || "").toLowerCase();
      if (
        ["completed", "cancelled", "nc"].includes(st) ||
        (st === "pending" && ["paid", "completed", "refunded"].includes(pst))
      ) {
        closedLinkedOrderIds.add(lr.id);
      }
    }
  }
  const allKitchen = rawKitchen.filter(
    (ko) => !ko.order_id || !closedLinkedOrderIds.has(ko.order_id),
  );

  const fromOrderIdSet = new Set(
    allOrders
      .filter((o) => matchesOrderToTable(o, fromTableId, fromRow.name, new Set()))
      .map((o) => o.id),
  );
  const fromKitchen = allKitchen.filter((ko) =>
    matchesKitchenOrderToTable(ko, fromRow.name, fromOrderIdSet, kitchenOrderId),
  );
  fromKitchen.forEach((ko) => {
    if (ko.order_id) fromOrderIdSet.add(ko.order_id);
  });
  const fromOrders = allOrders.filter((o) =>
    matchesOrderToTable(o, fromTableId, fromRow.name, fromOrderIdSet),
  );

  const toOrderIdSet = new Set(
    allOrders
      .filter((o) => matchesOrderToTable(o, toTableId, toRow.name, new Set()))
      .map((o) => o.id),
  );
  const toKitchen = allKitchen.filter((ko) =>
    matchesKitchenOrderToTable(ko, toRow.name, toOrderIdSet, null),
  );
  toKitchen.forEach((ko) => {
    if (ko.order_id) toOrderIdSet.add(ko.order_id);
  });
  const toOrders = allOrders.filter((o) =>
    matchesOrderToTable(o, toTableId, toRow.name, toOrderIdSet),
  );

  const destTableBusy = toKitchen.length > 0 || toOrders.length > 0;

  if (mode === "shift" && destTableBusy) {
    throw new Error(`${formatTableLabel(toRow.name)} is already occupied.`);
  }

  const [
    { data: fromSessionsRaw },
    { data: toSessionsRaw },
    { data: fromResRaw },
    { data: toResRaw },
  ] = await Promise.all([
    supabase
      .from("customer_order_sessions")
      .select("id")
      .eq("restaurant_id", restaurantId)
      .eq("entity_type", "table")
      .eq("entity_id", fromTableId)
      .neq("payment_status", "completed"),
    mode === "swap"
      ? supabase
          .from("customer_order_sessions")
          .select("id")
          .eq("restaurant_id", restaurantId)
          .eq("entity_type", "table")
          .eq("entity_id", toTableId)
          .neq("payment_status", "completed")
      : Promise.resolve({ data: [] as Array<{ id: string }> }),
    supabase
      .from("table_reservations")
      .select("id")
      .eq("restaurant_id", restaurantId)
      .eq("table_id", fromTableId)
      .eq("status", "seated"),
    mode === "swap"
      ? supabase
          .from("table_reservations")
          .select("id")
          .eq("restaurant_id", restaurantId)
          .eq("table_id", toTableId)
          .eq("status", "seated")
      : Promise.resolve({ data: [] as Array<{ id: string }> }),
  ]);

  const moveRecordsToTable = async (
    ordersToMove: typeof fromOrders,
    kitchenToMove: typeof fromKitchen,
    srcName: string,
    dstId: string,
    dstName: string,
    sessionIds: string[],
    seatedResIds: string[],
  ) => {
    const dstLabel = formatTableLabel(dstName);
    for (const o of ordersToMove) {
      const { error } = await supabase
        .from("orders")
        .update({
          table_id: dstId,
          entity_name: dstName,
          customer_name: isAutoTableLabel(o.customer_name, srcName)
            ? dstLabel
            : o.customer_name,
          delivery_notes: appendShiftNote(o.delivery_notes, srcName, mode, reason),
          updated_at: nowIso,
        })
        .eq("id", o.id);
      throwIfPostgrestError(error, "moving order to destination table");
    }

    for (const ko of kitchenToMove) {
      const { error } = await supabase
        .from("kitchen_orders")
        .update({
          table_number: dstName,
          source: buildShiftedSource(dstName, ko.source),
          customer_name: isAutoTableLabel(ko.customer_name, srcName)
            ? dstLabel
            : ko.customer_name,
          updated_at: nowIso,
        })
        .eq("id", ko.id);
      throwIfPostgrestError(error, "moving kitchen order to destination table");
    }

    if (sessionIds.length > 0) {
      const { error: sessionErr } = await supabase
        .from("customer_order_sessions")
        .update({ entity_id: dstId, updated_at: nowIso })
        .in("id", sessionIds);
      throwIfPostgrestError(sessionErr, "reassigning QR order session");
    }

    const orderResIds = ordersToMove
      .map((o) => o.reservation_id)
      .filter((id): id is string => Boolean(id));
    const allResIds = Array.from(new Set([...orderResIds, ...seatedResIds]));
    if (allResIds.length > 0) {
      const { error: resErr } = await supabase
        .from("table_reservations")
        .update({ table_id: dstId, updated_at: nowIso })
        .in("id", allResIds);
      throwIfPostgrestError(resErr, "reassigning table reservation");
    }
  };

  const fromSessionIds = (fromSessionsRaw || []).map((s) => s.id);
  const toSessionIds = (toSessionsRaw || []).map((s) => s.id);
  const fromResIds = (fromResRaw || []).map((r) => r.id);
  const toResIds = (toResRaw || []).map((r) => r.id);

  if (mode === "shift") {
    await moveRecordsToTable(
      fromOrders,
      fromKitchen,
      fromRow.name,
      toTableId,
      toRow.name,
      fromSessionIds,
      fromResIds,
    );
    const destStatus = OCCUPIED_TABLE_STATUSES.has((fromRow.status || "").toLowerCase())
      ? fromRow.status
      : "occupied";
    await updateTableStatusStrict(fromTableId, vacatedStatus, nowIso);
    await updateTableStatusStrict(toTableId, destStatus, nowIso);
  } else if (mode === "merge") {
    if (toOrders.length === 0 && toKitchen.length === 0) {
      await moveRecordsToTable(
        fromOrders,
        fromKitchen,
        fromRow.name,
        toTableId,
        toRow.name,
        fromSessionIds,
        fromResIds,
      );
    } else {
      if (toOrders.length > 0 && fromOrders.length > 0) {
        const primaryDestOrder = [...toOrders].sort((a, b) =>
          String(a.created_at).localeCompare(String(b.created_at)),
        )[0];
        const mergedItems = [
          ...(Array.isArray(primaryDestOrder.items) ? primaryDestOrder.items : []),
          ...fromOrders.flatMap((o) => (Array.isArray(o.items) ? o.items : [])),
        ];
        const mergedKitchenItems = [
          ...(Array.isArray(primaryDestOrder.kitchen_items)
            ? (primaryDestOrder.kitchen_items as unknown[])
            : []),
          ...fromOrders.flatMap((o) =>
            Array.isArray(o.kitchen_items) ? (o.kitchen_items as unknown[]) : [],
          ),
        ];
        const mergedTotal =
          Number(primaryDestOrder.total || 0) +
          fromOrders.reduce((s, o) => s + Number(o.total || 0), 0);

        const { error: destOrderErr } = await supabase
          .from("orders")
          .update({
            items: mergedItems,
            kitchen_items: mergedKitchenItems as never,
            total: mergedTotal,
            delivery_notes: appendShiftNote(
              primaryDestOrder.delivery_notes,
              fromRow.name,
              "merge",
              reason,
            ),
            updated_at: nowIso,
          })
          .eq("id", primaryDestOrder.id);
        throwIfPostgrestError(destOrderErr, "merging destination order");

        for (const srcOrder of fromOrders) {
          const { error: txErr } = await supabase
            .from("pos_transactions")
            .update({ order_id: primaryDestOrder.id })
            .eq("order_id", srcOrder.id)
            .eq("status", "pending");
          throwIfPostgrestError(txErr, "reassigning pending payment transaction");

          const { error: cancelSrcErr } = await supabase
            .from("orders")
            .update({
              status: "cancelled",
              cancellation_reason: `Merged into ${formatTableLabel(toRow.name)}`,
              cancelled_at: nowIso,
              cancelled_by_name: staffName || "Staff",
              updated_at: nowIso,
            })
            .eq("id", srcOrder.id);
          throwIfPostgrestError(cancelSrcErr, "closing merged source order");
        }
      } else if (fromOrders.length > 0) {
        await moveRecordsToTable(
          fromOrders,
          [],
          fromRow.name,
          toTableId,
          toRow.name,
          [],
          [],
        );
      }

      if (toKitchen.length > 0 && fromKitchen.length > 0) {
        const primaryDestKo = [...toKitchen].sort((a, b) =>
          String(a.created_at).localeCompare(String(b.created_at)),
        )[0];
        const baseItems = Array.isArray(primaryDestKo.items)
          ? ([...primaryDestKo.items] as unknown[])
          : [];
        const baseCompletion = Array.isArray(primaryDestKo.item_completion_status)
          ? ([...primaryDestKo.item_completion_status] as boolean[])
          : [];
        while (baseCompletion.length < baseItems.length) {
          baseCompletion.push(false);
        }
        for (const srcKo of fromKitchen) {
          const srcItems = Array.isArray(srcKo.items) ? (srcKo.items as unknown[]) : [];
          const srcComp = Array.isArray(srcKo.item_completion_status)
            ? ([...srcKo.item_completion_status] as boolean[])
            : [];
          while (srcComp.length < srcItems.length) {
            srcComp.push(false);
          }
          baseItems.push(...srcItems);
          baseCompletion.push(...srcComp);
        }
        const { error: destKoErr } = await supabase
          .from("kitchen_orders")
          .update({
            items: baseItems as never,
            item_completion_status: baseCompletion as never,
            updated_at: nowIso,
          })
          .eq("id", primaryDestKo.id);
        throwIfPostgrestError(destKoErr, "merging destination kitchen ticket");

        for (const srcKo of fromKitchen) {
          const { error: cancelKoErr } = await supabase
            .from("kitchen_orders")
            .update({ status: "cancelled", bumped_at: nowIso, updated_at: nowIso })
            .eq("id", srcKo.id);
          throwIfPostgrestError(cancelKoErr, "closing merged source kitchen ticket");
        }
      } else if (fromKitchen.length > 0) {
        await moveRecordsToTable(
          [],
          fromKitchen,
          fromRow.name,
          toTableId,
          toRow.name,
          [],
          [],
        );
      }

      if (fromSessionIds.length > 0) {
        const { error: sessionErr } = await supabase
          .from("customer_order_sessions")
          .update({ entity_id: toTableId, updated_at: nowIso })
          .in("id", fromSessionIds);
        throwIfPostgrestError(sessionErr, "reassigning QR order session");
      }
      if (fromResIds.length > 0) {
        const { error: resErr } = await supabase
          .from("table_reservations")
          .update({ table_id: toTableId, updated_at: nowIso })
          .in("id", fromResIds);
        throwIfPostgrestError(resErr, "reassigning table reservation");
      }
    }

    await updateTableStatusStrict(fromTableId, vacatedStatus, nowIso);
    const destStatus = OCCUPIED_TABLE_STATUSES.has((toRow.status || "").toLowerCase())
      ? toRow.status
      : "occupied";
    await updateTableStatusStrict(toTableId, destStatus, nowIso);
  } else if (mode === "swap") {
    await moveRecordsToTable(
      fromOrders,
      fromKitchen,
      fromRow.name,
      toTableId,
      toRow.name,
      fromSessionIds,
      fromResIds,
    );
    await moveRecordsToTable(
      toOrders,
      toKitchen,
      toRow.name,
      fromTableId,
      fromRow.name,
      toSessionIds,
      toResIds,
    );
    await updateTableStatusStrict(fromTableId, toRow.status || "occupied", nowIso);
    await updateTableStatusStrict(toTableId, fromRow.status || "occupied", nowIso);
  }

  return {
    success: true,
    mode,
    fromTableId,
    fromTableName: fromRow.name,
    toTableId,
    toTableName: toRow.name,
    vacatedStatus,
    shiftedOrdersCount: fromOrders.length,
    shiftedKitchenOrdersCount: fromKitchen.length,
  };
}
