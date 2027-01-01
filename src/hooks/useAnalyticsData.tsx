import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { addDays, endOfDay, format, startOfDay, subDays } from "date-fns";
import { useRestaurantId } from "./useRestaurantId";
import { DateRange } from "react-day-picker";

export interface AnalyticsTopProduct {
  name: string;
  category: string;
  orders: number;
  revenue: number;
  profit_margin: number | null;
  in_stock: boolean;
  trend: "up" | "down" | "stable";
}

export interface AnalyticsCategorySlice {
  name: string;
  value: number;
  percentage: number;
}

export interface AnalyticsBreakdownSlice {
  label: string;
  amount: number;
  percentage: number;
  count: number;
}

interface ParsedItem {
  id?: string;
  name: string;
  quantity: number;
  price: number;
}

function toNum(v: unknown): number {
  const n = typeof v === "number" ? v : Number(v);
  return Number.isFinite(n) ? n : 0;
}

function safeParseDateKey(raw: string | null | undefined): string | null {
  if (!raw) return null;
  const s = String(raw).trim();
  // Preserve plain YYYY-MM-DD calendar dates as-is; parse timestamps into local calendar day.
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) return s;
  const d = new Date(s);
  return Number.isNaN(d.getTime()) ? null : format(d, "yyyy-MM-dd");
}

function safeParseItems(order: any): ParsedItem[] {
  const source = Array.isArray(order?.kitchen_items) && order.kitchen_items.length > 0
    ? order.kitchen_items
    : order?.items;

  let list: any[] = [];
  if (Array.isArray(source)) {
    list = source;
  } else if (typeof source === "string" && source.trim().startsWith("[")) {
    try {
      const parsed = JSON.parse(source);
      if (Array.isArray(parsed)) list = parsed;
    } catch {
      list = [];
    }
  }

  const out: ParsedItem[] = [];
  for (const raw of list) {
    if (!raw) continue;
    if (typeof raw === "object") {
      const name = String(raw.name || raw.item_name || "").trim();
      if (!name) continue;
      out.push({
        id: raw.id || raw.menu_item_id || undefined,
        name,
        quantity: Math.max(0, toNum(raw.quantity ?? raw.qty ?? 1)) || 1,
        price: Math.max(0, toNum(raw.price ?? raw.unit_price ?? 0)),
      });
    } else if (typeof raw === "string") {
      const s = raw.trim();
      if (!s) continue;
      const m = /^(\d+(?:\.\d+)?)\s*x\s+(.+?)(?:\s*@\s*[\u20B9$]?([\d,.]+))?$/i.exec(s);
      if (m) {
        out.push({
          name: m[2].trim(),
          quantity: Math.max(1, Number(m[1]) || 1),
          price: m[3] ? Number(m[3].replace(/,/g, "")) || 0 : 0,
        });
      } else {
        out.push({ name: s, quantity: 1, price: 0 });
      }
    }
  }
  return out;
}

function normalizeCustomerKey(order: any): string | null {
  const phone = String(order?.customer_phone || "").replace(/\D/g, "");
  if (phone.length >= 6) return `p:${phone.slice(-10)}`;
  const name = String(order?.customer_name || "").trim().toLowerCase();
  if (name && name !== "walk-in" && name !== "walk in" && name !== "guest") {
    return `n:${name}`;
  }
  return null;
}

function isChargeableCompletedOrder(o: any): boolean {
  const status = String(o?.status || "").toLowerCase();
  if (status !== "completed") return false;
  const type = String(o?.order_type || "").toLowerCase();
  const pStatus = String(o?.payment_status || "").toLowerCase();
  const pm = String(o?.payment_method || "").toLowerCase();
  if (
    type === "nc" ||
    type === "non-chargeable" ||
    type === "non_chargeable" ||
    pStatus === "nc" ||
    pm === "nc"
  ) {
    return false;
  }
  return true;
}

function normalizeChannelLabel(order: any): string {
  const t = String(order?.order_type || "").trim().toLowerCase();
  if (t.includes("room")) return "Room Service";
  if (t.includes("take") || t.includes("parcel") || t.includes("pickup")) return "Takeaway";
  if (t.includes("deliv") || t.includes("zomato") || t.includes("swiggy") || t.includes("online") || t.includes("agg")) {
    return "Online / Delivery";
  }
  if (t.includes("qsr") || t.includes("counter") || t.includes("quick")) return "QSR Counter";
  return "Dine-In";
}

function addPaymentAmounts(
  totals: Record<string, { amount: number; count: number }>,
  order: any,
) {
  const bump = (label: string, amount: number) => {
    if (amount <= 0) return;
    if (!totals[label]) totals[label] = { amount: 0, count: 0 };
    totals[label].amount += amount;
    totals[label].count += 1;
  };
  const labelFor = (raw: string): string => {
    const m = raw.toLowerCase();
    if (m.includes("room")) return "Room Charge";
    if (m.includes("upi") || m.includes("gpay") || m.includes("phonepe") || m.includes("paytm") || m.includes("online")) return "UPI";
    if (m.includes("card") || m.includes("debit") || m.includes("credit")) return "Card";
    if (m.includes("cash")) return "Cash";
    return "Other";
  };

  const split = order?.split_payments;
  if (split && typeof split === "object") {
    if (Array.isArray(split) && split.length > 0) {
      for (const s of split) {
        if (!s || typeof s !== "object") continue;
        bump(labelFor(String((s as any).method || "")), toNum((s as any).amount));
      }
      return;
    }
    const entries = Object.entries(split);
    if (entries.length > 0) {
      for (const [k, v] of entries) {
        bump(labelFor(k), toNum(v));
      }
      return;
    }
  }
  bump(labelFor(String(order?.payment_method || "cash")), toNum(order?.total));
}

async function fetchAllOrderRows(
  table: "orders" | "room_food_orders",
  selectCols: string,
  restaurantId: string,
  startISO: string,
  endExclusiveISO: string,
) {
  const pageSize = 1000;
  const maxPages = 100;
  const all: any[] = [];
  const seen = new Set<string>();
  let lastCreatedAt: string | null = null;
  let lastId: string | null = null;

  for (let page = 0; page < maxPages; page++) {
    let q = supabase
      .from(table)
      .select(selectCols)
      .eq("restaurant_id", restaurantId)
      .eq("status", "completed")
      .gte("created_at", startISO)
      .lt("created_at", endExclusiveISO)
      .order("created_at", { ascending: false })
      .order("id", { ascending: true })
      .limit(pageSize);

    if (lastCreatedAt && lastId) {
      q = q.or(
        `created_at.lt.${lastCreatedAt},and(created_at.eq.${lastCreatedAt},id.gt.${lastId})`,
      );
    }

    const { data, error } = await q;
    if (error) {
      throw new Error(`Failed loading ${table}: ${error.message}`);
    }
    const batch = (data || []) as any[];
    for (const row of batch) {
      const rid = String(row?.id || "");
      if (rid && seen.has(rid)) continue;
      if (rid) seen.add(rid);
      all.push(row);
    }
    if (batch.length < pageSize) break;
    const last = batch[batch.length - 1];
    lastCreatedAt = String(last?.created_at || "");
    lastId = String(last?.id || "");
    if (!lastCreatedAt || !lastId) break;
    if (page === maxPages - 1) {
      throw new Error(`Too many rows in ${table}; please narrow the date range.`);
    }
  }
  return all;
}

export const useAnalyticsData = (dateRange?: DateRange) => {
  const { restaurantId, isLoading: isRestaurantLoading } = useRestaurantId();

  const rawFrom = dateRange?.from || subDays(new Date(), 29);
  const rawTo = dateRange?.to || new Date();
  const rangeFrom = startOfDay(rawFrom);
  const rangeTo = endOfDay(rawTo);
  const spanDays = Math.max(
    1,
    Math.round((startOfDay(rangeTo).getTime() - rangeFrom.getTime()) / (1000 * 60 * 60 * 24)) + 1,
  );
  const prevFrom = startOfDay(subDays(rangeFrom, spanDays));
  const prevTo = endOfDay(subDays(rangeFrom, 1));

  const query = useQuery({
    queryKey: [
      "analytics-data",
      restaurantId,
      format(rangeFrom, "yyyy-MM-dd"),
      format(rangeTo, "yyyy-MM-dd"),
    ],
    queryFn: async () => {
      if (!restaurantId) {
        throw new Error("No restaurant found for user");
      }

  const startISO = rangeFrom.toISOString();
      const endExclusiveISO = startOfDay(addDays(rangeTo, 1)).toISOString();
      const startDate = format(rangeFrom, "yyyy-MM-dd");
      const endDate = format(rangeTo, "yyyy-MM-dd");
      const prevStartISO = prevFrom.toISOString();
      const prevEndExclusiveISO = rangeFrom.toISOString();
      const prevStartDate = format(prevFrom, "yyyy-MM-dd");
      const prevEndDate = format(prevTo, "yyyy-MM-dd");

      const [
        customerInsightsRes,
        totalCustomersRes,
        regularOrdersRaw,
        roomOrdersRaw,
        prevOrdersRaw,
        prevRoomOrdersRaw,
        roomBillingsRes,
        prevRoomBillingsRes,
        roomsRes,
        reservationsRes,
        menuItemsRes,
      ] = await Promise.all([
        supabase
          .from("customer_insights")
          .select("*")
          .eq("restaurant_id", restaurantId)
          .order("total_spent", { ascending: false })
          .limit(100),
        supabase
          .from("customers")
          .select("id", { count: "exact", head: true })
          .eq("restaurant_id", restaurantId),
        fetchAllOrderRows(
          "orders",
          "id, total, status, order_type, created_at, items, kitchen_items, payment_method, payment_status, split_payments, customer_name, customer_phone",
          restaurantId,
          startISO,
          endExclusiveISO,
        ),
        fetchAllOrderRows(
          "room_food_orders",
          "id, order_id, total, status, created_at, items, customer_name",
          restaurantId,
          startISO,
          endExclusiveISO,
        ),
        fetchAllOrderRows(
          "orders",
          "id, total, status, order_type, payment_status, payment_method, customer_name, customer_phone, created_at",
          restaurantId,
          prevStartISO,
          prevEndExclusiveISO,
        ),
        fetchAllOrderRows(
          "room_food_orders",
          "id, order_id, total, status, created_at, customer_name",
          restaurantId,
          prevStartISO,
          prevEndExclusiveISO,
        ),
        supabase
          .from("room_billings")
          .select("id, total_amount, food_orders_total, payment_status, checkout_date, room_id")
          .eq("restaurant_id", restaurantId)
          .eq("payment_status", "paid")
          .gte("checkout_date", startDate)
          .lte("checkout_date", endDate)
          .order("checkout_date", { ascending: false }),
        supabase
          .from("room_billings")
          .select("total_amount, food_orders_total")
          .eq("restaurant_id", restaurantId)
          .eq("payment_status", "paid")
          .gte("checkout_date", prevStartDate)
          .lte("checkout_date", prevEndDate),
        supabase
          .from("rooms")
          .select("id, status, type, room_number, base_price")
          .eq("restaurant_id", restaurantId),
        supabase
          .from("reservations")
          .select("id, start_time, end_time, status, room_id")
          .eq("restaurant_id", restaurantId)
          .gte("start_time", startISO)
          .lt("start_time", endExclusiveISO)
          .order("start_time", { ascending: false }),
        supabase
          .from("menu_items")
          .select("id, name, category, price, is_available")
          .eq("restaurant_id", restaurantId),
      ]);

      const customerInsights = customerInsightsRes.data || [];
      const totalCustomersInDb = totalCustomersRes.count ?? customerInsights.length;
      const regularOrders = regularOrdersRaw.filter(isChargeableCompletedOrder);
      // Retain ALL parent order IDs (incl. excluded NC orders) so room_food_orders mirrors cannot re-introduce NC rows.
      const allRegularParentIds = new Set(regularOrdersRaw.map((o) => String(o.id)));
      const roomOrders = roomOrdersRaw
        .filter((r) => !r.order_id || !allRegularParentIds.has(String(r.order_id)))
        .map((r) => ({ ...r, order_type: "room_service", payment_method: "room_charge" }));
      const allChargeableOrders = [...regularOrders, ...roomOrders];

      const prevOrders = prevOrdersRaw.filter(isChargeableCompletedOrder);
      const allPrevParentIds = new Set(prevOrdersRaw.map((o) => String(o.id)));
      const prevRoomOrders = prevRoomOrdersRaw.filter(
        (r) => !r.order_id || !allPrevParentIds.has(String(r.order_id)),
      );
      const prevChargeableOrders = [...prevOrders, ...prevRoomOrders];
      const roomBillings = roomBillingsRes.data || [];
      const prevRoomBillings = prevRoomBillingsRes.data || [];
      const rooms = roomsRes.data || [];
      const reservations = reservationsRes.data || [];
      const menuItems = menuItemsRes.data || [];

      const midTime = rangeFrom.getTime() + (rangeTo.getTime() - rangeFrom.getTime()) / 2;

      // Top products & category mix strictly from real completed orders (no kitchen_orders double-count, zero Math.random())
      const topProducts = calculateTopProducts(allChargeableOrders, menuItems, midTime);
      const categoryData = calculateCategoryRevenue(allChargeableOrders, menuItems);

      // Unique customers per day & across range
      const uniqueCustSet = new Set<string>();
      const dailyCustSets: Record<string, Set<string>> = {};
      const paymentMap: Record<string, { amount: number; count: number }> = {};
      const channelMap: Record<string, { amount: number; count: number }> = {};

      for (const o of allChargeableOrders) {
        const key = normalizeCustomerKey(o);
        const dayKey = safeParseDateKey(o.created_at);
        if (key) {
          uniqueCustSet.add(key);
          if (dayKey) {
            if (!dailyCustSets[dayKey]) dailyCustSets[dayKey] = new Set();
            dailyCustSets[dayKey].add(key);
          }
        }
        addPaymentAmounts(paymentMap, o);
        const ch = normalizeChannelLabel(o);
        if (!channelMap[ch]) channelMap[ch] = { amount: 0, count: 0 };
        channelMap[ch].amount += toNum(o.total);
        channelMap[ch].count += 1;
      }

      // Subtract food_orders_total from room_billings so room food already in room_food_orders is counted once.
      const netRoomBillingAmount = (b: any) =>
        Math.max(0, toNum(b.total_amount) - toNum(b.food_orders_total));
      const roomBillingsNet = roomBillings.map((b) => ({
        ...b,
        total_amount: netRoomBillingAmount(b),
      }));
      const hotelRevTotal = roomBillingsNet.reduce(
        (sum, b) => sum + toNum(b.total_amount),
        0,
      );
      if (hotelRevTotal > 0) {
        channelMap["Hotel Rooms"] = {
          amount: (channelMap["Hotel Rooms"]?.amount || 0) + hotelRevTotal,
          count: (channelMap["Hotel Rooms"]?.count || 0) + roomBillings.length,
        };
      }

      const toBreakdown = (map: Record<string, { amount: number; count: number }>): AnalyticsBreakdownSlice[] => {
        const total = Object.values(map).reduce((s, v) => s + v.amount, 0);
        return Object.entries(map)
          .sort((a, b) => b[1].amount - a[1].amount)
          .map(([label, v]) => ({
            label,
            amount: Math.round(v.amount * 100) / 100,
            count: v.count,
            percentage: total > 0 ? Math.round((v.amount / total) * 100) : 0,
          }));
      };

      const paymentBreakdown = toBreakdown(paymentMap);
      const channelBreakdown = toBreakdown(channelMap);

      // Derive daily revenue stats directly from chargeable completed orders so headline, trend, channel & baseline always agree
      // (daily_revenue_stats trigger includes pending/NC orders and omits room_food_orders).
      const orderDayMap = new Map<string, { revenue: number; orders: number }>();
      for (const o of allChargeableOrders) {
        const dk = safeParseDateKey(o.created_at);
        if (!dk) continue;
        const curr = orderDayMap.get(dk) || { revenue: 0, orders: 0 };
        curr.revenue += toNum(o.total);
        curr.orders += 1;
        orderDayMap.set(dk, curr);
      }
      const effectiveRevenueStats = Array.from(orderDayMap.entries())
        .sort((a, b) => a[0].localeCompare(b[0]))
        .map(([date, agg]) => ({
          date,
          total_revenue: agg.revenue,
          order_count: agg.orders,
          average_order_value: agg.orders > 0 ? agg.revenue / agg.orders : 0,
        }));

      const salesPrediction = effectiveRevenueStats.slice(-14).map((stat) => ({
        date: format(new Date(stat.date), "dd MMM"),
        actual: Number(stat.total_revenue),
        predicted: null as number | null,
      }));

      // Only include identifiable unique customers — never copy anonymous order_count into customerTimeData.
      const custDates = Object.keys(dailyCustSets).sort();
      const customerTimeData = custDates.map((d) => ({
        date: d,
        value: dailyCustSets[d].size,
      }));

      const prevUniqueCusts = new Set<string>();
      for (const o of prevChargeableOrders) {
        const k = normalizeCustomerKey(o);
        if (k) prevUniqueCusts.add(k);
      }

      const prevRestRev = prevChargeableOrders.reduce((sum, o) => sum + toNum(o.total), 0);
      const prevHotelRev = prevRoomBillings.reduce(
        (sum, b) => sum + netRoomBillingAmount(b),
        0,
      );
      const prevTotalOrders = prevChargeableOrders.length;
      const prevTotalRevenue = prevRestRev + prevHotelRev;
      const hasPrevPeriod = prevTotalRevenue > 0 || prevTotalOrders > 0;

      const hotelMetrics = calculateHotelMetrics(rooms, reservations, roomBillingsNet);
      const consolidatedRevenue = calculateConsolidatedRevenue(
        effectiveRevenueStats,
        roomBillingsNet,
        rangeFrom,
        rangeTo,
      );

      // Real sparklines from daily series (no Math.random())
      const sparkRev = effectiveRevenueStats.slice(-14).map((s) => toNum(s.total_revenue));
      const sparkOrd = effectiveRevenueStats.slice(-14).map((s) => toNum(s.order_count));
      const sparkCust = customerTimeData.slice(-14).map((c) => toNum(c.value));
      const sparkAov = effectiveRevenueStats
        .slice(-14)
        .map((s) => (toNum(s.order_count) > 0 ? toNum(s.total_revenue) / toNum(s.order_count) : 0));

      return {
        revenueStats: [...effectiveRevenueStats].reverse(),
        customerInsights,
        recentOrders: allChargeableOrders,
        topProducts,
        salesPrediction,
        categoryData,
        customerTimeData,
        paymentBreakdown,
        channelBreakdown,
        uniqueCustomersInRange: uniqueCustSet.size,
        totalCustomersInDb,
        prevPeriod: hasPrevPeriod
          ? {
              revenue: prevTotalRevenue,
              orders: prevTotalOrders,
              customers: prevUniqueCusts.size,
              aov: prevTotalOrders > 0 ? prevRestRev / prevTotalOrders : 0,
            }
          : null,
        sparklines: {
          revenue: sparkRev,
          orders: sparkOrd,
          customers: sparkCust,
          aov: sparkAov,
        },
        roomBillings,
        hotelMetrics,
        consolidatedRevenue,
        menuItems,
      };
    },
    enabled: !!restaurantId && !isRestaurantLoading,
    staleTime: 5 * 60 * 1000,
    refetchInterval: 5 * 60 * 1000,
    refetchIntervalInBackground: false,
    refetchOnWindowFocus: false,
  });

  return query;
};

const calculateTopProducts = (
  orders: any[],
  menuItems: any[],
  midTime: number,
): AnalyticsTopProduct[] => {
  const menuById = new Map<string, any>();
  const menuByName = new Map<string, any>();
  for (const mi of menuItems) {
    if (mi.id) menuById.set(String(mi.id), mi);
    if (mi.name) menuByName.set(String(mi.name).trim().toLowerCase(), mi);
  }

  const stats: Record<
    string,
    {
      name: string;
      category: string;
      orders: number;
      revenue: number;
      firstHalf: number;
      secondHalf: number;
      inStock: boolean;
    }
  > = {};

  for (const order of orders) {
    const orderTime = new Date(order.created_at || 0).getTime();
    const isSecondHalf = Number.isFinite(orderTime) && orderTime >= midTime;
    const items = safeParseItems(order);

    for (const item of items) {
      const mi =
        (item.id ? menuById.get(String(item.id)) : undefined) ||
        menuByName.get(item.name.trim().toLowerCase());
      const name = item.name || mi?.name || "";
      if (!name) continue;
      const category = mi?.category || "Other";
      const price = item.price > 0 ? item.price : toNum(mi?.price);

      if (!stats[name]) {
        stats[name] = {
          name,
          category,
          orders: 0,
          revenue: 0,
          firstHalf: 0,
          secondHalf: 0,
          inStock: mi ? mi.is_available !== false : true,
        };
      }
      stats[name].orders += item.quantity;
      stats[name].revenue += item.quantity * price;
      if (isSecondHalf) stats[name].secondHalf += item.quantity;
      else stats[name].firstHalf += item.quantity;
    }
  }

  return Object.values(stats)
    .sort((a, b) => b.revenue - a.revenue)
    .slice(0, 10)
    .map((p) => {
      let trend: "up" | "down" | "stable" = "stable";
      if (p.firstHalf > 0 || p.secondHalf > 0) {
        if (p.secondHalf > p.firstHalf) trend = "up";
        else if (p.secondHalf < p.firstHalf) trend = "down";
      }
      return {
        name: p.name,
        category: p.category,
        orders: p.orders,
        revenue: Math.round(p.revenue * 100) / 100,
        profit_margin: null, // menu_items has no cost_price column; never fabricate
        in_stock: p.inStock,
        trend,
      };
    });
};

const calculateCategoryRevenue = (
  orders: any[],
  menuItems: any[],
): AnalyticsCategorySlice[] => {
  const menuById = new Map<string, any>();
  const menuByName = new Map<string, any>();
  for (const mi of menuItems) {
    if (mi.id) menuById.set(String(mi.id), mi);
    if (mi.name) menuByName.set(String(mi.name).trim().toLowerCase(), mi);
  }

  const categoryStats: Record<string, number> = {};
  let totalRevenue = 0;

  for (const order of orders) {
    const items = safeParseItems(order);
    for (const item of items) {
      const mi =
        (item.id ? menuById.get(String(item.id)) : undefined) ||
        menuByName.get(item.name.trim().toLowerCase());
      const category = mi?.category || "Other";
      const price = item.price > 0 ? item.price : toNum(mi?.price);
      const revenue = item.quantity * price;
      if (revenue <= 0) continue;
      categoryStats[category] = (categoryStats[category] || 0) + revenue;
      totalRevenue += revenue;
    }
  }

  const sorted = Object.entries(categoryStats).sort((a, b) => b[1] - a[1]);
  if (sorted.length === 0) return [];

  const top = sorted.slice(0, 5);
  const rest = sorted.slice(5);
  const restVal = rest.reduce((s, [, v]) => s + v, 0);
  const merged =
    restVal > 0 ? [...top, [`Other (${rest.length})`, restVal] as [string, number]] : top;

  return merged.map(([name, value]) => ({
    name,
    value: Math.round(value * 100) / 100,
    percentage: totalRevenue > 0 ? Math.round((value / totalRevenue) * 100) : 0,
  }));
};

const calculateHotelMetrics = (
  rooms: any[],
  reservations: any[],
  roomBillings: any[],
) => {
  const totalRooms = rooms.length;
  const occupiedRooms = rooms.filter((r) => r.status === "occupied").length;
  const occupancyRate = totalRooms > 0 ? (occupiedRooms / totalRooms) * 100 : 0;

  const totalRoomRevenue = roomBillings.reduce(
    (sum, billing) => sum + toNum(billing.total_amount),
    0,
  );
  const totalRoomNights = roomBillings.length;
  const adr = totalRoomNights > 0 ? totalRoomRevenue / totalRoomNights : 0;
  const revPAR = totalRooms > 0 ? totalRoomRevenue / totalRooms : 0;

  const avgLengthOfStay =
    reservations.length > 0
      ? reservations.reduce((sum, res) => {
          const checkIn = new Date(res.start_time);
          const checkOut = new Date(res.end_time);
          const nights = Math.max(
            0,
            Math.ceil((checkOut.getTime() - checkIn.getTime()) / (1000 * 60 * 60 * 24)),
          );
          return sum + nights;
        }, 0) / reservations.length
      : 0;

  return {
    totalRooms,
    occupiedRooms,
    occupancyRate,
    adr,
    revPAR,
    totalRoomRevenue,
    avgLengthOfStay,
    totalReservations: reservations.length,
  };
};

const calculateConsolidatedRevenue = (
  revenueStats: any[],
  roomBillings: any[],
  rangeFrom: Date,
  rangeTo: Date,
) => {
  const dayCount = Math.max(
    1,
    Math.round(
      (startOfDay(rangeTo).getTime() - startOfDay(rangeFrom).getTime()) /
        (1000 * 60 * 60 * 24),
    ) + 1,
  );

  const restByDate = new Map<string, number>();
  for (const stat of revenueStats) {
    const k = safeParseDateKey(stat.date);
    if (k) restByDate.set(k, (restByDate.get(k) || 0) + toNum(stat.total_revenue));
  }

  const hotelByDate = new Map<string, number>();
  for (const b of roomBillings) {
    const k = safeParseDateKey(b.checkout_date);
    if (k) hotelByDate.set(k, (hotelByDate.get(k) || 0) + toNum(b.total_amount));
  }

  const dailyRevenue = Array.from({ length: dayCount }).map((_, i) => {
    const date = format(addDays(rangeFrom, i), "yyyy-MM-dd");
    const restaurantRevenue = restByDate.get(date) || 0;
    const hotelRevenue = hotelByDate.get(date) || 0;
    return {
      date,
      restaurantRevenue,
      hotelRevenue,
      totalRevenue: restaurantRevenue + hotelRevenue,
    };
  });

  const totalRestaurantRevenue = dailyRevenue.reduce((sum, d) => sum + d.restaurantRevenue, 0);
  const totalHotelRevenue = dailyRevenue.reduce((sum, d) => sum + d.hotelRevenue, 0);
  const grandTotal = totalRestaurantRevenue + totalHotelRevenue;

  return {
    dailyRevenue,
    totalRestaurantRevenue,
    totalHotelRevenue,
    grandTotal,
    restaurantPercentage: grandTotal > 0 ? (totalRestaurantRevenue / grandTotal) * 100 : 0,
    hotelPercentage: grandTotal > 0 ? (totalHotelRevenue / grandTotal) * 100 : 0,
  };
};
