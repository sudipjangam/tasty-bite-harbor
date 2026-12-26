import { useState, useEffect, useMemo } from "react";
import { CurrencyDisplay } from "@/components/ui/currency-display";
import {
  Ban,
  TrendingUp,
  Package,
  ChevronRight,
  Clock,
  User,
  ClipboardList,
  X,
  Search,
  ArrowUpDown,
  ArrowUp,
  ArrowDown,
  Calendar,
  ChevronLeft,
  Filter,
} from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import {
  fetchKitchenOrderFallbacks,
  getNCOrderValue,
  getNCReasonLabel,
  KitchenOrderFallback,
  parseNCOrderItems,
  resolveNCOrderReason,
} from "@/hooks/useNCMetrics";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DatePickerWithRange } from "@/components/ui/date-picker-with-range";
import { DateRange } from "react-day-picker";
import {
  format,
  startOfDay,
  endOfDay,
  subDays,
  startOfWeek,
  endOfWeek,
  startOfMonth,
  endOfMonth,
  startOfYear,
} from "date-fns";

interface NCOrder {
  id: string;
  created_at: string;
  total: number;
  discount_amount: number | null;
  original_subtotal: number | null;
  nc_reason: string | null;
  discount_notes: string | null;
  customer_name: string;
  items: string[];
  kitchen_items: unknown;
  attendant: string | null;
  _kitchenFallback?: KitchenOrderFallback | null;
}

type DatePreset =
  | "today"
  | "yesterday"
  | "thisWeek"
  | "last7"
  | "last30"
  | "thisMonth"
  | "thisYear"
  | "custom";

const DATE_PRESETS: { id: DatePreset; label: string }[] = [
  { id: "today", label: "Today" },
  { id: "yesterday", label: "Yesterday" },
  { id: "thisWeek", label: "This Week" },
  { id: "last7", label: "Last 7 Days" },
  { id: "last30", label: "Last 30 Days" },
  { id: "thisMonth", label: "This Month" },
  { id: "thisYear", label: "This Year" },
  { id: "custom", label: "Custom Range" },
];

const getPresetRange = (preset: DatePreset): DateRange | undefined => {
  const now = new Date();
  switch (preset) {
    case "today":
      return { from: startOfDay(now), to: endOfDay(now) };
    case "yesterday":
      return {
        from: startOfDay(subDays(now, 1)),
        to: endOfDay(subDays(now, 1)),
      };
    case "thisWeek":
      return { from: startOfWeek(now, { weekStartsOn: 1 }), to: endOfDay(now) };
    case "last7":
      return { from: startOfDay(subDays(now, 6)), to: endOfDay(now) };
    case "last30":
      return { from: startOfDay(subDays(now, 29)), to: endOfDay(now) };
    case "thisMonth":
      return { from: startOfMonth(now), to: endOfMonth(now) };
    case "thisYear":
      return { from: startOfYear(now), to: endOfDay(now) };
    default:
      return undefined;
  }
};

type SortField = "created_at" | "value" | "customer_name" | "nc_reason";
type SortDirection = "asc" | "desc";

const REASON_BADGE_CLASSES: Record<string, string> = {
  staff_meal:
    "bg-blue-50 text-blue-700 border-blue-200 dark:bg-blue-950/60 dark:text-blue-300 dark:border-blue-800",
  owner_complimentary:
    "bg-violet-50 text-violet-700 border-violet-200 dark:bg-violet-950/60 dark:text-violet-300 dark:border-violet-800",
  vip_guest:
    "bg-purple-50 text-purple-700 border-purple-200 dark:bg-purple-950/60 dark:text-purple-300 dark:border-purple-800",
  promotional:
    "bg-emerald-50 text-emerald-700 border-emerald-200 dark:bg-emerald-950/60 dark:text-emerald-300 dark:border-emerald-800",
  event:
    "bg-teal-50 text-teal-700 border-teal-200 dark:bg-teal-950/60 dark:text-teal-300 dark:border-teal-800",
  complaint:
    "bg-rose-50 text-rose-700 border-rose-200 dark:bg-rose-950/60 dark:text-rose-300 dark:border-rose-800",
  management:
    "bg-indigo-50 text-indigo-700 border-indigo-200 dark:bg-indigo-950/60 dark:text-indigo-300 dark:border-indigo-800",
  other:
    "bg-amber-50 text-amber-800 border-amber-200 dark:bg-amber-950/60 dark:text-amber-300 dark:border-amber-800",
  unknown:
    "bg-slate-100 text-slate-700 border-slate-200 dark:bg-slate-800 dark:text-slate-300 dark:border-slate-700",
};

const getReasonBadgeClass = (reason: string): string => {
  return (
    REASON_BADGE_CLASSES[reason] ||
    "bg-violet-50 text-violet-700 border-violet-200 dark:bg-violet-950/60 dark:text-violet-300 dark:border-violet-800"
  );
};

const ROWS_PER_PAGE = 10;

export const NCOrdersReport = () => {
  const { restaurantId } = useRestaurantId();

  const [activePreset, setActivePreset] = useState<DatePreset>("last30");
  const [showCustomPicker, setShowCustomPicker] = useState(false);
  const [dateRange, setDateRange] = useState<DateRange | undefined>(
    getPresetRange("last30")
  );

  const [loading, setLoading] = useState(true);
  const [ncOrders, setNcOrders] = useState<NCOrder[]>([]);
  const [totalRevenue, setTotalRevenue] = useState(0);
  const [selectedOrder, setSelectedOrder] = useState<NCOrder | null>(null);

  // Search / Sort / Filter
  const [search, setSearch] = useState("");
  const [sortField, setSortField] = useState<SortField>("created_at");
  const [sortDir, setSortDir] = useState<SortDirection>("desc");
  const [reasonFilter, setReasonFilter] = useState<string>("all");
  const [currentPage, setCurrentPage] = useState(1);
  const [refreshTick, setRefreshTick] = useState(0);

  // Fetch data
  useEffect(() => {
    if (!restaurantId || !dateRange?.from) return;

    const fetchData = async () => {
      try {
        setLoading(true);

        const start = startOfDay(dateRange.from!).toISOString();
        const end = endOfDay(dateRange.to ?? dateRange.from!).toISOString();

        const baseNcQuery = supabase
          .from("orders")
          .select(
            "id, created_at, total, discount_amount, original_subtotal, nc_reason, discount_notes, customer_name, items, kitchen_items, attendant"
          )
          .eq("restaurant_id", restaurantId);
        const ncQuery =
          typeof (baseNcQuery as { or?: unknown }).or === "function"
            ? baseNcQuery.or(
                "order_type.eq.non-chargeable,status.eq.nc,payment_status.eq.nc"
              )
            : baseNcQuery.eq("order_type", "non-chargeable");

        const [ncResult, revenueResult] = await Promise.all([
          ncQuery
            .gte("created_at", start)
            .lte("created_at", end)
            .order("created_at", { ascending: false }),

          supabase
            .from("orders")
            .select("total, order_type, status, payment_status")
            .eq("restaurant_id", restaurantId)
            .neq("order_type", "non-chargeable")
            .eq("status", "completed")
            .gte("created_at", start)
            .lte("created_at", end),
        ]);

        const rawNcOrders = ncResult.data || [];
        const kitchenFallbacks = await fetchKitchenOrderFallbacks(rawNcOrders);
        setNcOrders(
          rawNcOrders.map((o) => ({
            ...o,
            items: Array.isArray(o.items) ? o.items : [],
            _kitchenFallback: o.id ? kitchenFallbacks.get(o.id) ?? null : null,
          }))
        );

        const revenue = (revenueResult.data || [])
          .filter(
            (o) =>
              o.order_type !== "non-chargeable" &&
              o.status !== "nc" &&
              o.payment_status !== "nc"
          )
          .reduce((sum, o) => sum + (Number(o.total) || 0), 0);
        setTotalRevenue(revenue);
      } catch (err) {
        console.error("NC orders fetch error:", err);
      } finally {
        setLoading(false);
      }
    };

    fetchData();
  }, [restaurantId, dateRange, refreshTick]);

  useEffect(() => {
    if (!restaurantId || typeof supabase.channel !== "function") return;
    let timer: ReturnType<typeof setTimeout> | null = null;
    const channel = supabase
      .channel(`nc-orders-report-${restaurantId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "orders",
          filter: `restaurant_id=eq.${restaurantId}`,
        },
        () => {
          if (timer) clearTimeout(timer);
          timer = setTimeout(() => setRefreshTick((t) => t + 1), 800);
        },
      )
      .subscribe();
    return () => {
      if (timer) clearTimeout(timer);
      supabase.removeChannel?.(channel);
    };
  }, [restaurantId]);

  const handlePresetClick = (preset: DatePreset) => {
    setActivePreset(preset);
    setCurrentPage(1);
    if (preset === "custom") {
      setShowCustomPicker(true);
      return;
    }
    setShowCustomPicker(false);
    const range = getPresetRange(preset);
    if (range) setDateRange(range);
  };

  const handleCustomDateChange = (range: DateRange | undefined) => {
    setDateRange(range);
    setActivePreset("custom");
    setShowCustomPicker(true);
    setCurrentPage(1);
  };

  const getOrderValue = (order: NCOrder) =>
    getNCOrderValue(order, order._kitchenFallback);

  const getOrderReason = (order: NCOrder) =>
    resolveNCOrderReason(order, order._kitchenFallback);

  // Metrics
  const totalNCValue = useMemo(
    () => ncOrders.reduce((sum, o) => sum + getOrderValue(o), 0),
    [ncOrders]
  );

  const ncPercentage = useMemo(
    () =>
      totalRevenue > 0
        ? (totalNCValue / (totalRevenue + totalNCValue)) * 100
        : 0,
    [totalNCValue, totalRevenue]
  );

  // Reason breakdown
  const reasonBreakdown = useMemo(() => {
    const map = new Map<string, { value: number; count: number }>();
    ncOrders.forEach((o) => {
      const r = getOrderReason(o);
      const ex = map.get(r) || { value: 0, count: 0 };
      map.set(r, { value: ex.value + getOrderValue(o), count: ex.count + 1 });
    });
    return Array.from(map.entries())
      .map(([reason, stats]) => ({ reason, ...stats }))
      .sort((a, b) => b.value - a.value);
  }, [ncOrders]);

  // All unique reasons for filter dropdown
  const allReasons = useMemo(
    () => ["all", ...Array.from(new Set(ncOrders.map((o) => getOrderReason(o))))],
    [ncOrders]
  );

  // Sort handler
  const handleSort = (field: SortField) => {
    if (sortField === field) {
      setSortDir((d) => (d === "asc" ? "desc" : "asc"));
    } else {
      setSortField(field);
      setSortDir("desc");
    }
    setCurrentPage(1);
  };

  const SortIcon = ({ field }: { field: SortField }) => {
    if (sortField !== field)
      return <ArrowUpDown className="h-3 w-3 ml-1 opacity-50" />;
    return sortDir === "asc" ? (
      <ArrowUp className="h-3 w-3 ml-1 text-violet-600 dark:text-violet-400" />
    ) : (
      <ArrowDown className="h-3 w-3 ml-1 text-violet-600 dark:text-violet-400" />
    );
  };

  // Filtered + sorted orders
  const processedOrders = useMemo(() => {
    let filtered = ncOrders;

    if (reasonFilter !== "all") {
      filtered = filtered.filter((o) => getOrderReason(o) === reasonFilter);
    }

    if (search.trim()) {
      const q = search.trim().toLowerCase();
      filtered = filtered.filter((o) => {
        const reason = getOrderReason(o);
        const itemNames = parseNCOrderItems(
          o.items,
          o.kitchen_items ?? o._kitchenFallback?.items
        )
          .map((item) => item.name.toLowerCase())
          .join(" ");
        return (
          o.customer_name?.toLowerCase().includes(q) ||
          o.id?.toLowerCase().includes(q) ||
          reason.toLowerCase().includes(q) ||
          getNCReasonLabel(reason).toLowerCase().includes(q) ||
          (o.attendant || "").toLowerCase().includes(q) ||
          itemNames.includes(q)
        );
      });
    }

    return [...filtered].sort((a, b) => {
      let cmp = 0;
      if (sortField === "created_at") {
        cmp =
          new Date(a.created_at).getTime() - new Date(b.created_at).getTime();
      } else if (sortField === "value") {
        cmp = getOrderValue(a) - getOrderValue(b);
      } else if (sortField === "customer_name") {
        cmp = (a.customer_name || "").localeCompare(b.customer_name || "");
      } else if (sortField === "nc_reason") {
        cmp = getNCReasonLabel(getOrderReason(a)).localeCompare(
          getNCReasonLabel(getOrderReason(b))
        );
      }
      return sortDir === "desc" ? -cmp : cmp;
    });
  }, [ncOrders, search, reasonFilter, sortField, sortDir]);

  const totalPages = Math.ceil(processedOrders.length / ROWS_PER_PAGE);
  const paginatedOrders = processedOrders.slice(
    (currentPage - 1) * ROWS_PER_PAGE,
    currentPage * ROWS_PER_PAGE
  );

  const parseItems = (order: NCOrder) =>
    parseNCOrderItems(
      order.items,
      order.kitchen_items ?? order._kitchenFallback?.items
    );

  const hasActiveFilters = search.trim() !== "" || reasonFilter !== "all";
  const clearFilters = () => {
    setSearch("");
    setReasonFilter("all");
    setCurrentPage(1);
  };

  // ──────────────────────────────────────────────────────────
  // LOADING SKELETON
  // ──────────────────────────────────────────────────────────
  if (loading) {
    return (
      <div className="space-y-6 p-1">
        <div className="animate-pulse space-y-4">
          <div className="h-10 rounded-2xl bg-slate-200/80 dark:bg-slate-800 w-1/2" />
          <div className="flex gap-2">
            {[1, 2, 3, 4, 5].map((i) => (
              <div
                key={i}
                className="h-8 w-24 rounded-full bg-slate-200/80 dark:bg-slate-800"
              />
            ))}
          </div>
          <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
            {[1, 2, 3].map((i) => (
              <div
                key={i}
                className="h-28 rounded-2xl bg-slate-200/80 dark:bg-slate-800"
              />
            ))}
          </div>
          <div className="h-64 rounded-2xl bg-slate-200/80 dark:bg-slate-800" />
        </div>
      </div>
    );
  }

  // ──────────────────────────────────────────────────────────
  // MAIN RENDER
  // ──────────────────────────────────────────────────────────
  return (
    <div className="relative space-y-6 p-1">
      {/* ── HEADER ── */}
      <div className="flex flex-col sm:flex-row sm:items-center sm:justify-between gap-4">
        <div className="flex items-center gap-3">
          <div
            className="w-10 h-10 rounded-xl flex items-center justify-center shadow-md shrink-0"
            style={{
              background:
                "linear-gradient(135deg, #7c3aed 0%, #db2777 50%, #ea580c 100%)",
            }}
          >
            <Ban className="h-5 w-5 text-white" />
          </div>
          <div>
            <h2 className="text-2xl font-extrabold tracking-tight text-slate-900 dark:text-white">
              Non-Chargeable Orders
            </h2>
            <p className="text-sm text-slate-500 dark:text-slate-400">
              Track, filter, and inspect complimentary order details
            </p>
          </div>
        </div>
      </div>

      {/* ── DATE PRESETS ── */}
      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-center gap-2">
          {DATE_PRESETS.map((preset) => {
            const isActive = activePreset === preset.id;
            return (
              <button
                key={preset.id}
                type="button"
                onClick={() => handlePresetClick(preset.id)}
                className={`px-3.5 py-1.5 text-xs font-semibold rounded-full border transition-all duration-150 ${
                  isActive
                    ? "bg-violet-600 border-violet-600 text-white shadow-sm"
                    : "bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-700 text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800 hover:text-slate-900 dark:hover:text-white"
                }`}
              >
                {preset.label}
              </button>
            );
          })}
        </div>
        {showCustomPicker && (
          <div className="flex items-center gap-2">
            <Calendar className="h-4 w-4 text-slate-500 dark:text-slate-400" />
            <DatePickerWithRange
              initialDateRange={dateRange}
              onDateRangeChange={handleCustomDateChange}
            />
          </div>
        )}
      </div>

      {/* ── STAT CARDS ── */}
      <div className="grid grid-cols-1 sm:grid-cols-3 gap-4">
        {/* Total NC Value */}
        <div className="relative overflow-hidden rounded-2xl p-5 bg-gradient-to-br from-violet-50 via-white to-pink-50/70 dark:from-violet-950/50 dark:via-slate-900 dark:to-pink-950/30 border border-violet-200/80 dark:border-violet-800/60 shadow-sm">
          <div className="flex items-center justify-between mb-3">
            <p className="text-xs font-bold uppercase tracking-wider text-violet-700 dark:text-violet-300">
              Total NC Value
            </p>
            <div className="w-9 h-9 rounded-xl bg-violet-600 text-white flex items-center justify-center shadow-sm">
              <Ban className="h-4 w-4" />
            </div>
          </div>
          <div className="text-3xl font-extrabold tracking-tight text-violet-700 dark:text-violet-300">
            <CurrencyDisplay amount={totalNCValue} showTooltip={false} />
          </div>
          <p className="text-xs text-slate-500 dark:text-slate-400 mt-1">
            Cost of complimentary orders
          </p>
        </div>

        {/* NC Order Count */}
        <div className="relative overflow-hidden rounded-2xl p-5 bg-gradient-to-br from-blue-50 via-white to-cyan-50/70 dark:from-blue-950/50 dark:via-slate-900 dark:to-cyan-950/30 border border-blue-200/80 dark:border-blue-800/60 shadow-sm">
          <div className="flex items-center justify-between mb-3">
            <p className="text-xs font-bold uppercase tracking-wider text-blue-700 dark:text-blue-300">
              NC Orders
            </p>
            <div className="w-9 h-9 rounded-xl bg-blue-600 text-white flex items-center justify-center shadow-sm">
              <Package className="h-4 w-4" />
            </div>
          </div>
          <div className="text-3xl font-extrabold tracking-tight text-blue-700 dark:text-blue-300">
            {ncOrders.length}
          </div>
          <p className="text-xs text-slate-500 dark:text-slate-400 mt-1">
            Total non-chargeable orders
          </p>
        </div>

        {/* % of Revenue */}
        <div className="relative overflow-hidden rounded-2xl p-5 bg-gradient-to-br from-amber-50 via-white to-orange-50/70 dark:from-amber-950/50 dark:via-slate-900 dark:to-orange-950/30 border border-orange-200/80 dark:border-orange-800/60 shadow-sm">
          <div className="flex items-center justify-between mb-3">
            <p className="text-xs font-bold uppercase tracking-wider text-orange-700 dark:text-orange-300">
              % of Revenue
            </p>
            <div className="w-9 h-9 rounded-xl bg-orange-600 text-white flex items-center justify-center shadow-sm">
              <TrendingUp className="h-4 w-4" />
            </div>
          </div>
          <div className="text-3xl font-extrabold tracking-tight text-orange-700 dark:text-orange-300">
            {ncPercentage.toFixed(1)}%
          </div>
          <p className="text-xs text-slate-500 dark:text-slate-400 mt-1">
            NC value as % of total revenue
          </p>
        </div>
      </div>

      {/* ── REASON BREAKDOWN ── */}
      <div className="rounded-2xl bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 overflow-hidden shadow-sm">
        <div className="p-5">
          <div className="flex items-center justify-between gap-2 mb-4">
            <h3 className="text-sm font-bold text-slate-900 dark:text-white flex items-center gap-2">
              <span className="w-1 h-5 rounded-full bg-gradient-to-b from-violet-600 to-pink-600" />
              Non-Chargeable Orders by Reason
            </h3>
            {reasonFilter !== "all" && (
              <button
                type="button"
                onClick={() => {
                  setReasonFilter("all");
                  setCurrentPage(1);
                }}
                className="text-xs font-semibold text-violet-700 dark:text-violet-300 hover:underline"
              >
                Show all reasons
              </button>
            )}
          </div>
          {reasonBreakdown.length === 0 ? (
            <div className="text-center py-8">
              <Ban className="h-10 w-10 text-slate-300 dark:text-slate-600 mx-auto mb-3" />
              <p className="text-slate-500 dark:text-slate-400 text-sm">
                No NC orders in this period
              </p>
            </div>
          ) : (
            <div className="space-y-2.5">
              {reasonBreakdown.map((item, idx) => {
                const pct =
                  totalNCValue > 0
                    ? (item.value / totalNCValue) * 100
                    : 0;
                const isSelected = reasonFilter === item.reason;
                return (
                  <button
                    key={item.reason}
                    type="button"
                    onClick={() => {
                      setReasonFilter((prev) =>
                        prev === item.reason ? "all" : item.reason
                      );
                      setCurrentPage(1);
                    }}
                    className={`w-full text-left p-2.5 rounded-xl border transition-all ${
                      isSelected
                        ? "bg-violet-50/80 dark:bg-violet-950/40 border-violet-300 dark:border-violet-700"
                        : "border-transparent hover:bg-slate-50 dark:hover:bg-slate-800/60"
                    }`}
                  >
                    <div className="flex items-center justify-between mb-1.5">
                      <div className="flex items-center gap-2">
                        <span
                          className={`inline-block text-[11px] font-semibold px-2.5 py-0.5 rounded-full border ${getReasonBadgeClass(
                            item.reason
                          )}`}
                        >
                          {getNCReasonLabel(item.reason)}
                        </span>
                        <span className="text-xs text-slate-500 dark:text-slate-400">
                          {item.count} order{item.count !== 1 ? "s" : ""}
                        </span>
                      </div>
                      <div className="text-right">
                        <span className="text-sm font-bold text-slate-900 dark:text-white">
                          <CurrencyDisplay
                            amount={item.value}
                            showTooltip={false}
                          />
                        </span>
                        <span className="text-xs text-slate-500 dark:text-slate-400 ml-2">
                          {pct.toFixed(1)}%
                        </span>
                      </div>
                    </div>
                    <div className="h-2 rounded-full bg-slate-100 dark:bg-slate-800 overflow-hidden">
                      <div
                        className="h-full rounded-full transition-all duration-500"
                        style={{
                          width: `${pct}%`,
                          background: `linear-gradient(90deg, ${
                            [
                              "#7c3aed",
                              "#db2777",
                              "#ea580c",
                              "#2563eb",
                              "#059669",
                              "#d97706",
                              "#dc2626",
                            ][idx % 7]
                          }, ${
                            [
                              "#db2777",
                              "#ea580c",
                              "#f59e0b",
                              "#0891b2",
                              "#10b981",
                              "#f59e0b",
                              "#e11d48",
                            ][idx % 7]
                          })`,
                        }}
                      />
                    </div>
                  </button>
                );
              })}
            </div>
          )}
        </div>
      </div>

      {/* ── ALL ORDERS TABLE ── */}
      <div className="rounded-2xl bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 overflow-hidden shadow-sm">
        {/* Table Header */}
        <div className="p-5 border-b border-slate-200 dark:border-slate-800">
          <div className="flex flex-col lg:flex-row items-start lg:items-center justify-between gap-3">
            <h3 className="text-sm font-bold text-slate-900 dark:text-white flex items-center gap-2">
              <span className="w-1 h-5 rounded-full bg-gradient-to-b from-blue-600 to-cyan-500" />
              <ClipboardList className="h-4 w-4 text-slate-600 dark:text-slate-300" />
              All Non-Chargeable Orders
              <span className="text-xs font-medium px-2 py-0.5 rounded-full bg-slate-100 dark:bg-slate-800 text-slate-600 dark:text-slate-300">
                {processedOrders.length}
              </span>
            </h3>

            {/* Search + Filter row */}
            <div className="flex flex-col sm:flex-row items-stretch sm:items-center gap-2 w-full lg:w-auto">
              {/* Search */}
              <div className="relative">
                <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-3.5 w-3.5 text-slate-400" />
                <input
                  type="text"
                  placeholder="Search customer, item, staff, reason..."
                  value={search}
                  onChange={(e) => {
                    setSearch(e.target.value);
                    setCurrentPage(1);
                  }}
                  className="pl-9 pr-8 py-2 text-xs rounded-xl bg-slate-50 dark:bg-slate-800/80 border border-slate-200 dark:border-slate-700 text-slate-900 dark:text-slate-100 placeholder:text-slate-400 focus:outline-none focus:ring-2 focus:ring-violet-500/30 focus:border-violet-500 transition-all w-full sm:w-64"
                />
                {search && (
                  <button
                    type="button"
                    aria-label="Clear search"
                    onClick={() => {
                      setSearch("");
                      setCurrentPage(1);
                    }}
                    className="absolute right-2.5 top-1/2 -translate-y-1/2 text-slate-400 hover:text-slate-700 dark:hover:text-slate-200"
                  >
                    <X className="h-3.5 w-3.5" />
                  </button>
                )}
              </div>

              {/* Reason filter */}
              <div className="relative">
                <Filter className="absolute left-3 top-1/2 -translate-y-1/2 h-3.5 w-3.5 text-slate-400 pointer-events-none" />
                <select
                  aria-label="Filter by reason"
                  value={reasonFilter}
                  onChange={(e) => {
                    setReasonFilter(e.target.value);
                    setCurrentPage(1);
                  }}
                  className="pl-9 pr-8 py-2 text-xs rounded-xl bg-slate-50 dark:bg-slate-800/80 border border-slate-200 dark:border-slate-700 text-slate-900 dark:text-slate-100 focus:outline-none focus:ring-2 focus:ring-violet-500/30 focus:border-violet-500 w-full sm:w-48"
                >
                  {allReasons.map((r) => (
                    <option key={r} value={r}>
                      {r === "all" ? "All Reasons" : getNCReasonLabel(r)}
                    </option>
                  ))}
                </select>
              </div>

              {hasActiveFilters && (
                <Button
                  type="button"
                  variant="ghost"
                  size="sm"
                  onClick={clearFilters}
                  className="text-xs text-slate-600 dark:text-slate-300 h-8 px-2.5"
                >
                  Reset
                </Button>
              )}
            </div>
          </div>
        </div>

        {/* Sort header row */}
        <div className="hidden sm:grid sm:grid-cols-12 px-5 py-3 text-[11px] font-bold uppercase tracking-wider bg-slate-50/90 dark:bg-slate-800/50 border-b border-slate-200 dark:border-slate-800 text-slate-600 dark:text-slate-300">
          <button
            type="button"
            className="col-span-4 flex items-center gap-1 hover:text-violet-700 dark:hover:text-violet-300 transition-colors text-left"
            onClick={() => handleSort("customer_name")}
          >
            Customer &amp; Staff <SortIcon field="customer_name" />
          </button>
          <button
            type="button"
            className="col-span-3 flex items-center gap-1 hover:text-violet-700 dark:hover:text-violet-300 transition-colors text-left"
            onClick={() => handleSort("nc_reason")}
          >
            Reason <SortIcon field="nc_reason" />
          </button>
          <button
            type="button"
            className="col-span-3 flex items-center gap-1 hover:text-violet-700 dark:hover:text-violet-300 transition-colors text-left"
            onClick={() => handleSort("created_at")}
          >
            Date &amp; Items <SortIcon field="created_at" />
          </button>
          <button
            type="button"
            className="col-span-2 flex items-center gap-1 hover:text-violet-700 dark:hover:text-violet-300 transition-colors text-right ml-auto"
            onClick={() => handleSort("value")}
          >
            Value <SortIcon field="value" />
          </button>
        </div>

        {/* Order rows */}
        <div className="divide-y divide-slate-100 dark:divide-slate-800/80">
          {paginatedOrders.length === 0 ? (
            <div className="text-center py-12 px-4">
              <Ban className="h-10 w-10 text-slate-300 dark:text-slate-600 mx-auto mb-3" />
              <p className="text-slate-600 dark:text-slate-300 text-sm font-medium">
                {hasActiveFilters
                  ? "No NC orders match your search or reason filter"
                  : "No NC orders in this period"}
              </p>
              {hasActiveFilters && (
                <Button
                  type="button"
                  variant="outline"
                  size="sm"
                  onClick={clearFilters}
                  className="mt-3 text-xs"
                >
                  Clear filters
                </Button>
              )}
            </div>
          ) : (
            paginatedOrders.map((order) => {
              const orderItems = parseItems(order);
              const reason = getOrderReason(order);
              const itemsPreview =
                orderItems.length > 0
                  ? orderItems
                      .slice(0, 2)
                      .map((it) => `${it.quantity}× ${it.name}`)
                      .join(", ") +
                    (orderItems.length > 2
                      ? ` +${orderItems.length - 2} more`
                      : "")
                  : "No items recorded";

              return (
                <button
                  key={order.id}
                  type="button"
                  onClick={() => setSelectedOrder(order)}
                  className="w-full text-left group transition-colors duration-150 hover:bg-violet-50/60 dark:hover:bg-violet-950/30 focus:outline-none focus-visible:bg-violet-50"
                >
                  <div className="grid grid-cols-1 sm:grid-cols-12 items-start sm:items-center gap-2 sm:gap-3 px-5 py-4">
                    {/* Customer & Staff */}
                    <div className="sm:col-span-4 min-w-0">
                      <p className="font-semibold text-sm text-slate-900 dark:text-slate-100 truncate">
                        {order.customer_name || "Walk-in Customer"}
                      </p>
                      {order.attendant && (
                        <p className="text-xs text-slate-500 dark:text-slate-400 flex items-center gap-1 mt-0.5 truncate">
                          <User className="h-3 w-3 shrink-0" />
                          <span className="truncate">{order.attendant}</span>
                        </p>
                      )}
                    </div>

                    {/* Reason */}
                    <div className="sm:col-span-3">
                      <span
                        className={`inline-block text-[11px] font-semibold px-2.5 py-0.5 rounded-full border ${getReasonBadgeClass(
                          reason
                        )}`}
                      >
                        {getNCReasonLabel(reason)}
                      </span>
                    </div>

                    {/* Date + items preview */}
                    <div className="sm:col-span-3 min-w-0">
                      <p className="text-xs text-slate-600 dark:text-slate-300 flex items-center gap-1">
                        <Clock className="h-3 w-3 shrink-0 text-slate-400" />
                        {format(new Date(order.created_at), "MMM d, h:mm a")}
                      </p>
                      <p className="text-xs text-slate-500 dark:text-slate-400 mt-0.5 truncate">
                        {orderItems.length} item
                        {orderItems.length !== 1 ? "s" : ""} • {itemsPreview}
                      </p>
                    </div>

                    {/* Value + chevron */}
                    <div className="sm:col-span-2 flex items-center justify-between sm:justify-end gap-2 w-full sm:w-auto">
                      <span className="text-xs text-slate-400 sm:hidden">
                        Tap to view details
                      </span>
                      <div className="flex items-center gap-1.5">
                        <span className="text-sm font-bold text-violet-700 dark:text-violet-300">
                          <CurrencyDisplay
                            amount={getOrderValue(order)}
                            showTooltip={false}
                          />
                        </span>
                        <ChevronRight className="h-4 w-4 text-slate-400 group-hover:text-violet-600 dark:group-hover:text-violet-300 group-hover:translate-x-0.5 transition-all" />
                      </div>
                    </div>
                  </div>
                </button>
              );
            })
          )}
        </div>

        {/* Pagination */}
        {totalPages > 1 && (
          <div className="flex flex-wrap items-center justify-between gap-2 px-5 py-3.5 bg-slate-50/70 dark:bg-slate-800/40 border-t border-slate-200 dark:border-slate-800">
            <p className="text-xs text-slate-500 dark:text-slate-400">
              Showing{" "}
              {Math.min(
                (currentPage - 1) * ROWS_PER_PAGE + 1,
                processedOrders.length
              )}
              –
              {Math.min(currentPage * ROWS_PER_PAGE, processedOrders.length)} of{" "}
              {processedOrders.length}
            </p>
            <div className="flex items-center gap-1.5">
              <button
                type="button"
                aria-label="Previous page"
                onClick={() => setCurrentPage((p) => Math.max(1, p - 1))}
                disabled={currentPage === 1}
                className="w-8 h-8 rounded-lg flex items-center justify-center bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-700 text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-700 disabled:opacity-40 disabled:cursor-not-allowed transition-colors"
              >
                <ChevronLeft className="h-3.5 w-3.5" />
              </button>
              {Array.from({ length: Math.min(totalPages, 5) }, (_, i) => {
                let page: number;
                if (totalPages <= 5) {
                  page = i + 1;
                } else if (currentPage <= 3) {
                  page = i + 1;
                } else if (currentPage >= totalPages - 2) {
                  page = totalPages - 4 + i;
                } else {
                  page = currentPage - 2 + i;
                }
                const isCurrent = currentPage === page;
                return (
                  <button
                    key={page}
                    type="button"
                    onClick={() => setCurrentPage(page)}
                    className={`w-8 h-8 rounded-lg text-xs font-semibold border transition-colors ${
                      isCurrent
                        ? "bg-violet-600 border-violet-600 text-white shadow-sm"
                        : "bg-white dark:bg-slate-800 border-slate-200 dark:border-slate-700 text-slate-700 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-700"
                    }`}
                  >
                    {page}
                  </button>
                );
              })}
              <button
                type="button"
                aria-label="Next page"
                onClick={() =>
                  setCurrentPage((p) => Math.min(totalPages, p + 1))
                }
                disabled={currentPage === totalPages}
                className="w-8 h-8 rounded-lg flex items-center justify-center bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-700 text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-700 disabled:opacity-40 disabled:cursor-not-allowed transition-colors"
              >
                <ChevronRight className="h-3.5 w-3.5" />
              </button>
            </div>
          </div>
        )}
      </div>

      {/* ── ORDER DETAIL DIALOG (Light-first high-contrast) ── */}
      <Dialog
        open={!!selectedOrder}
        onOpenChange={(open) => !open && setSelectedOrder(null)}
      >
        <DialogContent className="max-w-lg p-0 overflow-hidden bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 shadow-2xl rounded-2xl">
          <DialogHeader className="px-6 py-4 bg-gradient-to-r from-violet-50 via-purple-50/70 to-pink-50/70 dark:from-violet-950/50 dark:via-slate-900 dark:to-pink-950/30 border-b border-slate-200 dark:border-slate-800 pr-12 text-left">
            <div className="flex items-center gap-2.5">
              <div className="w-8 h-8 rounded-lg bg-violet-600 text-white flex items-center justify-center shrink-0">
                <Ban className="h-4 w-4" />
              </div>
              <div>
                <DialogTitle className="text-base font-bold text-slate-900 dark:text-white">
                  NC Order Details
                </DialogTitle>
                <DialogDescription className="text-xs text-slate-500 dark:text-slate-400">
                  Complimentary order breakdown
                </DialogDescription>
              </div>
            </div>
          </DialogHeader>

          {selectedOrder && (() => {
            const detailItems = parseItems(selectedOrder);
            const detailReason = getOrderReason(selectedOrder);
            const detailValue = getOrderValue(selectedOrder);
            const customNotes =
              selectedOrder.discount_notes &&
              selectedOrder.discount_notes !== "Non-Chargeable (100% off)"
                ? selectedOrder.discount_notes
                : null;

            return (
              <div className="px-6 pb-6 pt-4 space-y-4">
                {/* Order header info */}
                <div className="rounded-xl p-4 bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
                  <div className="flex items-start justify-between gap-3 mb-2.5">
                    <h3 className="font-bold text-base text-slate-900 dark:text-white">
                      {selectedOrder.customer_name || "Walk-in Customer"}
                    </h3>
                    <Badge
                      variant="outline"
                      className={`text-[11px] font-semibold px-2.5 py-0.5 shrink-0 ${getReasonBadgeClass(
                        detailReason
                      )}`}
                    >
                      {getNCReasonLabel(detailReason)}
                    </Badge>
                  </div>
                  <div className="flex flex-wrap items-center gap-x-4 gap-y-1.5 text-xs text-slate-600 dark:text-slate-300">
                    <div className="flex items-center gap-1.5">
                      <Clock className="h-3.5 w-3.5 text-slate-400" />
                      {format(
                        new Date(selectedOrder.created_at),
                        "MMM d, yyyy 'at' h:mm a"
                      )}
                    </div>
                    {selectedOrder.attendant && (
                      <div className="flex items-center gap-1.5">
                        <User className="h-3.5 w-3.5 text-slate-400" />
                        {selectedOrder.attendant}
                      </div>
                    )}
                  </div>
                  {customNotes && (
                    <p className="mt-2.5 pt-2.5 border-t border-slate-200 dark:border-slate-700 text-xs text-slate-600 dark:text-slate-300">
                      <span className="font-semibold text-slate-700 dark:text-slate-200">
                        Notes:
                      </span>{" "}
                      {customNotes}
                    </p>
                  )}
                </div>

                {/* Items */}
                <div>
                  <div className="flex items-center justify-between mb-2.5">
                    <h4 className="text-xs font-bold uppercase tracking-wider text-slate-500 dark:text-slate-400">
                      Order Items ({detailItems.length})
                    </h4>
                  </div>
                  {detailItems.length === 0 ? (
                    <div className="rounded-xl p-4 bg-slate-50 dark:bg-slate-800/50 border border-slate-200 dark:border-slate-700 text-xs text-slate-500 dark:text-slate-400 text-center">
                      No itemized details recorded for this order.
                    </div>
                  ) : (
                    <div className="space-y-2 max-h-60 overflow-y-auto pr-1">
                      {detailItems.map((item, idx) => {
                        const lineTotal = item.price * item.quantity;
                        return (
                          <div
                            key={idx}
                            className="flex items-center justify-between gap-3 px-4 py-3 rounded-xl bg-white dark:bg-slate-800/70 border border-slate-200 dark:border-slate-700"
                          >
                            <div className="flex items-center gap-3 min-w-0">
                              <span className="text-xs font-bold px-2 py-0.5 rounded-md bg-violet-100 text-violet-800 dark:bg-violet-900/60 dark:text-violet-300 shrink-0">
                                {item.quantity}×
                              </span>
                              <span className="text-sm font-medium text-slate-900 dark:text-slate-100 truncate">
                                {item.name}
                              </span>
                            </div>
                            <div className="text-right shrink-0">
                              {item.price > 0 ? (
                                <>
                                  <span className="text-sm font-semibold text-slate-900 dark:text-white">
                                    <CurrencyDisplay
                                      amount={lineTotal}
                                      showTooltip={false}
                                    />
                                  </span>
                                  {item.quantity > 1 && (
                                    <span className="block text-[11px] text-slate-500 dark:text-slate-400">
                                      @
                                      <CurrencyDisplay
                                        amount={item.price}
                                        showTooltip={false}
                                      />
                                    </span>
                                  )}
                                </>
                              ) : (
                                <span className="text-xs text-slate-400">—</span>
                              )}
                            </div>
                          </div>
                        );
                      })}
                    </div>
                  )}
                </div>

                {/* Total */}
                <div className="rounded-xl p-4 bg-violet-50 dark:bg-violet-950/40 border border-violet-200 dark:border-violet-800/70 flex items-center justify-between">
                  <div>
                    <p className="text-xs font-bold uppercase tracking-wider text-violet-900 dark:text-violet-200">
                      Original Value
                    </p>
                    <p className="text-xs text-violet-700/80 dark:text-violet-300/80 mt-0.5">
                      100% complimentary (excluded from income)
                    </p>
                  </div>
                  <div className="text-2xl font-extrabold text-violet-700 dark:text-violet-300">
                    <CurrencyDisplay amount={detailValue} showTooltip={false} />
                  </div>
                </div>

                {/* Order ID + Close */}
                <div className="flex items-center justify-between gap-3 pt-1">
                  <p className="text-[11px] text-slate-400 dark:text-slate-500 font-mono truncate">
                    ID: {selectedOrder.id}
                  </p>
                  <Button
                    type="button"
                    variant="outline"
                    size="sm"
                    onClick={() => setSelectedOrder(null)}
                    className="shrink-0"
                  >
                    Close
                  </Button>
                </div>
              </div>
            );
          })()}
        </DialogContent>
      </Dialog>
    </div>
  );
};

export default NCOrdersReport;
