import { useState, useEffect, useCallback, useRef } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import {
  Volume2,
  VolumeX,
  Filter,
  Maximize2,
  ChefHat,
  RefreshCw,
  AlertTriangle,
  LayoutGrid,
  List,
  Tv,
  Zap,
  Bell,
  BellOff,
  ClipboardList,
  Undo2,
} from "lucide-react";
import { Button } from "@/components/ui/button";
import HelpProvider from "@/components/Help/HelpProvider";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import OrderTicket from "./OrderTicket";
import OrdersColumn from "./OrdersColumn";
import DateFilter from "./DateFilter";
import { useKitchenSounds, SUPPORTED_LANGUAGES } from "@/hooks/useKitchenSounds";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useIsMobile } from "@/hooks/use-mobile";
import { Quick86Modal } from "@/components/Menu/Quick86Modal";
import { use86Cascade } from "@/hooks/use86Cascade";
import { useOnlineDelivery } from "@/hooks/useOnlineDelivery";
import { useFeatureGate } from "@/hooks/useFeatureGate";
import { KitchenVoiceSettings } from "./KitchenVoiceSettings";
import { KitchenLoadGauge } from "./KitchenLoadGauge";
import { Languages, Mic } from "lucide-react";
import {
  startOfDay,
  endOfDay,
  subDays,
  startOfMonth,
  endOfMonth,
  differenceInMinutes,
} from "date-fns";

// Enhanced KitchenOrder interface with all new fields
export interface KitchenOrder {
  id: string;
  source: string;
  status: "new" | "preparing" | "ready" | "bumped" | "completed";
  created_at: string;
  priority: "normal" | "rush" | "vip";
  station?: string;
  estimated_prep_time?: number;
  started_at?: string;
  completed_at?: string;
  bumped_at?: string;
  customer_name?: string;
  server_name?: string;
  order_type?: "dine_in" | "takeaway" | "delivery" | "room_service";
  items: {
    name: string;
    quantity: number;
    notes?: string[];
    has_allergy?: boolean;
    priority?: "first" | "normal" | "last";
    is_addition?: boolean;
    parent_order_number?: string | number;
  }[];
  item_completion_status?: boolean[];
}

// Station options for filtering
const STATION_OPTIONS = [
  { value: "all", label: "All Stations" },
  { value: "grill", label: "Grill" },
  { value: "fryer", label: "Fryer" },
  { value: "salad", label: "Salad & Cold" },
  { value: "drinks", label: "Drinks" },
  { value: "dessert", label: "Dessert" },
  { value: "expo", label: "Expo" },
];

// Page size for pagination
const PAGE_SIZE = 50;

// Time threshold in minutes to flag late orders
const LATE_ORDER_THRESHOLD = 15;

const KitchenDisplay = () => {
  const { restaurantName } = useRestaurantId();
  const [orders, setOrders] = useState<KitchenOrder[]>([]);
  const {
    isAudioEnabled,
    isVoiceEnabled,
    isOverdueAlertEnabled,
    selectedLanguage,
    setLanguage,
    enableAudio,
    disableAudio,
    setOverdueAlertEnabled,
    playNewOrder,
    playModified,
    playRushOrder,
    playReadyChime,
    playOverdueAlert,
    speakOrder,
  } = useKitchenSounds();
  const [dateFilter, setDateFilter] = useState("today");
  const [stationFilter, setStationFilter] = useState("all");
  const [isFullscreen, setIsFullscreen] = useState(false);
  const [isLoading, setIsLoading] = useState(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [channelStatus, setChannelStatus] = useState<
    "connected" | "reconnecting" | "disconnected"
  >("reconnecting");
  const lastWakeRefreshRef = useRef<number>(Date.now());
  const fetchOrdersRef = useRef<(resetPage?: boolean) => Promise<void>>(
    async () => {},
  );
  const stationFilterRef = useRef(stationFilter);
  const dateFilterRef = useRef(dateFilter);
  useEffect(() => {
    stationFilterRef.current = stationFilter;
    dateFilterRef.current = dateFilter;
  }, [stationFilter, dateFilter]);
  const [page, setPage] = useState(0);
  const [hasMore, setHasMore] = useState(true);
  const [restaurantId, setRestaurantId] = useState<string | null>(null);
  const [viewMode, setViewMode] = useState<"detailed" | "compact">("detailed");
  const [expandedOrders, setExpandedOrders] = useState<Set<string>>(new Set());
  const [showAllDayPrep, setShowAllDayPrep] = useState(false);
  const [lastBumpedOrder, setLastBumpedOrder] = useState<KitchenOrder | null>(null);
  const [show86Modal, setShow86Modal] = useState(false);
  const [showVoiceSettings, setShowVoiceSettings] = useState(false);
  const { unavailableCount } = use86Cascade();
  const { isOnlineDeliveryEnabled } = useOnlineDelivery();
  const { isLocked: is86LiveLocked } = useFeatureGate("aggregators.live_86");
  const { isLocked: is86MenuSyncLocked } = useFeatureGate("aggregators.menu_sync");
  const canShow86Button = isOnlineDeliveryEnabled && (!is86LiveLocked || !is86MenuSyncLocked);
  const { toast } = useToast();
  const queryClient = useQueryClient();

  // Transform raw order data to KitchenOrder type
  const transformOrderData = useCallback((order: any): KitchenOrder => {
    const itemsArray = Array.isArray(order.items) ? order.items : [];
    const itemCompletionStatus = Array.isArray(order.item_completion_status)
      ? order.item_completion_status
      : new Array(itemsArray.length).fill(false);

    const transformedItems = itemsArray.map((item: any, idx: number) => ({
      name: typeof item.name === "string" ? item.name : "Unknown Item",
      quantity: typeof item.quantity === "number" ? item.quantity : 1,
      notes: Array.isArray(item.notes) ? item.notes : undefined,
      priority: item.priority || "normal",
      is_addition: !!item.is_addition,
      parent_order_number: item.parent_order_number,
      has_allergy:
        item.has_allergy ||
        (Array.isArray(item.notes) &&
          item.notes.some((note: string) =>
            /allerg|gluten|dairy|nut|vegan|vegetarian/i.test(note),
          )),
    }));

    let displaySource = order.source;
    if (displaySource && displaySource.toLowerCase() === "qr") {
      displaySource = order.table_number
        ? `Table ${order.table_number} (QR)`
        : "QR Order";
    }

    return {
      id: order.id,
      source: displaySource,
      status: order.status as KitchenOrder["status"],
      created_at: order.created_at,
      priority: (order.priority as KitchenOrder["priority"]) || "normal",
      station: order.station,
      estimated_prep_time: order.estimated_prep_time,
      started_at: order.started_at,
      completed_at: order.completed_at,
      bumped_at: order.bumped_at,
      customer_name: order.customer_name,
      server_name: order.server_name,
      order_type: order.order_type,
      items: transformedItems,
      item_completion_status: itemCompletionStatus,
    };
  }, []);

  // Fetch restaurant ID on mount (with explicit error/retry state)
  const fetchRestaurantId = useCallback(async () => {
    setIsLoading(true);
    try {
      const {
        data: { user },
        error: userError,
      } = await supabase.auth.getUser();
      if (userError) throw userError;
      if (!user) {
        setLoadError(null);
        return;
      }

      const { data: profile, error: profileError } = await supabase
        .from("profiles")
        .select("restaurant_id")
        .eq("id", user.id)
        .maybeSingle();
      if (profileError) throw profileError;

      if (!profile?.restaurant_id) {
        throw new Error("No restaurant associated with this account");
      }
      setLoadError(null);
      setRestaurantId(profile.restaurant_id);
    } catch (error) {
      console.error("Error fetching restaurant ID:", error);
      setLoadError("Unable to load kitchen orders. Please retry.");
      toast({
        variant: "destructive",
        title: "Connection Error",
        description: "Could not load kitchen session. Tap Retry.",
      });
    } finally {
      setIsLoading(false);
    }
  }, [toast]);

  useEffect(() => {
    void fetchRestaurantId();
  }, [fetchRestaurantId]);

  // Fetch orders with server-side filtering and pagination
  const fetchOrders = useCallback(
    async (resetPage = false) => {
      if (!restaurantId) return;

      setIsLoading(true);
      const currentPage = resetPage ? 0 : page;

      try {
        let query = supabase
          .from("kitchen_orders")
          .select("*")
          .eq("restaurant_id", restaurantId)
          .not("source", "ilike", "QuickServe%") // Food truck orders use QS Active Orders, not KDS
          .is("bumped_at", null) // Exclude bumped orders
          .order("priority", { ascending: true }) // VIP first, then rush, then normal (alphabetically vip < rush < normal is false, so we use custom)
          .order("created_at", { ascending: false })
          .range(currentPage * PAGE_SIZE, (currentPage + 1) * PAGE_SIZE - 1);

        const today = new Date();

        // Apply date filters
        switch (dateFilter) {
          case "today":
            query = query
              .gte("created_at", startOfDay(today).toISOString())
              .lte("created_at", endOfDay(today).toISOString());
            break;
          case "yesterday":
            const yesterday = subDays(today, 1);
            query = query
              .gte("created_at", startOfDay(yesterday).toISOString())
              .lte("created_at", endOfDay(yesterday).toISOString());
            break;
          case "last7days":
            query = query
              .gte("created_at", startOfDay(subDays(today, 6)).toISOString())
              .lte("created_at", endOfDay(today).toISOString());
            break;
          case "thisMonth":
            query = query
              .gte("created_at", startOfMonth(today).toISOString())
              .lte("created_at", endOfMonth(today).toISOString());
            break;
        }

        // Apply station filter
        if (stationFilter !== "all") {
          query = query.eq("station", stationFilter);
        }

        const { data, error } = await query;

        if (error) throw error;

        if (data) {
          const typedOrders = data.map(transformOrderData);

          // Sort by priority (vip > rush > normal) then by created_at
          const sortedOrders = typedOrders.sort((a, b) => {
            const priorityOrder = { vip: 0, rush: 1, normal: 2 };
            const priorityDiff =
              priorityOrder[a.priority] - priorityOrder[b.priority];
            if (priorityDiff !== 0) return priorityDiff;
            return (
              new Date(b.created_at).getTime() -
              new Date(a.created_at).getTime()
            );
          });

          if (resetPage) {
            setOrders(sortedOrders);
            setPage(0);
          } else {
            setOrders((prev) =>
              currentPage === 0 ? sortedOrders : [...prev, ...sortedOrders],
            );
          }

          setHasMore(data.length === PAGE_SIZE);
        }
        setLoadError(null);
        lastWakeRefreshRef.current = Date.now();
      } catch (error) {
        console.error("Error fetching orders:", error);
        setLoadError("Failed to fetch orders. Please retry.");
        toast({
          variant: "destructive",
          title: "Error",
          description: "Failed to fetch orders",
        });
      } finally {
        setIsLoading(false);
      }
    },
    [restaurantId, dateFilter, stationFilter, page, transformOrderData, toast],
  );
  fetchOrdersRef.current = fetchOrders;

  // Re-fetch when filters change
  useEffect(() => {
    if (restaurantId) {
      fetchOrders(true);
    }
  }, [restaurantId, dateFilter, stationFilter]);

  // Helper function to check if an order falls within the current date filter
  const isWithinDateFilter = useCallback(
    (orderCreatedAt: string): boolean => {
      const orderDate = new Date(orderCreatedAt);
      const today = new Date();

      switch (dateFilter) {
        case "today":
          return orderDate >= startOfDay(today) && orderDate <= endOfDay(today);
        case "yesterday":
          const yesterday = subDays(today, 1);
          return (
            orderDate >= startOfDay(yesterday) &&
            orderDate <= endOfDay(yesterday)
          );
        case "last7days":
          return (
            orderDate >= startOfDay(subDays(today, 6)) &&
            orderDate <= endOfDay(today)
          );
        case "thisMonth":
          return (
            orderDate >= startOfMonth(today) && orderDate <= endOfMonth(today)
          );
        case "all":
          return true;
        default:
          return true;
      }
    },
    [dateFilter],
  );

  // Subscribe to real-time updates with restaurant_id filter + reconnect/wake recovery
  useEffect(() => {
    if (!restaurantId) return;

    let isCancelled = false;
    let channel: ReturnType<typeof supabase.channel> | null = null;
    let resubscribeTimer: ReturnType<typeof setTimeout> | null = null;
    let resubscribeAttempt = 0;
    let hasSubscribedOnce = false;
    const WAKE_STALE_MS = 60_000;

    const clearResubscribeTimer = () => {
      if (resubscribeTimer !== null) {
        clearTimeout(resubscribeTimer);
        resubscribeTimer = null;
      }
    };

    const scheduleResubscribe = () => {
      if (isCancelled || resubscribeTimer !== null) return;
      const staleChannel = channel;
      channel = null;
      if (staleChannel) {
        void supabase.removeChannel(staleChannel);
      }
      setChannelStatus("reconnecting");
      resubscribeAttempt += 1;
      const delayMs = Math.min(1000 * Math.pow(2, resubscribeAttempt - 1), 15000);
      resubscribeTimer = setTimeout(() => {
        resubscribeTimer = null;
        if (!isCancelled) {
          setupChannel();
        }
      }, delayMs);
    };

    const setupChannel = () => {
      if (isCancelled || channel) return;
      const thisChannel = supabase.channel(`kitchen-orders-${restaurantId}`);
      channel = thisChannel;
      thisChannel
        .on(
          "postgres_changes",
          {
            event: "*",
            schema: "public",
            table: "kitchen_orders",
            filter: `restaurant_id=eq.${restaurantId}`,
          },
          (payload) => {
            if (isCancelled || thisChannel !== channel) return;
            const isQuickServeTicket = (source: unknown) =>
              typeof source === "string" &&
              source.toLowerCase().startsWith("quickserve");

            if (payload.eventType === "INSERT") {
              const newOrderData = payload.new;

              if (isQuickServeTicket(newOrderData.source)) {
                return;
              }

              // Check if the new order falls within current date filter
              if (!isWithinDateFilter(newOrderData.created_at)) {
                return;
              }

              // Check station filter
              if (
                stationFilter !== "all" &&
                newOrderData.station !== stationFilter
              ) {
                return;
              }

              const newOrder = transformOrderData(newOrderData);

              setOrders((prev) => {
                const updated = [newOrder, ...prev];
                // Re-sort by priority
                return updated.sort((a, b) => {
                  const priorityOrder = { vip: 0, rush: 1, normal: 2 };
                  const priorityDiff =
                    priorityOrder[a.priority] - priorityOrder[b.priority];
                  if (priorityDiff !== 0) return priorityDiff;
                  return (
                    new Date(b.created_at).getTime() -
                    new Date(a.created_at).getTime()
                  );
                });
              });

              // Speak vernacular voice order call
              speakOrder({
                source: newOrder.source,
                orderType: newOrder.order_type,
                items: newOrder.items,
                isRush: newOrder.priority === "vip" || newOrder.priority === "rush",
              });

              toast({
                title:
                  newOrder.priority === "vip"
                    ? "🌟 VIP Order!"
                    : newOrder.priority === "rush"
                      ? "🔥 RUSH Order!"
                      : "New Order",
                description: `Order from ${newOrder.source}${
                  newOrder.customer_name ? ` - ${newOrder.customer_name}` : ""
                }`,
              });
            } else if (payload.eventType === "UPDATE") {
              const updatedOrderData = payload.new;

              if (isQuickServeTicket(updatedOrderData.source)) {
                setOrders((prev) =>
                  prev.filter((order) => order.id !== updatedOrderData.id),
                );
                return;
              }

              // If order was bumped, remove from list
              if (updatedOrderData.bumped_at) {
                setOrders((prev) =>
                  prev.filter((order) => order.id !== updatedOrderData.id),
                );
                return;
              }

              // Check if the updated order now falls within current date filter
              const nowWithinDateFilter = isWithinDateFilter(
                updatedOrderData.created_at,
              );

              // Check station filter
              const matchesStationFilter =
                stationFilter === "all" ||
                updatedOrderData.station === stationFilter;

              const updatedOrder = transformOrderData(updatedOrderData);

              let itemsChanged = false;

              setOrders((prev) => {
                const existingIndex = prev.findIndex(
                  (order) => order.id === updatedOrder.id,
                );

                if (existingIndex >= 0) {
                  const oldOrder = prev[existingIndex];
                  itemsChanged = JSON.stringify(oldOrder.items) !== JSON.stringify(updatedOrder.items);
                }

                if (nowWithinDateFilter && matchesStationFilter) {
                  if (existingIndex >= 0) {
                    // Order exists, update it
                    const updated = [...prev];
                    updated[existingIndex] = updatedOrder;
                    return updated;
                  } else {
                    // Order doesn't exist but now matches filters, add it (e.g., created_at was updated to today)
                    const updated = [updatedOrder, ...prev];
                    // Re-sort by priority
                    return updated.sort((a, b) => {
                      const priorityOrder = { vip: 0, rush: 1, normal: 2 };
                      const priorityDiff =
                        priorityOrder[a.priority] - priorityOrder[b.priority];
                      if (priorityDiff !== 0) return priorityDiff;
                      return (
                        new Date(b.created_at).getTime() -
                        new Date(a.created_at).getTime()
                      );
                    });
                  }
                } else {
                  // Order no longer matches filters, remove if present
                  if (existingIndex >= 0) {
                    return prev.filter((order) => order.id !== updatedOrder.id);
                  }
                  return prev;
                }
              });

              // Play notification on item modifications or status refreshes
              if (itemsChanged) {
                if (updatedOrder.priority === "vip" || updatedOrder.priority === "rush") {
                  playRushOrder();
                } else {
                  playModified();
                }
                toast({
                  title: "Order Items Modified",
                  description: `Items for ${updatedOrder.source} have been updated`,
                });
              } else if (
                updatedOrderData.status === "new" &&
                nowWithinDateFilter &&
                matchesStationFilter
              ) {
                if (updatedOrder.priority === "vip" || updatedOrder.priority === "rush") {
                  playRushOrder();
                } else {
                  playNewOrder();
                }
                toast({
                  title: "Order Updated",
                  description: `Order from ${updatedOrder.source} status is updated`,
                });
              }
            } else if (payload.eventType === "DELETE") {
              const deletedId = payload.old.id;
              setOrders((prev) => prev.filter((order) => order.id !== deletedId));
            }
          },
        )
        .subscribe((status) => {
          if (isCancelled || thisChannel !== channel) return;
          if (status === "SUBSCRIBED") {
            resubscribeAttempt = 0;
            clearResubscribeTimer();
            setChannelStatus("connected");
            if (hasSubscribedOnce) {
              void fetchOrdersRef.current(true);
            }
            hasSubscribedOnce = true;
          } else if (
            status === "CHANNEL_ERROR" ||
            status === "TIMED_OUT" ||
            status === "CLOSED"
          ) {
            setChannelStatus("disconnected");
            scheduleResubscribe();
          }
        });
    };

    const handleWake = (force = false) => {
      if (isCancelled) return;
      const channelDisconnected =
        !channel || (channel.state !== "joined" && channel.state !== "joining");
      if (
        force ||
        channelDisconnected ||
        Date.now() - lastWakeRefreshRef.current >= WAKE_STALE_MS
      ) {
        if (channelDisconnected) {
          clearResubscribeTimer();
          const staleChannel = channel;
          channel = null;
          if (staleChannel) {
            void supabase.removeChannel(staleChannel);
          }
          setupChannel();
        }
        void fetchOrdersRef.current(true);
      }
    };
    const onVisibilityChange = () => {
      if (document.visibilityState === "visible") handleWake(false);
    };
    const onFocus = () => handleWake(false);
    const onOnline = () => handleWake(true);
    const onAppWake = () => handleWake(false);

    setupChannel();
    document.addEventListener("visibilitychange", onVisibilityChange);
    window.addEventListener("focus", onFocus);
    window.addEventListener("online", onOnline);
    window.addEventListener("app:wake", onAppWake);

    return () => {
      isCancelled = true;
      clearResubscribeTimer();
      document.removeEventListener("visibilitychange", onVisibilityChange);
      window.removeEventListener("focus", onFocus);
      window.removeEventListener("online", onOnline);
      window.removeEventListener("app:wake", onAppWake);
      if (channel) {
        void supabase.removeChannel(channel);
      }
    };
  }, [
    restaurantId,
    toast,
    dateFilter,
    stationFilter,
    isWithinDateFilter,
    transformOrderData,
    playNewOrder,
    playModified,
    playRushOrder,
  ]);

  // Handle status update with time tracking
  const handleStatusUpdate = async (
    orderId: string,
    newStatus: KitchenOrder["status"],
  ) => {
    try {
      const updateData: any = { status: newStatus };

      // Add time tracking
      if (newStatus === "preparing") {
        updateData.started_at = new Date().toISOString();

        // Inventory deduction is non-blocking — edge fn uses SERVICE_ROLE_KEY, no auth header needed
        try {
          const { data: deductResult, error: deductError } =
            await supabase.functions.invoke("deduct-inventory-on-prep", {
              body: { order_id: orderId },
            });

          if (deductError) {
            console.warn("Inventory deduction error:", deductError.message);
            toast({
              variant: "destructive",
              title: "Inventory Warning",
              description: "Could not deduct inventory. Check stock levels.",
              duration: 5000,
            });
          } else if (deductResult && !deductResult.success && !deductResult.skipped) {
            const errorMessage = deductResult.errors
              ? deductResult.errors.join("\n")
              : deductResult.message || "Some ingredients could not be deducted";
            toast({
              variant: "destructive",
              title: deductResult.warning ? "Inventory Notice" : "Inventory Warning",
              description: errorMessage,
              duration: 8000,
            });
          }
        } catch (inventoryError) {
          console.error("Inventory deduction failed:", inventoryError);
          toast({
            variant: "destructive",
            title: "Inventory Warning",
            description: "Inventory deduction failed, but order will proceed.",
            duration: 5000,
          });
        }
      } else if (newStatus === "ready") {
        updateData.completed_at = new Date().toISOString();
      }

      // Fetch order_id FIRST to avoid circular trigger issues with .select() after update
      const { data: existingOrder } = await supabase
        .from("kitchen_orders")
        .select("order_id")
        .eq("id", orderId)
        .maybeSingle();

      // Update kitchen order status WITHOUT select to avoid triggering circular database triggers
      const { error: kitchenError } = await supabase
        .from("kitchen_orders")
        .update(updateData)
        .eq("id", orderId);

      if (kitchenError) throw kitchenError;

      // Also update the corresponding order status in orders table
      if (existingOrder?.order_id) {
        let orderStatus = "pending";
        if (newStatus === "preparing") orderStatus = "preparing";
        if (newStatus === "ready") orderStatus = "ready";
        if (newStatus === "completed") orderStatus = "completed";

        await supabase
          .from("orders")
          .update({ status: orderStatus, updated_at: new Date().toISOString() })
          .eq("id", existingOrder.order_id);
      }

      queryClient.invalidateQueries({ queryKey: ["all-orders"] });
      queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
      queryClient.invalidateQueries({ queryKey: ["active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["qs-active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["orders"] });
      queryClient.invalidateQueries({ queryKey: ["dashboard-orders"] });

      // Optimistic UI update - immediately move the order in local state
      setOrders((prev) =>
        prev.map((o) =>
          o.id === orderId
            ? {
                ...o,
                status: newStatus,
                ...(newStatus === "preparing"
                  ? { started_at: updateData.started_at }
                  : {}),
                ...(newStatus === "ready"
                  ? { completed_at: updateData.completed_at }
                  : {}),
              }
            : o,
        ),
      );

      toast({
        title: "Status Updated",
        description: `Order marked as ${newStatus}${
          newStatus === "preparing" ? " - Inventory updated" : ""
        }`,
      });
    } catch (error) {
      console.error("Error updating status:", error);
      toast({
        variant: "destructive",
        title: "Error",
        description:
          error instanceof Error
            ? error.message
            : "Failed to update order status",
      });
    }
  };

  // Handle bumping (archiving) an order
  const handleBumpOrder = async (orderId: string) => {
    try {
      const { data: existingOrder } = await supabase
        .from("kitchen_orders")
        .select("order_id")
        .eq("id", orderId)
        .maybeSingle();

      const { error } = await supabase
        .from("kitchen_orders")
        .update({ bumped_at: new Date().toISOString(), status: "completed" })
        .eq("id", orderId);

      if (error) throw error;

      // Sync status to orders table only when no sibling ticket remains active/ready
      if (existingOrder?.order_id) {
        const { data: siblings } = await supabase
          .from("kitchen_orders")
          .select("id, status, bumped_at")
          .eq("order_id", existingOrder.order_id);
        const activeSiblings = (siblings || []).filter(
          (s: any) =>
            s.id !== orderId &&
            !s.bumped_at &&
            ["new", "pending", "cooking", "preparing", "ready"].includes(
              String(s.status || "").toLowerCase(),
            ),
        );
        if (activeSiblings.length === 0) {
          await supabase
            .from("orders")
            .update({ status: "completed", updated_at: new Date().toISOString() })
            .eq("id", existingOrder.order_id);
        }
      }

      // Capture bumped ticket for 1-tap Undo Bump
      const bumpedTicket = orders.find((o) => o.id === orderId) || null;
      if (bumpedTicket) setLastBumpedOrder(bumpedTicket);

      // Optimistically remove from UI (realtime will also handle this)
      setOrders((prev) => prev.filter((order) => order.id !== orderId));

      queryClient.invalidateQueries({ queryKey: ["all-orders"] });
      queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
      queryClient.invalidateQueries({ queryKey: ["active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["qs-active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["orders"] });
      queryClient.invalidateQueries({ queryKey: ["dashboard-orders"] });

      toast({
        title: "Order Bumped",
        description: "Order archived. Use Undo Bump to restore.",
      });
    } catch (error) {
      console.error("Error bumping order:", error);
      toast({
        variant: "destructive",
        title: "Error",
        description: "Failed to bump order",
      });
    }
  };

  // Undo last bump (checks parent/siblings, errors, latest filters & preserves newer edits)
  const handleUndoBump = async () => {
    const prevOrder = lastBumpedOrder;
    if (!prevOrder) return;
    try {
      const { data: existingOrder, error: lookupError } = await supabase
        .from("kitchen_orders")
        .select("order_id")
        .eq("id", prevOrder.id)
        .maybeSingle();
      if (lookupError) throw lookupError;

      const { error } = await supabase
        .from("kitchen_orders")
        .update({ bumped_at: null, status: "ready" })
        .eq("id", prevOrder.id);
      if (error) throw error;

      if (existingOrder?.order_id) {
        // Set parent to ready only when no active sibling ticket is still cooking/new
        const { data: siblings, error: siblingErr } = await supabase
          .from("kitchen_orders")
          .select("id, status, bumped_at")
          .eq("order_id", existingOrder.order_id);
        if (siblingErr) throw siblingErr;

        const hasCookingSibling = (siblings || []).some(
          (s: any) =>
            s.id !== prevOrder.id &&
            !s.bumped_at &&
            ["new", "pending", "cooking", "preparing"].includes(
              String(s.status || "").toLowerCase(),
            ),
        );
        const nextParentStatus = hasCookingSibling ? "preparing" : "ready";
        const { error: parentErr } = await supabase
          .from("orders")
          .update({ status: nextParentStatus, updated_at: new Date().toISOString() })
          .eq("id", existingOrder.order_id);
        if (parentErr) throw parentErr;
      }

      // Fetch latest server row so newer item edits are preserved and latest filters apply
      const { data: freshRow } = await supabase
        .from("kitchen_orders")
        .select("*")
        .eq("id", prevOrder.id)
        .maybeSingle();

      const activeDate = dateFilterRef.current;
      const activeStation = stationFilterRef.current;
      const matchesDate = (iso?: string) => {
        if (!iso || activeDate === "all") return true;
        const d = new Date(iso);
        const now = new Date();
        if (activeDate === "today") return d >= startOfDay(now) && d <= endOfDay(now);
        if (activeDate === "yesterday") {
          const y = subDays(now, 1);
          return d >= startOfDay(y) && d <= endOfDay(y);
        }
        if (activeDate === "last7days") return d >= startOfDay(subDays(now, 6));
        if (activeDate === "thisMonth") return d >= startOfMonth(now) && d <= endOfMonth(now);
        return true;
      };

      if (
        freshRow &&
        matchesDate(freshRow.created_at) &&
        (activeStation === "all" || freshRow.station === activeStation)
      ) {
        const transformed = transformOrderData(freshRow);
        setOrders((prev) => {
          const merged = [
            transformed,
            ...prev.filter((o) => o.id !== transformed.id),
          ];
          const priorityOrder = { vip: 0, rush: 1, normal: 2 };
          return merged.sort((a, b) => {
            const pA = priorityOrder[a.priority as keyof typeof priorityOrder] ?? 2;
            const pB = priorityOrder[b.priority as keyof typeof priorityOrder] ?? 2;
            if (pA !== pB) return pA - pB;
            return new Date(b.created_at).getTime() - new Date(a.created_at).getTime();
          });
        });
      } else {
        void fetchOrdersRef.current(true);
      }

      setLastBumpedOrder((curr) => (curr === prevOrder ? null : curr));
      queryClient.invalidateQueries({ queryKey: ["all-orders"] });
      queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
      queryClient.invalidateQueries({ queryKey: ["active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["orders"] });

      toast({
        title: "Bump Undone",
        description: `${prevOrder.source} restored to Ready`,
      });
    } catch (error) {
      console.error("Error undoing bump:", error);
      toast({
        variant: "destructive",
        title: "Undo Failed",
        description: "Could not restore ticket to Ready",
      });
    }
  };

  // Handle item completion persistence
  const handleItemComplete = async (
    orderId: string,
    itemIndex: number,
    completed: boolean,
  ) => {
    try {
      const order = orders.find((o) => o.id === orderId);
      if (!order) return;

      const newCompletionStatus = [
        ...(order.item_completion_status ||
          new Array(order.items.length).fill(false)),
      ];
      newCompletionStatus[itemIndex] = completed;

      const { error } = await supabase
        .from("kitchen_orders")
        .update({ item_completion_status: newCompletionStatus })
        .eq("id", orderId);

      if (error) throw error;

      // Update local state
      setOrders((prev) =>
        prev.map((o) =>
          o.id === orderId
            ? { ...o, item_completion_status: newCompletionStatus }
            : o,
        ),
      );
    } catch (error) {
      console.error("Error updating item completion:", error);
      toast({
        variant: "destructive",
        title: "Error",
        description: "Failed to update item status. Please retry.",
      });
    }
  };

  // Handle item order update (DND)
  const handleUpdateItems = async (
    orderId: string,
    newItems: any[],
    newCompletionStatus: boolean[],
  ) => {
    try {
      const { error } = await supabase
        .from("kitchen_orders")
        .update({
          items: newItems,
          item_completion_status: newCompletionStatus,
        })
        .eq("id", orderId);

      if (error) throw error;

      // Update local state optimistically
      setOrders((prev) =>
        prev.map((o) =>
          o.id === orderId
            ? { ...o, items: newItems, item_completion_status: newCompletionStatus }
            : o,
        ),
      );
    } catch (error) {
      console.error("Error updating item order:", error);
      toast({
        variant: "destructive",
        title: "Error",
        description: "Failed to update item order",
      });
    }
  };

  // Handle priority change
  const handlePriorityChange = async (
    orderId: string,
    newPriority: KitchenOrder["priority"],
  ) => {
    try {
      const { data: existingOrder } = await supabase
        .from("kitchen_orders")
        .select("order_id")
        .eq("id", orderId)
        .maybeSingle();

      const { error } = await supabase
        .from("kitchen_orders")
        .update({ priority: newPriority })
        .eq("id", orderId);

      if (error) throw error;

      if (existingOrder?.order_id) {
        await supabase
          .from("orders")
          .update({ priority: newPriority, updated_at: new Date().toISOString() })
          .eq("id", existingOrder.order_id);
      }

      queryClient.invalidateQueries({ queryKey: ["all-orders"] });

      // Update local state and re-sort by priority
      setOrders((prev) => {
        const updated = prev.map((o) =>
          o.id === orderId ? { ...o, priority: newPriority } : o,
        );

        // Sort by priority: vip (0) -> rush (1) -> normal (2), then by created_at
        return updated.sort((a, b) => {
          const priorityOrder = { vip: 0, rush: 1, normal: 2 };
          const aPriority =
            priorityOrder[a.priority as keyof typeof priorityOrder] ?? 2;
          const bPriority =
            priorityOrder[b.priority as keyof typeof priorityOrder] ?? 2;

          if (aPriority !== bPriority) {
            return aPriority - bPriority;
          }

          // If same priority, sort by created_at (newest first)
          return (
            new Date(b.created_at).getTime() - new Date(a.created_at).getTime()
          );
        });
      });

      toast({
        title: "Priority Updated",
        description: `Order priority changed to ${newPriority.toUpperCase()}`,
      });
    } catch (error) {
      console.error("Error updating priority:", error);
      toast({
        variant: "destructive",
        title: "Error",
        description: "Failed to update order priority",
      });
    }
  };

  // Filter orders by status, excluding bumped
  const filterOrdersByStatus = (status: KitchenOrder["status"]) => {
    return orders.filter(
      (order) => order.status === status && !order.bumped_at,
    );
  };

  // Check if an order is late (exceeds threshold)
  const isOrderLate = (order: KitchenOrder): boolean => {
    if (order.status === "ready" || order.bumped_at) return false;
    const minutesSinceCreation = differenceInMinutes(
      new Date(),
      new Date(order.created_at),
    );
    return (
      minutesSinceCreation > (order.estimated_prep_time || LATE_ORDER_THRESHOLD)
    );
  };

  const toggleFullscreen = () => {
    if (!document.fullscreenElement) {
      document.documentElement.requestFullscreen();
      setIsFullscreen(true);
    } else {
      document.exitFullscreen();
      setIsFullscreen(false);
    }
  };

  const loadMore = () => {
    if (hasMore && !isLoading) {
      setPage((prev) => prev + 1);
      fetchOrders(false);
    }
  };

  const handleToggleExpand = (orderId: string) => {
    setExpandedOrders((prev) => {
      const newSet = new Set(prev);
      if (newSet.has(orderId)) {
        newSet.delete(orderId);
      } else {
        newSet.add(orderId);
      }
      return newSet;
    });
  };

  const isMobile = useIsMobile();
  const [mobileTab, setMobileTab] = useState<"new" | "preparing" | "ready" | "all" | "allday">("new");

  const totalOrders = orders.length;
  const newOrders = filterOrdersByStatus("new").length;
  const preparingOrders = filterOrdersByStatus("preparing").length;
  const readyOrders = filterOrdersByStatus("ready").length;
  const lateOrders = orders.filter(isOrderLate).length;

  // All-Day Batch Prep: aggregate unchecked item counts across active new/preparing tickets
  const allDayItems = (() => {
    const counts = new Map<string, number>();
    for (const order of orders) {
      if (order.bumped_at || (order.status !== "new" && order.status !== "preparing")) continue;
      order.items.forEach((item, idx) => {
        if (order.item_completion_status?.[idx]) return;
        counts.set(item.name, (counts.get(item.name) || 0) + (item.quantity || 1));
      });
    }
    return Array.from(counts.entries()).sort((a, b) => b[1] - a[1]);
  })();
  const allDayTotalQty = allDayItems.reduce((sum, [, qty]) => sum + qty, 0);
  const currentLang = SUPPORTED_LANGUAGES.find((l) => l.code === selectedLanguage) || SUPPORTED_LANGUAGES[0];

  // Periodic audio alert for delayed / overdue orders (>20 min) with mute support
  useEffect(() => {
    if (!isAudioEnabled || !isOverdueAlertEnabled) return;

    const overdueCheckInterval = setInterval(() => {
      const hasOverdueOrders = orders.some((order) => {
        if (order.status === "ready" || order.bumped_at) return false;
        const mins = differenceInMinutes(new Date(), new Date(order.created_at));
        return mins >= 20;
      });

      if (hasOverdueOrders) {
        playOverdueAlert();
      }
    }, 180000); // Check every 3 minutes

    return () => clearInterval(overdueCheckInterval);
  }, [orders, isAudioEnabled, isOverdueAlertEnabled, playOverdueAlert]);

  return (
    <div className="min-h-screen bg-[#f4f6fa] dark:bg-[#09111f] p-3 sm:p-5 pb-28 sm:pb-8">
      {isMobile ? (
        /* Mobile Top Bar — Swadeshi Navy/Orange */
        <div className="mb-3 bg-white dark:bg-[#101c31] border border-slate-200 dark:border-slate-700 rounded-2xl p-3 shadow-md">
          {/* Row 1: Brand / Title + Quick Action Icons */}
          <div className="flex items-center justify-between gap-2 mb-2.5">
            <div className="flex items-center gap-2 min-w-0">
              <div className="p-1.5 bg-gradient-to-br from-[#f97316] to-[#ea580c] rounded-xl text-white shadow-sm flex-shrink-0">
                <ChefHat className="h-4 w-4" />
              </div>
              <div className="min-w-0">
                <div className="flex items-center gap-1.5">
                  <h1 className="text-sm font-bold text-gray-900 dark:text-white truncate">
                    Kitchen Display System
                  </h1>
                  <span
                    className={`w-2 h-2 rounded-full flex-shrink-0 ${
                      channelStatus === "connected"
                        ? "bg-emerald-500 animate-pulse"
                        : channelStatus === "reconnecting"
                          ? "bg-amber-500 animate-pulse"
                          : "bg-rose-500"
                    }`}
                    title={
                      channelStatus === "connected"
                        ? "Live connection"
                        : channelStatus === "reconnecting"
                          ? "Reconnecting live feed"
                          : "Live feed disconnected"
                    }
                  />
                </div>
                <p className="text-[10px] text-gray-500 dark:text-gray-400 truncate">
                  Real-time order management dashboard
                </p>
              </div>
            </div>

            {/* Action icons */}
            <div className="flex items-center gap-1 flex-shrink-0">
              <Button
                variant="ghost"
                size="icon"
                onClick={() => isAudioEnabled ? disableAudio() : enableAudio()}
                className={`h-8 w-8 rounded-lg transition-all ${
                  isAudioEnabled
                    ? "bg-emerald-100 dark:bg-emerald-900/50 text-emerald-600 dark:text-emerald-400"
                    : "bg-gray-100 dark:bg-gray-700 text-gray-400"
                }`}
                title={isAudioEnabled ? "Mute kitchen alerts" : "Enable kitchen audio alerts"}
              >
                {isAudioEnabled ? <Volume2 className="h-4 w-4" /> : <VolumeX className="h-4 w-4" />}
              </Button>

              <Button
                variant="ghost"
                size="icon"
                onClick={() => setOverdueAlertEnabled(!isOverdueAlertEnabled)}
                disabled={!isAudioEnabled}
                className={`h-8 w-8 rounded-lg transition-all ${
                  isAudioEnabled && isOverdueAlertEnabled
                    ? "bg-amber-100 dark:bg-amber-900/50 text-amber-600 dark:text-amber-400"
                    : "bg-gray-100 dark:bg-gray-700 text-gray-400"
                }`}
                title={isOverdueAlertEnabled ? "Mute overdue order siren" : "Enable overdue order siren"}
              >
                {isAudioEnabled && isOverdueAlertEnabled ? <Bell className="h-4 w-4" /> : <BellOff className="h-4 w-4" />}
              </Button>

              <Button
                variant="ghost"
                size="icon"
                onClick={() => fetchOrders(true)}
                disabled={isLoading}
                className="h-8 w-8 rounded-lg bg-blue-100 dark:bg-blue-900/50 text-blue-600 dark:text-blue-400"
                title="Refresh orders"
              >
                <RefreshCw className={`h-4 w-4 ${isLoading ? "animate-spin" : ""}`} />
              </Button>

              {canShow86Button && (
                <Button
                  variant="ghost"
                  size="icon"
                  onClick={() => setShow86Modal(true)}
                  className={`h-8 w-8 rounded-lg ${
                    unavailableCount > 0
                      ? "bg-rose-100 dark:bg-rose-950/60 text-rose-600 animate-slow-pulse"
                      : "bg-gray-100 dark:bg-gray-700 text-gray-500"
                  }`}
                  title="1-Click 86 Out of Stock"
                >
                  <Zap className="h-4 w-4 fill-rose-600 text-rose-600" />
                </Button>
              )}

              <Button
                variant="ghost"
                size="icon"
                onClick={() => setViewMode(viewMode === "detailed" ? "compact" : "detailed")}
                className={`h-8 w-8 rounded-lg ${
                  viewMode === "compact"
                    ? "bg-purple-100 dark:bg-purple-900/50 text-purple-600 dark:text-purple-400"
                    : "bg-gray-100 dark:bg-gray-700 text-gray-600 dark:text-gray-400"
                }`}
                title={viewMode === "compact" ? "Detailed tickets" : "Compact tickets"}
              >
                {viewMode === "compact" ? <List className="h-4 w-4" /> : <LayoutGrid className="h-4 w-4" />}
              </Button>

              <Button
                variant="ghost"
                size="icon"
                onClick={() => setShowVoiceSettings(true)}
                className="h-8 w-8 rounded-lg bg-purple-100 dark:bg-purple-900/50 text-purple-600 dark:text-purple-300"
                title="Kitchen Voice Settings"
              >
                <Mic className="h-4 w-4" />
              </Button>

              <Button
                variant="ghost"
                size="icon"
                onClick={() => window.open("/kitchen-tv", "_blank")}
                className="h-8 w-8 rounded-lg bg-indigo-100 dark:bg-indigo-900/50 text-indigo-600 dark:text-indigo-400"
                title="Kitchen TV Mode"
              >
                <Tv className="h-4 w-4" />
              </Button>
            </div>
          </div>

          {/* Mobile Kitchen Load Gauge */}
          {isOnlineDeliveryEnabled && (
            <div className="mb-2.5">
              <KitchenLoadGauge compact />
            </div>
          )}

          {/* Row 2: Station Filter & Quick Date Filter */}
          <div className="flex items-center gap-2">
            <Select value={stationFilter} onValueChange={setStationFilter}>
              <SelectTrigger className="h-8 bg-gray-50 dark:bg-gray-800 border-gray-200 dark:border-gray-700 rounded-xl text-xs flex-1">
                <ChefHat className="w-3.5 h-3.5 mr-1 text-indigo-500" />
                <SelectValue placeholder="Station" />
              </SelectTrigger>
              <SelectContent>
                {STATION_OPTIONS.map((option) => (
                  <SelectItem key={option.value} value={option.value} className="text-xs">
                    {option.label}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>

            <div className="flex-1">
              <Select value={dateFilter} onValueChange={setDateFilter}>
                <SelectTrigger className="h-8 bg-gray-50 dark:bg-gray-800 border-gray-200 dark:border-gray-700 rounded-xl text-xs">
                  <SelectValue placeholder="Date Range" />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="today" className="text-xs">📅 Today</SelectItem>
                  <SelectItem value="yesterday" className="text-xs">Yesterday</SelectItem>
                  <SelectItem value="last7days" className="text-xs">Last 7 Days</SelectItem>
                  <SelectItem value="thisMonth" className="text-xs">This Month</SelectItem>
                  <SelectItem value="all" className="text-xs">All Time</SelectItem>
                </SelectContent>
              </Select>
            </div>
          </div>

          {/* Row 3: Status Segmented Control Tabs w/ All-Day Prep */}
          <div className="flex items-center gap-1.5 mt-2.5 overflow-x-auto pb-0.5 p-1 bg-slate-100 dark:bg-[#09111f] rounded-2xl border border-slate-200 dark:border-slate-700">
            <button
              type="button"
              onClick={() => setMobileTab("new")}
              className={`flex-1 min-w-[60px] py-1.5 px-1.5 rounded-xl text-[11px] font-bold transition-all flex flex-col items-center gap-0.5 ${
                mobileTab === "new"
                  ? "bg-gradient-to-r from-[#f97316] to-[#ea580c] text-white shadow-sm"
                  : "text-[#ea580c] dark:text-orange-400"
              }`}
            >
              <span className="leading-none">New</span>
              <span className={`text-[10px] px-1.5 rounded-full font-extrabold ${
                mobileTab === "new" ? "bg-white/25 text-white" : "bg-orange-100 dark:bg-orange-950/60 text-orange-800 dark:text-orange-300"
              }`}>
                {newOrders}
              </span>
            </button>

            <button
              type="button"
              onClick={() => setMobileTab("preparing")}
              className={`flex-1 min-w-[60px] py-1.5 px-1.5 rounded-xl text-[11px] font-bold transition-all flex flex-col items-center gap-0.5 ${
                mobileTab === "preparing"
                  ? "bg-gradient-to-r from-[#0f2547] to-[#1d4ed8] text-white shadow-sm"
                  : "text-[#1e3a8a] dark:text-blue-300"
              }`}
            >
              <span className="leading-none">Prep</span>
              <span className={`text-[10px] px-1.5 rounded-full font-extrabold ${
                mobileTab === "preparing" ? "bg-white/25 text-white" : "bg-blue-100 dark:bg-blue-950/60 text-blue-800 dark:text-blue-300"
              }`}>
                {preparingOrders}
              </span>
            </button>

            <button
              type="button"
              onClick={() => setMobileTab("ready")}
              className={`flex-1 min-w-[60px] py-1.5 px-1.5 rounded-xl text-[11px] font-bold transition-all flex flex-col items-center gap-0.5 ${
                mobileTab === "ready"
                  ? "bg-gradient-to-r from-emerald-600 to-emerald-700 text-white shadow-sm"
                  : "text-emerald-700 dark:text-emerald-400"
              }`}
            >
              <span className="leading-none">Ready</span>
              <span className={`text-[10px] px-1.5 rounded-full font-extrabold ${
                mobileTab === "ready" ? "bg-white/25 text-white" : "bg-emerald-100 dark:bg-emerald-950/60 text-emerald-800 dark:text-emerald-300"
              }`}>
                {readyOrders}
              </span>
            </button>

            <button
              type="button"
              onClick={() => setMobileTab("all")}
              className={`flex-1 min-w-[54px] py-1.5 px-1.5 rounded-xl text-[11px] font-bold transition-all flex flex-col items-center gap-0.5 ${
                mobileTab === "all"
                  ? "bg-[#0f2547] text-white shadow-sm"
                  : "text-slate-600 dark:text-slate-300"
              }`}
            >
              <span className="leading-none">All</span>
              <span className={`text-[10px] px-1.5 rounded-full font-extrabold ${
                mobileTab === "all" ? "bg-white/25 text-white" : "bg-slate-200 dark:bg-slate-800 text-slate-800 dark:text-slate-200"
              }`}>
                {totalOrders}
              </span>
            </button>

            <button
              type="button"
              onClick={() => setMobileTab("allday")}
              className={`flex-1 min-w-[64px] py-1.5 px-1.5 rounded-xl text-[11px] font-bold transition-all flex flex-col items-center gap-0.5 ${
                mobileTab === "allday"
                  ? "bg-gradient-to-r from-[#f97316] to-[#ea580c] text-white shadow-sm"
                  : "text-slate-700 dark:text-slate-300"
              }`}
            >
              <span className="leading-none">All-Day</span>
              <span className={`text-[10px] px-1.5 rounded-full font-extrabold ${
                mobileTab === "allday" ? "bg-white/25 text-white" : "bg-amber-100 dark:bg-amber-950/60 text-amber-800 dark:text-amber-300"
              }`}>
                {allDayTotalQty}
              </span>
            </button>
          </div>

          {lastBumpedOrder && (
            <button
              type="button"
              onClick={() => void handleUndoBump()}
              className="mt-2 w-full py-1.5 px-3 rounded-xl bg-amber-500 hover:bg-amber-600 text-white text-xs font-extrabold flex items-center justify-center gap-1.5"
            >
              <Undo2 className="w-3.5 h-3.5" />
              Undo Bump ({lastBumpedOrder.source})
            </button>
          )}

          {lateOrders > 0 && (
            <div className="mt-2 flex items-center justify-between px-3 py-1.5 bg-rose-50 dark:bg-rose-950/30 border border-rose-200 dark:border-rose-800/50 rounded-xl text-rose-700 dark:text-rose-300 text-xs font-semibold animate-slow-pulse">
              <span className="flex items-center gap-1">
                <AlertTriangle className="w-3.5 h-3.5" />
                {lateOrders} Late {lateOrders === 1 ? 'Order' : 'Orders'} (&gt;15 min)
              </span>
            </div>
          )}
        </div>
      ) : (
        /* Desktop Header — Swadeshi Navy/Orange KDS Command Bar */
        <div className="mb-3 bg-white dark:bg-[#101c31] border border-slate-200 dark:border-slate-700 rounded-2xl shadow-sm px-4 py-2.5">
          <div className="flex items-center justify-between gap-3 flex-wrap">
            {/* Left: Branding & Inline Date Filter */}
            <div className="flex items-center gap-3 flex-wrap">
              <div className="flex items-center gap-2">
                <div className="w-8 h-8 rounded-xl bg-gradient-to-br from-[#f97316] to-[#ea580c] text-white flex items-center justify-center shadow-sm">
                  <ChefHat className="h-4 w-4" />
                </div>
                <h1 className="text-lg font-black tracking-tight text-[#0f2547] dark:text-white">
                  Kitchen Display
                </h1>
                {restaurantName && (
                  <span className="text-[10px] font-bold uppercase px-1.5 py-0.5 rounded-md bg-[#1e3a8a] text-white truncate max-w-[130px]">
                    {restaurantName}
                  </span>
                )}
                <span
                  className={`inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[10px] font-bold border ${
                    channelStatus === "connected"
                      ? "border-emerald-300 bg-emerald-50 text-emerald-700 dark:bg-emerald-950/40 dark:text-emerald-300"
                      : channelStatus === "reconnecting"
                        ? "border-amber-300 bg-amber-50 text-amber-700 dark:bg-amber-950/40 dark:text-amber-300"
                        : "border-rose-300 bg-rose-50 text-rose-700 dark:bg-rose-950/40 dark:text-rose-300"
                  }`}
                >
                  <span
                    className={`w-1.5 h-1.5 rounded-full ${
                      channelStatus === "connected"
                        ? "bg-emerald-500 animate-pulse"
                        : channelStatus === "reconnecting"
                          ? "bg-amber-500 animate-pulse"
                          : "bg-rose-500"
                    }`}
                  />
                  {channelStatus === "connected" ? "LIVE" : channelStatus.toUpperCase()}
                </span>
              </div>

              {/* Inline Compact Date Filter */}
              <DateFilter value={dateFilter} onChange={setDateFilter} compact />
            </div>

            {/* Middle: Compact Swadeshi Stat Pills */}
            <div className="flex items-center gap-1.5 flex-wrap">
              <div className="flex items-center gap-1.5 px-2.5 py-1 rounded-xl bg-slate-100 dark:bg-slate-800 border border-slate-200 dark:border-slate-700 text-slate-700 dark:text-slate-200" title="Total Orders">
                <span className="text-[11px] font-medium">Total</span>
                <span className="text-xs font-black px-1.5 py-0.2 bg-[#0f2547] text-white rounded-md tabular-nums">{totalOrders}</span>
              </div>
              <div className="flex items-center gap-1.5 px-2.5 py-1 rounded-xl bg-orange-50 dark:bg-orange-950/40 border border-orange-200 dark:border-orange-700/60 text-orange-800 dark:text-orange-300" title="New Orders">
                <span className="text-[11px] font-medium">New</span>
                <span className="text-xs font-black px-1.5 py-0.2 bg-[#ea580c] text-white rounded-md tabular-nums">{newOrders}</span>
              </div>
              <div className="flex items-center gap-1.5 px-2.5 py-1 rounded-xl bg-blue-50 dark:bg-blue-950/40 border border-blue-200 dark:border-blue-700/60 text-[#1e3a8a] dark:text-blue-300" title="Preparing Orders">
                <span className="text-[11px] font-medium">Prep</span>
                <span className="text-xs font-black px-1.5 py-0.2 bg-[#1d4ed8] text-white rounded-md tabular-nums">{preparingOrders}</span>
              </div>
              <div className="flex items-center gap-1.5 px-2.5 py-1 rounded-xl bg-emerald-50 dark:bg-emerald-950/40 border border-emerald-200 dark:border-emerald-700/60 text-emerald-700 dark:text-emerald-300" title="Ready Orders">
                <span className="text-[11px] font-medium">Ready</span>
                <span className="text-xs font-black px-1.5 py-0.2 bg-emerald-600 text-white rounded-md tabular-nums">{readyOrders}</span>
              </div>
              {lateOrders > 0 && (
                <div className="flex items-center gap-1.5 px-2.5 py-1 rounded-xl bg-rose-50 dark:bg-rose-950/40 border border-rose-300 dark:border-rose-800 text-rose-700 dark:text-rose-300 animate-slow-pulse" title="Late Orders (>15 min)">
                  <AlertTriangle className="w-3.5 h-3.5 text-rose-600" />
                  <span className="text-[11px] font-bold">Late</span>
                  <span className="text-xs font-black px-1.5 py-0.2 bg-rose-600 text-white rounded-md">{lateOrders}</span>
                </div>
              )}
            </div>

            {/* Right: Actions & Tools Bar */}
            <div className="flex items-center gap-2">
              <HelpProvider />

              {/* Kitchen Load & Surge Throttle Meter */}
              {isOnlineDeliveryEnabled && <KitchenLoadGauge compact />}

              {/* All-Day Batch Prep Toggle */}
              <Button
                variant={showAllDayPrep ? "default" : "outline"}
                size="sm"
                onClick={() => setShowAllDayPrep((v) => !v)}
                className={`h-8 px-2.5 rounded-xl text-xs font-bold gap-1.5 ${
                  showAllDayPrep
                    ? "bg-gradient-to-r from-[#f97316] to-[#ea580c] text-white border-0"
                    : "border-slate-200 dark:border-slate-700 text-[#0f2547] dark:text-slate-200"
                }`}
                title="Combined remaining items across New & Preparing tickets"
              >
                <ClipboardList className="w-3.5 h-3.5" />
                <span>All-Day</span>
                <span className="px-1.5 rounded-md text-[10px] font-black bg-black/10 dark:bg-white/15 tabular-nums">
                  {allDayTotalQty}
                </span>
              </Button>

              {/* Undo Last Bump */}
              {lastBumpedOrder && (
                <Button
                  size="sm"
                  onClick={() => void handleUndoBump()}
                  className="h-8 px-2.5 rounded-xl text-xs font-bold gap-1 bg-amber-500 hover:bg-amber-600 text-white"
                  title="Restore last bumped order to Ready"
                >
                  <Undo2 className="w-3.5 h-3.5" />
                  <span>Undo</span>
                </Button>
              )}

              {/* Vernacular Voice Language Dropdown Selector (fixed width, zero clipping) */}
              <Select value={selectedLanguage} onValueChange={(val) => setLanguage(val)}>
                <SelectTrigger className="w-[168px] h-8 bg-white dark:bg-slate-800 rounded-xl border border-slate-200 dark:border-slate-700 text-xs font-bold">
                  <Languages className="w-3.5 h-3.5 mr-1 text-[#1d4ed8] shrink-0" />
                  <span className="truncate flex-1 text-left">{currentLang.name}</span>
                </SelectTrigger>
                <SelectContent className="max-h-64 rounded-xl border border-slate-200 dark:border-slate-700">
                  {SUPPORTED_LANGUAGES.map((lang) => (
                    <SelectItem key={lang.code} value={lang.code} className="text-xs font-medium">
                      <div className="flex items-center gap-1.5">
                        <span>{lang.flag}</span>
                        <span className="font-bold">{lang.name}</span>
                        <span className="text-slate-400 font-normal">({lang.nativeName})</span>
                      </div>
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>

              {/* Voice Settings Button */}
              <Button
                variant="ghost"
                size="icon"
                onClick={() => setShowVoiceSettings(true)}
                className="h-8 w-8 rounded-xl bg-[#0f2547] hover:bg-[#1e3a8a] text-white transition-all"
                title="Kitchen Voice Calls Settings"
              >
                <Mic className="h-4 w-4" />
              </Button>

              {/* Station Filter */}
              <Select value={stationFilter} onValueChange={setStationFilter}>
                <SelectTrigger className="w-32 h-8 bg-white/60 dark:bg-gray-700/60 rounded-xl border border-gray-200 dark:border-gray-600 text-xs font-medium">
                  <ChefHat className="w-3.5 h-3.5 mr-1 text-gray-500" />
                  <SelectValue placeholder="Station" />
                </SelectTrigger>
                <SelectContent>
                  {STATION_OPTIONS.map((option) => (
                    <SelectItem key={option.value} value={option.value}>
                      {option.label}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>

              {/* Toolbar button cluster */}
              <div className="flex items-center gap-1 bg-gray-100/80 dark:bg-gray-700/60 rounded-xl p-0.5 border border-gray-200/60 dark:border-gray-600">
                <Button
                  variant="ghost"
                  size="icon"
                  onClick={() => fetchOrders(true)}
                  disabled={isLoading}
                  className="h-7 w-7 rounded-lg text-blue-600 dark:text-blue-400 hover:bg-blue-100 dark:hover:bg-blue-900/50"
                  title="Refresh Orders"
                >
                  <RefreshCw className={`h-3.5 w-3.5 ${isLoading ? "animate-spin" : ""}`} />
                </Button>

                <Button
                  variant="ghost"
                  size="icon"
                  onClick={() => isAudioEnabled ? disableAudio() : enableAudio()}
                  className={`h-7 w-7 rounded-lg transition-all ${
                    isAudioEnabled
                      ? "text-emerald-600 dark:text-emerald-400 bg-emerald-100/80 dark:bg-emerald-900/50"
                      : "text-gray-400 hover:bg-gray-200 dark:hover:bg-gray-600"
                  }`}
                  title={isAudioEnabled ? "Mute Audio Chimes" : "Enable Audio Chimes"}
                >
                  {isAudioEnabled ? <Volume2 className="h-3.5 w-3.5" /> : <VolumeX className="h-3.5 w-3.5" />}
                </Button>

                <Button
                  variant="ghost"
                  size="icon"
                  onClick={() => setOverdueAlertEnabled(!isOverdueAlertEnabled)}
                  disabled={!isAudioEnabled}
                  className={`h-7 w-7 rounded-lg transition-all ${
                    isAudioEnabled && isOverdueAlertEnabled
                      ? "text-amber-600 dark:text-amber-400 bg-amber-100/80 dark:bg-amber-900/50"
                      : "text-gray-400 hover:bg-gray-200 dark:hover:bg-gray-600"
                  }`}
                  title={isOverdueAlertEnabled ? "Mute Overdue Siren" : "Enable Overdue Siren"}
                >
                  {isAudioEnabled && isOverdueAlertEnabled ? <Bell className="h-3.5 w-3.5" /> : <BellOff className="h-3.5 w-3.5" />}
                </Button>

                <Button
                  variant="ghost"
                  size="icon"
                  onClick={() => setViewMode(viewMode === "detailed" ? "compact" : "detailed")}
                  className={`h-7 w-7 rounded-lg transition-all ${
                    viewMode === "detailed"
                      ? "text-[#1e3a8a] dark:text-blue-300 bg-blue-100/80 dark:bg-blue-900/50"
                      : "text-slate-600 dark:text-slate-400 hover:bg-slate-200 dark:hover:bg-slate-600"
                  }`}
                  title={viewMode === "compact" ? "Switch to Detailed View" : "Switch to Compact View"}
                >
                  {viewMode === "compact" ? <List className="h-3.5 w-3.5" /> : <LayoutGrid className="h-3.5 w-3.5" />}
                </Button>

                <Button
                  variant="ghost"
                  size="icon"
                  onClick={toggleFullscreen}
                  className="h-7 w-7 rounded-lg text-gray-600 dark:text-gray-300 hover:bg-gray-200 dark:hover:bg-gray-600"
                  title="Toggle Fullscreen"
                >
                  <Maximize2 className="h-3.5 w-3.5" />
                </Button>

                {/* 1-Click 86 Stock Auto-Kill Button */}
                {canShow86Button && (
                  <Button
                    variant="ghost"
                    onClick={() => setShow86Modal(true)}
                    className={`h-7 rounded-lg px-2 text-xs font-bold gap-1 transition-all ${
                      unavailableCount > 0
                        ? "bg-rose-100 dark:bg-rose-950/60 text-rose-700 dark:text-rose-300 border border-rose-300 dark:border-rose-800 animate-slow-pulse"
                        : "text-rose-700 dark:text-rose-300 hover:bg-rose-50"
                    }`}
                    title="1-Click 86 Out of Stock Cascade"
                  >
                    <Zap className="h-3.5 w-3.5 text-rose-600 fill-rose-600" />
                    <span>86</span>
                    {unavailableCount > 0 && (
                      <span className="px-1 py-0.2 text-[9px] bg-rose-600 text-white rounded-full font-black">
                        {unavailableCount}
                      </span>
                    )}
                  </Button>
                )}

                <Button
                  variant="ghost"
                  size="icon"
                  onClick={() => window.open("/kitchen-tv", "_blank")}
                  className="h-7 w-7 rounded-lg text-indigo-600 dark:text-indigo-400 hover:bg-indigo-100 dark:hover:bg-indigo-900/50"
                  title="Open Kitchen TV Mode"
                >
                  <Tv className="h-3.5 w-3.5" />
                </Button>
              </div>
            </div>
          </div>
        </div>
      )}

      {loadError && (
        <div className="mb-3 p-3 rounded-xl bg-destructive/10 border border-destructive/20 text-destructive flex items-center justify-between gap-3 text-sm">
          <span className="flex items-center gap-2">
            <AlertTriangle className="h-4 w-4 flex-shrink-0" />
            {loadError}
          </span>
          <Button
            type="button"
            variant="outline"
            size="sm"
            disabled={isLoading}
            onClick={() =>
              restaurantId ? void fetchOrders(true) : void fetchRestaurantId()
            }
          >
            {isLoading ? "Retrying..." : "Retry"}
          </Button>
        </div>
      )}

      {/* Desktop All-Day Batch Prep Panel */}
      {!isMobile && showAllDayPrep && (
        <div className="mb-4 rounded-2xl border border-slate-200 dark:border-slate-700 bg-white dark:bg-[#101c31] overflow-hidden shadow-sm">
          <div className="bg-gradient-to-r from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] px-4 py-2.5 flex items-center justify-between text-white">
            <div>
              <h3 className="text-sm font-extrabold">All-Day Batch Prep</h3>
              <p className="text-[11px] text-blue-100">
                {hasMore
                  ? "Loaded tickets only — tap Load More below for remaining dishes"
                  : "Combined remaining dishes across active New & Preparing tickets"}
              </p>
            </div>
            <span className="px-2.5 py-0.5 rounded-lg bg-white/20 text-xs font-black tabular-nums">{allDayTotalQty} left</span>
          </div>
          <div className="p-3 grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-5 gap-2">
            {allDayItems.length === 0 ? (
              <p className="col-span-full text-xs text-center text-slate-500 py-3">All active items completed</p>
            ) : (
              allDayItems.map(([name, qty]) => (
                <div
                  key={name}
                  className="rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/70 px-3 py-2 flex items-center justify-between gap-2"
                >
                  <span className="text-xs font-bold text-slate-800 dark:text-slate-100 truncate">{name}</span>
                  <span className="px-2 py-0.5 rounded-lg bg-gradient-to-r from-[#f97316] to-[#ea580c] text-white text-xs font-black tabular-nums shrink-0">
                    {qty}×
                  </span>
                </div>
              ))
            )}
          </div>
        </div>
      )}

      {/* Columns: On Mobile render selected tab; On Desktop render 3-column grid */}
      {isMobile ? (
        <div>
          {mobileTab === "allday" && (
            <div className="rounded-2xl border border-slate-200 dark:border-slate-700 bg-white dark:bg-[#101c31] overflow-hidden shadow-sm">
              <div className="bg-gradient-to-r from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] px-4 py-3 flex items-center justify-between text-white">
                <div>
                  <h3 className="text-sm font-extrabold">All-Day Batch Prep</h3>
                  <p className="text-[11px] text-blue-100">
                    {hasMore
                      ? "Loaded tickets only — scroll & tap Load More for rest"
                      : "Remaining dishes to fire"}
                  </p>
                </div>
                <span className="px-2 py-0.5 rounded-lg bg-white/20 text-xs font-black tabular-nums">{allDayTotalQty}</span>
              </div>
              <div className="p-3 grid grid-cols-1 gap-2">
                {allDayItems.length === 0 ? (
                  <p className="text-xs text-center text-slate-500 py-8">
                    {isLoading
                      ? "Loading active items..."
                      : hasMore
                        ? "All loaded items completed (tap Load More for rest)"
                        : "All active items completed"}
                  </p>
                ) : (
                  allDayItems.map(([name, qty]) => (
                    <div
                      key={name}
                      className="rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/70 px-3 py-2.5 flex items-center justify-between"
                    >
                      <span className="text-sm font-bold text-slate-800 dark:text-slate-100 truncate">{name}</span>
                      <span className="px-2.5 py-0.5 rounded-lg bg-gradient-to-r from-[#f97316] to-[#ea580c] text-white text-sm font-black tabular-nums shrink-0">
                        {qty}×
                      </span>
                    </div>
                  ))
                )}
              </div>
            </div>
          )}
          {mobileTab === "new" && (
            <OrdersColumn
              title="New Orders"
              orders={filterOrdersByStatus("new")}
              onStatusUpdate={handleStatusUpdate}
              onBumpOrder={handleBumpOrder}
              onItemComplete={handleItemComplete}
              onPriorityChange={handlePriorityChange}
              onUpdateItems={handleUpdateItems}
              variant="new"
              isOrderLate={isOrderLate}
              isCompact={viewMode === "compact"}
              expandedOrders={expandedOrders}
              onToggleExpand={handleToggleExpand}
            />
          )}
          {mobileTab === "preparing" && (
            <OrdersColumn
              title="Preparing"
              orders={filterOrdersByStatus("preparing")}
              onStatusUpdate={handleStatusUpdate}
              onBumpOrder={handleBumpOrder}
              onItemComplete={handleItemComplete}
              onPriorityChange={handlePriorityChange}
              onUpdateItems={handleUpdateItems}
              variant="preparing"
              isOrderLate={isOrderLate}
              isCompact={viewMode === "compact"}
              expandedOrders={expandedOrders}
              onToggleExpand={handleToggleExpand}
            />
          )}
          {mobileTab === "ready" && (
            <OrdersColumn
              title="Ready"
              orders={filterOrdersByStatus("ready")}
              onStatusUpdate={handleStatusUpdate}
              onBumpOrder={handleBumpOrder}
              onItemComplete={handleItemComplete}
              onUpdateItems={handleUpdateItems}
              variant="ready"
              isOrderLate={isOrderLate}
              isCompact={viewMode === "compact"}
              expandedOrders={expandedOrders}
              onToggleExpand={handleToggleExpand}
            />
          )}
          {mobileTab === "all" && (
            <div className="space-y-4">
              <OrdersColumn
                title="New Orders"
                orders={filterOrdersByStatus("new")}
                onStatusUpdate={handleStatusUpdate}
                onBumpOrder={handleBumpOrder}
                onItemComplete={handleItemComplete}
                onPriorityChange={handlePriorityChange}
                onUpdateItems={handleUpdateItems}
                variant="new"
                isOrderLate={isOrderLate}
                isCompact={viewMode === "compact"}
                expandedOrders={expandedOrders}
                onToggleExpand={handleToggleExpand}
              />
              <OrdersColumn
                title="Preparing"
                orders={filterOrdersByStatus("preparing")}
                onStatusUpdate={handleStatusUpdate}
                onBumpOrder={handleBumpOrder}
                onItemComplete={handleItemComplete}
                onPriorityChange={handlePriorityChange}
                onUpdateItems={handleUpdateItems}
                variant="preparing"
                isOrderLate={isOrderLate}
                isCompact={viewMode === "compact"}
                expandedOrders={expandedOrders}
                onToggleExpand={handleToggleExpand}
              />
              <OrdersColumn
                title="Ready"
                orders={filterOrdersByStatus("ready")}
                onStatusUpdate={handleStatusUpdate}
                onBumpOrder={handleBumpOrder}
                onItemComplete={handleItemComplete}
                onUpdateItems={handleUpdateItems}
                variant="ready"
                isOrderLate={isOrderLate}
                isCompact={viewMode === "compact"}
                expandedOrders={expandedOrders}
                onToggleExpand={handleToggleExpand}
              />
            </div>
          )}
        </div>
      ) : (
        <div className="grid grid-cols-1 lg:grid-cols-3 gap-6">
          <OrdersColumn
            title="New Orders"
            orders={filterOrdersByStatus("new")}
            onStatusUpdate={handleStatusUpdate}
            onBumpOrder={handleBumpOrder}
            onItemComplete={handleItemComplete}
            onPriorityChange={handlePriorityChange}
            onUpdateItems={handleUpdateItems}
            variant="new"
            isOrderLate={isOrderLate}
            isCompact={viewMode === "compact"}
            expandedOrders={expandedOrders}
            onToggleExpand={handleToggleExpand}
          />
          <OrdersColumn
            title="Preparing"
            orders={filterOrdersByStatus("preparing")}
            onStatusUpdate={handleStatusUpdate}
            onBumpOrder={handleBumpOrder}
            onItemComplete={handleItemComplete}
            onPriorityChange={handlePriorityChange}
            onUpdateItems={handleUpdateItems}
            variant="preparing"
            isOrderLate={isOrderLate}
            isCompact={viewMode === "compact"}
            expandedOrders={expandedOrders}
            onToggleExpand={handleToggleExpand}
          />
          <OrdersColumn
            title="Ready"
            orders={filterOrdersByStatus("ready")}
            onStatusUpdate={handleStatusUpdate}
            onBumpOrder={handleBumpOrder}
            onItemComplete={handleItemComplete}
            onUpdateItems={handleUpdateItems}
            variant="ready"
            isOrderLate={isOrderLate}
            isCompact={viewMode === "compact"}
            expandedOrders={expandedOrders}
            onToggleExpand={handleToggleExpand}
          />
        </div>
      )}

      {/* Load More Button */}
      {hasMore && (
        <div className="flex justify-center mt-6">
          <Button
            onClick={loadMore}
            disabled={isLoading}
            className="bg-gradient-to-r from-[#0f2547] to-[#1d4ed8] hover:from-[#0b1b36] hover:to-[#1e3a8a] text-white rounded-xl px-6 py-2.5 text-sm font-bold shadow-lg"
          >
            {isLoading ? "Loading..." : "Load More Orders"}
          </Button>
        </div>
      )}
      {!isAudioEnabled && (
        <div 
          className="fixed top-3 left-1/2 transform -translate-x-1/2 z-50 bg-amber-500 text-white font-semibold px-4 py-2 rounded-full shadow-2xl flex items-center gap-2 animate-bounce cursor-pointer hover:bg-amber-600 transition-all border border-amber-400 text-xs sm:text-sm max-w-[90vw] text-center justify-center" 
          onClick={enableAudio}
        >
          <VolumeX className="w-4 h-4 animate-pulse flex-shrink-0" />
          <span>Tap to enable sound alerts</span>
        </div>
      )}

      {/* 1-Click 86 Stock Auto-Kill Dialog */}
      {canShow86Button && (
        <Quick86Modal
          isOpen={show86Modal}
          onClose={() => setShow86Modal(false)}
        />
      )}

      {/* Kitchen Vernacular Voice Settings Dialog */}
      <KitchenVoiceSettings
        isOpen={showVoiceSettings}
        onClose={() => setShowVoiceSettings(false)}
      />
    </div>
  );
};

export default KitchenDisplay;
