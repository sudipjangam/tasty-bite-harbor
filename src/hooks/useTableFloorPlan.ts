import { useState, useEffect, useMemo } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useToast } from "@/hooks/use-toast";
import {
  FloorTable,
  FloorSection,
  TableOccupancyStatus,
  TableActiveOrder,
  SplitCheck,
} from "@/types/tableFloorPlan";
import { differenceInMinutes } from "date-fns";
import { shiftTable } from "@/utils/tableShift";
import type { TableTransferConfirmParams } from "@/components/Tables/TableMergeTransferDialog";
import { isAutoTableLabel } from "@/utils/tableShiftRpc";

const OCCUPIED_STATUSES_FLOOR = new Set(["occupied", "seated", "served", "billed"]);

export const DEFAULT_SECTIONS: FloorSection[] = [
  { id: "main", name: "Main Dining", isDefault: true },
  { id: "ac-hall", name: "AC Hall" },
  { id: "rooftop", name: "Rooftop" },
  { id: "bar-lounge", name: "Bar & Lounge" },
  { id: "pdr", name: "Private Dining (PDR)" },
];

export function useTableFloorPlan() {
  const { restaurantId } = useRestaurantId();
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const [activeSection, setActiveSection] = useState<string>("Main Dining");
  const [selectedTableId, setSelectedTableId] = useState<string | null>(null);

  // 1. Fetch Tables from restaurant_tables
  const { data: rawTables = [], isLoading: isLoadingTables } = useQuery({
    queryKey: ["floor-tables", restaurantId],
    enabled: !!restaurantId,
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("restaurant_tables")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .order("name");

      if (error) {
        console.error("[useTableFloorPlan] Error fetching tables:", error);
        throw error;
      }
      return data || [];
    },
  });

  // 2. Fetch Active Dine-in Orders + Kitchen Orders for turn-times & live cart
  const { data: activeOrders = [] } = useQuery({
    queryKey: ["active-table-orders", restaurantId],
    enabled: !!restaurantId,
    staleTime: 30000,
    refetchInterval: 300000, // Fallback refresh every 5m (Realtime handles instant updates)
    refetchIntervalInBackground: false,
    queryFn: async () => {
      if (!restaurantId) return [];
      const [{ data: ordersData, error: ordersErr }, { data: kitchenData, error: koErr }] =
        await Promise.all([
          supabase
            .from("orders")
            .select(
              "id, order_number, customer_name, customer_phone, total, status, payment_status, payment_method, items, kitchen_items, delivery_notes, created_at, updated_at, table_id, entity_name, split_payments",
            )
            .eq("restaurant_id", restaurantId)
            .in("status", ["pending", "confirmed", "preparing", "ready", "held", "pending_approval"])
            .order("created_at", { ascending: false }),
          supabase
            .from("kitchen_orders")
            .select("id, order_id, source, table_number, customer_name, status, items, created_at")
            .eq("restaurant_id", restaurantId)
            .in("status", ["new", "pending", "preparing", "cooking", "ready", "held"]),
        ]);

      if (ordersErr) {
        console.warn("[useTableFloorPlan] Orders fetch error:", ordersErr);
        return [];
      }
      const activeOrdersFiltered = (ordersData || []).filter(
        (o: any) =>
          !(
            String(o.status || "").toLowerCase() === "pending" &&
            ["paid", "completed", "refunded"].includes(
              String(o.payment_status || "").toLowerCase(),
            ) &&
            Boolean(String(o.payment_method || "").trim())
          ),
      );
      const koList = koErr ? [] : kitchenData || [];
      const koByOrderId = new Map<string, (typeof koList)[number]>();
      for (const ko of koList) {
        if (ko.order_id) koByOrderId.set(ko.order_id, ko);
      }

      return activeOrdersFiltered.map((o) => ({
        ...o,
        _kitchenOrder: koByOrderId.get(o.id) || null,
      }));
    },
  });

  // 3. Realtime Subscription on restaurant_tables, orders & kitchen_orders
  useEffect(() => {
    if (!restaurantId) return;

    const channel = supabase
      .channel(`floorplan-realtime-${restaurantId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "restaurant_tables",
          filter: `restaurant_id=eq.${restaurantId}`,
        },
        () => {
          queryClient.invalidateQueries({ queryKey: ["floor-tables", restaurantId] });
        },
      )
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "orders",
          filter: `restaurant_id=eq.${restaurantId}`,
        },
        () => {
          queryClient.invalidateQueries({ queryKey: ["active-table-orders", restaurantId] });
        },
      )
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "kitchen_orders",
          filter: `restaurant_id=eq.${restaurantId}`,
        },
        () => {
          queryClient.invalidateQueries({ queryKey: ["active-table-orders", restaurantId] });
        },
      )
      .subscribe((status) => {
        if (status === "SUBSCRIBED") {
          queryClient.invalidateQueries({ queryKey: ["floor-tables", restaurantId] });
          queryClient.invalidateQueries({ queryKey: ["active-table-orders", restaurantId] });
        }
      });

    return () => {
      supabase.removeChannel(channel);
    };
  }, [restaurantId, queryClient]);

  // 4. Transform Tables with Section and Live Active Orders
  const tables: FloorTable[] = useMemo(() => {
    return rawTables.map((t) => {
      // Find matching active order for this table
      const matchingOrder = activeOrders.find((o: any) => {
        if (o.table_id) return o.table_id === t.id;
        if (isAutoTableLabel(o.entity_name, t.name)) return true;
        const ko = o._kitchenOrder;
        if (ko) {
          if (isAutoTableLabel(ko.table_number, t.name)) return true;
          const src = String(ko.source || "").trim().replace(/\s+/g, " ").toLowerCase();
          const tLow = t.name.trim().replace(/\s+/g, " ").toLowerCase();
          const bare = tLow.replace(/^table\s+/, "");
          if (
            src === `qsr-${tLow}` ||
            src === `qsr-table ${bare}` ||
            src === `pos-${tLow}` ||
            src === `pos-table ${bare}`
          ) {
            return true;
          }
        }
        return isAutoTableLabel(o.customer_name, t.name);
      });

      let activeOrder: TableActiveOrder | undefined;
      let computedStatus: TableOccupancyStatus =
        OCCUPIED_STATUSES_FLOOR.has(String(t.status || "").toLowerCase())
          ? "available"
          : ((t.status as TableOccupancyStatus) || "available");
      let occupiedMinutes = 0;

      if (matchingOrder) {
        const orderDate = new Date(matchingOrder.created_at);
        occupiedMinutes = differenceInMinutes(new Date(), orderDate);

        // Normalize items
        const rawItems = Array.isArray(matchingOrder.items) ? matchingOrder.items : [];
        const parsedItems = rawItems.map((item: any, itemIdx: number) => {
          if (typeof item === "string") {
            const match = item.match(/^(\d+)x\s+(.+?)(?:\s+@(\d+(?:\.\d+)?))?$/);
            return {
              id: `item-${itemIdx}`,
              name: match ? match[2] : item,
              quantity: match ? parseInt(match[1]) : 1,
              price: match && match[3] ? parseFloat(match[3]) : 150,
              status: matchingOrder.status === "ready" ? "ready" : "preparing",
            };
          }
          return {
            id: item.id || `item-${itemIdx}`,
            name: item.name || "Item",
            quantity: Number(item.quantity || 1),
            price: Number(item.price || 0),
            status: item.status || "preparing",
          };
        });

        const subtotal = Number(matchingOrder.total || 0);

        activeOrder = {
          orderId: matchingOrder.id,
          kitchenOrderId: matchingOrder._kitchenOrder?.id,
          orderNumber: matchingOrder.order_number,
          customerName: matchingOrder.customer_name || "Dine-in Guest",
          customerPhone: matchingOrder.customer_phone,
          guestCount: t.capacity || 4,
          seatedAt: matchingOrder.created_at,
          items: parsedItems,
          subtotal,
          taxAmount: Math.round(subtotal * 0.05),
          discountAmount: 0,
          total: subtotal,
          status: matchingOrder.status,
          isBillPrinted: matchingOrder.status === "held" || matchingOrder.status === "ready",
          currentCourse: "main",
        };

        if (activeOrder.isBillPrinted) {
          computedStatus = "billed";
        } else if (matchingOrder.status === "ready") {
          computedStatus = "served";
        } else {
          computedStatus = "seated";
        }
      }

      return {
        id: t.id,
        restaurant_id: t.restaurant_id,
        name: t.name,
        capacity: Number(t.capacity || 4),
        status: computedStatus,
        section: (t as any).section || "Main Dining",
        activeOrder,
        occupiedMinutes,
        created_at: t.created_at,
        updated_at: t.updated_at,
      };
    });
  }, [rawTables, activeOrders]);

  // Filtered tables by section
  const sectionTables = useMemo(() => {
    if (!activeSection || activeSection === "All") return tables;
    return tables.filter((t) => t.section === activeSection || !t.section);
  }, [tables, activeSection]);

  // Selected table
  const selectedTable = useMemo(() => {
    if (!selectedTableId) return null;
    return tables.find((t) => t.id === selectedTableId) || null;
  }, [tables, selectedTableId]);

  // Summary Metrics
  const floorStats = useMemo(() => {
    const total = tables.length;
    let available = 0;
    let seated = 0;
    let billed = 0;
    let totalGuests = 0;
    let totalCap = 0;

    tables.forEach((t) => {
      totalCap += t.capacity;
      if (t.status === "available") available += 1;
      else if (t.status === "seated" || t.status === "served") {
        seated += 1;
        totalGuests += t.activeOrder?.guestCount || t.capacity;
      } else if (t.status === "billed") billed += 1;
    });

    const occupancyRate = total > 0 ? Math.round(((total - available) / total) * 100) : 0;

    return {
      totalTables: total,
      availableTables: available,
      occupiedTables: seated + billed,
      billedTables: billed,
      totalCapacity: totalCap,
      currentGuests: totalGuests,
      occupancyRate,
    };
  }, [tables]);

  // 5. Mutations

  // Create Table Mutation
  const createTableMutation = useMutation({
    mutationFn: async (tableData: {
      name: string;
      capacity: number;
      section?: string;
    }) => {
      if (!restaurantId) throw new Error("No restaurant ID");

      const { data, error } = await supabase
        .from("restaurant_tables")
        .insert([
          {
            restaurant_id: restaurantId,
            name: tableData.name.trim().replace(/\s+/g, " "),
            capacity: tableData.capacity,
            status: "available",
          },
        ])
        .select()
        .single();

      if (error) throw error;
      return data;
    },
    onSuccess: () => {
      toast({ title: "Table Added", description: "New table created successfully." });
      queryClient.invalidateQueries({ queryKey: ["floor-tables", restaurantId] });
      queryClient.invalidateQueries({ queryKey: ["tables"] });
    },
  });

  // Update Table Mutation (Name, Capacity, Status)
  const updateTableMutation = useMutation({
    mutationFn: async ({
      id,
      name,
      capacity,
      status,
    }: {
      id: string;
      name?: string;
      capacity?: number;
      status?: TableOccupancyStatus;
      section?: string;
    }) => {
      const updatePayload: Record<string, any> = {
        updated_at: new Date().toISOString(),
      };
      if (name !== undefined) updatePayload.name = name.trim().replace(/\s+/g, " ");
      if (capacity !== undefined) updatePayload.capacity = capacity;
      if (status !== undefined) updatePayload.status = status;

      const { error } = await supabase
        .from("restaurant_tables")
        .update(updatePayload)
        .eq("id", id);

      if (error) throw error;
    },
    onSuccess: () => {
      toast({ title: "Table Updated", description: "Table details updated successfully." });
      queryClient.invalidateQueries({ queryKey: ["floor-tables", restaurantId] });
      queryClient.invalidateQueries({ queryKey: ["tables"] });
    },
    onError: (err: any) => {
      toast({ title: "Update Failed", description: err.message, variant: "destructive" });
    },
  });

  // Delete Table Mutation
  const deleteTableMutation = useMutation({
    mutationFn: async (tableId: string) => {
      const { error } = await supabase.from("restaurant_tables").delete().eq("id", tableId);
      if (error) throw error;
    },
    onSuccess: () => {
      toast({ title: "Table Deleted", description: "Table removed successfully." });
      queryClient.invalidateQueries({ queryKey: ["floor-tables", restaurantId] });
      queryClient.invalidateQueries({ queryKey: ["tables"] });
      queryClient.invalidateQueries({ queryKey: ["qsr-tables", restaurantId] });
      setSelectedTableId(null);
    },
  });

  // Seat Guests / Change Status Mutation
  const setTableStatusMutation = useMutation({
    mutationFn: async ({ tableId, status }: { tableId: string; status: TableOccupancyStatus }) => {
      const { error } = await supabase
        .from("restaurant_tables")
        .update({ status, updated_at: new Date().toISOString() })
        .eq("id", tableId);
      if (error) throw error;
    },
    onSuccess: (_, vars) => {
      toast({ title: "Table Status Updated", description: `Marked as ${vars.status.toUpperCase()}` });
      queryClient.invalidateQueries({ queryKey: ["floor-tables", restaurantId] });
      queryClient.invalidateQueries({ queryKey: ["tables"] });
      queryClient.invalidateQueries({ queryKey: ["qsr-tables", restaurantId] });
    },
  });

  // Transfer / Merge / Swap Table Mutation (atomic across orders, kitchen_orders, QR sessions & reservations)
  const transferTableMutation = useMutation({
    mutationFn: async ({
      fromTable,
      toTable,
      mode = "shift",
      vacatedStatus = "available",
      reason,
      printSlip,
    }: TableTransferConfirmParams<FloorTable>) => {
      if (!restaurantId) throw new Error("No restaurant ID");
      return shiftTable({
        restaurantId,
        fromTableId: fromTable.id,
        fromTableName: fromTable.name,
        toTableId: toTable.id,
        toTableName: toTable.name,
        mode,
        vacatedStatus,
        kitchenOrderId: (fromTable.activeOrder as any)?.kitchenOrderId || null,
        reason,
        printSlip,
        forceBrowserPrint: Boolean(printSlip),
        itemsCount: fromTable.activeOrder?.items?.length,
      });
    },
    onSuccess: (result, vars) => {
      const actionLabel =
        result.mode === "merge"
          ? "Merged"
          : result.mode === "swap"
            ? "Swapped"
            : "Shifted";
      toast({
        title: `Table ${actionLabel}!`,
        description: result.offlineQueued
          ? `Queued ${vars.fromTable.name} → ${vars.toTable.name} for sync.`
          : `${vars.fromTable.name} → ${vars.toTable.name} updated across POS, KDS & QR.`,
      });
      queryClient.invalidateQueries({ queryKey: ["floor-tables", restaurantId] });
      queryClient.invalidateQueries({ queryKey: ["active-table-orders", restaurantId] });
      queryClient.invalidateQueries({ queryKey: ["qsr-tables", restaurantId] });
      queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
      queryClient.invalidateQueries({ queryKey: ["active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["qs-active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["all-orders"] });
      setSelectedTableId(null);
    },
    onError: (err: any) => {
      toast({
        title: "Table Shift Failed",
        description: err?.message || "Could not shift table.",
        variant: "destructive",
      });
    },
  });

  // Fire Next Course Mutation (Sends trigger to Kitchen KDS)
  const fireCourseMutation = useMutation({
    mutationFn: async ({
      orderId,
      courseName,
      tableName,
    }: {
      orderId: string;
      courseName: "Mains" | "Dessert" | "Starters";
      tableName: string;
    }) => {
      if (!restaurantId) throw new Error("No restaurant ID");

      // Insert kitchen alert / priority KOT
      await supabase.from("kitchen_orders").insert([
        {
          restaurant_id: restaurantId,
          order_id: orderId,
          source: `FIRE ${courseName.toUpperCase()}`,
          status: "preparing",
          priority: "rush",
          items: [{ name: `🔥 FIRE ${courseName.toUpperCase()} for Table ${tableName}`, quantity: 1 }],
        },
      ]);
    },
    onSuccess: (_, vars) => {
      toast({
        title: `🔥 Course Fired: ${vars.courseName}`,
        description: `Kitchen alert sent for Table ${vars.tableName}.`,
      });
    },
  });

  // Split Bill Settlement Mutation
  const settleSplitBillMutation = useMutation({
    mutationFn: async ({
      orderId,
      tableId,
      checks,
    }: {
      orderId: string;
      tableId: string;
      checks: SplitCheck[];
    }) => {
      // 1. Record split payments in orders
      const splitPayload = checks.map((c) => ({
        method: c.paymentMethod,
        amount: c.totalAmount,
        guest_name: c.guestName,
        paid_at: new Date().toISOString(),
      }));

      await supabase
        .from("orders")
        .update({
          status: "completed",
          payment_status: "paid",
          payment_method: "split",
          split_payments: splitPayload,
          updated_at: new Date().toISOString(),
        })
        .eq("id", orderId);

      // 2. Free the table
      await supabase
        .from("restaurant_tables")
        .update({ status: "available", updated_at: new Date().toISOString() })
        .eq("id", tableId);
    },
    onSuccess: () => {
      toast({
        title: "Split Bill Settled! 💳",
        description: "All sub-checks collected and table is now available.",
      });
      queryClient.invalidateQueries({ queryKey: ["floor-tables", restaurantId] });
      queryClient.invalidateQueries({ queryKey: ["active-table-orders", restaurantId] });
      setSelectedTableId(null);
    },
  });

  return {
    tables: sectionTables,
    allTables: tables,
    sections: DEFAULT_SECTIONS,
    activeSection,
    setActiveSection,
    selectedTable,
    selectedTableId,
    setSelectedTableId,
    stats: floorStats,
    isLoading: isLoadingTables,
    createTable: createTableMutation.mutate,
    updateTable: updateTableMutation.mutate,
    deleteTable: deleteTableMutation.mutate,
    setTableStatus: setTableStatusMutation.mutate,
    transferTable: transferTableMutation.mutateAsync,
    isTransferringTable: transferTableMutation.isPending,
    fireCourse: fireCourseMutation.mutate,
    settleSplitBill: settleSplitBillMutation.mutate,
    isSettlingBill: settleSplitBillMutation.isPending,
  };
}
