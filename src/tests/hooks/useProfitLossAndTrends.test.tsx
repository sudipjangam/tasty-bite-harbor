import { describe, it, expect, vi, beforeEach } from "vitest";
import { renderHook, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import React from "react";
import { format, startOfMonth, subDays } from "date-fns";

const selectSpy = vi.fn();
const orSpy = vi.fn();

type MockDataset = {
  chargeableOrders: any[];
  ncOrders: any[];
  currentMonthOrders: any[];
  previousMonthOrders: any[];
  currentExpenses: any[];
  previousExpenses: any[];
  roomBillings: any[];
  invoices: any[];
};

let dataset: MockDataset;

vi.mock("@/integrations/supabase/client", () => ({
  supabase: {
    from: vi.fn((table: string) => {
      const state: {
        selectCols: string;
        eqs: Record<string, any>;
        orFilter: string | null;
        gte: Record<string, string>;
        lte: Record<string, string>;
      } = {
        selectCols: "",
        eqs: {},
        orFilter: null,
        gte: {},
        lte: {},
      };

      const chain: any = {
        select: vi.fn((cols: string) => {
          state.selectCols = cols;
          selectSpy(table, cols);
          return chain;
        }),
        eq: vi.fn((col: string, val: any) => {
          state.eqs[col] = val;
          return chain;
        }),
        neq: vi.fn().mockReturnThis(),
        or: vi.fn((expr: string) => {
          state.orFilter = expr;
          orSpy(table, expr);
          return chain;
        }),
        gte: vi.fn((col: string, val: string) => {
          state.gte[col] = val;
          return chain;
        }),
        lte: vi.fn((col: string, val: string) => {
          state.lte[col] = val;
          return chain;
        }),
        then: vi.fn((resolve: any) => {
          if (table === "orders") {
            if (state.orFilter?.includes("order_type.eq.non-chargeable")) {
              return resolve({ data: dataset.ncOrders, error: null });
            }
            if (state.orFilter?.includes("order_type.is.null")) {
              return resolve({ data: dataset.chargeableOrders, error: null });
            }
            const currentMonthPrefix = format(startOfMonth(new Date()), "yyyy-MM");
            const gteDate = state.gte.created_at || "";
            const prevMonthStart = startOfMonth(
              subDays(startOfMonth(new Date()), 1),
            );
            const prevMonthPrefix = format(prevMonthStart, "yyyy-MM");
            if (gteDate.startsWith(currentMonthPrefix)) {
              return resolve({ data: dataset.currentMonthOrders, error: null });
            }
            if (gteDate.startsWith(prevMonthPrefix)) {
              return resolve({ data: dataset.previousMonthOrders, error: null });
            }
            // Fallback for UTC shift around month start
            const currentStartISO = startOfMonth(new Date()).toISOString();
            return resolve({
              data:
                gteDate === currentStartISO
                  ? dataset.currentMonthOrders
                  : dataset.previousMonthOrders,
              error: null,
            });
          }

          if (table === "expenses") {
            if (!state.gte.expense_date) {
              return resolve({ data: dataset.currentExpenses, error: null });
            }
            const currentMonthYMD = format(
              startOfMonth(new Date()),
              "yyyy-MM-dd",
            );
            return resolve({
              data:
                state.gte.expense_date === currentMonthYMD
                  ? dataset.currentExpenses
                  : dataset.previousExpenses,
              error: null,
            });
          }

          if (table === "room_billings") {
            return resolve({ data: dataset.roomBillings, error: null });
          }

          if (table === "invoices") {
            return resolve({ data: dataset.invoices, error: null });
          }

          return resolve({ data: [], error: null });
        }),
      };
      return chain;
    }),
  },
}));

vi.mock("@/hooks/useRestaurantId", () => ({
  useRestaurantId: () => ({
    restaurantId: "rest-1",
    isLoading: false,
  }),
}));

import {
  useProfitLoss,
  getNCOrderActualValue,
} from "@/hooks/useProfitLoss";
import { useFinancialTrends } from "@/hooks/useFinancialTrends";

const createWrapper = () => {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return ({ children }: { children: React.ReactNode }) => (
    <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
  );
};

describe("NC order handling in useProfitLoss and useFinancialTrends", () => {
  beforeEach(() => {
    selectSpy.mockClear();
    orSpy.mockClear();
    dataset = {
      chargeableOrders: [],
      ncOrders: [],
      currentMonthOrders: [],
      previousMonthOrders: [],
      currentExpenses: [],
      previousExpenses: [],
      roomBillings: [],
      invoices: [],
    };
  });

  describe("getNCOrderActualValue", () => {
    it("resolves value from original_subtotal -> discount_amount -> total -> parsed items", () => {
      expect(
        getNCOrderActualValue({
          original_subtotal: 450,
          discount_amount: 0,
          total: 0,
          items: ["2x Burger @150"],
        }),
      ).toBe(450);

      expect(
        getNCOrderActualValue({
          original_subtotal: 0,
          discount_amount: 320,
          total: 0,
          items: [],
        }),
      ).toBe(320);

      expect(
        getNCOrderActualValue({
          original_subtotal: null,
          discount_amount: null,
          total: 180,
          items: [],
        }),
      ).toBe(180);

      expect(
        getNCOrderActualValue({
          original_subtotal: 0,
          discount_amount: 0,
          total: 0,
          items: ["2x Burger @150", JSON.stringify({ price: 100, quantity: 1 })],
        }),
      ).toBe(400);

      expect(
        getNCOrderActualValue({
          original_subtotal: 0,
          discount_amount: 0,
          total: 0,
          items: [{ price: 125, quantity: 2 }],
        }),
      ).toBe(250);
    });
  });

  describe("useProfitLoss", () => {
    it("excludes all NC orders from foodSales (keeping order_type=null chargeable orders) and adds NC value to operatingExpenses", async () => {
      dataset.chargeableOrders = [
        // Chargeable completed order with explicit order_type
        {
          total: 2000,
          status: "completed",
          order_type: "dine-in",
          payment_status: "paid",
        },
        // Chargeable completed order with order_type === null
        {
          total: 1000,
          status: "completed",
          order_type: null,
          payment_status: "paid",
        },
        // Sneaky NC orders that might slip into the chargeable query via payment_status/status
        {
          total: 500,
          status: "completed",
          order_type: "takeaway",
          payment_status: "nc",
        },
        {
          total: 400,
          status: "nc",
          order_type: null,
          payment_status: "nc",
        },
      ];

      dataset.ncOrders = [
        {
          order_type: "non-chargeable",
          payment_status: "nc",
          status: "completed",
          original_subtotal: 300,
          discount_amount: 300,
          total: 0,
          items: [],
        },
        {
          order_type: "takeaway",
          payment_status: "nc",
          status: "completed",
          original_subtotal: null,
          discount_amount: 200,
          total: 0,
          items: [],
        },
        {
          order_type: null,
          payment_status: null,
          status: "nc",
          original_subtotal: 0,
          discount_amount: 0,
          total: 0,
          items: ["2x Burger @150", { price: 50, quantity: 2 }],
        },
      ];

      dataset.currentExpenses = [
        { amount: 500, category: "ingredients" }, // COGS
        { amount: 600, category: "rent" }, // Operating expense
      ];

      const { result } = renderHook(
        () => useProfitLoss(new Date(2026, 5, 1), new Date(2026, 5, 30)),
        { wrapper: createWrapper() },
      );

      await waitFor(() => expect(result.current.isSuccess).toBe(true));

      const pl = result.current.data!;
      // Revenue: 2000 + 1000 = 3000 (NC orders completely excluded)
      expect(pl.revenue.foodSales).toBe(3000);
      expect(pl.revenue.totalRevenue).toBe(3000);

      // COGS = 500, Gross Profit = 2500
      expect(pl.costOfGoodsSold.totalCOGS).toBe(500);
      expect(pl.grossProfit).toBe(2500);

      // NC cost: 300 + 200 + (2*150 + 2*50 = 400) = 900 across 3 NC orders
      expect(pl.ncOrderCount).toBe(3);
      expect(pl.operatingExpenses.nonChargeableOrders).toBe(900);
      // Operating expenses: rent 600 + NC 900 = 1500
      expect(pl.operatingExpenses.totalExpenses).toBe(1500);

      // Net profit: 2500 - 1500 = 1000; Margin: 1000 / 3000 * 100 = 33.333...%
      expect(pl.netProfit).toBe(1000);
      expect(pl.profitMargin).toBeCloseTo(33.3333, 2);

      // Verify Supabase filters include NULL order_type for revenue and all 3 NC markers for NC query
      expect(orSpy).toHaveBeenCalledWith(
        "orders",
        "order_type.is.null,order_type.neq.non-chargeable",
      );
      expect(orSpy).toHaveBeenCalledWith(
        "orders",
        "order_type.eq.non-chargeable,payment_status.eq.nc,status.eq.nc",
      );
    });
  });

  describe("useFinancialTrends", () => {
    it("excludes NC and non-completed orders from revenue/AOV, treats NC values as expenses, and avoids select(*)", async () => {
      // Previous month:
      // Revenue: 2 chargeable completed orders (1000 + 1000 = 2000, AOV = 1000)
      // Expenses: 400 recorded + 100 NC = 500
      // Profit: 2000 - 500 = 1500, Margin: 75%
      dataset.previousMonthOrders = [
        {
          total: 1000,
          status: "completed",
          order_type: "dine-in",
          payment_status: "paid",
        },
        {
          total: 1000,
          status: "completed",
          order_type: null,
          payment_status: "paid",
        },
        // Non-completed order should be ignored from revenue & AOV
        {
          total: 9999,
          status: "cancelled",
          order_type: "dine-in",
          payment_status: "pending",
        },
        // NC order should NOT add to revenue/AOV, MUST add 100 to expenses
        {
          total: 100,
          status: "nc",
          order_type: "non-chargeable",
          payment_status: "nc",
          original_subtotal: 100,
        },
      ];
      dataset.previousExpenses = [{ amount: 400, category: "utilities" }];

      // Current month:
      // Revenue: 2 chargeable completed orders (1500 + 1500 = 3000, AOV = 1500 -> +50% revenue, +50% AOV)
      // Expenses: 500 recorded + 500 NC (200 from discount_amount + 300 from items) = 1000 -> +100% expenseGrowth
      // Profit: 3000 - 1000 = 2000 -> +33.3% profitGrowth
      // Margin: 2000 / 3000 = 66.6667% -> -8.3% marginGrowth
      dataset.currentMonthOrders = [
        {
          total: 1500,
          status: "completed",
          order_type: "dine-in",
          payment_status: "paid",
        },
        {
          total: 1500,
          status: "completed",
          order_type: "takeaway",
          payment_status: "paid",
        },
        // Pending order excluded
        {
          total: 800,
          status: "pending",
          order_type: "dine-in",
          payment_status: "pending",
        },
        // NC orders excluded from revenue/AOV even if total is non-zero or status is completed
        {
          total: 200,
          status: "completed",
          order_type: "non-chargeable",
          payment_status: "nc",
          original_subtotal: 0,
          discount_amount: 200,
          items: [],
        },
        {
          total: 0,
          status: "completed",
          order_type: "dine-in",
          payment_status: "nc",
          original_subtotal: 0,
          discount_amount: 0,
          items: ["2x Burger @150"],
        },
      ];
      dataset.currentExpenses = [{ amount: 500, category: "rent" }];
      dataset.invoices = [
        { total_amount: 1000, paid_amount: 250, status: "sent" },
      ];

      const { result } = renderHook(() => useFinancialTrends(), {
        wrapper: createWrapper(),
      });

      await waitFor(() => expect(result.current.isSuccess).toBe(true));

      const trends = result.current.data!;
      expect(trends.revenueGrowth).toBe(50);
      expect(trends.averageOrderValue).toBe(1500);
      expect(trends.averageOrderGrowth).toBe(50);
      expect(trends.expenseGrowth).toBe(100);
      expect(trends.profitGrowth).toBe(33.3);
      expect(trends.marginGrowth).toBe(-8.3);
      expect(trends.outstandingInvoicesTotal).toBe(750);
      expect(trends.outstandingInvoicesCount).toBe(1);

      // Verify no select("*") calls on orders, expenses, or invoices
      for (const [table, cols] of selectSpy.mock.calls) {
        expect(cols, `table ${table} used select("*")` ).not.toBe("*");
      }
    });
  });
});
