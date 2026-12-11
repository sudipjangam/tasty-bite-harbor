import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { format, subDays, startOfDay, endOfDay } from "date-fns";
import { useRealtimeSubscription } from "./useRealtimeSubscription";
import { useRestaurantId } from "./useRestaurantId";

export interface PeakHourData {
  hour: string;
  customers: number;
  revenue: number;
}

export interface RealTimeBusinessMetrics {
  peakHoursData: PeakHourData[];
  busyHours: string[];
  slowHours: string[];
  averageWaitTime: number;
  totalDailyOrders: number;
  todayRevenue: number;
  weekdayComparison: Array<{
    day: string;
    orders: number;
    revenue: number;
  }>;
}

export const useRealTimeBusinessData = () => {
  const { restaurantId, isLoading: isRestaurantLoading } = useRestaurantId();

  // Setup real-time subscription for orders table (scoped to restaurant)
  useRealtimeSubscription({
    table: "orders",
    queryKey: ["realtime-business-data", restaurantId],
    schema: "public",
    filter: restaurantId ? { column: "restaurant_id", value: restaurantId } : null,
    enabled: !!restaurantId,
  });

  return useQuery({
    queryKey: ["realtime-business-data", restaurantId],
    queryFn: async () => {
      if (!restaurantId) throw new Error("No restaurant found");

      // Get data for the last 7 days for analysis
      const sevenDaysAgo = subDays(new Date(), 7);
      const today = new Date();

      // Egress fix: select only columns needed for peak-hour/weekday calculations
      // (was select("*") — only created_at, status, order_type, total are used)
      const orderColumns = "id, created_at, status, order_type, total";

      // Fetch orders for the last 7 days
      const { data: weekOrders } = await supabase
        .from("orders")
        .select(orderColumns)
        .eq("restaurant_id", restaurantId)
        .gte("created_at", sevenDaysAgo.toISOString())
        .order("created_at", { ascending: true });

      // Fetch today's orders specifically
      const { data: todayOrders } = await supabase
        .from("orders")
        .select(orderColumns)
        .eq("restaurant_id", restaurantId)
        .gte("created_at", startOfDay(today).toISOString())
        .lte("created_at", endOfDay(today).toISOString());

      // Calculate peak hours based on order frequency
      const hourCounts: Record<string, { customers: number; revenue: number }> =
        {};

      // Initialize business hours (9 AM to 10 PM)
      for (let i = 9; i <= 22; i++) {
        const hourLabel =
          i < 12 ? `${i} AM` : i === 12 ? `${i} PM` : `${i - 12} PM`;
        hourCounts[hourLabel] = { customers: 0, revenue: 0 };
      }

      // Process week orders for hour analysis - ONLY COUNT COMPLETED ORDERS
      if (weekOrders) {
        weekOrders.forEach((order) => {
          // Only count completed orders for revenue
          if (order.status !== "completed") return;

          const orderDate = new Date(order.created_at);
          const hour = orderDate.getHours();

          if (hour >= 9 && hour <= 22) {
            const hourLabel =
              hour < 12
                ? `${hour} AM`
                : hour === 12
                  ? `${hour} PM`
                  : `${hour - 12} PM`;
            hourCounts[hourLabel].customers += 1;
            // Only count revenue if not a non-chargeable order
            if (order.order_type !== "non-chargeable") {
              hourCounts[hourLabel].revenue += order.total || 0;
            }
          }
        });
      }

      // Convert to peak hours data
      const peakHoursData: PeakHourData[] = Object.entries(hourCounts).map(
        ([hour, data]) => ({
          hour,
          customers: data.customers,
          revenue: data.revenue,
        }),
      );

      // Identify busy and slow hours
      const avgCustomersPerHour =
        peakHoursData.reduce((sum, h) => sum + h.customers, 0) /
        peakHoursData.length;
      const busyHours = peakHoursData
        .filter((h) => h.customers > avgCustomersPerHour * 1.2)
        .map((h) => h.hour);

      const slowHours = peakHoursData
        .filter((h) => h.customers < avgCustomersPerHour * 0.8)
        .map((h) => h.hour);

      // Calculate weekday comparison
      const dayOfWeekData: Record<string, { orders: number; revenue: number }> =
        {
          Mon: { orders: 0, revenue: 0 },
          Tue: { orders: 0, revenue: 0 },
          Wed: { orders: 0, revenue: 0 },
          Thu: { orders: 0, revenue: 0 },
          Fri: { orders: 0, revenue: 0 },
          Sat: { orders: 0, revenue: 0 },
          Sun: { orders: 0, revenue: 0 },
        };

      if (weekOrders) {
        weekOrders.forEach((order) => {
          const dayOfWeek = format(new Date(order.created_at), "EEE");
          if (dayOfWeekData[dayOfWeek]) {
            dayOfWeekData[dayOfWeek].orders += 1;
            // Only count revenue from completed orders that are not non-chargeable
            if (
              order.status === "completed" &&
              order.order_type !== "non-chargeable"
            ) {
              dayOfWeekData[dayOfWeek].revenue += order.total || 0;
            }
          }
        });
      }

      const weekdayComparison = Object.entries(dayOfWeekData).map(
        ([day, data]) => ({
          day,
          orders: data.orders,
          revenue: data.revenue,
        }),
      );

      // Calculate today's metrics - ONLY COUNT COMPLETED, CHARGEABLE ORDERS FOR REVENUE
      const totalDailyOrders = todayOrders?.length || 0;
      const completedTodayOrders =
        todayOrders?.filter(
          (order) =>
            order.status === "completed" &&
            order.order_type !== "non-chargeable",
        ) || [];
      const todayRevenue = completedTodayOrders.reduce(
        (sum, order) => sum + (order.total || 0),
        0,
      );

      // Estimate average wait time based on order volume and hour
      const currentHour = new Date().getHours();
      const currentHourLabel =
        currentHour < 12
          ? `${currentHour} AM`
          : currentHour === 12
            ? `${currentHour} PM`
            : `${currentHour - 12} PM`;
      const currentHourOrders = hourCounts[currentHourLabel]?.customers || 0;

      // Basic wait time calculation: more orders = longer wait
      let averageWaitTime = 5; // Base wait time in minutes
      if (currentHourOrders > avgCustomersPerHour * 1.5) {
        averageWaitTime = 15; // Busy period
      } else if (currentHourOrders > avgCustomersPerHour) {
        averageWaitTime = 10; // Moderate period
      }

      const metrics: RealTimeBusinessMetrics = {
        peakHoursData,
        busyHours,
        slowHours,
        averageWaitTime,
        totalDailyOrders,
        todayRevenue,
        weekdayComparison,
      };

      return metrics;
    },
    enabled: !!restaurantId && !isRestaurantLoading,
    staleTime: 120000,
    refetchInterval: 300000, // Refetch every 5 minutes (Realtime handles updates)
    refetchIntervalInBackground: false,
  });
};
