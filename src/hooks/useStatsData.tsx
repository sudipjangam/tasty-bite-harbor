import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { subDays, startOfMonth, subMonths } from "date-fns";
import { useRestaurantId } from "./useRestaurantId";

export const useStatsData = () => {
  const { restaurantId, isLoading: isRestaurantLoading } = useRestaurantId();

  return useQuery({
    queryKey: ["dashboard-orders", restaurantId],
    queryFn: async () => {
      if (!restaurantId) {
        throw new Error("No restaurant found for user");
      }

      // Fetch from start of previous month (or 60 days ago) to cover full current month + full previous month for accurate trends
      const startOfPrevMonth = startOfMonth(subMonths(new Date(), 1)).toISOString();
      const sixtyDaysAgo = subDays(new Date(), 60).toISOString();
      const cutoffDate = startOfPrevMonth < sixtyDaysAgo ? startOfPrevMonth : sixtyDaysAgo;

      // Always include any currently active orders (pending, preparing, ready, held) regardless of created date
      // Egress fix: select only columns used by dashboard stats (was select("*"))
      const { data: orders, error } = await supabase
        .from("orders")
        .select("id, total, status, order_type, created_at, customer_name, customer_phone, payment_method, discount_amount, source, split_payments")
        .eq("restaurant_id", restaurantId)
        .or(`created_at.gte.${cutoffDate},status.in.(pending,preparing,ready,held)`);

      if (error) throw error;

      // Fetch room billings for revenue calculation
      // Egress fix: select only columns used by dashboard stats (was select("*"))
      const { data: roomBillings } = await supabase
        .from("room_billings")
        .select("id, total_amount, payment_status, room_id, checkout_date, created_at")
        .eq("restaurant_id", restaurantId)
        .gte("created_at", cutoffDate);

      // Transform room billings to match orders structure for easier processing
      const roomBillingsAsOrders = (roomBillings || []).map((billing) => ({
        ...billing,
        total: billing.total_amount,
        status: billing.payment_status === "paid" ? "completed" : "pending",
        order_type: null as string | null,
        customer_name: `Room ${billing.room_id}`,
        created_at: billing.checkout_date,
        source: "room_billing",
      }));

      return {
        orders: orders || [],
        roomBillings: roomBillingsAsOrders,
        allRevenueSources: [...(orders || []), ...roomBillingsAsOrders],
      };
    },
    enabled: !!restaurantId && !isRestaurantLoading,
    staleTime: 5 * 60 * 1000,
    refetchInterval: 5 * 60 * 1000,
    refetchOnWindowFocus: false,
    refetchOnMount: true,
    refetchIntervalInBackground: false,
  });
};
