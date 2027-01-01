import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { format, subDays, startOfMonth, endOfMonth } from "date-fns";
import { useRestaurantId } from "./useRestaurantId";

const CATEGORY_LABELS: Record<string, string> = {
  groceries: "Groceries & Ingredients",
  ingredients: "Raw Ingredients",
  staff_salary: "Staff Salaries",
  utilities: "Utilities",
  rent: "Rent & Property",
  equipment: "Equipment & Supplies",
  marketing: "Marketing & Advertising",
  maintenance: "Maintenance & Repairs",
  transport: "Transport & Fuel",
  packaging: "Packaging",
  insurance: "Insurance",
  license: "Licenses & Permits",
  other: "Other Expenses",
};

export function normalizeExpenseCategory(raw: string | null | undefined): string {
  const s = String(raw || "").trim().toLowerCase().replace(/\s+/g, "_");
  switch (s) {
    case "":
      return "other";
    case "salaries":
    case "salary":
    case "staff_salaries":
    case "staff_salary":
      return "staff_salary";
    case "raw_ingredients":
    case "ingredients":
      return "ingredients";
    case "groceries":
    case "groceries_&_ingredients":
      return "groceries";
    case "utility":
    case "utilities":
      return "utilities";
    case "rent":
    case "rent_&_property":
      return "rent";
    case "maintenance":
    case "maintenance_&_repairs":
      return "maintenance";
    case "equipment":
    case "equipment_&_supplies":
      return "equipment";
    case "marketing":
    case "marketing_&_advertising":
      return "marketing";
    case "transport":
    case "transport_&_fuel":
    case "fuel":
      return "transport";
    case "license":
    case "licenses":
    case "licenses_&_permits":
      return "license";
    default:
      return s;
  }
}

export function normalizePaymentMethod(raw: string | null | undefined): string {
  const s = String(raw || "").trim().toLowerCase().replace(/\s+/g, "_");
  switch (s) {
    case "bank":
    case "bank_transfer":
    case "neft":
    case "rtgs":
    case "imps":
      return "bank_transfer";
    case "upi":
    case "gpay":
    case "phonepe":
    case "paytm":
      return "upi";
    case "card":
    case "debit":
    case "credit":
      return "card";
    case "cheque":
    case "check":
      return "cheque";
    default:
      return "cash";
  }
}

export const PAYMENT_METHOD_LABELS: Record<string, string> = {
  cash: "Cash",
  upi: "UPI",
  bank_transfer: "Bank Transfer",
  card: "Card",
  cheque: "Cheque",
};

export interface RecurringExpenseLike {
  id: string;
  category: string;
  vendor_name: string | null;
  expense_date: string;
  is_recurring: boolean | null;
  recurring_frequency?: string | null;
}

const parseLocalDate = (raw: string | null | undefined): Date | null => {
  if (!raw) return null;
  const part = String(raw).slice(0, 10);
  const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(part);
  if (!m) {
    const d = new Date(raw);
    return Number.isNaN(d.getTime())
      ? null
      : new Date(d.getFullYear(), d.getMonth(), d.getDate());
  }
  return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
};

const addMonthsClamped = (d: Date, months: number): Date => {
  const total = d.getFullYear() * 12 + d.getMonth() + months;
  const y = Math.floor(total / 12);
  const m = total % 12;
  const lastDay = new Date(y, m + 1, 0).getDate();
  return new Date(y, m, Math.min(d.getDate(), lastDay));
};

export function isRecurringExpenseDue(
  lastLoggedDate: Date,
  frequency: string | null | undefined,
  now: Date = new Date(),
): boolean {
  const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  const freq = String(frequency || "monthly").trim().toLowerCase();
  let nextDue: Date;
  switch (freq) {
    case "daily":
      nextDue = new Date(
        lastLoggedDate.getFullYear(),
        lastLoggedDate.getMonth(),
        lastLoggedDate.getDate() + 1,
      );
      return today >= nextDue;
    case "weekly":
      nextDue = new Date(
        lastLoggedDate.getFullYear(),
        lastLoggedDate.getMonth(),
        lastLoggedDate.getDate() + 7,
      );
      return today >= nextDue;
    case "quarterly":
      return (
        today.getFullYear() * 12 + today.getMonth() >=
        addMonthsClamped(lastLoggedDate, 3).getFullYear() * 12 +
          addMonthsClamped(lastLoggedDate, 3).getMonth()
      );
    case "yearly":
    case "annual":
      return (
        today.getFullYear() * 12 + today.getMonth() >=
        addMonthsClamped(lastLoggedDate, 12).getFullYear() * 12 +
          addMonthsClamped(lastLoggedDate, 12).getMonth()
      );
    case "monthly":
    default:
      return (
        today.getFullYear() * 12 + today.getMonth() >
        lastLoggedDate.getFullYear() * 12 + lastLoggedDate.getMonth()
      );
  }
}

export function computeDueRecurringTemplates<T extends RecurringExpenseLike>(
  rows: T[],
  now: Date = new Date(),
): T[] {
  const templates = new Map<string, { row: T; date: Date }>();
  const latestByKey = new Map<string, Date>();

  for (const e of rows) {
    const dt = parseLocalDate(e.expense_date);
    if (!dt) continue;
    const key = `${normalizeExpenseCategory(e.category)}|${String(e.vendor_name || "").trim().toLowerCase()}`;
    const prevLatest = latestByKey.get(key);
    if (!prevLatest || dt > prevLatest) {
      latestByKey.set(key, dt);
    }
    if (e.is_recurring) {
      const prevTpl = templates.get(key);
      if (!prevTpl || dt > prevTpl.date) {
        templates.set(key, { row: e, date: dt });
      }
    }
  }

  const due: T[] = [];
  templates.forEach(({ row, date }, key) => {
    const lastLogged = latestByKey.get(key) || date;
    if (isRecurringExpenseDue(lastLogged, row.recurring_frequency, now)) {
      due.push(row);
    }
  });
  return due;
}

export const useExpenseData = () => {
  const { restaurantId, isLoading: isRestaurantLoading } = useRestaurantId();

  return useQuery({
    queryKey: ["expense-data", restaurantId],
    queryFn: async () => {
      if (!restaurantId) throw new Error("No restaurant found");

      const now = new Date();
      const thirtyDaysAgo = subDays(now, 30);
      const startMonth = startOfMonth(now);
      const endMonth = endOfMonth(now);
      const monthStartStr = format(startMonth, "yyyy-MM-dd");
      const monthEndStr = format(endMonth, "yyyy-MM-dd");

      const [
        expensesRes,
        monthlyRes,
        usageRes,
        wasteRes,
        budgetsRes,
      ] = await Promise.all([
        supabase
          .from("expenses")
          .select("*")
          .eq("restaurant_id", restaurantId)
          .gte("expense_date", format(thirtyDaysAgo, "yyyy-MM-dd"))
          .order("expense_date", { ascending: true }),
        supabase
          .from("expenses")
          .select("category, amount, payment_method")
          .eq("restaurant_id", restaurantId)
          .gte("expense_date", monthStartStr)
          .lte("expense_date", monthEndStr),
        supabase
          .from("inventory_transactions")
          .select("total_cost")
          .eq("restaurant_id", restaurantId)
          .eq("transaction_type", "usage")
          .gte("created_at", monthStartStr)
          .lte("created_at", `${monthEndStr}T23:59:59`),
        supabase
          .from("inventory_transactions")
          .select("total_cost")
          .eq("restaurant_id", restaurantId)
          .eq("transaction_type", "waste")
          .gte("created_at", monthStartStr)
          .lte("created_at", `${monthEndStr}T23:59:59`),
        supabase
          .from("budgets")
          .select("id, budget_type, status")
          .eq("restaurant_id", restaurantId)
          .eq("budget_year", now.getFullYear())
          .eq("status", "active")
          .limit(5),
      ]);

      const expenses = expensesRes.data || [];
      const monthlyExpenses = monthlyRes.data || [];
      const inventoryUsage = usageRes.data || [];
      const wastageTransactions = wasteRes.data || [];

      let configuredMonthlyBudget: number | null = null;
      const activeBudgets = budgetsRes.data || [];
      if (activeBudgets.length > 0) {
        const ids = activeBudgets.map((b) => b.id).filter(Boolean);
        const { data: lines } = await supabase
          .from("budget_line_items")
          .select("budget_id, budgeted_amount")
          .in("budget_id", ids);
        if (lines && lines.length > 0) {
          const typeById = new Map<string, string>();
          activeBudgets.forEach((b) =>
            typeById.set(b.id, String(b.budget_type || "monthly").toLowerCase()),
          );
          let sum = 0;
          for (const line of lines) {
            const amt = Number(line.budgeted_amount) || 0;
            const bType = typeById.get(line.budget_id) || "monthly";
            if (bType === "annual" || bType === "yearly") sum += amt / 12;
            else if (bType === "quarterly") sum += amt / 3;
            else sum += amt;
          }
          if (sum > 0) configuredMonthlyBudget = Math.round(sum);
        }
      }

      const inventoryConsumptionCost = inventoryUsage.reduce(
        (sum, t) => sum + Math.abs(t.total_cost || 0),
        0,
      );
      const inventoryWastageCost = wastageTransactions.reduce(
        (sum, t) => sum + Math.abs(t.total_cost || 0),
        0,
      );
      const wastageCount = wastageTransactions.length;

      const categoryTotals: Record<string, number> = {};
      const methodTotals: Record<string, number> = {};
      for (const expense of monthlyExpenses) {
        const amt = Number(expense.amount) || 0;
        if (amt <= 0) continue;
        const cat = normalizeExpenseCategory(expense.category);
        categoryTotals[cat] = (categoryTotals[cat] || 0) + amt;
        const method = normalizePaymentMethod(expense.payment_method);
        methodTotals[method] = (methodTotals[method] || 0) + amt;
      }

      const expenseBreakdown = Object.entries(categoryTotals)
        .sort((a, b) => b[1] - a[1])
        .map(([category, amount]) => ({
          slug: category,
          name:
            CATEGORY_LABELS[category] ||
            category
              .replace(/_/g, " ")
              .replace(/\b\w/g, (c) => c.toUpperCase()),
          value: Math.round(amount),
          percentage: 0,
        }));

      const totalExpensesMonth = expenseBreakdown.reduce(
        (sum, item) => sum + item.value,
        0,
      );
      if (totalExpensesMonth > 0) {
        expenseBreakdown.forEach((item) => {
          item.percentage = Math.round((item.value / totalExpensesMonth) * 100);
        });
      }

      const totalMethodBase = Object.values(methodTotals).reduce(
        (s, v) => s + v,
        0,
      );
      const paymentMethodSplit = Object.entries(methodTotals)
        .sort((a, b) => b[1] - a[1])
        .map(([method, amount]) => ({
          method,
          label: PAYMENT_METHOD_LABELS[method] || method,
          amount: Math.round(amount),
          percentage:
            totalMethodBase > 0
              ? Math.round((amount / totalMethodBase) * 100)
              : 0,
        }));

      const dailyExpenses: Record<string, number> = {};
      for (const expense of expenses) {
        const date = expense.expense_date;
        dailyExpenses[date] =
          (dailyExpenses[date] || 0) + (Number(expense.amount) || 0);
      }

      const expenseTrendData = Object.entries(dailyExpenses).map(
        ([date, amount]) => ({
          date,
          amount: Math.round(amount),
        }),
      );

      const staffExpenses = expenses
        .filter((e) => normalizeExpenseCategory(e.category) === "staff_salary")
        .reduce((sum, e) => sum + (Number(e.amount) || 0), 0);

      const elapsedDays = Math.max(1, now.getDate());

      return {
        expenseBreakdown,
        paymentMethodSplit,
        expenseTrendData,
        totalMonthlyExpenses: totalExpensesMonth,
        activeCategoriesCount: expenseBreakdown.length,
        elapsedDays,
        isNewMonthZero: now.getDate() <= 3 && totalExpensesMonth === 0,
        configuredMonthlyBudget,
        staffExpenses: Math.round(staffExpenses),
        inventoryConsumption: Math.round(inventoryConsumptionCost * 100) / 100,
        inventoryWastage: Math.round(inventoryWastageCost * 100) / 100,
        wastageCount,
        totalExpenses: expenses.reduce(
          (sum, e) => sum + (Number(e.amount) || 0),
          0,
        ),
      };
    },
    enabled: !!restaurantId && !isRestaurantLoading,
    staleTime: 120000,
    refetchInterval: 300000,
  });
};
