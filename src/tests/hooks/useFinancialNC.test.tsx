import { describe, it, expect } from "vitest";
import { calculateProfitLoss } from "@/hooks/useProfitLoss";
import { calculateFinancialTrends } from "@/hooks/useFinancialTrends";

describe("Financial Report NC Orders Handling", () => {
  it("excludes NC orders from P&L revenue and books NC order value under operating expenses", () => {
    const orders = [{ total: 5000 }];
    const roomBillings = [{ total_amount: 2000 }];
    const expenses = [
      { amount: 1000, category: "ingredients" },
      { amount: 500, category: "utilities" },
    ];
    const ncOrders = [
      { discount_amount: 1780, total: 0 },
      { discount_amount: null, total: 220 },
    ];

    const pl = calculateProfitLoss(orders, roomBillings, expenses, ncOrders);

    expect(pl.revenue.foodSales).toBe(5000);
    expect(pl.revenue.roomRevenue).toBe(2000);
    expect(pl.revenue.totalRevenue).toBe(7000);
    expect(pl.costOfGoodsSold.totalCOGS).toBe(1000);
    expect(pl.grossProfit).toBe(6000);
    expect(pl.operatingExpenses.nonChargeableOrders).toBe(2000);
    expect(pl.operatingExpenses.totalExpenses).toBe(2500);
    expect(pl.netProfit).toBe(3500);
  });

  it("excludes NC orders from FinancialTrends revenue/AOV and counts them in expenses", () => {
    const currentOrders = [
      { total: 4000, status: "completed", order_type: "dine-in", discount_amount: 0 },
      { total: 0, status: "completed", order_type: "non-chargeable", discount_amount: 1000 },
      { total: 500, status: "pending", order_type: "dine-in", discount_amount: 0 },
    ];
    const previousOrders = [
      { total: 2000, status: "completed", order_type: null, discount_amount: 0 },
      { total: 0, status: "completed", order_type: "non-chargeable", discount_amount: 500 },
    ];
    const currentExpenses = [{ amount: 500 }];
    const previousExpenses = [{ amount: 500 }];

    const trends = calculateFinancialTrends(
      currentOrders,
      previousOrders,
      currentExpenses,
      previousExpenses,
      [],
    );

    // Revenue: 4000 vs 2000 -> +100%
    expect(trends.revenueGrowth).toBe(100);
    // AOV only counts completed chargeable orders (4000 / 1)
    expect(trends.averageOrderValue).toBe(4000);
    // Expenses: (500 + 1000 NC) = 1500 vs (500 + 500 NC) = 1000 -> +50%
    expect(trends.expenseGrowth).toBe(50);
    // Profit: (4000 - 1500) = 2500 vs (2000 - 1000) = 1000 -> +150%
    expect(trends.profitGrowth).toBe(150);
  });
});
