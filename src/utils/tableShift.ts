import * as offlineDB from "@/utils/offlineDB";
import { enqueueWrite, hasPendingKitchenOrderInsert } from "@/utils/syncManager";
import {
  buildShiftedSource,
  executeOnlineTableShift,
  formatTableLabel,
  isAutoTableLabel,
  type ExecuteTableShiftParams,
  type TableShiftMode,
  type TableShiftResult,
  type VacatedTableStatus,
} from "@/utils/tableShiftRpc";
import { thermalPrinterService } from "@/services/thermalPrinterService";

export type {
  ExecuteTableShiftParams,
  TableShiftMode,
  TableShiftResult,
  VacatedTableStatus,
};

export interface ShiftTableParams extends ExecuteTableShiftParams {
  isOffline?: boolean;
  printSlip?: boolean;
  forceBrowserPrint?: boolean;
  itemsCount?: number;
}

const ACTIVE_TICKETS_SNAPSHOT_PREFIX = "qsr_active_tickets_snapshot_";
const ACTIVE_ORDERS_SNAPSHOT_PREFIX = "qsr_active_orders_snapshot_";
const ACTIVE_ORDERS_UNPAID_PREFIX = "qsr_active_orders_snapshot_unpaid_";

function matchesLocalOrderToTable(
  lo: offlineDB.OfflineQsrOrder,
  tableId: string,
  tableName: string,
  explicitKoId?: string | null,
): boolean {
  if (explicitKoId && lo.id === explicitKoId) return true;
  if (
    lo.status === "completed" ||
    lo.status === "deleted" ||
    lo.status === "cancelled"
  ) {
    return false;
  }
  if (lo.tableId) {
    return lo.tableId === tableId;
  }
  const raw = tableName.trim().toLowerCase();
  const labeled = formatTableLabel(tableName).toLowerCase();
  const bare = raw.replace(/^table\s+/, "");
  const tn = (lo.tableName || "").trim().toLowerCase();
  if (tn && (tn === raw || tn === labeled || tn === bare)) return true;

  const src = (lo.source || "").trim().toLowerCase();
  return (
    src === `qsr-${raw}` ||
    src === `qsr-${labeled}` ||
    src === `pos-${raw}` ||
    src === `pos-${labeled}`
  );
}

function matchesSnapshotTicketToTable(
  ticket: Record<string, unknown>,
  tableId: string,
  tableName: string,
  explicitKoId?: string | null,
): boolean {
  if (explicitKoId && ticket.id === explicitKoId) return true;
  if (ticket.table_id && ticket.table_id === tableId) return true;

  const raw = tableName.trim().toLowerCase();
  const labeled = formatTableLabel(tableName).toLowerCase();
  const bare = raw.replace(/^table\s+/, "");
  const tn = String(ticket.table_number || "").trim().toLowerCase();
  if (tn && (tn === raw || tn === labeled || tn === bare)) return true;

  const src = String(ticket.source || "").trim().toLowerCase();
  return (
    src.includes(`table ${raw}`) ||
    src.includes(`table-${raw}`) ||
    src === `qsr-${raw}` ||
    src === `qsr-${labeled}` ||
    src === `pos-${raw}` ||
    src === `pos-${labeled}`
  );
}

async function updateLocalStateForTableShift(params: {
  restaurantId: string;
  fromTableId: string;
  fromTableName: string;
  toTableId: string;
  toTableName: string;
  mode: TableShiftMode;
  vacatedStatus: VacatedTableStatus;
  kitchenOrderId?: string | null;
  markUnsynced: boolean;
}): Promise<number> {
  const {
    restaurantId,
    fromTableId,
    fromTableName,
    toTableId,
    toTableName,
    mode,
    vacatedStatus,
    kitchenOrderId,
    markUnsynced,
  } = params;
  const nowIso = new Date().toISOString();
  const fromLabel = formatTableLabel(fromTableName);
  const toLabel = formatTableLabel(toTableName);
  let touchedCount = 0;

  // 1. Update IndexedDB localOrders mirrors
  try {
    const locals = await offlineDB.getLocalOrdersByRestaurant(restaurantId);
    const fromLocals = locals.filter((lo) =>
      matchesLocalOrderToTable(lo, fromTableId, fromTableName, kitchenOrderId),
    );
    const toLocals =
      mode === "shift"
        ? []
        : locals.filter((lo) =>
            matchesLocalOrderToTable(lo, toTableId, toTableName, null),
          );

    if (mode === "shift") {
      for (const lo of fromLocals) {
        await offlineDB.saveLocalOrder({
          ...lo,
          tableId: toTableId,
          tableName: toTableName,
          source: buildShiftedSource(toTableName, lo.source),
          customerName: isAutoTableLabel(lo.customerName, fromTableName)
            ? toLabel
            : lo.customerName,
          updatedAt: nowIso,
          ...(markUnsynced && { synced: false }),
        });
        touchedCount += 1;
      }
    } else if (mode === "swap") {
      for (const lo of fromLocals) {
        await offlineDB.saveLocalOrder({
          ...lo,
          tableId: toTableId,
          tableName: toTableName,
          source: buildShiftedSource(toTableName, lo.source),
          customerName: isAutoTableLabel(lo.customerName, fromTableName)
            ? toLabel
            : lo.customerName,
          updatedAt: nowIso,
          ...(markUnsynced && { synced: false }),
        });
        touchedCount += 1;
      }
      for (const lo of toLocals) {
        await offlineDB.saveLocalOrder({
          ...lo,
          tableId: fromTableId,
          tableName: fromTableName,
          source: buildShiftedSource(fromTableName, lo.source),
          customerName: isAutoTableLabel(lo.customerName, toTableName)
            ? fromLabel
            : lo.customerName,
          updatedAt: nowIso,
          ...(markUnsynced && { synced: false }),
        });
        touchedCount += 1;
      }
    } else if (mode === "merge") {
      if (toLocals.length > 0 && fromLocals.length > 0) {
        const primary = toLocals[0];
        const mergedItems = [
          ...(primary.items || []),
          ...fromLocals.flatMap((lo) => lo.items || []),
        ];
        const mergedComp = [...(primary.itemCompletionStatus || [])];
        while (mergedComp.length < (primary.items || []).length) {
          mergedComp.push(false);
        }
        for (const src of fromLocals) {
          const srcComp = [...(src.itemCompletionStatus || [])];
          while (srcComp.length < (src.items || []).length) {
            srcComp.push(false);
          }
          mergedComp.push(...srcComp);
        }
        const mergedTotal =
          Number(primary.total || 0) +
          fromLocals.reduce((s, lo) => s + Number(lo.total || 0), 0);

        await offlineDB.saveLocalOrder({
          ...primary,
          items: mergedItems,
          itemCompletionStatus: mergedComp,
          total: mergedTotal,
          updatedAt: nowIso,
          ...(markUnsynced && { synced: false }),
        });
        for (const src of fromLocals) {
          await offlineDB.saveLocalOrder({
            ...src,
            status: "cancelled",
            updatedAt: nowIso,
            ...(markUnsynced && { synced: false }),
          });
          touchedCount += 1;
        }
      } else {
        for (const lo of fromLocals) {
          await offlineDB.saveLocalOrder({
            ...lo,
            tableId: toTableId,
            tableName: toTableName,
            source: buildShiftedSource(toTableName, lo.source),
            customerName: isAutoTableLabel(lo.customerName, fromTableName)
              ? toLabel
              : lo.customerName,
            updatedAt: nowIso,
            ...(markUnsynced && { synced: false }),
          });
          touchedCount += 1;
        }
      }
    }
  } catch (err) {
    console.warn("[tableShift] Could not update localOrders mirror:", err);
  }

  // 2. Update cached restaurant_tables statuses in IDB
  if (typeof offlineDB.updateCachedTableStatus === "function") {
    try {
      if (mode === "swap") {
        await offlineDB.updateCachedTableStatus(fromTableId, "occupied");
        await offlineDB.updateCachedTableStatus(toTableId, "occupied");
      } else {
        await offlineDB.updateCachedTableStatus(fromTableId, vacatedStatus);
        await offlineDB.updateCachedTableStatus(toTableId, "occupied");
      }
    } catch {
      /* ignore cached table update failure */
    }
  }

  // 3. Update localStorage ticket/active-orders snapshots so offline refresh reflects new table
  if (typeof localStorage !== "undefined") {
    const rewriteSnapshot = (key: string, isTicketSnapshot: boolean) => {
      try {
        const raw = localStorage.getItem(key);
        if (!raw) return;
        const parsed = JSON.parse(raw);
        if (!Array.isArray(parsed)) return;

        let next: Record<string, unknown>[];

        if (mode === "merge") {
          const fromEntries = parsed.filter((e: Record<string, unknown>) =>
            matchesSnapshotTicketToTable(e, fromTableId, fromTableName, kitchenOrderId),
          );
          const destIdx = parsed.findIndex((e: Record<string, unknown>) =>
            matchesSnapshotTicketToTable(e, toTableId, toTableName, null),
          );
          if (destIdx >= 0 && fromEntries.length > 0) {
            const destEntry = parsed[destIdx];
            const baseItems = Array.isArray(destEntry.items) ? [...destEntry.items] : [];
            const baseComp = Array.isArray(destEntry.item_completion_status)
              ? [...destEntry.item_completion_status]
              : Array.isArray(destEntry.itemCompletionStatus)
                ? [...destEntry.itemCompletionStatus]
                : [];
            while (baseComp.length < baseItems.length) baseComp.push(false);
            let addedTotal = 0;
            for (const src of fromEntries) {
              const sItems = Array.isArray(src.items) ? src.items : [];
              const sComp = Array.isArray(src.item_completion_status)
                ? [...src.item_completion_status]
                : Array.isArray(src.itemCompletionStatus)
                  ? [...src.itemCompletionStatus]
                  : [];
              while (sComp.length < sItems.length) sComp.push(false);
              baseItems.push(...sItems);
              baseComp.push(...sComp);
              addedTotal += Number(src.total || 0);
            }
            const fromSet = new Set(fromEntries);
            next = parsed
              .filter((e: Record<string, unknown>) => !fromSet.has(e))
              .map((e: Record<string, unknown>) =>
                e === destEntry
                  ? {
                      ...destEntry,
                      items: baseItems,
                      ...(destEntry.item_completion_status !== undefined && {
                        item_completion_status: baseComp,
                      }),
                      ...(destEntry.itemCompletionStatus !== undefined && {
                        itemCompletionStatus: baseComp,
                      }),
                      ...(destEntry.total !== undefined && {
                        total: Number(destEntry.total || 0) + addedTotal,
                      }),
                      updated_at: nowIso,
                    }
                  : e,
              );
          } else {
            next = parsed.map((entry: Record<string, unknown>) => {
              const isFrom = matchesSnapshotTicketToTable(
                entry,
                fromTableId,
                fromTableName,
                kitchenOrderId,
              );
              if (!isFrom) return entry;
              const targetLabel = formatTableLabel(toTableName);
              const existingSource = String(entry.source || "");
              const nextSource =
                existingSource.toLowerCase() === "qr" ||
                existingSource.toLowerCase().includes("(qr)")
                  ? isTicketSnapshot
                    ? existingSource
                    : `QSR-${targetLabel} (QR)`
                  : `QSR-${targetLabel}`;
              const existingCustomer = String(
                entry.customer_name ?? entry.customerName ?? "",
              );
              const nextCustomer = isAutoTableLabel(existingCustomer, fromTableName)
                ? targetLabel
                : existingCustomer || null;
              return {
                ...entry,
                ...(isTicketSnapshot ? { table_number: toTableName, table_id: toTableId } : {}),
                source: nextSource,
                ...(entry.customer_name !== undefined && { customer_name: nextCustomer }),
                ...(entry.customerName !== undefined && {
                  customerName: nextCustomer || undefined,
                }),
                updated_at: nowIso,
              };
            });
          }
        } else {
          next = parsed.map((entry: Record<string, unknown>) => {
            const isFrom = matchesSnapshotTicketToTable(
              entry,
              fromTableId,
              fromTableName,
              kitchenOrderId,
            );
            const isTo =
              mode === "swap" &&
              matchesSnapshotTicketToTable(entry, toTableId, toTableName, null);
            if (!isFrom && !isTo) return entry;

            const targetId = isFrom ? toTableId : fromTableId;
            const targetName = isFrom ? toTableName : fromTableName;
            const origName = isFrom ? fromTableName : toTableName;
            const targetLabel = formatTableLabel(targetName);
            const existingSource = String(entry.source || "");
            const nextSource =
              existingSource.toLowerCase() === "qr" ||
              existingSource.toLowerCase().includes("(qr)")
                ? isTicketSnapshot
                  ? existingSource
                  : `QSR-${targetLabel} (QR)`
                : `QSR-${targetLabel}`;

            const existingCustomer = String(
              entry.customer_name ?? entry.customerName ?? "",
            );
            const nextCustomer = isAutoTableLabel(existingCustomer, origName)
              ? targetLabel
              : existingCustomer || null;

            return {
              ...entry,
              ...(isTicketSnapshot ? { table_number: targetName, table_id: targetId } : {}),
              source: nextSource,
              ...(entry.customer_name !== undefined && { customer_name: nextCustomer }),
              ...(entry.customerName !== undefined && {
                customerName: nextCustomer || undefined,
              }),
              updated_at: nowIso,
            };
          });
        }
        localStorage.setItem(key, JSON.stringify(next));
      } catch {
        /* ignore malformed snapshot */
      }
    };

    rewriteSnapshot(`${ACTIVE_TICKETS_SNAPSHOT_PREFIX}${restaurantId}`, true);
    rewriteSnapshot(`${ACTIVE_ORDERS_SNAPSHOT_PREFIX}${restaurantId}`, false);
    rewriteSnapshot(`${ACTIVE_ORDERS_UNPAID_PREFIX}${restaurantId}`, false);
  }

  return touchedCount;
}

/**
 * Shift, merge, or swap a dining table's active orders, KOTs, QR sessions, and reservations.
 * Works both online (via atomic Postgres `shift_table` RPC or fallback) and offline (queued sync).
 */
export async function shiftTable(
  params: ShiftTableParams,
): Promise<TableShiftResult> {
  const mode: TableShiftMode = params.mode || "shift";
  const vacatedStatus: VacatedTableStatus =
    params.vacatedStatus === "dirty" ? "dirty" : "available";

  const networkOffline =
    params.isOffline ||
    (typeof navigator !== "undefined" && !navigator.onLine);
  const pendingInsert =
    !networkOffline && params.kitchenOrderId
      ? await hasPendingKitchenOrderInsert(params.kitchenOrderId)
      : false;

  const queueOfflineShift = async (): Promise<TableShiftResult> => {
    const nowIso = new Date().toISOString();
    await enqueueWrite(
      "table_shift",
      {
        restaurant_id: params.restaurantId,
        from_table_id: params.fromTableId,
        from_table_name: params.fromTableName,
        to_table_id: params.toTableId,
        to_table_name: params.toTableName,
        mode,
        vacated_status: vacatedStatus,
        ...(params.kitchenOrderId && { kitchen_order_id: params.kitchenOrderId }),
        ...(params.reason && { reason: params.reason }),
        ...(params.staffName && { staff_name: params.staffName }),
        updated_at: nowIso,
      },
      "update",
    );

    const touched = await updateLocalStateForTableShift({
      restaurantId: params.restaurantId,
      fromTableId: params.fromTableId,
      fromTableName: params.fromTableName,
      toTableId: params.toTableId,
      toTableName: params.toTableName,
      mode,
      vacatedStatus,
      kitchenOrderId: params.kitchenOrderId,
      markUnsynced: true,
    });

    if (params.printSlip) {
      thermalPrinterService
        .printTableShiftSlip(
          {
            fromTable: formatTableLabel(params.fromTableName),
            toTable: formatTableLabel(params.toTableName),
            mode,
            serverName: params.staffName || undefined,
            reason: params.reason || undefined,
            itemsCount: params.itemsCount,
          },
          { forceBrowser: params.forceBrowserPrint },
        )
        .catch(() => {});
    }

    return {
      success: true,
      mode,
      fromTableId: params.fromTableId,
      fromTableName: params.fromTableName,
      toTableId: params.toTableId,
      toTableName: params.toTableName,
      vacatedStatus,
      offlineQueued: true,
      shiftedOrdersCount: touched,
      shiftedKitchenOrdersCount: touched,
    };
  };

  if (networkOffline || pendingInsert) {
    return queueOfflineShift();
  }

  try {
    const result = await executeOnlineTableShift({
      ...params,
      mode,
      vacatedStatus,
    });

    await updateLocalStateForTableShift({
      restaurantId: params.restaurantId,
      fromTableId: params.fromTableId,
      fromTableName: params.fromTableName,
      toTableId: params.toTableId,
      toTableName: params.toTableName,
      mode,
      vacatedStatus,
      kitchenOrderId: params.kitchenOrderId,
      markUnsynced: false,
    });

    if (params.printSlip) {
      thermalPrinterService
        .printTableShiftSlip(
          {
            fromTable: formatTableLabel(params.fromTableName),
            toTable: formatTableLabel(params.toTableName),
            mode,
            serverName: params.staffName || undefined,
            reason: params.reason || undefined,
            itemsCount: params.itemsCount,
          },
          { forceBrowser: params.forceBrowserPrint },
        )
        .catch(() => {});
    }

    return result;
  } catch (err) {
    if (typeof navigator !== "undefined" && !navigator.onLine) {
      return queueOfflineShift();
    }
    throw err;
  }
}
