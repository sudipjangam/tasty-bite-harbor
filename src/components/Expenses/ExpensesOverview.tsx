import React from "react";
import { useExpenseData, normalizeExpenseCategory } from "@/hooks/useExpenseData";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import {
  ArrowUpRight,
  ArrowDownRight,
  Trash2,
  AlertTriangle,
  Lightbulb,
  CheckCircle2,
  PackageCheck,
  Star,
  Target,
  Repeat,
} from "lucide-react";
import { format, startOfMonth, endOfMonth, subMonths, getDaysInMonth } from "date-fns";
import Highcharts from "highcharts";
import HighchartsReact from "highcharts-react-official";
import { useCurrencyContext } from "@/contexts/CurrencyContext";

const COLORS = [
  "#1e3a8a",
  "#ea580c",
  "#059669",
  "#1d4ed8",
  "#d97706",
  "#dc2626",
  "#7c3aed",
  "#0284c7",
];

interface ExpensesOverviewProps {
  onOpenLedger?: () => void;
}

const ExpensesOverview: React.FC<ExpensesOverviewProps> = ({ onOpenLedger }) => {
  const { data: expenseData, isLoading } = useExpenseData();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { restaurantId } = useRestaurantId();

  const { data: prevMonthTotal = 0 } = useQuery({
    queryKey: ["prev-month-expenses", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return 0;
      const prevMonth = subMonths(new Date(), 1);
      const { data } = await supabase
        .from("expenses")
        .select("amount")
        .eq("restaurant_id", restaurantId)
        .gte("expense_date", format(startOfMonth(prevMonth), "yyyy-MM-dd"))
        .lte("expense_date", format(endOfMonth(prevMonth), "yyyy-MM-dd"));
      return (data || []).reduce((sum, e) => sum + (Number(e.amount) || 0), 0);
    },
    enabled: !!restaurantId,
  });

  const { data: recentExpenses = [] } = useQuery({
    queryKey: ["recent-expenses-overview", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data } = await supabase
        .from("expenses")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .order("expense_date", { ascending: false })
        .limit(8);
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const isDark =
    typeof document !== "undefined" &&
    document.documentElement.classList.contains("dark");

  if (isLoading) {
    return (
      <div className="space-y-4">
        <div className="h-36 bg-slate-200 dark:bg-slate-800 rounded-2xl animate-pulse" />
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
          {[1, 2, 3, 4].map((i) => (
            <div key={i} className="h-24 bg-slate-200 dark:bg-slate-800 rounded-2xl animate-pulse" />
          ))}
        </div>
      </div>
    );
  }

  const now = new Date();
  const totalExpenses = expenseData?.totalExpenses || 0;
  const monthlyExpenses = expenseData?.totalMonthlyExpenses || 0;
  const inventoryConsumption = expenseData?.inventoryConsumption || 0;
  const inventoryWastage = expenseData?.inventoryWastage || 0;
  const wastageCount = expenseData?.wastageCount || 0;
  const elapsedDays = expenseData?.elapsedDays || Math.max(1, now.getDate());
  const avgDaily = monthlyExpenses / elapsedDays;
  const breakdownData = expenseData?.expenseBreakdown || [];
  const activeCategoriesCount = expenseData?.activeCategoriesCount ?? breakdownData.length;
  const topCategory =
    breakdownData.length > 0 ? breakdownData[0] : { name: "None", value: 0 };
  const trendData = expenseData?.expenseTrendData || [];
  const isNewMonthZero = expenseData?.isNewMonthZero ?? (now.getDate() <= 3 && monthlyExpenses === 0);

  const trendPercentage =
    prevMonthTotal > 0
      ? Math.round(((monthlyExpenses - prevMonthTotal) / prevMonthTotal) * 1000) / 10
      : 0;
  const isUp = trendPercentage > 0;
  const hasPrev = prevMonthTotal > 0;

  const configuredBudget = expenseData?.configuredMonthlyBudget ?? null;
  const budgetConfigured = configuredBudget !== null && configuredBudget > 0;
  const budgetUsedPct = budgetConfigured
    ? Math.min(999, Math.round((monthlyExpenses / configuredBudget!) * 100))
    : 0;
  const budgetRemaining = budgetConfigured
    ? Math.max(0, configuredBudget! - monthlyExpenses)
    : 0;

  const areaChartOptions: Highcharts.Options = {
    chart: {
      type: "area",
      height: 210,
      backgroundColor: "transparent",
    },
    title: { text: undefined },
    credits: { enabled: false },
    xAxis: {
      categories: trendData.map((d: any) => format(new Date(d.date), "MMM dd")),
      labels: { style: { color: isDark ? "#94a3b8" : "#64748b", fontSize: "10px" } },
      lineColor: isDark ? "#334155" : "#e2e8f0",
      tickColor: "transparent",
    },
    yAxis: {
      title: { text: undefined },
      labels: {
        formatter: function () {
          const val = Number(this.value);
          return `${currencySymbol}${val >= 1000 ? `${(val / 1000).toFixed(0)}k` : val}`;
        },
        style: { color: isDark ? "#94a3b8" : "#64748b", fontSize: "10px" },
      },
      gridLineColor: isDark ? "#1e293b" : "#f1f5f9",
    },
    tooltip: {
      backgroundColor: isDark ? "#0f172a" : "#ffffff",
      borderColor: isDark ? "#334155" : "#cbd5e1",
      borderRadius: 10,
      style: { color: isDark ? "#f8fafc" : "#0f172a" },
      formatter: function (this: any) {
        return `<strong>${this.x}</strong><br/>${currencySymbol}${Number(this.y).toLocaleString("en-IN")}`;
      },
    },
    legend: { enabled: false },
    plotOptions: {
      area: {
        fillColor: {
          linearGradient: { x1: 0, y1: 0, x2: 0, y2: 1 },
          stops: [
            [0, "rgba(30,58,138,0.28)"],
            [1, "rgba(30,58,138,0)"],
          ],
        },
        lineWidth: 2.5,
        marker: { enabled: false, states: { hover: { enabled: true, radius: 5 } } },
      },
    },
    series: [
      {
        type: "area",
        name: "Expenses",
        data: trendData.map((d: any) => d.amount),
        color: "#1e3a8a",
      },
    ],
  };

  const pieChartOptions: Highcharts.Options = {
    chart: { type: "pie", height: 170, backgroundColor: "transparent" },
    title: { text: undefined },
    credits: { enabled: false },
    tooltip: {
      backgroundColor: isDark ? "#0f172a" : "#ffffff",
      borderColor: isDark ? "#334155" : "#cbd5e1",
      borderRadius: 10,
      style: { color: isDark ? "#f8fafc" : "#0f172a" },
      formatter: function (this: any) {
        return `<strong>${this.point?.name}</strong><br/>${currencySymbol}${Number(this.y).toLocaleString("en-IN")}`;
      },
    },
    plotOptions: {
      pie: {
        innerSize: "68%",
        borderWidth: 2,
        borderColor: isDark ? "#0f172a" : "#ffffff",
        dataLabels: { enabled: false },
        showInLegend: false,
      },
    },
    series: [
      {
        type: "pie",
        name: "Category",
        data: breakdownData.map((item: any, idx: number) => ({
          name: item.name,
          y: item.value,
          color: COLORS[idx % COLORS.length],
        })),
      },
    ],
  };

  const getCategoryLabel = (cat: string) => {
    const norm = normalizeExpenseCategory(cat);
    const map: Record<string, string> = {
      staff_salary: "Salaries",
      groceries: "Groceries",
      ingredients: "Ingredients",
      utilities: "Utilities",
      rent: "Rent",
      equipment: "Equipment",
      marketing: "Marketing",
      maintenance: "Maintenance",
      transport: "Transport",
      packaging: "Packaging",
      other: "Other",
    };
    return map[norm] || norm.replace(/_/g, " ").replace(/\b\w/g, (c) => c.toUpperCase());
  };

  const getStatusClass = (status: string) => {
    const s = String(status || "paid").toLowerCase();
    if (s === "pending") return "bg-amber-500/15 text-amber-700 dark:text-amber-300";
    if (s === "overdue") return "bg-rose-500/15 text-rose-700 dark:text-rose-300";
    return "bg-emerald-500/15 text-emerald-700 dark:text-emerald-300";
  };

  const alerts: { icon: React.ReactNode; text: string; time: string; cls: string }[] = [];
  if (budgetConfigured && budgetUsedPct >= 80) {
    alerts.push({
      icon: <AlertTriangle className="h-4 w-4 text-amber-600 dark:text-amber-400" />,
      text: `Budget at ${budgetUsedPct}%. ${currencySymbol}${budgetRemaining.toLocaleString("en-IN")} remaining.`,
      time: "Now",
      cls: "bg-amber-500/15",
    });
  }
  if (wastageCount > 0) {
    alerts.push({
      icon: <Trash2 className="h-4 w-4 text-rose-600 dark:text-rose-400" />,
      text: `${wastageCount} wastage entries recorded this month totaling ${currencySymbol}${inventoryWastage.toLocaleString("en-IN")}.`,
      time: format(now, "MMM dd"),
      cls: "bg-rose-500/15",
    });
  }
  alerts.push({
    icon: <Lightbulb className="h-4 w-4 text-[#1e3a8a] dark:text-blue-400" />,
    text:
      monthlyExpenses > 0
        ? `Daily avg is ${currencySymbol}${Math.round(avgDaily).toLocaleString("en-IN")} (day ${elapsedDays}). Projected month spend: ${currencySymbol}${Math.round(avgDaily * getDaysInMonth(now)).toLocaleString("en-IN")}.`
        : `No expenses logged for ${format(now, "MMMM")} yet. Tap + Add Expense to start tracking.`,
    time: "Today",
    cls: "bg-blue-500/15",
  });
  if (inventoryConsumption > 0) {
    alerts.push({
      icon: <CheckCircle2 className="h-4 w-4 text-emerald-600 dark:text-emerald-400" />,
      text: `FIFO inventory usage tracked at ${currencySymbol}${inventoryConsumption.toLocaleString("en-IN")} this month.`,
      time: format(now, "MMM dd"),
      cls: "bg-emerald-500/15",
    });
  }

  return (
    <div className="space-y-4">
      {/* Swadeshi Hero Card */}
      <div className="relative overflow-hidden rounded-2xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] text-white shadow-lg">
        <div className="h-1 w-full bg-[#f97316]" />
        <div className="p-4 sm:p-5 flex flex-col lg:flex-row lg:items-center justify-between gap-4">
          <div className="min-w-0">
            <div className="flex items-center gap-2 flex-wrap">
              <span className="text-[11px] font-bold tracking-wider uppercase text-white/75">
                This Month · {format(now, "MMM yyyy")}
              </span>
              <span className="px-2 py-0.5 rounded-full bg-white/15 text-[11px] font-bold whitespace-nowrap inline-flex items-center gap-1">
                {isNewMonthZero ? (
                  `New month · Day ${now.getDate()}`
                ) : hasPrev ? (
                  <>
                    {isUp ? <ArrowUpRight className="h-3 w-3" /> : <ArrowDownRight className="h-3 w-3" />}
                    {isUp ? "+" : ""}{trendPercentage}% MoM
                  </>
                ) : (
                  "Current period"
                )}
              </span>
            </div>
            <div className="text-3xl sm:text-4xl font-extrabold tabular-nums mt-1.5">
              {currencySymbol}{monthlyExpenses.toLocaleString("en-IN")}
            </div>
          </div>
          <div className="grid grid-cols-3 gap-2 sm:gap-3 lg:min-w-[360px]">
            <div className="rounded-xl bg-white/12 border border-white/15 px-3 py-2.5">
              <p className="text-[10px] text-white/75 truncate">Last 30 Days</p>
              <p className="text-sm sm:text-base font-bold tabular-nums truncate">
                {currencySymbol}{Math.round(totalExpenses).toLocaleString("en-IN")}
              </p>
            </div>
            <div className="rounded-xl bg-white/12 border border-white/15 px-3 py-2.5">
              <p className="text-[10px] text-white/75 truncate">Daily Avg</p>
              <p className="text-sm sm:text-base font-bold tabular-nums truncate">
                {currencySymbol}{Math.round(avgDaily).toLocaleString("en-IN")}
              </p>
            </div>
            <div className="rounded-xl bg-white/12 border border-white/15 px-3 py-2.5">
              <p className="text-[10px] text-white/75 truncate">Categories</p>
              <p className="text-sm sm:text-base font-bold tabular-nums">
                {activeCategoriesCount}
              </p>
            </div>
          </div>
        </div>
      </div>

      {/* 4 Operational KPIs */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-emerald-600 rounded-2xl p-3.5 shadow-sm">
          <div className="flex items-center justify-between gap-2">
            <span className="text-xs font-semibold text-slate-500 dark:text-slate-400 truncate">Inventory (FIFO)</span>
            <PackageCheck className="h-4 w-4 text-emerald-600 shrink-0" />
          </div>
          <p className="text-lg sm:text-xl font-extrabold tabular-nums text-slate-900 dark:text-white mt-1.5 truncate">
            {currencySymbol}{inventoryConsumption.toLocaleString("en-IN")}
          </p>
          <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5 truncate">Used this month</p>
        </div>

        <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-rose-600 rounded-2xl p-3.5 shadow-sm">
          <div className="flex items-center justify-between gap-2">
            <span className="text-xs font-semibold text-slate-500 dark:text-slate-400 truncate">Wastage Cost</span>
            <Trash2 className="h-4 w-4 text-rose-600 shrink-0" />
          </div>
          <p className="text-lg sm:text-xl font-extrabold tabular-nums text-slate-900 dark:text-white mt-1.5 truncate">
            {currencySymbol}{inventoryWastage.toLocaleString("en-IN")}
          </p>
          <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5 truncate">{wastageCount} waste entries</p>
        </div>

        <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#ea580c] rounded-2xl p-3.5 shadow-sm">
          <div className="flex items-center justify-between gap-2">
            <span className="text-xs font-semibold text-slate-500 dark:text-slate-400 truncate">Top Category</span>
            <Star className="h-4 w-4 text-[#ea580c] shrink-0" />
          </div>
          <p className="text-base sm:text-lg font-extrabold text-slate-900 dark:text-white mt-1.5 truncate">
            {topCategory.name}
          </p>
          <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5 truncate">
            {currencySymbol}{topCategory.value.toLocaleString("en-IN")} total
          </p>
        </div>

        <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1d4ed8] rounded-2xl p-3.5 shadow-sm">
          <div className="flex items-center justify-between gap-2">
            <span className="text-xs font-semibold text-slate-500 dark:text-slate-400 truncate">Budget Used</span>
            <Target className="h-4 w-4 text-[#1d4ed8] shrink-0" />
          </div>
          <p className="text-lg sm:text-xl font-extrabold tabular-nums text-slate-900 dark:text-white mt-1.5">
            {budgetConfigured ? `${budgetUsedPct}%` : "Not set"}
          </p>
          <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5 truncate">
            {budgetConfigured
              ? `${currencySymbol}${budgetRemaining.toLocaleString("en-IN")} left`
              : "Set in Financials → Budgets"}
          </p>
        </div>
      </div>

      {/* Charts */}
      <div className="grid grid-cols-1 lg:grid-cols-5 gap-4">
        <div className="lg:col-span-3 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] rounded-2xl p-4 shadow-sm">
          <div className="flex items-center justify-between gap-2 mb-3">
            <span className="text-sm font-bold text-slate-900 dark:text-white truncate">Expense Trend (30 Days)</span>
            <span className="text-xs font-bold tabular-nums text-[#1e3a8a] dark:text-blue-400 whitespace-nowrap">
              {currencySymbol}{Math.round(totalExpenses).toLocaleString("en-IN")}
            </span>
          </div>
          {trendData.length === 0 ? (
            <div className="h-[210px] flex items-center justify-center text-xs text-slate-400">
              No expense data in the last 30 days
            </div>
          ) : (
            <HighchartsReact highcharts={Highcharts} options={areaChartOptions} />
          )}
        </div>

        <div className="lg:col-span-2 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#ea580c] rounded-2xl p-4 shadow-sm">
          <span className="text-sm font-bold text-slate-900 dark:text-white block mb-3">Category Breakdown</span>
          {breakdownData.length === 0 ? (
            <div className="h-[210px] flex items-center justify-center text-xs text-slate-400">
              No expenses logged this month
            </div>
          ) : (
            <>
              <HighchartsReact highcharts={Highcharts} options={pieChartOptions} />
              <div className="space-y-1.5 mt-3">
                {breakdownData.slice(0, 6).map((item: any, idx: number) => (
                  <div key={item.slug || idx} className="flex items-center justify-between text-xs gap-2">
                    <span className="flex items-center gap-2 text-slate-700 dark:text-slate-300 truncate">
                      <span className="w-2.5 h-2.5 rounded-full shrink-0" style={{ backgroundColor: COLORS[idx % COLORS.length] }} />
                      <span className="truncate">{item.name}</span>
                    </span>
                    <span className="font-bold tabular-nums text-slate-900 dark:text-white shrink-0">
                      {currencySymbol}{item.value.toLocaleString("en-IN")} ({item.percentage}%)
                    </span>
                  </div>
                ))}
              </div>
            </>
          )}
        </div>
      </div>

      {/* Recent + Smart Alerts */}
      <div className="grid grid-cols-1 lg:grid-cols-3 gap-4">
        <div className="lg:col-span-2 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl overflow-hidden shadow-sm">
          <div className="flex items-center justify-between px-4 py-3 border-b border-slate-100 dark:border-slate-800">
            <span className="text-sm font-bold text-slate-900 dark:text-white">Recent Expenses</span>
            {onOpenLedger && (
              <button
                type="button"
                onClick={onOpenLedger}
                className="text-xs font-bold text-[#ea580c] hover:underline whitespace-nowrap"
              >
                View all →
              </button>
            )}
          </div>
          {recentExpenses.length === 0 ? (
            <div className="py-10 text-center text-xs text-slate-400">
              No expenses recorded yet.
            </div>
          ) : (
            <div className="divide-y divide-slate-100 dark:divide-slate-800">
              {recentExpenses.map((e: any) => (
                <div key={e.id} className="px-4 py-2.5 flex items-center justify-between gap-3">
                  <div className="min-w-0 flex-1">
                    <div className="flex items-center gap-1.5 flex-wrap">
                      <span className="text-xs font-bold text-slate-900 dark:text-white truncate max-w-[260px]">
                        {e.vendor_name || e.subcategory || getCategoryLabel(e.category)}
                      </span>
                      <span className="px-1.5 py-0.5 rounded bg-blue-50 dark:bg-blue-950/60 text-[#1e3a8a] dark:text-blue-300 text-[10px] font-bold">
                        {getCategoryLabel(e.category)}
                      </span>
                      {e.is_recurring && (
                        <Repeat className="h-3 w-3 text-[#ea580c] shrink-0" />
                      )}
                      <span className={`px-1.5 py-0.5 rounded text-[10px] font-bold capitalize ${getStatusClass(e.status)}`}>
                        {e.status || "paid"}
                      </span>
                    </div>
                    <p className="text-[11px] text-slate-500 dark:text-slate-400 truncate mt-0.5">
                      {format(new Date(e.expense_date), "MMM dd, yyyy")}
                      {e.description ? ` · ${e.description}` : ""}
                    </p>
                  </div>
                  <span className="text-xs sm:text-sm font-extrabold tabular-nums text-rose-600 dark:text-rose-400 shrink-0">
                    −{currencySymbol}{(Number(e.amount) || 0).toLocaleString("en-IN")}
                  </span>
                </div>
              ))}
            </div>
          )}
        </div>

        <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-emerald-600 rounded-2xl p-4 shadow-sm">
          <div className="flex items-center justify-between mb-3">
            <span className="text-sm font-bold text-slate-900 dark:text-white">Smart Alerts</span>
            {onOpenLedger && (
              <button
                type="button"
                onClick={onOpenLedger}
                className="text-xs font-bold text-[#1e3a8a] dark:text-blue-400 hover:underline whitespace-nowrap"
              >
                Open Ledger
              </button>
            )}
          </div>
          <div className="space-y-2.5">
            {alerts.map((alert, idx) => (
              <div key={idx} className="flex items-start gap-2.5">
                <div className={`w-8 h-8 rounded-lg shrink-0 flex items-center justify-center ${alert.cls}`}>
                  {alert.icon}
                </div>
                <div className="min-w-0">
                  <p className="text-xs text-slate-700 dark:text-slate-200 leading-relaxed">{alert.text}</p>
                  <p className="text-[10px] text-slate-400 mt-0.5">{alert.time}</p>
                </div>
              </div>
            ))}
          </div>
        </div>
      </div>
    </div>
  );
};

export default ExpensesOverview;
