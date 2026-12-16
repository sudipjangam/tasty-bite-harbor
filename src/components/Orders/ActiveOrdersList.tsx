import { useEffect, useState, useRef } from "react";
import { supabase } from "@/integrations/supabase/client";
import {
  Search,
  Filter,
  Download,
  Star,
  Zap,
  CheckCircle,
} from "lucide-react";
import { Card } from "@/components/ui/card";
import { useToast } from "@/hooks/use-toast";
import {
  formatDistanceToNow,
  subDays,
  startOfDay,
  endOfDay,
  isWithinInterval,
  format,
} from "date-fns";
import type { DateRange } from "react-day-picker";
import type { Json } from "@/integrations/supabase/types";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import type { OrderItem as GlobalOrderItem } from "@/types/orders";
import { DatePickerWithRange } from "@/components/ui/date-picker-with-range";
import AdaptivePaymentDialog from "./POS/AdaptivePaymentDialog";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useAuth } from "@/hooks/useAuth";
import { exportToExcel } from "@/utils/exportUtils";

interface LocalOrderItem {
  name: string;
  quantity: number;
  notes?: string[];
  price?: number;
}

interface ActiveOrder {
  id: string;
  source: string;
  status: "new" | "preparing" | "ready" | "completed" | "held";
  priority?: "normal" | "rush" | "vip";
  items: LocalOrderItem[];
  created_at: string;
  updated_at?: string;
  server_name?: string;
  discount_amount?: number;
  discount_percentage?: number;
  discount_unavailable?: boolean;
  item_completion_status?: boolean[];
}

interface ActiveOrdersListProps {
  onRecallOrder?: (payload: {
    items: any[];
    kitchenOrderId: string;
    source: string;
  }) => void;
}

function parseOrderItems(items: Json): LocalOrderItem[] {
  if (!items) return [];

  try {
    if (Array.isArray(items)) {
      return items.map((item) => {
        const itemObj = item as Record<string, any>;
        return {
          name:
            typeof itemObj.name === "string" ? itemObj.name : "Unknown Item",
          quantity: typeof itemObj.quantity === "number" ? itemObj.quantity : 1,
          notes: Array.isArray(itemObj.notes) ? itemObj.notes : [],
          price: typeof itemObj.price === "number" ? itemObj.price : undefined,
        };
      });
    }

    const parsedItems = typeof items === "string" ? JSON.parse(items) : items;

    if (Array.isArray(parsedItems)) {
      return parsedItems.map((item) => {
        const itemObj = item as Record<string, any>;
        return {
          name:
            typeof itemObj.name === "string" ? itemObj.name : "Unknown Item",
          quantity: typeof itemObj.quantity === "number" ? itemObj.quantity : 1,
          notes: Array.isArray(itemObj.notes) ? itemObj.notes : [],
          price: typeof itemObj.price === "number" ? itemObj.price : undefined,
        };
      });
    }

    return [];
  } catch (error) {
    console.error("Error parsing order items:", error);
    return [];
  }
}

const ActiveOrdersList = ({
  onRecallOrder,
}: ActiveOrdersListProps = {}): JSX.Element => {
  const [activeOrders, setActiveOrders] = useState<ActiveOrder[]>([]);
  const [selectedOrder, setSelectedOrder] = useState<ActiveOrder | null>(null);
  const [searchTerm, setSearchTerm] = useState("");
  const [statusFilter, setStatusFilter] = useState("all");
  const [dateFilter, setDateFilter] = useState("today");
  const [customDateRange, setCustomDateRange] = useState<DateRange | undefined>(
    undefined,
  );

  const [restaurantName, setRestaurantName] = useState("Restaurant");
  const { toast } = useToast();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { user } = useAuth();
  const { restaurantId: hookRestaurantId, restaurantName: hookRestaurantName } =
    useRestaurantId();

  // Check if user has admin/manager/owner role
  const canViewSensitiveData =
    user?.role?.toLowerCase() === "admin" ||
    user?.role?.toLowerCase() === "manager" ||
    user?.role?.toLowerCase() === "owner";

  const [loadError, setLoadError] = useState<string | null>(null);
  const enrichmentSeq = useRef(0);
  const orderVersions = useRef(new Map<string, number>());
  const manualRetryRef = useRef<(() => void) | null>(null);
  const selectedOrderIdRef = useRef<string | null>(null);
  selectedOrderIdRef.current = selectedOrder?.id ?? null;
  const dialogRefreshSeqRef = useRef(0);

  useEffect(() => {
    let isCancelled = false;
    let channel: any = null;
    let retryTimer: ReturnType<typeof setTimeout> | null = null;
    let postSubSyncTimer: ReturnType<typeof setTimeout> | null = null;
    const activeOrderVersions = orderVersions.current;
    activeOrderVersions.clear();
    setActiveOrders([]);
    setSelectedOrder(null);
    if (hookRestaurantName) {
      setRestaurantName(hookRestaurantName);
    }

    const clearRetryTimer = () => {
      if (retryTimer !== null) {
        clearTimeout(retryTimer);
        retryTimer = null;
      }
    };

    const clearPostSubTimer = () => {
      if (postSubSyncTimer !== null) {
        clearTimeout(postSubSyncTimer);
        postSubSyncTimer = null;
      }
    };

    const issueOrderToken = (orderId: string): number => {
      enrichmentSeq.current += 1;
      const token = enrichmentSeq.current;
      activeOrderVersions.set(orderId, token);
      return token;
    };

    const consumeOrderToken = (orderId: string, token: number): boolean => {
      if (isCancelled || activeOrderVersions.get(orderId) !== token) {
        return false;
      }
      activeOrderVersions.delete(orderId);
      return true;
    };

    const supersedeOrderToken = (orderId: string) => {
      activeOrderVersions.delete(orderId);
    };

    const fetchOrderDiscounts = async (
      orderIdRef: string,
      kitchenRowId?: string,
      maxAttempts = 2,
    ): Promise<{
      discount_amount?: number;
      discount_percentage?: number;
      discount_unavailable?: boolean;
      items?: Json;
      item_completion_status?: boolean[] | null;
    } | null> => {
      let lastError: unknown = null;
      for (let attempt = 0; attempt < maxAttempts; attempt++) {
        // H-16: Read kitchen_orders items/completion and linked order discount from same query revision
        if (kitchenRowId) {
          const { data, error } = await supabase
            .from("kitchen_orders")
            .select(
              "order_id, items, item_completion_status, orders!kitchen_orders_order_id_fkey(discount_amount, discount_percentage)",
            )
            .eq("id", kitchenRowId)
            .maybeSingle();
          if (!error) {
            const ord = (data as any)?.orders;
            const unavailable = Boolean((data as any)?.order_id && !ord);
            return {
              items: data?.items,
              item_completion_status: Array.isArray(data?.item_completion_status)
                ? (data.item_completion_status as boolean[])
                : undefined,
              discount_amount: unavailable ? undefined : (ord?.discount_amount ?? 0),
              discount_percentage: unavailable ? undefined : (ord?.discount_percentage ?? 0),
              discount_unavailable: unavailable,
            };
          }
          lastError = error;
        } else {
          const { data, error } = await supabase
            .from("orders")
            .select("discount_amount, discount_percentage")
            .eq("id", orderIdRef)
            .maybeSingle();
          if (!error) return data;
          lastError = error;
        }
        if (attempt + 1 < maxAttempts) {
          await new Promise((res) => setTimeout(res, 250 * (attempt + 1)));
        }
      }
      throw lastError;
    };

    const fetchActiveOrders = async () => {
      let resolvedRestaurantId: string | null = hookRestaurantId || null;
      let snapshotInFlight = false;
      let activeSnapshotPromise: Promise<void> | null = null;
      let queuedReload = false;
      let bufferedEvents: any[] = [];
      let retryAttempt = 0;
      const MAX_LOAD_RETRIES = 3;
      let sawPostgresReady = false;

      const scheduleDiscountUpdate = (
        rowId: string,
        linkedOrderId: string,
        rawItems: Json,
        token: number,
      ) => {
        fetchOrderDiscounts(linkedOrderId, rowId)
          .then((revData) => {
            if (!consumeOrderToken(rowId, token)) return;
            const resolvedItems =
              revData?.items !== undefined ? revData.items : rawItems;
            const isUnavailable = Boolean(revData?.discount_unavailable);
            setActiveOrders((prev) =>
              prev.map((order) =>
                order.id === rowId
                  ? {
                      ...order,
                      items: parseOrderItems(resolvedItems),
                      ...(revData && {
                        item_completion_status:
                          revData.item_completion_status ?? [],
                      }),
                      discount_amount: isUnavailable
                        ? undefined
                        : (revData?.discount_amount ?? 0),
                      discount_percentage: isUnavailable
                        ? undefined
                        : (revData?.discount_percentage ?? 0),
                      discount_unavailable: isUnavailable,
                    }
                  : order,
              ),
            );
          })
          .catch(() => {
            if (!consumeOrderToken(rowId, token)) return;
            setActiveOrders((prev) =>
              prev.map((order) =>
                order.id === rowId
                  ? {
                      ...order,
                      items: parseOrderItems(rawItems),
                      discount_amount: undefined,
                      discount_percentage: undefined,
                      discount_unavailable: true,
                    }
                  : order,
              ),
            );
          });
      };

      const scheduleNewOrderEnrichment = (
        newOrder: any,
        token: number,
      ) => {
        const publishInserted = (
          orderData?: {
            discount_amount?: number;
            discount_percentage?: number;
            discount_unavailable?: boolean;
            items?: Json;
            item_completion_status?: boolean[] | null;
          } | null,
          discountUnavailable = false,
        ) => {
          const isUnavailable = discountUnavailable || Boolean(orderData?.discount_unavailable);
          const resolvedItems =
            orderData?.items !== undefined
              ? parseOrderItems(orderData.items)
              : parseOrderItems(newOrder.items);
          const resolvedCompletion = Array.isArray(orderData?.item_completion_status)
            ? orderData.item_completion_status
            : Array.isArray(newOrder.item_completion_status)
              ? newOrder.item_completion_status
              : [];
          const formattedOrder: ActiveOrder = {
            id: newOrder.id,
            source: newOrder.source,
            status: newOrder.status,
            priority: (newOrder.priority as "normal" | "rush" | "vip") || "normal",
            items: resolvedItems,
            created_at: newOrder.created_at,
            updated_at: newOrder.updated_at,
            discount_amount: isUnavailable ? undefined : orderData?.discount_amount || 0,
            discount_percentage: isUnavailable ? undefined : orderData?.discount_percentage || 0,
            discount_unavailable: isUnavailable,
            item_completion_status: resolvedCompletion,
          };

          setActiveOrders((prev) => {
            if (prev.some((o) => o.id === formattedOrder.id)) {
              return prev.map((o) => (o.id === formattedOrder.id ? formattedOrder : o));
            }
            return [formattedOrder, ...prev];
          });
        };

        fetchOrderDiscounts(newOrder.order_id, newOrder.id)
          .then((orderData) => {
            if (!consumeOrderToken(newOrder.id, token)) return;
            publishInserted(orderData, false);
          })
          .catch(() => {
            if (!consumeOrderToken(newOrder.id, token)) return;
            publishInserted(null, true);
          });
      };

      const reconcileSnapshotWithEvents = (
        snapshotOrders: ActiveOrder[],
        events: any[],
      ): ActiveOrder[] => {
        let next = [...snapshotOrders];
        for (const payload of events) {
          if (payload.eventType === "INSERT" && payload.new) {
            const newOrder = payload.new;
            const matches = statusFilter === "all" || newOrder.status === statusFilter;
            if (!matches) continue;
            if (newOrder.order_id) {
              const existingIdx = next.findIndex((o) => o.id === newOrder.id);
              if (existingIdx === -1) {
                const token = issueOrderToken(newOrder.id);
                next = [
                  {
                    id: newOrder.id,
                    source: newOrder.source,
                    status: newOrder.status,
                    priority: (newOrder.priority as "normal" | "rush" | "vip") || "normal",
                    items: parseOrderItems(newOrder.items),
                    created_at: newOrder.created_at,
                    updated_at: newOrder.updated_at,
                    discount_unavailable: true,
                    item_completion_status: Array.isArray(newOrder.item_completion_status)
                      ? newOrder.item_completion_status
                      : [],
                  },
                  ...next,
                ];
                scheduleNewOrderEnrichment(newOrder, token);
              }
            } else {
              const formatted: ActiveOrder = {
                id: newOrder.id,
                source: newOrder.source,
                status: newOrder.status,
                priority: (newOrder.priority as "normal" | "rush" | "vip") || "normal",
                items: parseOrderItems(newOrder.items),
                created_at: newOrder.created_at,
                updated_at: newOrder.updated_at,
                discount_amount: 0,
                discount_percentage: 0,
                discount_unavailable: false,
                item_completion_status: Array.isArray(newOrder.item_completion_status)
                  ? newOrder.item_completion_status
                  : [],
              };
              const idx = next.findIndex((o) => o.id === formatted.id);
              if (idx === -1) next = [formatted, ...next];
            }
          } else if (payload.eventType === "UPDATE" && payload.new) {
            const u = payload.new;
            const matches = statusFilter === "all" || u.status === statusFilter;
            const idx = next.findIndex((o) => o.id === u.id);
            // H-17: Preserve newer snapshot when an older buffered event arrives
            if (idx >= 0) {
              const existing = next[idx];
              const existingTs = existing.updated_at ? new Date(existing.updated_at).getTime() : 0;
              const eventTs = u.updated_at ? new Date(u.updated_at).getTime() : 0;
              if (existingTs && eventTs && eventTs < existingTs) {
                continue;
              }
            }
            if (!matches) {
              supersedeOrderToken(u.id);
              next = next.filter((o) => o.id !== u.id);
              continue;
            }
            if (idx >= 0) {
              const existing = next[idx];
              // H-18: Always keep items and item_completion_status from same revision
              next[idx] = {
                ...existing,
                source: u.source,
                status: u.status,
                priority: (u.priority as any) || "normal",
                items: parseOrderItems(u.items),
                ...(u.order_id
                  ? {
                      discount_amount: undefined,
                      discount_percentage: undefined,
                      discount_unavailable: true,
                    }
                  : {
                      discount_amount: 0,
                      discount_percentage: 0,
                      discount_unavailable: false,
                    }),
                created_at: u.created_at,
                updated_at: u.updated_at,
                item_completion_status: Array.isArray(u.item_completion_status)
                  ? u.item_completion_status
                  : [],
              };
            } else {
              next = [
                {
                  id: u.id,
                  source: u.source,
                  status: u.status,
                  priority: (u.priority as any) || "normal",
                  items: parseOrderItems(u.items),
                  created_at: u.created_at,
                  updated_at: u.updated_at,
                  ...(u.order_id
                    ? { discount_unavailable: true }
                    : {
                        discount_amount: 0,
                        discount_percentage: 0,
                        discount_unavailable: false,
                      }),
                  item_completion_status: Array.isArray(u.item_completion_status)
                    ? u.item_completion_status
                    : [],
                },
                ...next,
              ];
            }
            if (u.order_id) {
              const token = issueOrderToken(u.id);
              scheduleDiscountUpdate(u.id, u.order_id, u.items, token);
            } else {
              supersedeOrderToken(u.id);
            }
          } else if (payload.eventType === "DELETE" && payload.old?.id) {
            supersedeOrderToken(payload.old.id);
            next = next.filter((o) => o.id !== payload.old.id);
          }
        }
        return next.sort(
          (a, b) =>
            new Date(b.created_at).getTime() - new Date(a.created_at).getTime(),
        );
      };

      const ensureSubscription = () => {
        if (channel || isCancelled || !resolvedRestaurantId) return;
        channel = supabase
          .channel(`kitchen-orders-active-${resolvedRestaurantId}`)
          .on(
            "postgres_changes",
            {
              event: "*",
              schema: "public",
              table: "kitchen_orders",
              filter: `restaurant_id=eq.${resolvedRestaurantId}`,
            },
            (payload) => {
              if (isCancelled) return;

              if (
                payload.eventType === "INSERT" &&
                payload.new?.status === "new" &&
                (statusFilter === "all" || payload.new.status === statusFilter)
              ) {
                toast({
                  title: "New Order Received!",
                  description: `Order from ${payload.new.source}`,
                });
              }

              if (snapshotInFlight) {
                bufferedEvents.push(payload);
                return;
              }

              if (payload.eventType === "INSERT") {
                const newOrder = payload.new;

                if (statusFilter !== "all" && newOrder.status !== statusFilter) {
                  return;
                }

                const handleNewOrder = (
                  orderData?: {
                    discount_amount?: number;
                    discount_percentage?: number;
                    discount_unavailable?: boolean;
                    items?: Json;
                    item_completion_status?: boolean[] | null;
                  } | null,
                ) => {
                  if (isCancelled) return;
                  const isUnavailable = Boolean(orderData?.discount_unavailable);
                  const resolvedItems =
                    orderData?.items !== undefined
                      ? parseOrderItems(orderData.items)
                      : parseOrderItems(newOrder.items);
                  const resolvedCompletion = Array.isArray(
                    orderData?.item_completion_status,
                  )
                    ? orderData.item_completion_status
                    : Array.isArray(newOrder.item_completion_status)
                      ? newOrder.item_completion_status
                      : [];
                  const formattedOrder: ActiveOrder = {
                    id: newOrder.id,
                    source: newOrder.source,
                    status: newOrder.status as
                      | "new"
                      | "preparing"
                      | "ready"
                      | "completed"
                      | "held",
                    priority:
                      (newOrder.priority as "normal" | "rush" | "vip") ||
                      "normal",
                    items: resolvedItems,
                    created_at: newOrder.created_at,
                    updated_at: newOrder.updated_at,
                    discount_amount: isUnavailable
                      ? undefined
                      : orderData?.discount_amount || 0,
                    discount_percentage: isUnavailable
                      ? undefined
                      : orderData?.discount_percentage || 0,
                    discount_unavailable: isUnavailable,
                    item_completion_status: resolvedCompletion,
                  };

                  setActiveOrders((prev) => {
                    if (prev.some((o) => o.id === formattedOrder.id)) {
                      return prev.map((o) =>
                        o.id === formattedOrder.id ? formattedOrder : o,
                      );
                    }
                    return [formattedOrder, ...prev];
                  });
                };

                if (newOrder.order_id) {
                  const insertToken = issueOrderToken(newOrder.id);
                  fetchOrderDiscounts(newOrder.order_id, newOrder.id)
                    .then((orderData) => {
                      if (!consumeOrderToken(newOrder.id, insertToken)) return;
                      handleNewOrder(orderData);
                    })
                    .catch(() => {
                      if (!consumeOrderToken(newOrder.id, insertToken)) return;
                      handleNewOrder({ discount_unavailable: true });
                    });
                } else {
                  handleNewOrder();
                }
              } else if (payload.eventType === "UPDATE") {
                const updatedOrder = payload.new;

                if (
                  statusFilter !== "all" &&
                  updatedOrder.status !== statusFilter
                ) {
                  supersedeOrderToken(updatedOrder.id);
                  setActiveOrders((prev) =>
                    prev.filter((order) => order.id !== updatedOrder.id),
                  );
                  return;
                }

                setActiveOrders((prev) => {
                  const existingIndex = prev.findIndex(
                    (o) => o.id === updatedOrder.id,
                  );

                  if (existingIndex !== -1) {
                    return prev.map((order) => {
                      if (order.id !== updatedOrder.id) return order;
                      return {
                        id: updatedOrder.id,
                        source: updatedOrder.source,
                        status: updatedOrder.status as any,
                        priority: (updatedOrder.priority as any) || "normal",
                        items: parseOrderItems(updatedOrder.items),
                        ...(updatedOrder.order_id
                          ? {
                              discount_amount: undefined,
                              discount_percentage: undefined,
                              discount_unavailable: true,
                            }
                          : {
                              discount_amount: 0,
                              discount_percentage: 0,
                              discount_unavailable: false,
                            }),
                        created_at: updatedOrder.created_at,
                        updated_at: updatedOrder.updated_at,
                        item_completion_status: Array.isArray(
                          updatedOrder.item_completion_status,
                        )
                          ? updatedOrder.item_completion_status
                          : [],
                      };
                    });
                  }

                  const formattedOrder: ActiveOrder = {
                    id: updatedOrder.id,
                    source: updatedOrder.source,
                    status: updatedOrder.status as any,
                    priority: (updatedOrder.priority as any) || "normal",
                    items: parseOrderItems(updatedOrder.items),
                    created_at: updatedOrder.created_at,
                    updated_at: updatedOrder.updated_at,
                    ...(updatedOrder.order_id
                      ? { discount_unavailable: true }
                      : {
                          discount_amount: 0,
                          discount_percentage: 0,
                          discount_unavailable: false,
                        }),
                    item_completion_status: Array.isArray(
                      updatedOrder.item_completion_status,
                    )
                      ? updatedOrder.item_completion_status
                      : [],
                  };
                  return [formattedOrder, ...prev];
                });

                if (updatedOrder.order_id) {
                  const currentVer = issueOrderToken(updatedOrder.id);
                  scheduleDiscountUpdate(
                    updatedOrder.id,
                    updatedOrder.order_id,
                    updatedOrder.items,
                    currentVer,
                  );
                } else {
                  supersedeOrderToken(updatedOrder.id);
                }

                if (updatedOrder.status === "ready") {
                  toast({
                    title: "Order Ready!",
                    description: `Order from ${updatedOrder.source} is ready for pickup`,
                  });
                }
              } else if (payload.eventType === "DELETE") {
                if (isCancelled) return;
                const deletedOrderId = payload.old?.id;
                if (deletedOrderId) {
                  supersedeOrderToken(deletedOrderId);
                  setActiveOrders((prev) =>
                    prev.filter((order) => order.id !== deletedOrderId),
                  );
                }
              }
            },
          )
          .on("system", {}, (sysPayload: any) => {
            if (
              sysPayload?.extension === "postgres_changes" &&
              sysPayload?.status === "ok" &&
              !isCancelled
            ) {
              sawPostgresReady = true;
              clearPostSubTimer();
              void loadOrders();
            }
          })
          .subscribe((status) => {
            if (status === "SUBSCRIBED" && !isCancelled) {
              void loadOrders();
              if (!sawPostgresReady && postSubSyncTimer === null) {
                postSubSyncTimer = setTimeout(() => {
                  postSubSyncTimer = null;
                  if (!isCancelled) {
                    void loadOrders();
                  }
                }, 350);
              }
            }
          });
      };

      const loadOrders = async (): Promise<void> => {
        if (snapshotInFlight && activeSnapshotPromise) {
          queuedReload = true;
          return activeSnapshotPromise;
        }

        clearRetryTimer();
        snapshotInFlight = true;
        bufferedEvents = [];

        const run = async () => {
          try {
            // H-19: Resolve user/profile inside loadOrders so network failures retry & surface Retry UI
            if (!resolvedRestaurantId) {
              const userRes = await supabase.auth.getUser();
              if (isCancelled) return;
              const { data: profile, error: profileErr } = await supabase
                .from("profiles")
                .select("restaurant_id")
                .eq("id", userRes.data.user?.id)
                .maybeSingle();
              if (profileErr) throw profileErr;
              if (isCancelled) return;
              if (!profile?.restaurant_id) {
                throw new Error("No restaurant associated with this account");
              }
              resolvedRestaurantId = profile.restaurant_id;

              const { data: restaurant } = await supabase
                .from("restaurants")
                .select("name")
                .eq("id", resolvedRestaurantId)
                .maybeSingle();
              if (!isCancelled && restaurant?.name) {
                setRestaurantName(restaurant.name);
              }
            }

            // Build query based on status filter
            let query = supabase
              .from("kitchen_orders")
              .select(
                `
            *,
            orders!kitchen_orders_order_id_fkey (
              discount_amount,
              discount_percentage
            )
          `,
              )
              .eq("restaurant_id", resolvedRestaurantId);

            // Apply status filter - "all" shows everything, otherwise filter by specific status
            if (statusFilter !== "all") {
              query = query.eq("status", statusFilter);
            }

            const { data: orders, error } = await query.order("created_at", {
              ascending: false,
            });
            if (error) throw error;
            if (isCancelled) return;

            retryAttempt = 0;
            setLoadError(null);
            ensureSubscription();

            // Invalidate any pending pre-snapshot enrichment lookups before accepting snapshot
            activeOrderVersions.clear();

            if (orders) {
              const formattedOrders: ActiveOrder[] = orders.map((order) => {
                const orderData = order.orders as any;
                const discountUnavailable = Boolean(order.order_id && !orderData);
                return {
                  id: order.id,
                  source: order.source,
                  status: order.status as
                    | "new"
                    | "preparing"
                    | "ready"
                    | "completed"
                    | "held",
                  priority:
                    (order.priority as "normal" | "rush" | "vip") || "normal",
                  items: parseOrderItems(order.items),
                  created_at: order.created_at,
                  updated_at: order.updated_at,
                  discount_amount: discountUnavailable ? undefined : orderData?.discount_amount || 0,
                  discount_percentage: discountUnavailable ? undefined : orderData?.discount_percentage || 0,
                  discount_unavailable: discountUnavailable,
                  item_completion_status: Array.isArray(
                    order.item_completion_status,
                  )
                    ? order.item_completion_status
                    : [],
                };
              });

              const eventsToReconcile = bufferedEvents;
              bufferedEvents = [];

              if (eventsToReconcile.length === 0) {
                setActiveOrders(formattedOrders);
              } else {
                setActiveOrders(
                  reconcileSnapshotWithEvents(formattedOrders, eventsToReconcile),
                );
              }
            }
          } catch (err) {
            if (isCancelled) return;
            console.error("[ActiveOrdersList] Failed to load orders:", err);
            if (bufferedEvents.length > 0) {
              const failedEvents = bufferedEvents;
              bufferedEvents = [];
              setActiveOrders((prev) =>
                reconcileSnapshotWithEvents(prev, failedEvents),
              );
            } else {
              bufferedEvents = [];
            }
            retryAttempt += 1;
            if (retryAttempt <= MAX_LOAD_RETRIES) {
              const delayMs = 1000 * Math.pow(2, retryAttempt - 1);
              retryTimer = setTimeout(() => {
                retryTimer = null;
                if (!isCancelled) {
                  void loadOrders();
                }
              }, delayMs);
            } else {
              setLoadError("Unable to load active orders. Please retry.");
            }
          } finally {
            snapshotInFlight = false;
            bufferedEvents = [];
            activeSnapshotPromise = null;
            if (queuedReload && !isCancelled) {
              queuedReload = false;
              void loadOrders();
            }
          }
        };

        activeSnapshotPromise = run();
        return activeSnapshotPromise;
      };

      manualRetryRef.current = () => {
        if (isCancelled) return;
        retryAttempt = 0;
        setLoadError(null);
        clearRetryTimer();
        void loadOrders();
      };

      await loadOrders();
      if (isCancelled || !resolvedRestaurantId) return;

      // Real-time subscription scoped to restaurant_id (Egress & log optimization)
      channel = supabase
        .channel(`kitchen-orders-active-${resolvedRestaurantId}`)
        .on(
          "postgres_changes",
          {
            event: "*",
            schema: "public",
            table: "kitchen_orders",
            filter: `restaurant_id=eq.${resolvedRestaurantId}`,
          },
          (payload) => {
            if (isCancelled) return;

            if (snapshotInFlight) {
              bufferedEvents.push(payload);
              return;
            }

            if (payload.eventType === "INSERT") {
              const newOrder = payload.new;

              // If statusFilter is active, ignore new orders not matching current filter
              if (statusFilter !== "all" && newOrder.status !== statusFilter) {
                return;
              }

              const handleNewOrder = (
                orderData?: {
                  discount_amount?: number;
                  discount_percentage?: number;
                  discount_unavailable?: boolean;
                  items?: Json;
                  item_completion_status?: boolean[] | null;
                } | null,
              ) => {
                if (isCancelled) return;
                const isUnavailable = Boolean(orderData?.discount_unavailable);
                const resolvedItems =
                  orderData?.items !== undefined
                    ? parseOrderItems(orderData.items)
                    : parseOrderItems(newOrder.items);
                const resolvedCompletion = Array.isArray(
                  orderData?.item_completion_status,
                )
                  ? orderData.item_completion_status
                  : Array.isArray(newOrder.item_completion_status)
                    ? newOrder.item_completion_status
                    : [];
                const formattedOrder: ActiveOrder = {
                  id: newOrder.id,
                  source: newOrder.source,
                  status: newOrder.status as
                    | "new"
                    | "preparing"
                    | "ready"
                    | "completed"
                    | "held",
                  priority:
                    (newOrder.priority as "normal" | "rush" | "vip") ||
                    "normal",
                  items: resolvedItems,
                  created_at: newOrder.created_at,
                  updated_at: newOrder.updated_at,
                  discount_amount: isUnavailable
                    ? undefined
                    : orderData?.discount_amount || 0,
                  discount_percentage: isUnavailable
                    ? undefined
                    : orderData?.discount_percentage || 0,
                  discount_unavailable: isUnavailable,
                  item_completion_status: resolvedCompletion,
                };

                setActiveOrders((prev) => {
                  if (prev.some((o) => o.id === formattedOrder.id)) {
                    return prev.map((o) =>
                      o.id === formattedOrder.id ? formattedOrder : o,
                    );
                  }
                  return [formattedOrder, ...prev];
                });
              };

              // Fetch the discount information from orders table if linked, guarded by per-order token
              if (newOrder.order_id) {
                const insertToken = issueOrderToken(newOrder.id);
                fetchOrderDiscounts(newOrder.order_id, newOrder.id)
                  .then((orderData) => {
                    if (!consumeOrderToken(newOrder.id, insertToken)) return;
                    handleNewOrder(orderData);
                  })
                  .catch(() => {
                    if (!consumeOrderToken(newOrder.id, insertToken)) return;
                    const formattedOrder: ActiveOrder = {
                      id: newOrder.id,
                      source: newOrder.source,
                      status: newOrder.status as any,
                      priority:
                        (newOrder.priority as "normal" | "rush" | "vip") ||
                        "normal",
                      items: parseOrderItems(newOrder.items),
                      created_at: newOrder.created_at,
                      updated_at: newOrder.updated_at,
                      discount_unavailable: true,
                      item_completion_status: Array.isArray(
                        newOrder.item_completion_status,
                      )
                        ? newOrder.item_completion_status
                        : [],
                    };
                    setActiveOrders((prev) => {
                      if (prev.some((o) => o.id === formattedOrder.id)) {
                        return prev.map((o) =>
                          o.id === formattedOrder.id ? formattedOrder : o,
                        );
                      }
                      return [formattedOrder, ...prev];
                    });
                  });
              } else {
                supersedeOrderToken(newOrder.id);
                handleNewOrder(null);
              }
            } else if (payload.eventType === "UPDATE") {
              const updatedOrder = payload.new;
              const matchesFilter =
                statusFilter === "all" || updatedOrder.status === statusFilter;

              if (!matchesFilter) {
                supersedeOrderToken(updatedOrder.id);
                setActiveOrders((prev) =>
                  prev.filter((order) => order.id !== updatedOrder.id),
                );
                return;
              }

              // H-18: Apply items and item_completion_status together; mark discount unavailable while lookup resolves
              setActiveOrders((prev) => {
                const exists = prev.some(
                  (order) => order.id === updatedOrder.id,
                );
                if (exists) {
                  return prev.map((order) => {
                    if (order.id !== updatedOrder.id) return order;
                    return {
                      ...order,
                      source: updatedOrder.source,
                      status: updatedOrder.status as any,
                      priority: (updatedOrder.priority as any) || "normal",
                      items: parseOrderItems(updatedOrder.items),
                      ...(updatedOrder.order_id
                        ? {
                            discount_amount: undefined,
                            discount_percentage: undefined,
                            discount_unavailable: true,
                          }
                        : {
                            discount_amount: 0,
                            discount_percentage: 0,
                            discount_unavailable: false,
                          }),
                      created_at: updatedOrder.created_at,
                      updated_at: updatedOrder.updated_at,
                      item_completion_status: Array.isArray(
                        updatedOrder.item_completion_status,
                      )
                        ? updatedOrder.item_completion_status
                        : [],
                    };
                  });
                }

                const formattedOrder: ActiveOrder = {
                  id: updatedOrder.id,
                  source: updatedOrder.source,
                  status: updatedOrder.status as any,
                  priority: (updatedOrder.priority as any) || "normal",
                  items: parseOrderItems(updatedOrder.items),
                  created_at: updatedOrder.created_at,
                  updated_at: updatedOrder.updated_at,
                  ...(updatedOrder.order_id
                    ? { discount_unavailable: true }
                    : {
                        discount_amount: 0,
                        discount_percentage: 0,
                        discount_unavailable: false,
                      }),
                  item_completion_status: Array.isArray(
                    updatedOrder.item_completion_status,
                  )
                    ? updatedOrder.item_completion_status
                    : [],
                };
                return [formattedOrder, ...prev];
              });

              // Asynchronously enrich discount fields guarded by unique request token
              if (updatedOrder.order_id) {
                const currentVer = issueOrderToken(updatedOrder.id);
                scheduleDiscountUpdate(
                  updatedOrder.id,
                  updatedOrder.order_id,
                  updatedOrder.items,
                  currentVer,
                );
              } else {
                supersedeOrderToken(updatedOrder.id);
              }

              if (updatedOrder.status === "ready") {
                toast({
                  title: "Order Ready!",
                  description: `Order from ${updatedOrder.source} is ready for pickup`,
                });
              }
            } else if (payload.eventType === "DELETE") {
              if (isCancelled) return;
              const deletedOrderId = payload.old?.id;
              if (deletedOrderId) {
                supersedeOrderToken(deletedOrderId);
                setActiveOrders((prev) =>
                  prev.filter((order) => order.id !== deletedOrderId),
                );
              }
            }
          },
        )
        .on("system", {}, (sysPayload: any) => {
          if (
            sysPayload?.extension === "postgres_changes" &&
            sysPayload?.status === "ok" &&
            !isCancelled
          ) {
            sawPostgresReady = true;
            clearPostSubTimer();
            void loadOrders();
          }
        })
        .subscribe((status) => {
          // Reconcile snapshot on SUBSCRIBED, plus a short post-join catch-up until Postgres Changes system ready confirms
          if (status === "SUBSCRIBED" && !isCancelled) {
            void loadOrders();
            if (!sawPostgresReady && postSubSyncTimer === null) {
              postSubSyncTimer = setTimeout(() => {
                postSubSyncTimer = null;
                if (!isCancelled) {
                  void loadOrders();
                }
              }, 350);
            }
          }
        });
    };

    fetchActiveOrders();

    return () => {
      isCancelled = true;
      clearRetryTimer();
      clearPostSubTimer();
      manualRetryRef.current = null;
      orderVersions.current.clear();
      if (channel) {
        supabase.removeChannel(channel);
      }
    };
  }, [toast, statusFilter, hookRestaurantId, user?.id]);

  // Apply date filtering
  const getDateFilteredOrders = (orders: ActiveOrder[]) => {
    const today = new Date();

    switch (dateFilter) {
      case "today":
        return orders.filter(
          (order) => new Date(order.created_at) >= startOfDay(today),
        );
      case "yesterday":
        return orders.filter((order) =>
          isWithinInterval(new Date(order.created_at), {
            start: startOfDay(subDays(today, 1)),
            end: startOfDay(today),
          }),
        );
      case "last7days":
        return orders.filter(
          (order) => new Date(order.created_at) >= subDays(today, 7),
        );
      case "thisMonth":
        return orders.filter((order) => {
          const orderDate = new Date(order.created_at);
          return (
            orderDate.getMonth() === today.getMonth() &&
            orderDate.getFullYear() === today.getFullYear()
          );
        });
      case "custom":
        if (customDateRange?.from && customDateRange?.to) {
          return orders.filter((order) =>
            isWithinInterval(new Date(order.created_at), {
              start: startOfDay(customDateRange.from!),
              end: endOfDay(customDateRange.to!),
            }),
          );
        }
        return orders;
      default:
        return orders;
    }
  };

  // Filter orders based on status, search term and date (H-15: enforce statusFilter on cached/retained rows)
  const filteredOrders = getDateFilteredOrders(activeOrders).filter((order) => {
    if (statusFilter !== "all" && order.status !== statusFilter) {
      return false;
    }
    // Filter by search term
    if (searchTerm) {
      const searchLower = searchTerm.toLowerCase();
      // Search in source
      if (order.source.toLowerCase().includes(searchLower)) {
        return true;
      }
      // Search in items
      return order.items.some((item) =>
        item.name.toLowerCase().includes(searchLower),
      );
    }

    return true;
  });

  // Calculate total for an order
  const calculateOrderTotal = (items: LocalOrderItem[]): number => {
    return items.reduce((sum, item) => {
      const price = typeof item.price === "number" ? item.price : 0;
      return sum + price * item.quantity;
    }, 0);
  };

  // Calculate final total after discount
  const calculateFinalTotal = (
    items: LocalOrderItem[],
    discountAmount?: number,
  ): number => {
    const subtotal = calculateOrderTotal(items);
    const discount = discountAmount || 0;
    return subtotal - discount;
  };

  // Check if all items in order are delivered
  const isAllItemsDelivered = (order: ActiveOrder): boolean => {
    const items = order.items || [];
    const completionStatus = order.item_completion_status || [];
    return (
      items.length > 0 &&
      completionStatus.length >= items.length &&
      completionStatus.slice(0, items.length).every((status) => status === true)
    );
  };

  const getCardStyleByStatus = (
    status: string,
    allDelivered: boolean = false,
  ) => {
    // Purple for all items delivered (ready for payment) - takes priority
    if (allDelivered && status !== "completed") {
      return "bg-gradient-to-br from-purple-100 via-violet-150 to-indigo-200 border-l-4 border-purple-500 shadow-lg shadow-purple-200/60 hover:shadow-purple-300/70 hover:scale-[1.01] transition-all duration-200";
    }

    switch (status) {
      case "new":
        return "bg-gradient-to-br from-slate-50 via-indigo-50 to-blue-100 border-l-4 border-indigo-500 shadow-md hover:shadow-lg hover:shadow-indigo-200/60 hover:scale-[1.01] transition-all duration-200";
      case "preparing":
        return "bg-gradient-to-br from-red-100 via-orange-100 to-amber-150 border-l-4 border-red-500 shadow-lg shadow-red-200/60 hover:shadow-red-300/70 hover:scale-[1.01] transition-all duration-200";
      case "ready":
        return "bg-gradient-to-br from-green-100 via-emerald-150 to-teal-200 border-l-4 border-green-500 shadow-lg shadow-green-200/60 hover:shadow-green-300/70 hover:scale-[1.01] transition-all duration-200";
      case "completed":
        return "bg-gradient-to-br from-blue-100 via-sky-150 to-cyan-200 border-l-4 border-blue-500 shadow-lg shadow-blue-200/60 hover:shadow-blue-300/70 hover:scale-[1.01] transition-all duration-200";
      case "held":
        return "bg-gradient-to-br from-amber-100 via-yellow-150 to-orange-200 border-l-4 border-amber-500 shadow-lg shadow-amber-200/60 hover:shadow-amber-300/70 hover:scale-[1.01] transition-all duration-200";
      default:
        return "bg-gradient-to-br from-gray-50 to-slate-100 border-l-4 border-gray-400 shadow-sm hover:shadow-md transition-all duration-200";
    }
  };

  const getStatusBadgeColor = (status: string) => {
    switch (status) {
      case "new":
        return "bg-gradient-to-r from-indigo-500 to-blue-500 text-white shadow-sm";
      case "preparing":
        return "bg-gradient-to-r from-red-500 to-orange-500 text-white shadow-sm";
      case "ready":
        return "bg-gradient-to-r from-green-500 to-emerald-500 text-white shadow-sm";
      case "completed":
        return "bg-gradient-to-r from-blue-500 to-cyan-500 text-white shadow-sm";
      case "held":
        return "bg-gradient-to-r from-amber-500 to-yellow-500 text-white shadow-sm";
      case "served":
        return "bg-gradient-to-r from-purple-500 to-violet-500 text-white shadow-sm";
      default:
        return "bg-gray-100 text-gray-800";
    }
  };

  // Export orders to Excel
  const handleExportOrders = () => {
    if (!filteredOrders || filteredOrders.length === 0) {
      toast({
        variant: "destructive",
        title: "No Data to Export",
        description: "There are no orders to export for the selected filters.",
      });
      return;
    }

    try {
      const hasUnavailableDiscounts = filteredOrders.some(
        (order) => order.discount_unavailable,
      );
      // Calculate totals only across orders with verified discount revisions
      const verifiedOrders = filteredOrders.filter(
        (order) => !order.discount_unavailable,
      );
      const totalRevenue = verifiedOrders.reduce(
        (sum, order) =>
          sum + calculateFinalTotal(order.items, order.discount_amount),
        0,
      );
      const totalDiscount = verifiedOrders.reduce(
        (sum, order) => sum + (order.discount_amount || 0),
        0,
      );

      // Prepare data for export
      const exportData = filteredOrders.map((order) => ({
        "Order ID": order.id.slice(0, 8) + "...",
        Source: order.source,
        Items: order.items.map((i) => `${i.quantity}x ${i.name}`).join(", "),
        [`Gross Total (${currencySymbol})`]: parseFloat(
          calculateOrderTotal(order.items).toFixed(2),
        ),
        [`Discount (${currencySymbol})`]: order.discount_unavailable
          ? "Unavailable"
          : order.discount_amount
            ? `${order.discount_amount.toFixed(2)} (${
                order.discount_percentage
              }%)`
            : "-",
        [`Net Total (${currencySymbol})`]: order.discount_unavailable
          ? "Unavailable"
          : parseFloat(
              calculateFinalTotal(order.items, order.discount_amount).toFixed(2),
            ),
        Status: order.status as string,
        "Created Date": format(new Date(order.created_at), "yyyy-MM-dd"),
        "Created Time": format(new Date(order.created_at), "HH:mm:ss"),
      }));

      // Add empty row as separator
      exportData.push({
        "Order ID": "",
        Source: "",
        Items: "",
        [`Gross Total (${currencySymbol})`]: "" as any,
        [`Discount (${currencySymbol})`]: "",
        [`Net Total (${currencySymbol})`]: "" as any,
        Status: "-",
        "Created Date": "",
        "Created Time": "",
      });

      // Add summary row
      exportData.push({
        "Order ID": "SUMMARY",
        Source: `Total Orders: ${filteredOrders.length}`,
        Items: "",
        [`Gross Total (${currencySymbol})`]: "" as any,
        [`Discount (${currencySymbol})`]: hasUnavailableDiscounts
          ? "Partial (unavailable rows excluded)"
          : parseFloat(totalDiscount.toFixed(2)),
        [`Net Total (${currencySymbol})`]: hasUnavailableDiscounts
          ? "Unavailable"
          : parseFloat(totalRevenue.toFixed(2)),
        Status: "-",
        "Created Date": format(new Date(), "yyyy-MM-dd"),
        "Created Time": "",
      });

      // Generate filename: RestaurantName_POS_Orders_YYYY-MM-DD
      const sanitizedRestaurantName = restaurantName.replace(
        /[^a-zA-Z0-9]/g,
        "_",
      );
      const dateStr = format(new Date(), "yyyy-MM-dd");
      const filename = `${sanitizedRestaurantName}_POS_Orders_${dateStr}`;

      // Use shared export utility
      const success = exportToExcel(exportData, filename, "POS Orders");

      if (success) {
        toast({
          title: "Export Successful",
          description: `Orders exported to ${filename}.xlsx`,
        });
      } else {
        throw new Error("Export failed");
      }
    } catch (error) {
      console.error("Export error:", error);
      toast({
        variant: "destructive",
        title: "Export Failed",
        description: "An error occurred while exporting orders.",
      });
    }
  };

  // Handle priority change
  const handlePriorityChange = async (
    orderId: string,
    priority: "normal" | "rush" | "vip",
  ) => {
    try {
      const { error } = await supabase
        .from("kitchen_orders")
        .update({ priority })
        .eq("id", orderId);

      if (error) throw error;

      toast({
        title: "Priority Updated",
        description: `Order priority changed to ${priority.toUpperCase()}`,
      });

      // Update local state optimistically
      setActiveOrders((prev) =>
        prev.map((order) =>
          order.id === orderId ? { ...order, priority } : order,
        ),
      );
    } catch (error) {
      console.error("Error updating priority:", error);
      toast({
        variant: "destructive",
        title: "Update Failed",
        description: "Could not update order priority",
      });
    }
  };

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap gap-2 mb-4">
        <div className="flex-1 relative min-w-[200px]">
          <Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-gray-500" />
          <Input
            placeholder="Search orders..."
            value={searchTerm}
            onChange={(e) => setSearchTerm(e.target.value)}
            className="pl-10"
          />
        </div>

        <Select value={statusFilter} onValueChange={setStatusFilter}>
          <SelectTrigger className="w-[180px]">
            <Filter className="mr-2 h-4 w-4" />
            <SelectValue placeholder="Filter by status" />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="all">All Orders</SelectItem>
            <SelectItem value="new">New Orders</SelectItem>
            <SelectItem value="preparing">Preparing</SelectItem>
            <SelectItem value="ready">Ready</SelectItem>
            <SelectItem value="completed">Completed</SelectItem>
            <SelectItem value="held">Held Orders</SelectItem>
          </SelectContent>
        </Select>

        {/* Export button - Only visible to admin/manager/owner */}
        {canViewSensitiveData && (
          <Button
            variant="outline"
            size="icon"
            onClick={handleExportOrders}
            className="bg-green-50 hover:bg-green-100 border-green-200 dark:bg-green-900/20 dark:hover:bg-green-900/40 dark:border-green-700"
            title="Export to Excel"
          >
            <Download className="h-4 w-4 text-green-600 dark:text-green-400" />
          </Button>
        )}
      </div>

      <div className="mb-4 flex flex-wrap items-center gap-2">
        <Tabs
          defaultValue="today"
          value={dateFilter}
          onValueChange={(value) => {
            setDateFilter(value);
            if (value !== "custom") {
              setCustomDateRange(undefined);
            }
          }}
        >
          <TabsList>
            <TabsTrigger value="today">Today</TabsTrigger>
            <TabsTrigger value="yesterday">Yesterday</TabsTrigger>
            <TabsTrigger value="last7days">Last 7 Days</TabsTrigger>
            <TabsTrigger value="thisMonth">This Month</TabsTrigger>
            <TabsTrigger value="custom">Custom</TabsTrigger>
          </TabsList>
        </Tabs>

        {/* Custom Date Range Picker */}
        {dateFilter === "custom" && (
          <DatePickerWithRange
            initialDateRange={customDateRange}
            onDateRangeChange={(range) => setCustomDateRange(range)}
          />
        )}
      </div>

      <div className="h-[calc(70vh-180px)] overflow-auto">
        {loadError && (
          <div className="mb-3 p-3 rounded-lg bg-destructive/10 border border-destructive/20 text-destructive flex items-center justify-between gap-3 text-sm">
            <span>{loadError}</span>
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => manualRetryRef.current?.()}
            >
              Retry
            </Button>
          </div>
        )}
        <div className="grid gap-4 grid-cols-1 sm:grid-cols-2 lg:grid-cols-3">
          {filteredOrders.length > 0 ? (
            filteredOrders.map((order) => {
              const allDelivered = isAllItemsDelivered(order);
              return (
                <Card
                  key={order.id}
                  className={`p-4 rounded-xl cursor-pointer overflow-hidden ${getCardStyleByStatus(
                    order.status,
                    allDelivered,
                  )}`}
                  onClick={() => {
                    dialogRefreshSeqRef.current += 1;
                    setSelectedOrder(order);
                  }}
                >
                  <div className="flex flex-col h-full">
                    <div className="flex items-start justify-between mb-2">
                      <div className="flex-1 mr-2">
                        <h3 className="font-semibold text-sm truncate text-gray-800">
                          {order.source}
                        </h3>
                        {/* Priority Badge */}
                        <div className="flex gap-1 mt-1">
                          {order.priority === "vip" && (
                            <span className="px-2 py-0.5 text-xs font-bold rounded-full bg-gradient-to-r from-yellow-400 to-orange-500 text-white shadow-sm flex items-center gap-1">
                              <Star className="w-3 h-3" />
                              VIP
                            </span>
                          )}
                          {order.priority === "rush" && (
                            <span className="px-2 py-0.5 text-xs font-bold rounded-full bg-gradient-to-r from-red-500 to-pink-500 text-white shadow-sm flex items-center gap-1">
                              <Zap className="w-3 h-3" />
                              RUSH
                            </span>
                          )}
                        </div>
                      </div>
                      <span
                        className={`text-xs px-3 py-1 rounded-full font-medium ${
                          allDelivered && order.status !== "completed"
                            ? getStatusBadgeColor("served")
                            : getStatusBadgeColor(order.status)
                        }`}
                      >
                        {allDelivered && order.status !== "completed"
                          ? "served"
                          : order.status}
                      </span>
                    </div>

                    <div className="space-y-2 flex-1">
                      <div className="text-xs text-muted-foreground">
                        {formatDistanceToNow(new Date(order.created_at), {
                          addSuffix: true,
                        })}
                        {" • "}
                        {format(
                          new Date(
                            order.source === "quickserve"
                              ? order.created_at
                              : order.updated_at || order.created_at
                          ),
                          "hh:mm a"
                        )}
                      </div>

                      <ul className="text-xs space-y-1 max-h-16 overflow-y-auto">
                        {order.items.map((item, index) => (
                          <li key={index} className="flex justify-between">
                            <span className="truncate flex-1">
                              {item.quantity}x {item.name}
                            </span>
                            <span className="pl-1">
                              {currencySymbol}
                              {item.price
                                ? (item.price * item.quantity).toFixed(2)
                                : "0.00"}
                            </span>
                          </li>
                        ))}
                      </ul>
                    </div>

                    <div className="mt-2 pt-2 border-t flex justify-between items-center">
                      <div className="font-semibold text-sm">
                        {order.discount_unavailable ? (
                          <span className="text-amber-600">Total unavailable</span>
                        ) : (
                          <>
                            Total: {currencySymbol}
                            {calculateFinalTotal(
                              order.items,
                              order.discount_amount,
                            ).toFixed(2)}
                          </>
                        )}
                      </div>
                      <div className="flex gap-1 flex-wrap">
                        {/* Priority Selector */}
                        <Select
                          value={order.priority || "normal"}
                          onValueChange={(value: "normal" | "rush" | "vip") => {
                            handlePriorityChange(order.id, value);
                          }}
                        >
                          <SelectTrigger
                            className="h-7 text-xs w-[90px]"
                            onClick={(e) => e.stopPropagation()}
                          >
                            <SelectValue />
                          </SelectTrigger>
                          <SelectContent>
                            <SelectItem value="vip">
                              <div className="flex items-center gap-1">
                                <Star className="w-3 h-3 text-yellow-500" />
                                <span className="text-xs">VIP</span>
                              </div>
                            </SelectItem>
                            <SelectItem value="rush">
                              <div className="flex items-center gap-1">
                                <Zap className="w-3 h-3 text-red-500" />
                                <span className="text-xs">RUSH</span>
                              </div>
                            </SelectItem>
                            <SelectItem value="normal">
                              <div className="flex items-center gap-1">
                                <CheckCircle className="w-3 h-3 text-gray-500" />
                                <span className="text-xs">Normal</span>
                              </div>
                            </SelectItem>
                          </SelectContent>
                        </Select>
                        <Button
                          variant="outline"
                          size="sm"
                          className="text-xs"
                          onClick={(e) => {
                            e.stopPropagation();
                            setSelectedOrder(order);
                          }}
                        >
                          Details
                        </Button>
                        {order.status === "held" && onRecallOrder && (
                          <Button
                            variant="default"
                            size="sm"
                            className="text-xs bg-amber-600 hover:bg-amber-700"
                            onClick={async (e) => {
                              e.stopPropagation();

                              // Convert order items to POS OrderItem format
                              const recalledItems: any[] = order.items.map(
                                (item) => ({
                                  id: crypto.randomUUID(),
                                  menuItemId: undefined,
                                  name: item.name,
                                  price: item.price || 0,
                                  quantity: item.quantity,
                                  modifiers: item.notes || [],
                                }),
                              );

                              // Do NOT delete the held order; send its ID back so POS can update it
                              onRecallOrder({
                                items: recalledItems,
                                kitchenOrderId: order.id,
                                source: order.source,
                              });

                              toast({
                                title: "Order Recalled",
                                description:
                                  "Held order has been recalled to POS",
                              });
                            }}
                          >
                            Recall
                          </Button>
                        )}
                      </div>
                    </div>
                  </div>
                </Card>
              );
            })
          ) : (
            <div className="col-span-full text-center p-4 text-muted-foreground">
              No orders found matching your filters
            </div>
          )}
        </div>
      </div>

      <AdaptivePaymentDialog
        isOpen={!!selectedOrder}
        onClose={() => {
          dialogRefreshSeqRef.current += 1;
          setSelectedOrder(null);
        }}
        orderItems={
          selectedOrder?.items
            ? selectedOrder.items.map((item) => ({
                id: crypto.randomUUID(),
                name: item.name,
                package_price: item.price || 0,
                price: item.price || 0,
                quantity: item.quantity,
                modifiers: item.notes,
              }))
            : []
        }
        onSuccess={() => {
          // Refresh orders - the realtime subscription will handle the list update,
          // but we can force a manual recall if needed, or close dialog.
          // Usually onSuccess means payment done or edits saved and finalized.
          dialogRefreshSeqRef.current += 1;
          setSelectedOrder(null);
        }}
        onOrderUpdated={async () => {
          // When an item quantity is updated inside the dialog, we need to refresh
          // the current selectedOrder so the dialog doesn't close and shows waiting state.
          if (!selectedOrder) return;
          const targetOrderId = selectedOrder.id;
          dialogRefreshSeqRef.current += 1;
          const refreshSeq = dialogRefreshSeqRef.current;

          const { data: updatedOrder, error: refreshErr } = await supabase
            .from("kitchen_orders")
            .select(
              "*, orders!kitchen_orders_order_id_fkey(discount_amount, discount_percentage)",
            )
            .eq("id", targetOrderId)
            .maybeSingle();

          if (
            refreshErr ||
            refreshSeq !== dialogRefreshSeqRef.current ||
            selectedOrderIdRef.current !== targetOrderId
          ) {
            return;
          }

          if (updatedOrder) {
            const orderData = updatedOrder.orders as any;
            const discountUnavailable = Boolean(
              updatedOrder.order_id && !orderData,
            );
            const formattedOrder: ActiveOrder = {
              id: updatedOrder.id,
              source: updatedOrder.source,
              status: updatedOrder.status as any,
              items: parseOrderItems(updatedOrder.items),
              created_at: updatedOrder.created_at,
              updated_at: updatedOrder.updated_at,
              discount_amount: discountUnavailable
                ? undefined
                : orderData?.discount_amount || 0,
              discount_percentage: discountUnavailable
                ? undefined
                : orderData?.discount_percentage || 0,
              discount_unavailable: discountUnavailable,
              item_completion_status: Array.isArray(
                updatedOrder.item_completion_status,
              )
                ? updatedOrder.item_completion_status
                : [],
            };

            // Update both the list and the selected item
            setActiveOrders((prev) =>
              prev.map((o) =>
                o.id === formattedOrder.id ? formattedOrder : o,
              ),
            );
            setSelectedOrder(formattedOrder);
          }
        }}
        tableNumber={selectedOrder?.source || "Order"}
        orderId={selectedOrder?.id}
        itemCompletionStatus={selectedOrder?.item_completion_status}
        serverName={selectedOrder?.server_name}
      />
    </div>
  );
};

export default ActiveOrdersList;
