import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { subDays, format, startOfMonth, endOfMonth } from "date-fns";
import { useRestaurantId } from "./useRestaurantId";
import {
  getNCOrderActualValue,
  isNonChargeableOrder,
  OrderNCLike,
} from "./useProfitLoss";

export interface FinancialTrends {
  revenueGrowth: number;
  profitGrowth: number;
  expenseGrowth: number;
  marginGrowth: number;
  outstandingInvoicesTotal: number;
  outstandingInvoicesCount: number;
  averageOrderValue: number;
  averageOrderGrowth: number;
}

interface ExpenseLike {
  amount?: number | string | null;
  category?: string | null;
  expense_date?: string | null;
}

interface InvoiceLike {
  total_amount?: number | string | null;
  paid_amount?: number | string | null;
  status?: string | null;
}

const summarizePeriodFinancials = (
  orders: OrderNCLike[] | null | undefined,
  expenses: ExpenseLike[] | null | undefined,
) => {
  const safeOrders = orders || [];
  const chargeableCompletedOrders = safeOrders.filter(
    (order) => !isNonChargeableOrder(order) && order.status === "completed",
  );
  const ncOrders = safeOrders.filter(isNonChargeableOrder);

  const revenue = chargeableCompletedOrders.reduce(
    (sum, order) => sum + (Number(order.total) || 0),
    0,
  );
  const ncExpenseTotal = ncOrders.reduce(
    (sum, order) => sum + getNCOrderActualValue(order),
    0,
  );
  const recordedExpenseTotal = (expenses || []).reduce(
    (sum, expense) => sum + (Number(expense.amount) || 0),
    0,
  );
  const expenseTotal = recordedExpenseTotal + ncExpenseTotal;
  const profit = revenue - expenseTotal;
  const margin = revenue > 0 ? (profit / revenue) * 100 : 0;
  const aov =
    chargeableCompletedOrders.length > 0
      ? revenue / chargeableCompletedOrders.length
      : 0;

  return { revenue, expenseTotal, profit, margin, aov };
};

export const calculateFinancialTrends = (
  currentOrders: OrderNCLike[] = [],
  previousOrders: OrderNCLike[] = [],
  currentExpenses: ExpenseLike[] = [],
  previousExpenses: ExpenseLike[] = [],
  invoices: InvoiceLike[] = [],
): FinancialTrends => {
  const current = summarizePeriodFinancials(currentOrders, currentExpenses);
  const previous = summarizePeriodFinancials(previousOrders, previousExpenses);

  const revenueGrowth =
    previous.revenue > 0
      ? ((current.revenue - previous.revenue) / previous.revenue) * 100
      : 0;

  const expenseGrowth =
    previous.expenseTotal > 0
      ? ((current.expenseTotal - previous.expenseTotal) /
          previous.expenseTotal) *
        100
      : 0;

  const profitGrowth =
    previous.profit !== 0
      ? ((current.profit - previous.profit) / Math.abs(previous.profit)) * 100
      : current.profit > 0
      ? 100
      : current.profit < 0
      ? -100
      : 0;

  const marginGrowth =
    previous.margin !== 0 ? current.margin - previous.margin : 0;

  const outstandingInvoicesTotal = invoices.reduce(
    (sum, invoice) =>
      sum +
      ((Number(invoice.total_amount) || 0) -
        (Number(invoice.paid_amount) || 0)),
    0,
  );
  const outstandingInvoicesCount = invoices.length;

  const averageOrderGrowth =
    previous.aov > 0 ? ((current.aov - previous.aov) / previous.aov) * 100 : 0;

  return {
    revenueGrowth: Math.round(revenueGrowth * 10) / 10,
    profitGrowth: Math.round(profitGrowth * 10) / 10,
    expenseGrowth: Math.round(expenseGrowth * 10) / 10,
    marginGrowth: Math.round(marginGrowth * 10) / 10,
    outstandingInvoicesTotal: Math.round(outstandingInvoicesTotal),
    outstandingInvoicesCount,
    averageOrderValue: Math.round(current.aov),
    averageOrderGrowth: Math.round(averageOrderGrowth * 10) / 10,
  };
};

export const useFinancialTrends = () => {
  const { restaurantId, isLoading: isRestaurantLoading } = useRestaurantId();

  return useQuery({
    queryKey: ["financial-trends", restaurantId],
    queryFn: async () => {
      if (!restaurantId) throw new Error("No restaurant found");

      // Get current and previous month date ranges
      const currentMonthStart = startOfMonth(new Date());
      const currentMonthEnd = endOfMonth(new Date());
      const previousMonthStart = startOfMonth(subDays(currentMonthStart, 1));
      const previousMonthEnd = endOfMonth(subDays(currentMonthStart, 1));

      const orderSelectCols =
        "total, status, order_type, payment_status, discount_amount, original_subtotal, items, created_at";
      const expenseSelectCols = "amount, category, expense_date";

      // Fetch current month orders
      const { data: currentOrders } = await supabase
        .from("orders")
        .select(orderSelectCols)
        .eq("restaurant_id", restaurantId)
        .gte("created_at", currentMonthStart.toISOString())
        .lte("created_at", currentMonthEnd.toISOString());

      // Fetch previous month orders
      const { data: previousOrders } = await supabase
        .from("orders")
        .select(orderSelectCols)
        .eq("restaurant_id", restaurantId)
        .gte("created_at", previousMonthStart.toISOString())
        .lte("created_at", previousMonthEnd.toISOString());

      // Fetch current month expenses
      const { data: currentExpenses } = await supabase
        .from("expenses")
        .select(expenseSelectCols)
        .eq("restaurant_id", restaurantId)
        .gte("expense_date", format(currentMonthStart, "yyyy-MM-dd"))
        .lte("expense_date", format(currentMonthEnd, "yyyy-MM-dd"));

      // Fetch previous month expenses
      const { data: previousExpenses } = await supabase
        .from("expenses")
        .select(expenseSelectCols)
        .eq("restaurant_id", restaurantId)
        .gte("expense_date", format(previousMonthStart, "yyyy-MM-dd"))
        .lte("expense_date", format(previousMonthEnd, "yyyy-MM-dd"));

      // Fetch outstanding invoices
      const { data: invoices } = await supabase
        .from("invoices")
        .select("total_amount, paid_amount, status")
        .eq("restaurant_id", restaurantId)
        .neq("status", "paid");

      return calculateFinancialTrends(
        currentOrders || [],
        previousOrders || [],
        currentExpenses || [],
        previousExpenses || [],
        invoices || [],
      );
    },
    enabled: !!restaurantId && !isRestaurantLoading,
    refetchInterval: 300000, // Refetch every 5 minutes
  });
};
