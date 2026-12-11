import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "./useRestaurantId";

export interface NCMetrics {
  totalNCValue: number;
  ncOrderCount: number;
  ncPercentageOfRevenue: number;
  byReason: { reason: string; value: number; count: number }[];
  trends: { date: string; value: number; count: number }[];
}

export interface ParsedNCItem {
  quantity: number;
  name: string;
  price: number;
}

export interface NCOrderLike {
  id?: string;
  total?: number | null;
  discount_amount?: number | null;
  original_subtotal?: number | null;
  nc_reason?: string | null;
  discount_notes?: string | null;
  items?: unknown;
  kitchen_items?: unknown;
}

export interface KitchenOrderFallback {
  order_id: string | null;
  nc_reason: string | null;
  items: unknown;
}

export const NC_REPORT_REASON_LABELS: Record<string, string> = {
  staff_meal: "Staff Meal",
  promotional: "Promotional",
  promotional_giveaway: "Promotional Giveaway",
  vip_guest: "VIP Guest",
  complaint: "Complaint Resolution",
  customer_complaint: "Customer Complaint",
  management: "Management Discretion",
  event: "Event/Catering",
  owner_complimentary: "Owner Complimentary",
  wastage: "Wastage / Quality Check",
  other: "Other",
  unknown: "Unknown",
};

const REASON_ALIAS_TO_KEY: Record<string, string> = Object.fromEntries(
  Object.entries(NC_REPORT_REASON_LABELS).flatMap(([key, label]) => [
    [key, key],
    [label.trim().toLowerCase(), key],
  ]),
);

const normalizeNCReasonKey = (raw: string): string => {
  const trimmed = raw.trim();
  const lower = trimmed.toLowerCase();
  const snake = lower.replace(/\s+/g, "_");
  return REASON_ALIAS_TO_KEY[lower] || REASON_ALIAS_TO_KEY[snake] || trimmed;
};

export const getNCReasonLabel = (reason: string): string => {
  if (!reason) return NC_REPORT_REASON_LABELS.unknown;
  const canonical = normalizeNCReasonKey(reason);
  return NC_REPORT_REASON_LABELS[canonical] || reason;
};

const parseSingleNCItem = (raw: unknown): ParsedNCItem | null => {
  if (raw === null || raw === undefined) return null;

  let candidate: unknown = raw;
  if (typeof candidate === "string") {
    const trimmed = candidate.trim();
    if (!trimmed) return null;

    if (trimmed.startsWith("{")) {
      try {
        const parsed = JSON.parse(trimmed);
        if (parsed && typeof parsed === "object") {
          candidate = parsed;
        }
      } catch {
        // Fall through to text parsing
      }
    }

    if (typeof candidate === "string") {
      // Matches "2x Paneer Tikka @200", "1x Cold Coffee (Less Ice) @150.50", "2x Chai @ ₹20"
      const qtyAtMatch = trimmed.match(
        /^(\d+(?:\.\d+)?)\s*x\s+(.+?)\s*@\s*(?:[₹$€£]\s*)?(\d+(?:\.\d+)?)\s*$/i,
      );
      if (qtyAtMatch) {
        return {
          quantity: parseFloat(qtyAtMatch[1]) || 1,
          name: qtyAtMatch[2].trim(),
          price: parseFloat(qtyAtMatch[3]) || 0,
        };
      }

      const atOnlyMatch = trimmed.match(
        /^(.+?)\s*@\s*(?:[₹$€£]\s*)?(\d+(?:\.\d+)?)\s*$/,
      );
      if (atOnlyMatch) {
        return {
          quantity: 1,
          name: atOnlyMatch[1].trim(),
          price: parseFloat(atOnlyMatch[2]) || 0,
        };
      }

      const qtyOnlyMatch = trimmed.match(/^(\d+(?:\.\d+)?)\s*x\s+(.+)$/i);
      if (qtyOnlyMatch) {
        return {
          quantity: parseFloat(qtyOnlyMatch[1]) || 1,
          name: qtyOnlyMatch[2].trim(),
          price: 0,
        };
      }

      return { quantity: 1, name: trimmed, price: 0 };
    }
  }

  if (typeof candidate === "object" && candidate !== null) {
    const obj = candidate as Record<string, unknown>;
    const rawQty = Number(obj.quantity ?? obj.qty ?? 1);
    const quantity = Number.isFinite(rawQty) && rawQty > 0 ? rawQty : 1;
    const rawPrice = Number(
      obj.customPrice ??
        obj.price ??
        obj.unitPrice ??
        obj.unit_price ??
        obj.amount ??
        0,
    );
    const price = Number.isFinite(rawPrice) && rawPrice >= 0 ? rawPrice : 0;
    const name =
      String(obj.name ?? obj.itemName ?? obj.title ?? "Item").trim() || "Item";
    return { quantity, name, price };
  }

  return null;
};

const parseRawItemsList = (items: unknown): ParsedNCItem[] => {
  if (!items) return [];

  let list: unknown = items;
  if (typeof list === "string") {
    try {
      const parsed = JSON.parse(list);
      list = Array.isArray(parsed) ? parsed : [list];
    } catch {
      list = [list];
    }
  }

  if (!Array.isArray(list)) return [];
  return list
    .map(parseSingleNCItem)
    .filter((item): item is ParsedNCItem => item !== null);
};

/**
 * Parses NC order items from string ("2x Item @200") or JSON object formats,
 * falling back to structured kitchen items when the primary list has no priced items.
 */
export const parseNCOrderItems = (
  items: unknown,
  fallbackItems?: unknown,
): ParsedNCItem[] => {
  const primary = parseRawItemsList(items);
  if (primary.length === 0) {
    return parseRawItemsList(fallbackItems);
  }
  const hasPrimaryPrices = primary.some((item) => item.price > 0);
  if (!hasPrimaryPrices && fallbackItems) {
    const fallback = parseRawItemsList(fallbackItems);
    if (fallback.some((item) => item.price > 0)) {
      return fallback;
    }
  }
  return primary;
};

const sumItemsValue = (items: unknown): number =>
  parseRawItemsList(items).reduce(
    (sum, item) => sum + item.quantity * item.price,
    0,
  );

/**
 * Extracts NC order value with fallback chain:
 * discount_amount -> total -> original_subtotal -> parsed items -> kitchen_items -> kitchen_orders.items.
 */
export const getNCOrderValue = (
  order: NCOrderLike,
  kitchenFallback?: KitchenOrderFallback | null,
): number => {
  const discountAmount = Number(order.discount_amount) || 0;
  if (discountAmount > 0) return discountAmount;

  const total = Number(order.total) || 0;
  if (total > 0) return total;

  const originalSubtotal = Number(order.original_subtotal) || 0;
  if (originalSubtotal > 0) return originalSubtotal;

  const itemsValue = sumItemsValue(order.items);
  if (itemsValue > 0) return itemsValue;

  const kitchenItemsValue = sumItemsValue(order.kitchen_items);
  if (kitchenItemsValue > 0) return kitchenItemsValue;

  if (kitchenFallback?.items) {
    const linkedKitchenValue = sumItemsValue(kitchenFallback.items);
    if (linkedKitchenValue > 0) return linkedKitchenValue;
  }

  return 0;
};

/**
 * Resolves NC reason from order.nc_reason -> kitchen_orders.nc_reason -> order.discount_notes -> "unknown".
 */
export const resolveNCOrderReason = (
  order: NCOrderLike,
  kitchenFallback?: KitchenOrderFallback | null,
): string => {
  const direct = typeof order.nc_reason === "string" ? order.nc_reason.trim() : "";
  if (direct) return normalizeNCReasonKey(direct);

  const kitchenReason =
    typeof kitchenFallback?.nc_reason === "string"
      ? kitchenFallback.nc_reason.trim()
      : "";
  if (kitchenReason) return normalizeNCReasonKey(kitchenReason);

  const discountNotes =
    typeof order.discount_notes === "string" ? order.discount_notes.trim() : "";
  if (discountNotes) return normalizeNCReasonKey(discountNotes);

  return "unknown";
};

/**
 * Queries kitchen_orders for NC orders missing nc_reason or a computable value.
 */
export const fetchKitchenOrderFallbacks = async (
  orders: NCOrderLike[],
): Promise<Map<string, KitchenOrderFallback>> => {
  const fallbackMap = new Map<string, KitchenOrderFallback>();
  const idsToLookup = orders
    .filter((order) => {
      if (!order.id) return false;
      const missingReason = !(
        typeof order.nc_reason === "string" && order.nc_reason.trim()
      );
      const missingValue = getNCOrderValue(order) <= 0;
      return missingReason || missingValue;
    })
    .map((order) => order.id as string);

  if (idsToLookup.length === 0) return fallbackMap;

  try {
    const query = supabase
      .from("kitchen_orders")
      .select("order_id, nc_reason, items");
    if (typeof query?.in !== "function") {
      return fallbackMap;
    }
    const { data, error } = await query.in("order_id", idsToLookup);
    if (error || !Array.isArray(data)) {
      return fallbackMap;
    }

    for (const row of data) {
      if (!row?.order_id) continue;
      const existing = fallbackMap.get(row.order_id);
      if (!existing) {
        fallbackMap.set(row.order_id, {
          order_id: row.order_id,
          nc_reason: row.nc_reason ?? null,
          items: row.items ?? null,
        });
      } else {
        const mergedReason = existing.nc_reason?.trim()
          ? existing.nc_reason
          : (row.nc_reason ?? null);
        const existingItems = Array.isArray(existing.items) ? existing.items : [];
        const rowItems = Array.isArray(row.items) ? row.items : [];
        fallbackMap.set(row.order_id, {
          order_id: row.order_id,
          nc_reason: mergedReason,
          items: [...existingItems, ...rowItems],
        });
      }
    }
  } catch (err) {
    console.warn("Failed to fetch kitchen_orders fallback for NC orders:", err);
  }

  return fallbackMap;
};

interface UseNCMetricsOptions {
  startDate?: Date;
  endDate?: Date;
}

// Helper function to format date as YYYY-MM-DD
const formatDate = (date: Date): string => {
  const year = date.getFullYear();
  const month = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  return `${year}-${month}-${day}`;
};

// Helper function to get start of day
const getStartOfDay = (date: Date): Date => {
  const d = new Date(date);
  d.setHours(0, 0, 0, 0);
  return d;
};

// Helper function to get end of day
const getEndOfDay = (date: Date): Date => {
  const d = new Date(date);
  d.setHours(23, 59, 59, 999);
  return d;
};

export const useNCMetrics = (options: UseNCMetricsOptions = {}) => {
  const { restaurantId } = useRestaurantId();
  const { startDate = getStartOfDay(new Date()), endDate = getEndOfDay(new Date()) } = options;

  return useQuery({
    queryKey: ["nc-metrics", restaurantId, startDate, endDate],
    queryFn: async (): Promise<NCMetrics> => {
      if (!restaurantId) {
        return {
          totalNCValue: 0,
          ncOrderCount: 0,
          ncPercentageOfRevenue: 0,
          byReason: [],
          trends: [],
        };
      }

      //Fetch NC orders (include status=nc or payment_status=nc for legacy post-pay NC orders)
      const baseNcQuery = supabase
        .from("orders")
        .select(
          "id, discount_amount, original_subtotal, nc_reason, discount_notes, items, kitchen_items, created_at, total",
        )
        .eq("restaurant_id", restaurantId);
      const ncQuery =
        typeof (baseNcQuery as { or?: unknown }).or === "function"
          ? baseNcQuery.or(
              "order_type.eq.non-chargeable,status.eq.nc,payment_status.eq.nc",
            )
          : baseNcQuery.eq("order_type", "non-chargeable");

      const { data: ncOrders, error: ncError } = await ncQuery
        .gte("created_at", startDate.toISOString())
        .lte("created_at", endDate.toISOString());

      if (ncError) {
        console.error("Error fetching NC orders:", ncError);
        throw ncError;
      }

      // Fetch all orders for percentage calculation
      const { data: allOrders, error: allError } = await supabase
        .from("orders")
        .select("total, order_type, status, payment_status")
        .eq("restaurant_id", restaurantId)
        .or("order_type.is.null,order_type.neq.non-chargeable") // Exclude NC orders from revenue while keeping NULL order_type
        .gte("created_at", startDate.toISOString())
        .lte("created_at", endDate.toISOString());

      if (allError) {
        console.error("Error fetching all orders:", allError);
        throw allError;
      }

      const rawNcOrders = ncOrders || [];
      const kitchenFallbacks = await fetchKitchenOrderFallbacks(rawNcOrders);

      // Calculate total NC value
      // For NC orders, the original value is stored in discount_amount,
      // falling back to total -> original_subtotal -> parsed items -> kitchen_items.
      const totalNCValue = rawNcOrders.reduce((sum, order) => {
        const fb = order.id ? kitchenFallbacks.get(order.id) : undefined;
        return sum + getNCOrderValue(order, fb);
      }, 0);

      // Calculate total revenue (excluding NC orders)
      const totalRevenue = (allOrders || [])
        .filter(
          (order) =>
            order.order_type !== "non-chargeable" &&
            order.status !== "nc" &&
            order.payment_status !== "nc",
        )
        .reduce((sum, order) => sum + (Number(order.total) || 0), 0);

      // Calculate NC percentage
      const ncPercentageOfRevenue =
        totalRevenue > 0 ? (totalNCValue / (totalRevenue + totalNCValue)) * 100 : 0;

      // Group by reason
      const byReasonMap = new Map<string, { value: number; count: number }>();
      rawNcOrders.forEach((order) => {
        const fb = order.id ? kitchenFallbacks.get(order.id) : undefined;
        const reason = resolveNCOrderReason(order, fb);
        const existing = byReasonMap.get(reason) || { value: 0, count: 0 };
        const value = getNCOrderValue(order, fb);
        byReasonMap.set(reason, {
          value: existing.value + value,
          count: existing.count + 1,
        });
      });

      const byReason = Array.from(byReasonMap.entries()).map(([reason, stats]) => ({
        reason,
        ...stats,
      }));

      // Calculate trends (daily aggregation)
      const trendMap = new Map<string, { value: number; count: number }>();
      rawNcOrders.forEach((order) => {
        const fb = order.id ? kitchenFallbacks.get(order.id) : undefined;
        const date = formatDate(new Date(order.created_at));
        const existing = trendMap.get(date) || { value: 0, count: 0 };
        const value = getNCOrderValue(order, fb);
        trendMap.set(date, {
          value: existing.value + value,
          count: existing.count + 1,
        });
      });

      const trends = Array.from(trendMap.entries())
        .map(([date, stats]) => ({ date, ...stats }))
        .sort((a, b) => a.date.localeCompare(b.date));

      return {
        totalNCValue,
        ncOrderCount: (ncOrders || []).length,
        ncPercentageOfRevenue,
        byReason,
        trends,
      };
    },
    enabled: !!restaurantId,
    staleTime: 5 * 60 * 1000, // 5 minutes
  });
};
