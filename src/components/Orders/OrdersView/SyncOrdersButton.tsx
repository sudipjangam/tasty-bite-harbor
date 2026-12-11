import React, { useState } from "react";
import { Button } from "@/components/ui/button";
import { RefreshCw } from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { formatOrderItemString } from "@/lib/order-utils";
import { useToast } from "@/hooks/use-toast";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useQueryClient } from "@tanstack/react-query";

export const SyncOrdersButton = () => {
  const [isSyncing, setIsSyncing] = useState(false);
  const { toast } = useToast();
  const { restaurantId } = useRestaurantId();
  const queryClient = useQueryClient();

  const handleSync = async () => {
    if (!restaurantId) {
      toast({ title: "No restaurant selected", variant: "destructive" });
      return;
    }

    setIsSyncing(true);
    try {
      const today = new Date();
      today.setHours(0, 0, 0, 0);
      const tomorrow = new Date(today);
      tomorrow.setDate(tomorrow.getDate() + 1);

      // 1. Fetch all kitchen orders for today that have an order_id, scoped to restaurant
      const { data: kitchenOrders, error: koError } = await supabase
        .from("kitchen_orders")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .gte("created_at", today.toISOString())
        .lt("created_at", tomorrow.toISOString())
        .not("order_id", "is", null);

      if (koError) throw koError;

      //push to bitbucket
      if (!kitchenOrders || kitchenOrders.length === 0) {
        toast({
          title: "No orders to sync",
          description: "No kitchen orders found for today.",
        });
        return;
      }

      // 2. Fetch all orders for today to get discount & NC info, scoped to restaurant
      const { data: existingOrders, error: ordersError } = await supabase
        .from("orders")
        .select("id, discount_amount, order_type, payment_status, status, discount_notes, nc_reason")
        .eq("restaurant_id", restaurantId)
        .gte("created_at", today.toISOString())
        .lt("created_at", tomorrow.toISOString());

      if (ordersError) throw ordersError;

      const ordersMap = new Map(existingOrders?.map((o) => [o.id, o]) || []);
      let updatedCount = 0;

      // 3. Iterate and update corresponding 'orders'
      for (const ko of kitchenOrders) {
        if (!ko.items || !Array.isArray(ko.items)) continue;

        // Calculate Gross Total from kitchen items
        const grossTotal = ko.items.reduce((sum: number, item: any) => {
          const price = Number(item.price) || 0;
          const qty = Number(item.quantity) || 1;
          return sum + price * qty;
        }, 0);

        // Get existing order metadata
        const existingOrder = ordersMap.get(ko.order_id);
        const isNC =
          existingOrder?.order_type === "non-chargeable" ||
          existingOrder?.payment_status === "nc" ||
          existingOrder?.status === "nc" ||
          ko.order_type === "non-chargeable" ||
          ko.order_type === "nc";

        const discountAmount = Number(existingOrder?.discount_amount) || 0;

        // Calculate Net Total (NC orders must always remain total: 0)
        const netTotal = isNC ? 0 : Math.max(0, grossTotal - discountAmount);

        // Format items for orders table
        const formattedItems = ko.items.map((item: any) => {
          return formatOrderItemString(item.quantity, item.name, item.price, item.notes);
        });

        // Update the main orders table with Net Total and formatted items
        const { error: updateError } = await supabase
          .from("orders")
          .update({
            total: netTotal,
            items: formattedItems,
            ...(isNC && {
              order_type: "non-chargeable",
              original_subtotal: grossTotal,
              discount_amount: grossTotal,
              discount_percentage: 100,
              discount_notes:
                existingOrder?.discount_notes || "Non-Chargeable (100% off)",
              ...((existingOrder?.nc_reason || (ko as any).nc_reason) && {
                nc_reason: existingOrder?.nc_reason || (ko as any).nc_reason,
              }),
            }),
          })
          .eq("id", ko.order_id);

        if (!updateError) {
          updatedCount++;
        } else {
          console.error("Failed to update order", ko.order_id, updateError);
        }
      }

      // Invalidate caches so UI reflects synced data
      queryClient.invalidateQueries({ queryKey: ["all-orders"] });
      queryClient.invalidateQueries({ queryKey: ["orders"] });
      queryClient.invalidateQueries({ queryKey: ["dashboard-orders"] });

      toast({
        title: "Sync Complete",
        description: `Successfully synchronized ${updatedCount} orders (respecting discounts).`,
      });
    } catch (error) {
      console.error("Sync error:", error);
      toast({
        variant: "destructive",
        title: "Sync Failed",
        description: "An error occurred while syncing orders.",
      });
    } finally {
      setIsSyncing(false);
    }
  };

  return (
    <Button
      variant="outline"
      onClick={handleSync}
      disabled={isSyncing}
      className="gap-2"
    >
      <RefreshCw className={`h-4 w-4 ${isSyncing ? "animate-spin" : ""}`} />
      {isSyncing ? "Syncing..." : "Fix Data Sync"}
    </Button>
  );
};
