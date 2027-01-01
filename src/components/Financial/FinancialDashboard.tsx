import React, { useEffect, useMemo, useState } from "react";
import { startOfDay, startOfMonth, endOfMonth, subMonths, format } from "date-fns";
import { ProfitLossStatement } from "./ProfitLossStatement";
import { CashFlowManagement } from "./CashFlowManagement";
import { InvoiceManagement } from "./InvoiceManagement";
import { BudgetManagement } from "./BudgetManagement";
import { TaxReporting } from "./TaxReporting";
import { FinancialReports } from "./FinancialReports";
import HotelRevenueManager from "../Revenue/HotelRevenueManager";
import {
  TrendingUp,
  FileText,
  Wallet,
  Receipt,
  Target,
  Hotel,
  Landmark,
  Lock,
  ChevronLeft,
  ChevronRight,
  IndianRupee,
  LayoutGrid,
} from "lucide-react";
import {
  useFinancialTabAccess,
} from "@/hooks/useFinancialTabAccess";
import { useProfitLoss } from "@/hooks/useProfitLoss";
import { useFinancialData } from "@/hooks/useFinancialData";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { usePlanType } from "@/hooks/usePlanType";
import { getFilingDueDates } from "@/hooks/useGSTData";
import { UpgradeDialog } from "@/components/Shared/UpgradeDialog";
import { Badge } from "@/components/ui/badge";
import { cn } from "@/lib/utils";

type FinancialView =
  | "hub"
  | "overview"
  | "profit-loss"
  | "cash-flow"
  | "invoices"
  | "budgets"
  | "reports"
  | "revenue";

function fmtINR(n: number): string {
  return "₹" + Math.round(n || 0).toLocaleString("en-IN");
}

function fmtShortINR(n: number): string {
  const v = Math.abs(n || 0);
  const sign = n < 0 ? "−" : "";
  if (v >= 100000) return `${sign}₹${(v / 100000).toFixed(2)}L`;
  if (v >= 1000) return `${sign}₹${(v / 1000).toFixed(1)}k`;
  return `${sign}₹${Math.round(v)}`;
}

const TONE_CLASSES: Record<
  string,
  { bar: string; iconBg: string; iconText: string; statText: string; navActive: string }
> = {
  orange: {
    bar: "bg-orange-500",
    iconBg: "bg-orange-50 dark:bg-orange-950/50",
    iconText: "text-orange-600 dark:text-orange-400",
    statText: "text-orange-600 dark:text-orange-400",
    navActive: "bg-orange-50 text-orange-700 dark:bg-orange-950/50 dark:text-orange-300",
  },
  blue: {
    bar: "bg-blue-700",
    iconBg: "bg-blue-50 dark:bg-blue-950/50",
    iconText: "text-blue-700 dark:text-blue-400",
    statText: "text-blue-700 dark:text-blue-400",
    navActive: "bg-blue-50 text-blue-800 dark:bg-blue-950/50 dark:text-blue-300",
  },
  navy: {
    bar: "bg-[#1e3a8a]",
    iconBg: "bg-indigo-50 dark:bg-indigo-950/50",
    iconText: "text-[#1e3a8a] dark:text-indigo-300",
    statText: "text-[#1e3a8a] dark:text-indigo-300",
    navActive: "bg-indigo-50 text-[#1e3a8a] dark:bg-indigo-950/50 dark:text-indigo-300",
  },
  amber: {
    bar: "bg-amber-600",
    iconBg: "bg-amber-50 dark:bg-amber-950/50",
    iconText: "text-amber-600 dark:text-amber-400",
    statText: "text-amber-700 dark:text-amber-400",
    navActive: "bg-amber-50 text-amber-800 dark:bg-amber-950/50 dark:text-amber-300",
  },
  emerald: {
    bar: "bg-emerald-600",
    iconBg: "bg-emerald-50 dark:bg-emerald-950/50",
    iconText: "text-emerald-600 dark:text-emerald-400",
    statText: "text-emerald-700 dark:text-emerald-400",
    navActive: "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300",
  },
  slate: {
    bar: "bg-slate-700",
    iconBg: "bg-slate-100 dark:bg-slate-800",
    iconText: "text-slate-700 dark:text-slate-300",
    statText: "text-slate-700 dark:text-slate-300",
    navActive: "bg-slate-100 text-slate-900 dark:bg-slate-800 dark:text-slate-100",
  },
};

const FinancialDashboard = () => {
  const {
    hasTabAccess,
    getRequiredPlan,
    getTabInfo,
    currentPlanDisplay,
  } = useFinancialTabAccess();
  const { hasHotelFeatures } = usePlanType();
  const { restaurantName } = useRestaurantId();

  const [activeView, setActiveView] = useState<FinancialView>("hub");
  const [upgradeDialogOpen, setUpgradeDialogOpen] = useState(false);
  const [selectedRestrictedTab, setSelectedRestrictedTab] = useState<string | null>(null);
  const [dateKey, setDateKey] = useState(() => format(new Date(), "yyyy-MM-dd"));

  useEffect(() => {
    const syncDate = () => {
      const next = format(new Date(), "yyyy-MM-dd");
      setDateKey((prev) => (prev === next ? prev : next));
    };
    const timer = window.setInterval(syncDate, 60_000);
    window.addEventListener("focus", syncDate);
    return () => {
      window.clearInterval(timer);
      window.removeEventListener("focus", syncDate);
    };
  }, []);

  const monthRange = useMemo(() => {
    const [y, m, d] = dateKey.split("-").map(Number);
    const now = new Date(y, (m || 1) - 1, d || 1);
    return {
      start: startOfMonth(now),
      end: endOfMonth(now),
      prevStart: startOfMonth(subMonths(now, 1)),
      prevEnd: endOfMonth(subMonths(now, 1)),
      label: format(now, "MMMM yyyy"),
    };
  }, [dateKey]);

  const {
    data: plData,
    isLoading: plLoading,
    isError: plError,
    refetch: refetchPl,
  } = useProfitLoss(monthRange.start, monthRange.end);
  const { data: prevPlData } = useProfitLoss(monthRange.prevStart, monthRange.prevEnd);
  const {
    data: financialData,
    isLoading: finLoading,
    isError: finError,
    refetch: refetchFin,
  } = useFinancialData();
  const filingDates = useMemo(() => getFilingDueDates(), [dateKey]);

  const hubLoading = plLoading || finLoading;
  const hubError = plError || finError;

  const stats = useMemo(() => {
    const rev = plData?.revenue.totalRevenue ?? 0;
    const prevRev = prevPlData?.revenue.totalRevenue ?? 0;
    const cogs = plData?.costOfGoodsSold.totalCOGS ?? 0;
    const opex = plData?.operatingExpenses.totalExpenses ?? 0;
    const net = plData?.netProfit ?? 0;
    const margin = plData?.profitMargin ?? 0;
    const momPct = prevRev > 0 ? ((rev - prevRev) / prevRev) * 100 : null;

    const invoices = financialData?.invoices || [];
    const unpaid = invoices.filter((i) => i.status !== "paid" && i.status !== "cancelled");
    const [y, m, d] = dateKey.split("-").map(Number);
    const today = startOfDay(new Date(y, (m || 1) - 1, d || 1));
    const overdue = unpaid.filter((i) => {
      if (!i.due_date) return false;
      const raw = String(i.due_date);
      const due = startOfDay(new Date(raw.length === 10 ? `${raw}T00:00:00` : raw));
      return due < today;
    });
    const pendingAmt = unpaid.reduce(
      (s, i) => s + Math.max(0, (i.total_amount || 0) - (i.paid_amount || 0)),
      0,
    );
    const overdueAmt = overdue.reduce(
      (s, i) => s + Math.max(0, (i.total_amount || 0) - (i.paid_amount || 0)),
      0,
    );

    const budgets = financialData?.budgets || [];
    const totalBudget = budgets.reduce(
      (s, b) =>
        s +
        (b.budget_line_items || []).reduce(
          (ls: number, li: any) => ls + (Number(li.budgeted_amount) || 0),
          0,
        ),
      0,
    );
    const totalSpent = budgets.reduce(
      (s, b) =>
        s +
        (b.budget_line_items || []).reduce(
          (ls: number, li: any) => ls + (Number(li.actual_amount) || 0),
          0,
        ),
      0,
    );
    const budgetPct = totalBudget > 0 ? Math.round((totalSpent / totalBudget) * 100) : null;

    return {
      rev,
      prevRev,
      cogs,
      opex,
      net,
      margin,
      momPct,
      unpaidCount: unpaid.length,
      overdueCount: overdue.length,
      pendingAmt,
      overdueAmt,
      totalInvoices: invoices.length,
      budgetPct,
      budgetCount: budgets.length,
    };
  }, [plData, prevPlData, financialData, dateKey]);

  const tools = useMemo(
    () => [
      {
        id: "profit-loss" as FinancialView,
        title: "Profit & Loss",
        desc: "Sales, costs & net margin",
        icon: TrendingUp,
        tone: "orange",
        stat: !hasTabAccess("profit-loss")
          ? `Requires ${getRequiredPlan("profit-loss")}`
          : plLoading
            ? "Loading…"
            : plError
              ? "Unavailable"
              : stats.rev > 0
                ? `${fmtShortINR(stats.net)} net · ${stats.margin.toFixed(1)}%`
                : "View statement",
      },
      {
        id: "cash-flow" as FinancialView,
        title: "Cash Flow",
        desc: "Pending & received cash",
        icon: Wallet,
        tone: "blue",
        stat: !hasTabAccess("cash-flow")
          ? `Requires ${getRequiredPlan("cash-flow")}`
          : finLoading
            ? "Loading…"
            : finError
              ? "Unavailable"
              : stats.pendingAmt > 0
                ? `${fmtShortINR(stats.pendingAmt)} to collect`
                : "₹0 pending",
      },
      {
        id: "invoices" as FinancialView,
        title: "Invoices",
        desc: "Create & track customer bills",
        icon: Receipt,
        tone: "navy",
        stat: !hasTabAccess("invoices")
          ? `Requires ${getRequiredPlan("invoices")}`
          : finLoading
            ? "Loading…"
            : finError
              ? "Unavailable"
              : stats.overdueCount > 0
                ? `${stats.overdueCount} overdue · ${stats.unpaidCount} open`
                : stats.totalInvoices > 0
                  ? `${stats.totalInvoices} bills`
                  : "Create first bill",
        statAlert: hasTabAccess("invoices") && !finError && !finLoading && stats.overdueCount > 0,
      },
      {
        id: "budgets" as FinancialView,
        title: "Budgets",
        desc: "Monthly spending limits",
        icon: Target,
        tone: "amber",
        stat: !hasTabAccess("budgets")
          ? `Requires ${getRequiredPlan("budgets")}`
          : finLoading
            ? "Loading…"
            : finError
              ? "Unavailable"
              : stats.budgetPct !== null
                ? `${stats.budgetPct}% used`
                : "Set targets",
      },
      {
        id: "reports" as FinancialView,
        title: "GST & Tax",
        desc: "GSTR-1, GSTR-3B, ITC & HSN",
        icon: Landmark,
        tone: "emerald",
        stat: !hasTabAccess("reports")
          ? `Requires ${getRequiredPlan("reports")}`
          : filingDates.gstr1.isOverdue
            ? "GSTR-1 overdue"
            : `GSTR-1 due ${format(filingDates.gstr1.date, "dd MMM")}`,
        statAlert: hasTabAccess("reports") && filingDates.gstr1.isOverdue,
      },
      {
        id: "overview" as FinancialView,
        title: "Summary & Reports",
        desc: "KPIs, breakdowns & exports",
        icon: FileText,
        tone: "slate",
        stat: !hasTabAccess("overview")
          ? `Requires ${getRequiredPlan("overview")}`
          : plLoading
            ? "Loading…"
            : plError
              ? "Unavailable"
              : stats.rev > 0
                ? `${fmtShortINR(stats.rev)} sales`
                : "Open overview",
      },
    ],
    [stats, filingDates, hasTabAccess, getRequiredPlan, plLoading, plError, finLoading, finError],
  );

  const handleOpenView = (viewId: FinancialView) => {
    if (viewId === "hub") {
      setActiveView("hub");
      return;
    }
    if (viewId === "revenue") return; // Disabled "Coming soon" hotel revenue slot
    if (!hasTabAccess(viewId)) {
      setSelectedRestrictedTab(viewId);
      setUpgradeDialogOpen(true);
      return;
    }
    setActiveView(viewId);
  };

  const currentTitle =
    activeView === "hub"
      ? "Financials"
      : tools.find((t) => t.id === activeView)?.title || "Financials";

  const renderHub = () => (
    <div className="space-y-5">
      {hubError && (
        <div className="rounded-xl border border-rose-200 dark:border-rose-800 bg-rose-50 dark:bg-rose-950/40 px-4 py-3 flex items-center justify-between gap-3">
          <p className="text-xs font-medium text-rose-700 dark:text-rose-300">
            Could not load some financial metrics. Showing available data only.
          </p>
          <button
            type="button"
            onClick={() => {
              if (plError) void refetchPl();
              if (finError) void refetchFin();
            }}
            className="shrink-0 text-xs font-semibold px-2.5 py-1 rounded-lg bg-rose-600 text-white hover:bg-rose-700"
          >
            Retry
          </button>
        </div>
      )}

      {/* Swadeshi Brand Hero Net Profit Card */}
      <div className="rounded-2xl overflow-hidden text-white shadow-lg bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8]">
        <div className="h-1 w-full bg-gradient-to-r from-[#f97316] to-[#ea580c]" />
        <div className="p-4 sm:p-5 space-y-4">
          <div className="flex items-start justify-between gap-3">
            <div className="min-w-0">
              <p className="text-xs font-medium text-white/75">
                Net Profit · {monthRange.label}
              </p>
              <p className="text-2xl sm:text-3xl font-bold tracking-tight tabular-nums mt-0.5">
                {plLoading || plError ? "—" : fmtINR(stats.net)}
              </p>
            </div>
            {!plLoading && !plError && stats.momPct !== null ? (
              <span className="text-xs font-semibold px-2.5 py-1 rounded-full tabular-nums shrink-0 bg-orange-500/25 text-orange-200 border border-orange-400/40">
                {stats.momPct >= 0 ? "+" : ""}
                {stats.momPct.toFixed(1)}% MoM
              </span>
            ) : (
              <span className="text-xs font-medium px-2.5 py-1 rounded-full shrink-0 bg-white/15 text-white/90">
                {hubLoading ? "Loading" : monthRange.label.split(" ")[0]}
              </span>
            )}
          </div>

          <div className="grid grid-cols-3 gap-3 pt-3 border-t border-white/15">
            <div>
              <p className="text-xs text-white/70">Revenue</p>
              <p className="text-sm sm:text-base font-semibold tabular-nums mt-0.5 text-white">
                {plLoading || plError ? "—" : fmtShortINR(stats.rev)}
              </p>
            </div>
            <div>
              <p className="text-xs text-white/70">Expenses</p>
              <p className="text-sm sm:text-base font-semibold tabular-nums mt-0.5 text-orange-300">
                {plLoading || plError ? "—" : fmtShortINR(stats.cogs + stats.opex)}
              </p>
            </div>
            <div>
              <p className="text-xs text-white/70">Margin</p>
              <p className="text-sm sm:text-base font-semibold tabular-nums mt-0.5 text-emerald-300">
                {plLoading || plError ? "—" : `${stats.margin.toFixed(1)}%`}
              </p>
            </div>
          </div>
        </div>
      </div>

      {/* Zero-scroll All Financial Tools Grid */}
      <div className="space-y-2.5">
        <div className="flex items-center justify-between">
          <h2 className="text-xs font-semibold uppercase tracking-wider text-slate-500 dark:text-slate-400">
            All Financial Tools
          </h2>
          <span className="text-xs text-slate-500 dark:text-slate-400">
            Tap any section
          </span>
        </div>

        <div className="grid grid-cols-2 lg:grid-cols-3 gap-3">
          {tools.map((tool) => {
            const tone = TONE_CLASSES[tool.tone];
            const Icon = tool.icon;
            const locked = !hasTabAccess(tool.id);
            return (
              <button
                key={tool.id}
                type="button"
                onClick={() => handleOpenView(tool.id)}
                className="group text-left bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 hover:border-slate-300 dark:hover:border-slate-700 rounded-xl overflow-hidden shadow-sm transition-all active:scale-[0.99] flex flex-col justify-between min-w-0"
              >
                <div className={cn("h-1 w-full", tone.bar)} />
                <div className="p-3.5 flex flex-col justify-between gap-2.5 flex-1 w-full">
                  <div className="flex items-center justify-between w-full">
                    <div className={cn("w-9 h-9 rounded-lg flex items-center justify-center", tone.iconBg, tone.iconText)}>
                      <Icon className="h-[18px] w-[18px]" />
                    </div>
                    {locked ? (
                      <Badge variant="secondary" className="text-[10px] px-1.5 py-0.5 gap-1">
                        <Lock className="h-2.5 w-2.5" />
                        {getRequiredPlan(tool.id)}
                      </Badge>
                    ) : (
                      <ChevronRight className="h-4 w-4 text-slate-400 group-hover:translate-x-0.5 transition-transform" />
                    )}
                  </div>
                  <div className="min-w-0">
                    <div className="text-sm font-semibold text-slate-900 dark:text-white leading-tight truncate">
                      {tool.title}
                    </div>
                    <div className="text-xs text-slate-500 dark:text-slate-400 mt-0.5 leading-snug">
                      {tool.desc}
                    </div>
                  </div>
                  <div
                    className={cn(
                      "text-xs font-semibold tabular-nums pt-2 border-t border-slate-100 dark:border-slate-800 w-full truncate",
                      tool.statAlert ? "text-rose-600 dark:text-rose-400" : tone.statText,
                    )}
                  >
                    {tool.stat}
                  </div>
                </div>
              </button>
            );
          })}
        </div>
      </div>

      {/* Needs Attention quick strip */}
      <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl overflow-hidden shadow-sm">
        <div className="px-4 py-2.5 border-b border-slate-100 dark:border-slate-800 text-xs font-semibold uppercase tracking-wider text-slate-500 dark:text-slate-400">
          Needs Attention
        </div>
        <div className="divide-y divide-slate-100 dark:divide-slate-800">
          {hasTabAccess("invoices") && !finLoading && !finError && stats.overdueCount > 0 && (
            <button
              type="button"
              onClick={() => handleOpenView("invoices")}
              className="w-full px-4 py-3 flex items-center gap-3 text-left hover:bg-slate-50 dark:hover:bg-slate-800/50 transition-colors"
            >
              <span className="w-2 h-2 rounded-full bg-rose-600 shrink-0" />
              <div className="min-w-0 flex-1">
                <p className="text-xs font-semibold text-slate-900 dark:text-white truncate">
                  {stats.overdueCount} overdue invoice{stats.overdueCount === 1 ? "" : "s"} ({fmtINR(stats.overdueAmt)})
                </p>
                <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                  Follow up to collect pending balance
                </p>
              </div>
              <ChevronRight className="h-4 w-4 text-rose-500 shrink-0" />
            </button>
          )}
          <button
            type="button"
            onClick={() => handleOpenView("reports")}
            className="w-full px-4 py-3 flex items-center gap-3 text-left hover:bg-slate-50 dark:hover:bg-slate-800/50 transition-colors"
          >
            <span className={cn("w-2 h-2 rounded-full shrink-0", filingDates.gstr1.isOverdue ? "bg-rose-600" : "bg-emerald-600")} />
            <div className="min-w-0 flex-1">
              <p className="text-xs font-semibold text-slate-900 dark:text-white truncate">
                GSTR-1 {filingDates.gstr1.isOverdue ? "overdue" : `due ${format(filingDates.gstr1.date, "dd MMM yyyy")}`}
              </p>
              <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                {filingDates.gstr1.isOverdue
                  ? "File return immediately in GST & Tax"
                  : `${filingDates.gstr1.daysRemaining} days left · Period ${filingDates.gstr1.period}`}
              </p>
            </div>
            <ChevronRight className="h-4 w-4 text-emerald-600 shrink-0" />
          </button>
          {!plLoading && !plError && stats.rev === 0 && (
            <button
              type="button"
              onClick={() => handleOpenView("profit-loss")}
              className="w-full px-4 py-3 flex items-center gap-3 text-left hover:bg-slate-50 dark:hover:bg-slate-800/50 transition-colors"
            >
              <span className="w-2 h-2 rounded-full bg-orange-500 shrink-0" />
              <div className="min-w-0 flex-1">
                <p className="text-xs font-semibold text-slate-900 dark:text-white truncate">
                  No sales recorded this month yet
                </p>
                <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                  Completed POS bills &amp; logged expenses populate P&amp;L and GST automatically
                </p>
              </div>
              <ChevronRight className="h-4 w-4 text-orange-500 shrink-0" />
            </button>
          )}
        </div>
      </div>
    </div>
  );

  const renderDetail = () => {
    switch (activeView) {
      case "overview":
        return <FinancialReports />;
      case "profit-loss":
        return <ProfitLossStatement />;
      case "cash-flow":
        return <CashFlowManagement />;
      case "invoices":
        return <InvoiceManagement />;
      case "budgets":
        return <BudgetManagement />;
      case "reports":
        return <TaxReporting />;
      case "revenue":
        return <HotelRevenueManager />;
      default:
        return renderHub();
    }
  };

  return (
    <div className="p-3 sm:p-5 max-w-7xl mx-auto pb-24 md:pb-8">
      <div className="flex flex-col md:flex-row gap-4 md:gap-6 items-start">
        {/* Desktop Persistent Sidebar — zero horizontal scroll */}
        <aside className="hidden md:flex md:w-60 shrink-0 flex-col bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-3 shadow-sm sticky top-4">
          <div className="flex items-center gap-2.5 px-2.5 py-2.5 mb-2 border-b border-slate-100 dark:border-slate-800">
            <div className="w-9 h-9 rounded-xl bg-gradient-to-br from-[#f97316] to-[#ea580c] flex items-center justify-center text-white shrink-0 shadow-sm">
              <IndianRupee className="h-[18px] w-[18px]" />
            </div>
            <div className="min-w-0">
              <p className="text-sm font-bold text-slate-900 dark:text-white truncate">Financials</p>
              <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                {restaurantName || "Restaurant"}
              </p>
            </div>
          </div>

          <button
            type="button"
            onClick={() => handleOpenView("hub")}
            className={cn(
              "w-full flex items-center gap-2.5 px-3 py-2 rounded-lg text-xs font-semibold text-left transition-colors mb-1",
              activeView === "hub"
                ? "bg-orange-50 text-orange-700 dark:bg-orange-950/50 dark:text-orange-300"
                : "text-slate-600 dark:text-slate-300 hover:bg-slate-50 dark:hover:bg-slate-800",
            )}
          >
            <LayoutGrid className="h-4 w-4 shrink-0" />
            <span className="truncate">Home Hub</span>
          </button>

          {tools.map((tool) => {
            const Icon = tool.icon;
            const tone = TONE_CLASSES[tool.tone];
            const active = activeView === tool.id;
            const locked = !hasTabAccess(tool.id);
            return (
              <button
                key={tool.id}
                type="button"
                onClick={() => handleOpenView(tool.id)}
                className={cn(
                  "w-full flex items-center gap-2.5 px-3 py-2 rounded-lg text-xs font-semibold text-left transition-colors mb-0.5",
                  active
                    ? tone.navActive
                    : "text-slate-600 dark:text-slate-300 hover:bg-slate-50 dark:hover:bg-slate-800",
                )}
              >
                <Icon className="h-4 w-4 shrink-0" />
                <span className="truncate flex-1">{tool.title}</span>
                {locked && <Lock className="h-3 w-3 text-slate-400 shrink-0" />}
              </button>
            );
          })}

          {hasHotelFeatures && (
            <button
              type="button"
              disabled
              className="w-full flex items-center gap-2.5 px-3 py-2 rounded-lg text-xs font-medium text-left text-slate-400 cursor-not-allowed mt-1"
              title="Hotel Revenue Management - Coming Soon"
            >
              <Hotel className="h-4 w-4 shrink-0" />
              <span className="truncate">Hotel Revenue (Soon)</span>
            </button>
          )}
        </aside>

        {/* Main Workspace */}
        <div className="flex-1 min-w-0 w-full space-y-4">
          {/* Compact Mobile Header */}
          <div className="flex md:hidden items-center justify-between gap-2 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl px-3.5 py-3 shadow-sm">
            <div className="flex items-center gap-2.5 min-w-0">
              {activeView !== "hub" ? (
                <button
                  type="button"
                  onClick={() => setActiveView("hub")}
                  className="w-8 h-8 rounded-lg bg-slate-100 dark:bg-slate-800 flex items-center justify-center text-slate-700 dark:text-slate-200 shrink-0"
                  aria-label="Back to Financials"
                >
                  <ChevronLeft className="h-[18px] w-[18px]" />
                </button>
              ) : (
                <div className="w-8 h-8 rounded-lg bg-gradient-to-br from-[#f97316] to-[#ea580c] flex items-center justify-center text-white shrink-0 shadow-sm">
                  <IndianRupee className="h-4 w-4" />
                </div>
              )}
              <div className="min-w-0">
                <h1 className="text-base font-bold text-slate-900 dark:text-white leading-tight truncate">
                  {currentTitle}
                </h1>
                <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                  {restaurantName || monthRange.label}
                </p>
              </div>
            </div>
            {activeView === "hub" && (
              <span className="shrink-0 text-xs font-semibold px-2.5 py-1 rounded-lg bg-orange-50 dark:bg-orange-950/50 text-orange-700 dark:text-orange-300 border border-orange-200/70 dark:border-orange-800/50 whitespace-nowrap">
                {format(monthRange.start, "MMM yyyy")}
              </span>
            )}
          </div>

          {/* Active View */}
          {activeView === "hub" ? (
            renderHub()
          ) : (
            <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-3.5 sm:p-5 shadow-sm">
              {renderDetail()}
            </div>
          )}
        </div>
      </div>

      {/* Upgrade Dialog */}
      {selectedRestrictedTab && (
        <UpgradeDialog
          isOpen={upgradeDialogOpen}
          onClose={() => {
            setUpgradeDialogOpen(false);
            setSelectedRestrictedTab(null);
          }}
          featureName={getTabInfo(selectedRestrictedTab).name}
          featureDescription={getTabInfo(selectedRestrictedTab).description}
          requiredPlan={getRequiredPlan(selectedRestrictedTab)}
          currentPlan={currentPlanDisplay}
        />
      )}
    </div>
  );
};

export default FinancialDashboard;
