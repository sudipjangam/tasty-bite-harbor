import React, { useState } from "react";
import { useAuthState } from "@/hooks/useAuthState";
import AuthLoader from "@/components/Auth/AuthLoader";
import ExpensesList from "@/components/Expenses/ExpensesList";
import ExpensesOverview from "@/components/Expenses/ExpensesOverview";
import ExpenseAnalytics from "@/components/Expenses/ExpenseAnalytics";
import ExpenseHelpDialog from "@/components/Expenses/ExpenseHelpDialog";
import ExpenseWastageTab from "@/components/Expenses/ExpenseWastageTab";
import { Tabs } from "@/components/ui/tabs";
import {
  IndianRupee,
  LayoutDashboard,
  List,
  BarChart3,
  Trash2,
} from "lucide-react";
import { usePlanType } from "@/hooks/usePlanType";
import { FeatureLock } from "@/components/Auth/FeatureLock";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import {
  computeDueRecurringTemplates,
  type RecurringExpenseLike,
} from "@/hooks/useExpenseData";

const Expenses = () => {
  const { restaurantId, restaurantName } = useRestaurantId();
  const { user, loading } = useAuthState();
  const [activeTab, setActiveTab] = useState("overview");
  const { label: planLabel } = usePlanType();

  const { data: dueRecurringCount = 0 } = useQuery({
    queryKey: ["expenses-due-count", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return 0;
      const pageSize = 1000;
      const maxPages = 100;
      const fetchAllPages = async (
        applyFilter: (q: any) => any,
      ) => {
        const all: RecurringExpenseLike[] = [];
        let page = 0;
        while (true) {
          if (page >= maxPages) {
            throw new Error("Too many expense rows to compute recurring reminders");
          }
          const from = page * pageSize;
          const to = from + pageSize - 1;
          const base = supabase
            .from("expenses")
            .select(
              "id, category, vendor_name, expense_date, is_recurring, recurring_frequency",
            )
            .eq("restaurant_id", restaurantId);
          const { data, error } = await applyFilter(base)
            .order("expense_date", { ascending: false })
            .order("id", { ascending: false })
            .range(from, to);
          if (error) throw error;
          const chunk = (data || []) as RecurringExpenseLike[];
          all.push(...chunk);
          if (chunk.length < pageSize) break;
          page++;
        }
        return all;
      };

      const recurringRows = await fetchAllPages((q) =>
        q.eq("is_recurring", true),
      );
      if (recurringRows.length === 0) return 0;

      // Look back 12 months so quarterly/yearly/weekly/monthly non-recurring entries match accurately.
      const now = new Date();
      const lookbackStart = new Date(now.getFullYear(), now.getMonth() - 12, 1);
      const lookbackStr = `${lookbackStart.getFullYear()}-${String(lookbackStart.getMonth() + 1).padStart(2, "0")}-01`;
      const recentRows = await fetchAllPages((q) =>
        q.gte("expense_date", lookbackStr),
      );
      const byId = new Map<string, RecurringExpenseLike>();
      for (const r of recurringRows) byId.set(r.id, r);
      for (const r of recentRows) byId.set(r.id, r);
      return computeDueRecurringTemplates(Array.from(byId.values()), now).length;
    },
    enabled: !!restaurantId,
    staleTime: 60000,
  });

  if (loading || !user) {
    return <AuthLoader />;
  }

  const tabs = [
    { id: "overview", label: "Overview", icon: LayoutDashboard, feature: "expenses.basic" as const },
    { id: "expenses", label: "Expenses", icon: List, feature: "expenses.basic" as const, badge: dueRecurringCount },
    { id: "analytics", label: "Analytics", icon: BarChart3, feature: "expenses.advanced" as const },
    { id: "wastage", label: "Wastage", icon: Trash2, feature: "expenses.advanced" as const },
  ];

  return (
    <div className="min-h-screen bg-slate-50 dark:bg-slate-950 p-2.5 sm:p-4 lg:p-6">
      {/* Swadeshi Top Header */}
      <div className="mb-3 sm:mb-5 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] rounded-2xl p-3.5 sm:p-4 shadow-sm flex items-center justify-between gap-3">
        <div className="flex items-center gap-3 min-w-0">
          <div className="w-10 h-10 rounded-xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] flex items-center justify-center shadow-sm shrink-0">
            <IndianRupee className="h-5 w-5 text-white" />
          </div>
          <div className="min-w-0">
            <div className="flex items-center gap-2 min-w-0">
              <h1 className="text-base sm:text-xl font-extrabold text-[#0f2547] dark:text-white tracking-tight truncate">
                Expenses &amp; Payouts
              </h1>
              {restaurantName && (
                <span className="hidden sm:inline-flex px-2 py-0.5 rounded-md bg-[#1e3a8a] text-white text-[10px] font-bold uppercase tracking-wider truncate max-w-[140px]">
                  {restaurantName}
                </span>
              )}
              <span className="px-1.5 py-0.5 rounded-md bg-emerald-500/15 text-emerald-700 dark:text-emerald-400 text-[10px] font-extrabold whitespace-nowrap shrink-0">
                LIVE
              </span>
            </div>
            <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
              Track &amp; analyse {planLabel.toLowerCase()} expenses, FIFO usage &amp; wastage
            </p>
          </div>
        </div>
        <div className="shrink-0">
          <ExpenseHelpDialog />
        </div>
      </div>

      {/* 4-Tab Swadeshi Bar — fits ALL 4 tabs directly inside 360px phones */}
      <Tabs value={activeTab} onValueChange={setActiveTab} className="w-full">
        <div className="mb-4 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-1.5 shadow-sm">
          <div className="grid grid-cols-4 sm:flex sm:items-center gap-1.5">
            {tabs.map((tab) => {
              const Icon = tab.icon;
              const isActive = activeTab === tab.id;
              return (
                <FeatureLock key={tab.id} feature={tab.feature} interceptClicks={true}>
                  <button
                    type="button"
                    onClick={() => setActiveTab(tab.id)}
                    className={`relative w-full sm:w-auto flex flex-col sm:flex-row items-center justify-center gap-1 sm:gap-2 px-1 sm:px-4 py-2 rounded-xl text-[11px] sm:text-xs font-bold transition-all whitespace-nowrap ${
                      isActive
                        ? "bg-gradient-to-r from-[#1e3a8a] to-[#1d4ed8] text-white shadow-sm"
                        : "text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800"
                    }`}
                  >
                    <Icon className="h-4 w-4 shrink-0" />
                    <span className="truncate max-w-full">{tab.label}</span>
                    {tab.badge ? (
                      <span className="absolute -top-1 -right-0.5 sm:static px-1.5 py-0 rounded-full bg-[#f97316] text-white text-[9px] font-extrabold leading-4">
                        {tab.badge}
                      </span>
                    ) : null}
                  </button>
                </FeatureLock>
              );
            })}
          </div>
        </div>

        {/* Content */}
        <div className="w-full min-w-0">
          {activeTab === "overview" && (
            <div className="animate-in fade-in">
              <ExpensesOverview onOpenLedger={() => setActiveTab("expenses")} />
            </div>
          )}

          {activeTab === "expenses" && (
            <div className="animate-in fade-in">
              <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-3 sm:p-5">
                <ExpensesList />
              </div>
            </div>
          )}

          {activeTab === "analytics" && (
            <div className="animate-in fade-in">
              <ExpenseAnalytics />
            </div>
          )}

          {activeTab === "wastage" && (
            <div className="animate-in fade-in">
              <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-3 sm:p-5">
                <ExpenseWastageTab />
              </div>
            </div>
          )}
        </div>
      </Tabs>
    </div>
  );
};

export default Expenses;
