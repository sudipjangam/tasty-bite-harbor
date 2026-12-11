import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { startOfMonth, endOfMonth, format, startOfDay, endOfDay } from "date-fns";
import { useRestaurantId } from "./useRestaurantId";
import { parseNCOrderItems } from "./useNCMetrics";

export interface OrderNCLike {
  total?: number | string | null;
  status?: string | null;
  order_type?: string | null;
  payment_status?: string | null;
  original_subtotal?: number | string | null;
  discount_amount?: number | string | null;
  items?: unknown;
}

export interface RoomBillingLike {
  total_amount?: number | string | null;
}

export interface ExpenseCategoryLike {
  amount?: number | string | null;
  category?: string | null;
}

export const isNonChargeableOrder = (order: OrderNCLike): boolean =>
  order.order_type === "non-chargeable" ||
  order.payment_status === "nc" ||
  order.status === "nc";

const positiveNumber = (value: unknown): number => {
  const num = Number(value);
  return Number.isFinite(num) && num > 0 ? num : 0;
};

export const sumOrderItemsValue = (items: unknown): number => {
  const normalized =
    items && !Array.isArray(items) && typeof items === "object"
      ? [items]
      : items;
  return parseNCOrderItems(normalized).reduce(
    (sum, item) => sum + item.quantity * item.price,
    0,
  );
};

/**
 * Computes the actual value of an NC order from original_subtotal,
 * falling back to discount_amount, total, or parsed item prices.
 */
export const getNCOrderActualValue = (order: OrderNCLike): number =>
  positiveNumber(order.original_subtotal) ||
  positiveNumber(order.discount_amount) ||
  positiveNumber(order.total) ||
  sumOrderItemsValue(order.items);

export interface ProfitLossData {
  revenue: {
    foodSales: number;
    roomRevenue: number;
    otherRevenue: number;
    totalRevenue: number;
  };
  costOfGoodsSold: {
    foodCosts: number;
    beverageCosts: number;
    roomSupplies: number;
    totalCOGS: number;
  };
  grossProfit: number;
  operatingExpenses: {
    staffSalaries: number;
    utilities: number;
    rent: number;
    marketing: number;
    maintenance: number;
    other: number;
    nonChargeableOrders: number;
    totalExpenses: number;
  };
  ncOrderCount: number;
  netProfit: number;
  profitMargin: number;
}

export const calculateProfitLoss = (
  orders: OrderNCLike[] = [],
  roomBillings: RoomBillingLike[] = [],
  expenses: ExpenseCategoryLike[] = [],
  ncOrders: OrderNCLike[] = [],
): ProfitLossData => {
  const chargeableOrders = orders.filter(
    (order) => !isNonChargeableOrder(order),
  );
  const foodSales = chargeableOrders.reduce(
    (sum, order) => sum + (Number(order.total) || 0),
    0,
  );
  const roomRevenue = roomBillings.reduce(
    (sum, billing) => sum + (Number(billing.total_amount) || 0),
    0,
  );
  const totalRevenue = foodSales + roomRevenue;

  const nonChargeableOrders = ncOrders.reduce(
    (sum, order) => sum + getNCOrderActualValue(order),
    0,
  );
  const ncOrderCount = ncOrders.length;

  const expensesByCategory = expenses.reduce((acc, expense) => {
    const category = expense.category || "other";
    acc[category] = (acc[category] || 0) + (Number(expense.amount) || 0);
    return acc;
  }, {} as Record<string, number>);

  const costOfGoodsSold = {
    foodCosts: expensesByCategory.ingredients || 0,
    beverageCosts: expensesByCategory.beverages || 0,
    roomSupplies: expensesByCategory.room_supplies || 0,
    totalCOGS:
      (expensesByCategory.ingredients || 0) +
      (expensesByCategory.beverages || 0) +
      (expensesByCategory.room_supplies || 0),
  };

  const grossProfit = totalRevenue - costOfGoodsSold.totalCOGS;

  const baseOperatingExpenses = Object.entries(expensesByCategory)
    .filter(
      ([category]) =>
        !["ingredients", "beverages", "room_supplies"].includes(category),
    )
    .reduce((sum, [_, amount]) => sum + amount, 0);

  const operatingExpenses = {
    staffSalaries: expensesByCategory.staff_salary || 0,
    utilities: expensesByCategory.utilities || 0,
    rent: expensesByCategory.rent || 0,
    marketing: expensesByCategory.marketing || 0,
    maintenance: expensesByCategory.maintenance || 0,
    other: expensesByCategory.other || 0,
    nonChargeableOrders,
    totalExpenses: baseOperatingExpenses + nonChargeableOrders,
  };

  const netProfit = grossProfit - operatingExpenses.totalExpenses;
  const profitMargin =
    totalRevenue > 0 ? (netProfit / totalRevenue) * 100 : 0;

  return {
    revenue: {
      foodSales,
      roomRevenue,
      otherRevenue: 0,
      totalRevenue,
    },
    costOfGoodsSold,
    grossProfit,
    operatingExpenses,
    ncOrderCount,
    netProfit,
    profitMargin,
  };
};

export const useProfitLoss = (startDate?: Date, endDate?: Date) => {
  const { restaurantId, isLoading: isRestaurantLoading } = useRestaurantId();
  const start = startDate || startOfMonth(new Date());
  const end = endDate || endOfMonth(new Date());

  return useQuery({
    queryKey: [
      "profit-loss",
      restaurantId,
      format(start, "yyyy-MM-dd"),
      format(end, "yyyy-MM-dd"),
    ],
    queryFn: async (): Promise<ProfitLossData> => {
      if (!restaurantId) throw new Error("No restaurant found");

      // Use full timestamp boundaries to avoid cutting off same-day orders
      const startISO = startOfDay(start).toISOString();
      const endISO = endOfDay(end).toISOString();

      // Fetch revenue data - only completed, chargeable orders (preserve NULL order_type)
      const { data: orders } = await supabase
        .from("orders")
        .select("total, created_at, order_type, payment_status, status")
        .eq("restaurant_id", restaurantId)
        .eq("status", "completed")
        .or("order_type.is.null,order_type.neq.non-chargeable")
        .gte("created_at", startISO)
        .lte("created_at", endISO);

      // Fetch NC orders in the date range to track their cost under expenses
      const { data: ncOrders } = await supabase
        .from("orders")
        .select(
          "original_subtotal, discount_amount, total, items, order_type, payment_status, status",
        )
        .eq("restaurant_id", restaurantId)
        .or("order_type.eq.non-chargeable,payment_status.eq.nc,status.eq.nc")
        .gte("created_at", startISO)
        .lte("created_at", endISO);

      const { data: roomBillings } = await supabase
        .from("room_billings")
        .select("total_amount, created_at")
        .eq("restaurant_id", restaurantId)
        .gte("created_at", startISO)
        .lte("created_at", endISO);

      // Fetch expense data
      const { data: expenses } = await supabase
        .from("expenses")
        .select("amount, category")
        .eq("restaurant_id", restaurantId)
        .gte("expense_date", format(start, "yyyy-MM-dd"))
        .lte("expense_date", format(end, "yyyy-MM-dd"));

      return calculateProfitLoss(
        orders || [],
        roomBillings || [],
        expenses || [],
        ncOrders || [],
      );
    },
    enabled: !!restaurantId && !isRestaurantLoading,
    refetchInterval: 300000, // 5 minutes
  });
};
