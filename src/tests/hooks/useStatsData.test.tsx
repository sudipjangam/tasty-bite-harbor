import { describe, it, expect, vi, beforeEach } from "vitest";
import { renderHook, waitFor } from "@testing-library/react";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import React from "react";

const selectSpy = vi.fn();

vi.mock("@/integrations/supabase/client", () => ({
  supabase: {
    channel: vi.fn(() => ({
      on: vi.fn().mockReturnThis(),
      subscribe: vi.fn().mockReturnThis(),
    })),
    removeChannel: vi.fn(),
    from: vi.fn((table: string) => {
      const chain: any = {
        select: vi.fn((cols: string) => {
          selectSpy(table, cols);
          return chain;
        }),
        eq: vi.fn().mockReturnThis(),
        or: vi.fn().mockReturnThis(),
        gte: vi.fn().mockReturnThis(),
        lte: vi.fn().mockReturnThis(),
        then: vi.fn((resolve: any) => {
          if (table === "orders") {
            return resolve({
              data: [
                {
                  id: "ord-1",
                  total: 1200,
                  status: "completed",
                  order_type: "dine-in",
                  created_at: new Date().toISOString(),
                  customer_name: "Aditya",
                  customer_phone: "9999999999",
                  payment_method: "upi",
                  discount_amount: 0,
                  source: "pos",
                  split_payments: null,
                },
                {
                  id: "ord-nc",
                  total: 0,
                  status: "completed",
                  order_type: "non-chargeable",
                  created_at: new Date().toISOString(),
                  customer_name: "Staff",
                  customer_phone: null,
                  payment_method: "nc",
                  discount_amount: 1780,
                  source: "quickserve",
                  split_payments: null,
                },
              ],
              error: null,
            });
          }
          if (table === "room_billings") {
            return resolve({ data: [], error: null });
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

vi.mock("@/hooks/useRealtimeSubscription", () => ({
  useRealtimeSubscription: vi.fn(),
}));

import { useStatsData } from "@/hooks/useStatsData";

describe("useStatsData", () => {
  beforeEach(() => {
    selectSpy.mockClear();
  });

  it("queries orders without invalid table_number column and returns revenue sources", async () => {
    const queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });
    const wrapper = ({ children }: { children: React.ReactNode }) => (
      <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
    );

    const { result } = renderHook(() => useStatsData(), { wrapper });

    await waitFor(() => expect(result.current.isSuccess).toBe(true));

    const ordersSelectCall = selectSpy.mock.calls.find(
      ([table]) => table === "orders",
    );
    expect(ordersSelectCall).toBeDefined();
    expect(ordersSelectCall?.[1]).not.toContain("table_number");
    expect(result.current.data?.orders).toHaveLength(2);
    expect(result.current.data?.allRevenueSources).toHaveLength(2);
  });
});
