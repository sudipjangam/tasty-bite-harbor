import { useState, useEffect, useRef } from "react";
import { useForm, useFieldArray } from "react-hook-form";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import { Badge } from "@/components/ui/badge";
import {
  Form,
  FormControl,
  FormField,
  FormItem,
  FormLabel,
} from "@/components/ui/form";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { useToast } from "@/hooks/use-toast";
import {
  Loader2,
  Plus,
  X,
  Utensils,
  ShoppingBag,
  Trash2,
  User,
  CreditCard,
  AlertTriangle,
  FileText,
  Banknote,
} from "lucide-react";
import { useQuery } from "@tanstack/react-query";
import type { Order } from "@/types/orders";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useAuth } from "@/hooks/useAuth";
import { formatOrderItemString, formatItemsSummary, toKitchenOrderType } from "@/lib/order-utils";
import { useQueryClient } from "@tanstack/react-query";
import { NC_REASON_OPTIONS } from "@/constants/ncReasons";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import {
  ManagerPinCancelModal,
  type ApprovedByRole,
} from "@/components/Orders/ManagerPinCancelModal";

interface ImprovedAddOrderFormProps {
  onSuccess: () => void;
  onCancel: () => void;
  editingOrder?: Order | null;
}

interface OrderFormValues {
  orderType: "dineIn" | "takeAway";
  tableNumber?: string;
  customerName?: string;
  customerPhone?: string;
  orderItems: {
    category: string;
    itemName: string;
    quantity: number;
    notes?: string;
    unitPrice: number;
  }[];
  attendant: string;
  specialInstructions?: string;
  discountType: "percentage" | "amount";
  discountValue: number;
  paymentMethod: string;
  paymentStatus: string;
  ncReason?: string;
  orderStatus: string;
  priority: string;
}

const ImprovedAddOrderForm = ({
  onSuccess,
  onCancel,
  editingOrder,
}: ImprovedAddOrderFormProps) => {
  const [loading, setLoading] = useState(false);
  const [pendingCancelSubmit, setPendingCancelSubmit] = useState<{
    restaurantId: string;
    resolvedOrderId: string | null;
    resolvedKitchenOrderId: string | null;
    orderData: Record<string, any>;
    kitchenItems: any[];
  } | null>(null);
  const cancelSucceededRef = useRef(false);
  const { toast } = useToast();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { user } = useAuth();
  const { restaurantId: activeRestaurantId } = useRestaurantId();
  const queryClient = useQueryClient();

  // Get attendant name from logged-in user
  const attendantName = user
    ? `${user.first_name || ""} ${user.last_name || ""}`.trim()
    : "";

  // Fetch menu items for dropdown
  const { data: menuItems } = useQuery({
    queryKey: ["menuItems"],
    queryFn: async () => {
      const { data: profile } = await supabase
        .from("profiles")
        .select("restaurant_id")
        .eq("id", (await supabase.auth.getUser()).data.user?.id)
        .maybeSingle();

      if (!profile?.restaurant_id) {
        throw new Error("No restaurant found for user");
      }

      const { data, error } = await supabase
        .from("menu_items")
        .select("*")
        .eq("restaurant_id", profile.restaurant_id);

      if (error) throw error;
      return data;
    },
  });

  // Fetch tables for dropdown
  const { data: tables } = useQuery({
    queryKey: ["tables"],
    queryFn: async () => {
      const { data: profile } = await supabase
        .from("profiles")
        .select("restaurant_id")
        .eq("id", (await supabase.auth.getUser()).data.user?.id)
        .maybeSingle();

      if (!profile?.restaurant_id) {
        throw new Error("No restaurant found for user");
      }

      const { data, error } = await supabase
        .from("rooms")
        .select("*")
        .eq("restaurant_id", profile.restaurant_id)
        .eq("status", "available");

      if (error) throw error;
      return data;
    },
  });

  // Fetch staff for attendant dropdown
  const { data: staffMembers } = useQuery({
    queryKey: ["staff"],
    queryFn: async () => {
      const { data: profile } = await supabase
        .from("profiles")
        .select("restaurant_id")
        .eq("id", (await supabase.auth.getUser()).data.user?.id)
        .maybeSingle();

      if (!profile?.restaurant_id) {
        throw new Error("No restaurant found for user");
      }

      const { data, error } = await supabase
        .from("profiles")
        .select("*")
        .eq("restaurant_id", profile.restaurant_id);

      if (error) throw error;
      return data;
    },
  });

  // Parse editing order items if available
  const parseEditingOrderItems = () => {
    if (!editingOrder) return [];

    return editingOrder.items.map((itemString) => {
      const quantityMatch = itemString.match(/^(\d+)x /);
      const quantity = quantityMatch ? parseInt(quantityMatch[1]) : 1;

      let remainingString = itemString.replace(/^\d+x /, "");

      let unitPrice = 0;
      const priceMatch = remainingString.match(/@(\d+(?:\.\d+)?)$/);
      if (priceMatch) {
        unitPrice = parseFloat(priceMatch[1]) || 0;
        remainingString = remainingString.replace(/\s*@\d+(?:\.\d+)?$/, "");
      }
      remainingString = remainingString.replace(/\s*@(undefined|null)$/i, "");

      let notes = "";
      const notesMatch = remainingString.match(/\((.*?)\)$/);
      if (notesMatch) {
        const rawNotes = notesMatch[1].trim();
        if (rawNotes && rawNotes !== "[]") {
          notes = rawNotes;
        }
        remainingString = remainingString.replace(/\s*\(.*?\)$/, "");
      }

      const itemName = remainingString.trim();

      const menuItem = menuItems?.find(
        (item) =>
          item.name === itemName ||
          item.name.toLowerCase() === itemName.toLowerCase() ||
          item.name.toLowerCase().includes(itemName.toLowerCase()) ||
          itemName.toLowerCase().includes(item.name.toLowerCase()),
      );

      const finalPrice = unitPrice > 0 ? unitPrice : menuItem?.price || 0;

      return {
        category: menuItem?.category || "",
        itemName: itemName,
        quantity: quantity,
        notes: notes,
        unitPrice: finalPrice,
      };
    });
  };

  const determineOrderTypeAndTable = () => {
    if (!editingOrder)
      return { orderType: "dineIn" as const, tableNumber: undefined };

    if (editingOrder.customer_name.startsWith("Table")) {
      return {
        orderType: "dineIn" as const,
        tableNumber: editingOrder.customer_name.replace("Table ", ""),
      };
    } else {
      return {
        orderType: "takeAway" as const,
        tableNumber: undefined,
      };
    }
  };

  const { orderType, tableNumber } = determineOrderTypeAndTable();

  const form = useForm<OrderFormValues>({
    defaultValues: {
      orderType: orderType,
      tableNumber: tableNumber,
      customerName:
        editingOrder && !editingOrder.customer_name.startsWith("Table")
          ? editingOrder.customer_name
          : "",
      customerPhone: editingOrder?.customer_phone || "",
      orderItems:
        editingOrder && menuItems
          ? parseEditingOrderItems()
          : [
              {
                category: "",
                itemName: "",
                quantity: 1,
                notes: "",
                unitPrice: 0,
              },
            ],
      attendant: editingOrder?.attendant || attendantName,
      specialInstructions: "",
      discountType: editingOrder?.discount_percentage ? "percentage" : "amount",
      discountValue:
        editingOrder?.discount_percentage || editingOrder?.discount_amount || 0,
      paymentMethod: editingOrder?.payment_method || "cash",
      paymentStatus: editingOrder?.payment_status || "unpaid",
      ncReason: (editingOrder as any)?.nc_reason || "",
      orderStatus: editingOrder?.status || "pending",
      priority: editingOrder?.priority || "normal",
    },
  });

  // Update form values when editing order is available AND when menuItems load
  useEffect(() => {
    if (editingOrder) {
      const parsedItems = parseEditingOrderItems();
      const { orderType, tableNumber } = determineOrderTypeAndTable();

      form.reset({
        orderType,
        tableNumber,
        customerName: !editingOrder.customer_name.startsWith("Table")
          ? editingOrder.customer_name
          : "",
        customerPhone: editingOrder?.customer_phone || "",
        orderItems:
          parsedItems.length > 0
            ? parsedItems
            : [
                {
                  category: "",
                  itemName: "",
                  quantity: 1,
                  notes: "",
                  unitPrice: 0,
                },
              ],
        attendant: editingOrder?.attendant || "",
        specialInstructions: "",
        discountType: editingOrder?.discount_percentage
          ? "percentage"
          : "amount",
        discountValue:
          editingOrder?.discount_percentage ||
          editingOrder?.discount_amount ||
          0,
        paymentMethod: editingOrder?.payment_method || "cash",
        paymentStatus: editingOrder?.payment_status || "unpaid",
        ncReason: (editingOrder as any)?.nc_reason || "",
        orderStatus: editingOrder?.status || "pending",
        priority: editingOrder?.priority || "normal",
      });
    }
  }, [editingOrder, menuItems]);

  const { fields, append, remove } = useFieldArray({
    control: form.control,
    name: "orderItems",
  });

  const watchedItems = form.watch("orderItems");
  const subtotal = watchedItems.reduce(
    (sum, item) => sum + (item.quantity || 0) * (item.unitPrice || 0),
    0,
  );

  const discountType = form.watch("discountType");
  const discountValue = form.watch("discountValue");
  const paymentStatus = form.watch("paymentStatus");
  const isNC = paymentStatus === "nc";

  const discountAmount =
    discountType === "percentage"
      ? (subtotal * (discountValue || 0)) / 100
      : discountValue || 0;

  const effectiveDiscountAmount = isNC ? subtotal : discountAmount;
  const orderTotal = isNC ? 0 : Math.max(0, subtotal - discountAmount);

  const onSubmit = async (values: OrderFormValues) => {
    try {
      setLoading(true);
      const isSubmitNC = values.paymentStatus === "nc";

      if (isSubmitNC && !values.ncReason?.trim()) {
        toast({
          variant: "destructive",
          title: "NC Reason Required",
          description: "Please select a reason for this non-chargeable order.",
        });
        setLoading(false);
        return;
      }

      const { data: profile } = await supabase
        .from("profiles")
        .select("restaurant_id")
        .eq("id", (await supabase.auth.getUser()).data.user?.id)
        .maybeSingle();

      if (!profile?.restaurant_id) {
        throw new Error("No restaurant found for user");
      }

      const orderData = {
        restaurant_id: profile.restaurant_id,
        customer_name:
          values.orderType === "dineIn"
            ? `Table ${values.tableNumber}`
            : values.customerName || "Take Away",
        customer_phone: values.customerPhone || null,
        items: values.orderItems.map((item) => {
          return formatOrderItemString(item.quantity, item.itemName, item.unitPrice, item.notes);
        }),
        total: isSubmitNC ? 0 : orderTotal,
        discount_amount: isSubmitNC ? subtotal : discountAmount || 0,
        discount_percentage: isSubmitNC
          ? 100
          : values.discountType === "percentage"
          ? values.discountValue
          : 0,
        ...(isSubmitNC && {
          original_subtotal: subtotal,
          discount_notes: "Non-Chargeable (100% off)",
          nc_reason: values.ncReason?.trim() || null,
        }),
        status: isSubmitNC
          ? "nc"
          : editingOrder
          ? values.orderStatus
          : "pending",
        source: editingOrder?.source || "manual",
        order_type: isSubmitNC
          ? "non-chargeable"
          : values.orderType === "dineIn"
          ? "dine-in"
          : "takeaway",
        attendant: values.attendant || attendantName || null,
        payment_method: isSubmitNC ? "nc" : values.paymentMethod || null,
        payment_status: values.paymentStatus || "unpaid",
        priority: values.priority || "normal",
      };

      const kitchenItems = values.orderItems.map((item) => ({
        name: item.itemName,
        quantity: item.quantity,
        price: item.unitPrice,
        notes: item.notes ? [item.notes] : [],
      }));

      if (editingOrder) {
        // Guard status -> "cancelled" with Manager PIN + full soft-cancel across orders/kitchen_orders/pos_transactions
        if (
          !isSubmitNC &&
          values.orderStatus === "cancelled" &&
          editingOrder.status !== "cancelled"
        ) {
          const [{ data: directOrder }, { data: directKitchen }] = await Promise.all([
            supabase
              .from("orders")
              .select("id")
              .eq("id", editingOrder.id)
              .maybeSingle(),
            supabase
              .from("kitchen_orders")
              .select("id, order_id")
              .eq("id", editingOrder.id)
              .maybeSingle(),
          ]);

          const resolvedOrderId = directOrder?.id || directKitchen?.order_id || null;
          let resolvedKitchenOrderId = directKitchen?.id || null;
          if (!resolvedKitchenOrderId && resolvedOrderId) {
            const { data: linkedKitchen } = await supabase
              .from("kitchen_orders")
              .select("id")
              .eq("order_id", resolvedOrderId)
              .maybeSingle();
            resolvedKitchenOrderId = linkedKitchen?.id || null;
          }

          cancelSucceededRef.current = false;
          setPendingCancelSubmit({
            restaurantId: activeRestaurantId || profile.restaurant_id,
            resolvedOrderId,
            resolvedKitchenOrderId,
            orderData,
            kitchenItems,
          });
          setLoading(false);
          return;
        }

        const { error: orderError } = await supabase
          .from("orders")
          .update(orderData)
          .eq("id", editingOrder.id);

        if (orderError) throw orderError;

        const { data: linkedKitchenOrder } = await supabase
          .from("kitchen_orders")
          .select("id")
          .eq("order_id", editingOrder.id)
          .maybeSingle();

        if (linkedKitchenOrder) {
          const { error: kitchenError } = await supabase
            .from("kitchen_orders")
            .update({
              items: kitchenItems,
              source: orderData.customer_name,
              ...(isSubmitNC && {
                order_type: "nc",
                nc_reason: values.ncReason?.trim() || null,
              }),
            })
            .eq("order_id", editingOrder.id);

          if (kitchenError) {
            console.error("Failed to update kitchen order:", kitchenError);
            toast({
              title: "Warning",
              description: "Order updated but kitchen sync failed.",
              variant: "destructive",
            });
          }
        }

        toast({
          title: "Success",
          description: "Order updated successfully",
        });
      } else {
        const { data: newOrder, error: orderError } = await supabase
          .from("orders")
          .insert([orderData])
          .select()
          .single();

        if (orderError) throw orderError;

        if (newOrder) {
          const { error: kitchenError } = await supabase
            .from("kitchen_orders")
            .insert({
              restaurant_id: profile.restaurant_id,
              source: orderData.customer_name,
              status: "new",
              items: kitchenItems,
              order_id: newOrder.id,
              order_type: toKitchenOrderType(orderData.order_type),
              customer_name: values.customerName,
              ...(isSubmitNC && { nc_reason: values.ncReason?.trim() || null }),
            });

          if (kitchenError) {
            console.error("Failed to create kitchen order:", kitchenError);
            toast({
              title: "Warning",
              description: "Order created but sent to kitchen failed.",
              variant: "destructive",
            });
          }
        }

        toast({
          title: "Success",
          description: "Order created successfully",
        });
      }

      queryClient.invalidateQueries({ queryKey: ["active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
      queryClient.invalidateQueries({ queryKey: ["qs-active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["all-orders"] });
      queryClient.invalidateQueries({ queryKey: ["orders"] });
      queryClient.invalidateQueries({ queryKey: ["quickserve-todays-count"] });
      queryClient.invalidateQueries({
        queryKey: ["quickserve-todays-revenue"],
      });

      onSuccess();
    } catch (error) {
      console.error("Error saving order:", error);
      toast({
        title: "Error",
        description: "Failed to save order. Please try again.",
        variant: "destructive",
      });
    } finally {
      setLoading(false);
    }
  };

  const executeAuthorizedFormCancel = async (
    reason: string,
    approvedByRole: ApprovedByRole,
  ) => {
    if (!editingOrder || !pendingCancelSubmit) return;
    const nowIso = new Date().toISOString();
    const staffName =
      [user?.first_name, user?.last_name].filter(Boolean).join(" ") ||
      user?.email ||
      "Staff";

    try {
      const { resolvedOrderId, resolvedKitchenOrderId } = pendingCancelSubmit;

      if (resolvedOrderId) {
        const { error: orderError } = await supabase
          .from("orders")
          .update({
            status: "cancelled",
            cancellation_reason: reason,
            cancelled_at: nowIso,
            cancelled_by: user?.id || null,
            cancelled_by_name: staffName,
            cancel_approved_by: approvedByRole,
            updated_at: nowIso,
          } as any)
          .eq("id", resolvedOrderId);

        if (orderError) throw orderError;

        const { error: txnError } = await supabase
          .from("pos_transactions")
          .update({ status: "cancelled" })
          .eq("order_id", resolvedOrderId);

        if (txnError) throw txnError;
      }

      if (resolvedKitchenOrderId) {
        const { error: kitchenError } = await supabase
          .from("kitchen_orders")
          .update({
            status: "cancelled",
            bumped_at: nowIso,
            updated_at: nowIso,
          })
          .eq("id", resolvedKitchenOrderId);

        if (kitchenError) throw kitchenError;
      } else if (resolvedOrderId) {
        const { error: kitchenError } = await supabase
          .from("kitchen_orders")
          .update({
            status: "cancelled",
            bumped_at: nowIso,
            updated_at: nowIso,
          })
          .eq("order_id", resolvedOrderId);

        if (kitchenError) throw kitchenError;
      }

      if (!resolvedOrderId && resolvedKitchenOrderId) {
        const { error: txnError } = await supabase
          .from("pos_transactions")
          .update({ status: "cancelled" })
          .eq("kitchen_order_id", resolvedKitchenOrderId);

        if (txnError) throw txnError;
      }

      toast({
        title: "Order Cancelled",
        description:
          approvedByRole === "manager_pin"
            ? "Order has been cancelled and logged (Manager PIN verified)."
            : "Order has been cancelled and logged.",
      });

      queryClient.invalidateQueries({ queryKey: ["active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
      queryClient.invalidateQueries({ queryKey: ["qs-active-orders"] });
      queryClient.invalidateQueries({ queryKey: ["all-orders"] });
      queryClient.invalidateQueries({ queryKey: ["orders"] });
      queryClient.invalidateQueries({ queryKey: ["quickserve-todays-count"] });
      queryClient.invalidateQueries({
        queryKey: ["quickserve-todays-revenue"],
      });
      queryClient.invalidateQueries({ queryKey: ["qsr-todays-revenue"] });

      cancelSucceededRef.current = true;
    } catch (error) {
      console.error("Error cancelling order:", error);
      toast({
        variant: "destructive",
        title: "Cancellation Failed",
        description: "Failed to cancel order. Please try again.",
      });
      throw error;
    }
  };

  const categories = Array.from(
    new Set(menuItems?.map((item) => item.category) || []),
  );
  const watchedOrderType = form.watch("orderType");

  // Short order ID for display
  const shortOrderId = editingOrder
    ? editingOrder.id.length > 8
      ? `#${editingOrder.id.substring(0, 8).toUpperCase()}`
      : `#${editingOrder.id.toUpperCase()}`
    : null;

  return (
    <div
      className="w-full max-w-[720px] mx-auto overflow-hidden flex flex-col"
      style={{
        background: "rgba(255,255,255,0.9)",
        backdropFilter: "blur(40px)",
        border: "1px solid rgba(255,255,255,0.92)",
        borderRadius: 20,
        boxShadow: "0 32px 80px rgba(29,78,216,0.22), 0 8px 24px rgba(0,0,0,0.1)",
        maxHeight: 'calc(100vh - 40px)',
      }}
    >
      {/* ═══ Modal Header Band ═══ */}
      <div className="flex-shrink-0 overflow-hidden" style={{ borderRadius: "20px 20px 0 0" }}>
        <div
          className="px-4 md:px-6 pt-4 pb-4 flex items-start justify-between relative"
          style={{
            background: "linear-gradient(135deg, #1e3a8a 0%, #1d4ed8 40%, #f97316 100%)",
          }}
        >
          {/* Decorative orbs */}
          <div className="absolute -right-8 -top-8 w-40 h-40 rounded-full bg-white/[0.06] pointer-events-none" />
          <div className="absolute left-0 bottom-0 w-20 h-20 rounded-full bg-white/[0.04] pointer-events-none translate-y-1/2 -translate-x-1/4" />

          <div className="relative z-10">
            <h2 className="text-lg font-extrabold text-white tracking-tight">
              {editingOrder ? `Edit Order ${shortOrderId}` : "New Order"}
            </h2>
            <p className="text-xs text-white/65 font-medium mt-0.5">
              {editingOrder
                ? `${editingOrder.customer_name} · Ordered ${new Date(editingOrder.created_at).toLocaleDateString()}`
                : "Create a new order"}
            </p>
          </div>

          {/* Close button */}
          <button
            onClick={onCancel}
            className="relative z-10 w-[30px] h-[30px] rounded-full bg-white/20 border border-white/30 flex items-center justify-center text-white text-sm font-semibold hover:bg-white/35 transition-all flex-shrink-0"
          >
            <X className="w-3.5 h-3.5" />
          </button>
        </div>
      </div>

      {/* ═══ Modal Body ═══ */}
      <div className="flex-1 overflow-y-auto px-4 md:px-6 py-4 md:py-5" style={{ scrollbarWidth: "thin" }}>
        <Form {...form}>
          <form onSubmit={form.handleSubmit(onSubmit)} id="order-form" className="space-y-5">

            {/* ── Order Type Toggle ── */}
            <div
              className="flex gap-1 p-1 rounded-xl"
              style={{ background: "rgba(29,78,216,0.07)" }}
            >
              <button
                type="button"
                onClick={() => form.setValue("orderType", "dineIn")}
                className={`flex-1 flex items-center justify-center gap-2 py-2.5 rounded-[9px] text-xs font-bold transition-all ${
                  watchedOrderType === "dineIn"
                    ? "bg-white text-blue-600 shadow-lg border border-blue-100"
                    : "text-slate-400 hover:text-slate-600"
                }`}
              >
                <Utensils className="w-3.5 h-3.5" />
                Dine In
              </button>
              <button
                type="button"
                onClick={() => form.setValue("orderType", "takeAway")}
                className={`flex-1 flex items-center justify-center gap-2 py-2.5 rounded-[9px] text-xs font-bold transition-all ${
                  watchedOrderType === "takeAway"
                    ? "bg-white text-blue-600 shadow-lg border border-blue-100"
                    : "text-slate-400 hover:text-slate-600"
                }`}
              >
                <ShoppingBag className="w-3.5 h-3.5" />
                Take Away
              </button>
            </div>

            {/* ── Customer / Table Fields ── */}
            {watchedOrderType === "dineIn" ? (
              <div className="grid grid-cols-2 gap-3">
                <FormField
                  control={form.control}
                  name="tableNumber"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                        Table
                      </FormLabel>
                      <Select onValueChange={field.onChange} value={field.value}>
                        <FormControl>
                          <SelectTrigger
                            className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium focus:border-blue-300 focus:ring-2 focus:ring-blue-100"
                          >
                            <SelectValue placeholder="Select table..." />
                          </SelectTrigger>
                        </FormControl>
                        <SelectContent>
                          {tables?.map((table) => (
                            <SelectItem
                              key={table.id}
                              value={table.name || String(table.id)}
                            >
                              🪑 Table {table.name} ({table.capacity} seats)
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="customerPhone"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                        Phone Number
                      </FormLabel>
                      <FormControl>
                        <Input
                          {...field}
                          placeholder="Enter phone number…"
                          className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium placeholder:text-slate-300 focus:border-blue-300 focus:ring-2 focus:ring-blue-100"
                        />
                      </FormControl>
                    </FormItem>
                  )}
                />
              </div>
            ) : (
              <div className="grid grid-cols-2 gap-3">
                <FormField
                  control={form.control}
                  name="customerName"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                        Customer Name
                      </FormLabel>
                      <FormControl>
                        <Input
                          {...field}
                          placeholder="Walk-in Customer"
                          className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium placeholder:text-slate-300 focus:border-blue-300 focus:ring-2 focus:ring-blue-100"
                        />
                      </FormControl>
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="customerPhone"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                        Phone Number
                      </FormLabel>
                      <FormControl>
                        <Input
                          {...field}
                          placeholder="Enter phone number…"
                          className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium placeholder:text-slate-300 focus:border-blue-300 focus:ring-2 focus:ring-blue-100"
                        />
                      </FormControl>
                    </FormItem>
                  )}
                />
              </div>
            )}

            {/* ── Items Section ── */}
            <div>
              <div className="flex items-center justify-between mb-2.5">
                <span className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                  Items ({fields.length})
                </span>
                <button
                  type="button"
                  onClick={() =>
                    append({
                      category: "",
                      itemName: "",
                      quantity: 1,
                      notes: "",
                      unitPrice: 0,
                    })
                  }
                  className="flex items-center gap-1 text-[11px] font-bold text-white px-3 py-1 rounded-[7px] transition-all hover:-translate-y-px"
                  style={{
                    background: "linear-gradient(135deg, #f97316 0%, #1d4ed8 100%)",
                    boxShadow: "0 3px 10px rgba(249,115,22,0.35)",
                  }}
                >
                  <Plus className="w-3 h-3" /> Add Item
                </button>
              </div>

              {/* Items List */}
              <div className="space-y-2 max-h-[220px] overflow-y-auto pr-1" style={{ scrollbarWidth: "thin" }}>
                {fields.length === 0 && (
                  <div className="text-center py-8 text-slate-300">
                    <ShoppingBag className="h-8 w-8 mx-auto mb-2 opacity-50" />
                    <p className="text-xs">No items yet</p>
                  </div>
                )}

                {fields.map((field, index) => (
                  <div
                    key={field.id}
                    className="flex flex-wrap items-center gap-2 px-3 py-2.5 rounded-xl transition-all hover:bg-white hover:border-blue-200 hover:shadow-md"
                    style={{
                      background: "rgba(255,255,255,0.78)",
                      border: "1.5px solid rgba(29,78,216,0.09)",
                      backdropFilter: "blur(10px)",
                    }}
                  >
                    {/* Number badge */}
                    <div
                      className="w-[22px] h-[22px] rounded-full flex items-center justify-center text-[10px] font-bold text-white flex-shrink-0"
                      style={{
                        background: "linear-gradient(135deg, #f97316 0%, #1d4ed8 100%)",
                        boxShadow: "0 2px 8px rgba(249,115,22,0.35)",
                      }}
                    >
                      {index + 1}
                    </div>

                    {/* Item name / select */}
                    <div className="flex-1 min-w-0">
                      <FormField
                        control={form.control}
                        name={`orderItems.${index}.itemName`}
                        render={({ field: itemField }) => (
                          <FormItem className="space-y-0">
                            {itemField.value && itemField.value.trim() !== "" ? (
                              <div className="flex items-center gap-2">
                                <span className="text-[13px] font-bold text-slate-800 truncate">
                                  {itemField.value}
                                </span>
                              </div>
                            ) : (
                              <div className="space-y-1">
                                <FormField
                                  control={form.control}
                                  name={`orderItems.${index}.category`}
                                  render={({ field: catField }) => (
                                    <Select
                                      onValueChange={catField.onChange}
                                      value={catField.value}
                                    >
                                      <SelectTrigger className="h-7 text-[10px] rounded-lg border-slate-200">
                                        <SelectValue placeholder="Category..." />
                                      </SelectTrigger>
                                      <SelectContent>
                                        {categories.map((category) => (
                                          <SelectItem key={category} value={category || "other"} className="text-xs">
                                            {category}
                                          </SelectItem>
                                        ))}
                                      </SelectContent>
                                    </Select>
                                  )}
                                />
                                <Select
                                  onValueChange={(value) => {
                                    const menuItem = menuItems?.find(
                                      (item) => item.name === value,
                                    );
                                    if (menuItem) {
                                      form.setValue(`orderItems.${index}.unitPrice`, menuItem.price);
                                      form.setValue(`orderItems.${index}.category`, menuItem.category);
                                    }
                                    itemField.onChange(value);
                                  }}
                                  value={itemField.value}
                                >
                                  <SelectTrigger className="h-7 text-[10px] rounded-lg border-slate-200">
                                    <SelectValue placeholder="Select item..." />
                                  </SelectTrigger>
                                  <SelectContent>
                                    {menuItems
                                      ?.filter(
                                        (item) =>
                                          !form.watch(`orderItems.${index}.category`) ||
                                          item.category === form.watch(`orderItems.${index}.category`),
                                      )
                                      .map((item) => (
                                        <SelectItem key={item.id} value={item.name || item.id} className="text-xs">
                                          {item.name} - {currencySymbol}{item.price}
                                        </SelectItem>
                                      ))}
                                  </SelectContent>
                                </Select>
                              </div>
                            )}
                          </FormItem>
                        )}
                      />
                    </div>

                    {/* Price label */}
                    <span className="font-mono text-[10px] md:text-[11px] font-semibold text-slate-400 flex-shrink-0">
                      {currencySymbol}{form.watch(`orderItems.${index}.unitPrice`) || 0}ea
                    </span>

                    {/* Quantity control */}
                    <div
                      className="flex items-center rounded-[9px] overflow-hidden flex-shrink-0"
                      style={{
                        border: "1.5px solid rgba(29,78,216,0.18)",
                        background: "rgba(255,255,255,0.92)",
                      }}
                    >
                      <FormField
                        control={form.control}
                        name={`orderItems.${index}.quantity`}
                        render={({ field: qtyField }) => (
                          <>
                            <button
                              type="button"
                              onClick={() => qtyField.onChange(Math.max(1, (qtyField.value || 1) - 1))}
                              className="w-7 h-7 flex items-center justify-center text-slate-500 hover:bg-blue-50 hover:text-blue-600 font-bold text-sm transition-all"
                            >
                              −
                            </button>
                            <span className="px-2 font-mono text-[13px] font-bold text-slate-800 min-w-[30px] text-center leading-7">
                              {qtyField.value}
                            </span>
                            <button
                              type="button"
                              onClick={() => qtyField.onChange((qtyField.value || 1) + 1)}
                              className="w-7 h-7 flex items-center justify-center text-slate-500 hover:bg-blue-50 hover:text-blue-600 font-bold text-sm transition-all"
                            >
                              +
                            </button>
                          </>
                        )}
                      />
                    </div>

                    {/* Subtotal */}
                    <span className="font-mono text-[11px] font-bold text-blue-600 min-w-[40px] text-right flex-shrink-0">
                      {currencySymbol}
                      {((form.watch(`orderItems.${index}.quantity`) || 0) *
                        (form.watch(`orderItems.${index}.unitPrice`) || 0)).toFixed(0)}
                    </span>

                    {/* Delete */}
                    <button
                      type="button"
                      onClick={() => remove(index)}
                      className="text-slate-300 hover:text-red-500 hover:bg-red-50 p-1 rounded-md transition-all flex-shrink-0"
                    >
                      <X className="w-3.5 h-3.5" />
                    </button>
                  </div>
                ))}
              </div>
            </div>

            {/* ── Divider ── */}
            <div className="h-px" style={{ background: "linear-gradient(90deg, transparent, rgba(29,78,216,0.18), transparent)" }} />

            {/* ── Discount Section ── */}
            <div>
              <div className="text-[10px] font-bold text-slate-400 uppercase tracking-widest mb-2.5">
                Discount
              </div>
              <div className="grid grid-cols-2 gap-3">
                <FormField
                  control={form.control}
                  name="discountType"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                        Discount Type
                      </FormLabel>
                      <Select onValueChange={field.onChange} value={field.value}>
                        <FormControl>
                          <SelectTrigger className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-xs font-medium">
                            <SelectValue placeholder="Type" />
                          </SelectTrigger>
                        </FormControl>
                        <SelectContent>
                          <SelectItem value="amount">Amount ({currencySymbol})</SelectItem>
                          <SelectItem value="percentage">Percentage (%)</SelectItem>
                        </SelectContent>
                      </Select>
                    </FormItem>
                  )}
                />
                <FormField
                  control={form.control}
                  name="discountValue"
                  render={({ field }) => (
                    <FormItem>
                      <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                        Discount Value
                      </FormLabel>
                      <FormControl>
                        <Input
                          type="number"
                          placeholder="0"
                          {...field}
                          onChange={(e) =>
                            field.onChange(parseFloat(e.target.value) || 0)
                          }
                          className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium focus:border-blue-300 focus:ring-2 focus:ring-blue-100"
                        />
                      </FormControl>
                    </FormItem>
                  )}
                />
              </div>
            </div>

            {/* ── Summary Box ── */}
            <div
              className="p-4 rounded-[14px]"
              style={{
                background: "linear-gradient(135deg, rgba(29,78,216,0.06), rgba(249,115,22,0.06))",
                border: "1.5px solid rgba(29,78,216,0.13)",
                backdropFilter: "blur(10px)",
              }}
            >
              <div className="flex justify-between text-[13px] text-slate-500 mb-2 font-medium">
                <span>Subtotal</span>
                <span className="font-mono">{currencySymbol}{subtotal.toFixed(0)}</span>
              </div>
              <div className="flex justify-between text-[13px] mb-2 font-medium">
                <span className="text-slate-500">
                  {isNC ? "Non-Chargeable (100% off)" : "Discount"}
                </span>
                <span className="font-mono text-red-500">−{currencySymbol}{effectiveDiscountAmount.toFixed(0)}</span>
              </div>
              <div
                className="flex justify-between text-base font-extrabold text-slate-800 pt-2.5 mt-1"
                style={{ borderTop: "1.5px solid rgba(29,78,216,0.13)" }}
              >
                <span>Total payable</span>
                <span
                  className="text-lg font-mono"
                  style={{
                    background: "linear-gradient(135deg, #f97316 0%, #1d4ed8 100%)",
                    WebkitBackgroundClip: "text",
                    WebkitTextFillColor: "transparent",
                  }}
                >
                  {currencySymbol}{orderTotal.toFixed(2)}
                </span>
              </div>
            </div>

            {/* ── Payment & Status Section (Edit mode) ── */}
            {editingOrder && (
              <>
                <div className="h-px" style={{ background: "linear-gradient(90deg, transparent, rgba(29,78,216,0.18), transparent)" }} />
                <div>
                  <div className="text-[10px] font-bold text-slate-400 uppercase tracking-widest mb-2.5 flex items-center gap-1">
                    <CreditCard className="w-3 h-3" /> Payment & Status
                  </div>
                  <div className="grid grid-cols-2 gap-3">
                    <FormField
                      control={form.control}
                      name="paymentMethod"
                      render={({ field }) => (
                        <FormItem>
                          <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                            Payment Method
                          </FormLabel>
                          <Select onValueChange={field.onChange} value={field.value}>
                            <FormControl>
                              <SelectTrigger className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium">
                                <SelectValue placeholder="Select method..." />
                              </SelectTrigger>
                            </FormControl>
                            <SelectContent>
                              <SelectItem value="cash">💵 Cash</SelectItem>
                              <SelectItem value="card">💳 Card</SelectItem>
                              <SelectItem value="upi">📱 UPI</SelectItem>
                              <SelectItem value="qr">🔲 QR Payment</SelectItem>
                              <SelectItem value="online">🌐 Online Banking</SelectItem>
                              <SelectItem value="split">🔀 Split Payment</SelectItem>
                            </SelectContent>
                          </Select>
                        </FormItem>
                      )}
                    />
                    <FormField
                      control={form.control}
                      name="paymentStatus"
                      render={({ field }) => (
                        <FormItem>
                          <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                            Payment Status
                          </FormLabel>
                          <Select onValueChange={field.onChange} value={field.value}>
                            <FormControl>
                              <SelectTrigger className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium">
                                <SelectValue placeholder="Select status..." />
                              </SelectTrigger>
                            </FormControl>
                            <SelectContent>
                              <SelectItem value="unpaid">⏳ Unpaid</SelectItem>
                              <SelectItem value="paid">✅ Paid</SelectItem>
                              <SelectItem value="partial">🔄 Partial</SelectItem>
                              <SelectItem value="refunded">↩️ Refunded</SelectItem>
                              <SelectItem value="nc">🚫 Non-Chargeable</SelectItem>
                            </SelectContent>
                          </Select>
                        </FormItem>
                      )}
                    />
                    <FormField
                      control={form.control}
                      name="orderStatus"
                      render={({ field }) => (
                        <FormItem>
                          <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                            Order Status
                          </FormLabel>
                          <Select onValueChange={field.onChange} value={field.value}>
                            <FormControl>
                              <SelectTrigger className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium">
                                <SelectValue placeholder="Select status..." />
                              </SelectTrigger>
                            </FormControl>
                            <SelectContent>
                              <SelectItem value="pending">🟡 Pending</SelectItem>
                              <SelectItem value="preparing">🔵 Preparing</SelectItem>
                              <SelectItem value="ready">🟢 Ready</SelectItem>
                              <SelectItem value="completed">✅ Completed</SelectItem>
                              <SelectItem value="held">⏸️ Held</SelectItem>
                              <SelectItem value="cancelled">❌ Cancelled</SelectItem>
                            </SelectContent>
                          </Select>
                        </FormItem>
                      )}
                    />
                    <FormField
                      control={form.control}
                      name="priority"
                      render={({ field }) => (
                        <FormItem>
                          <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest">
                            Priority
                          </FormLabel>
                          <Select onValueChange={field.onChange} value={field.value}>
                            <FormControl>
                              <SelectTrigger className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium">
                                <SelectValue placeholder="Select priority..." />
                              </SelectTrigger>
                            </FormControl>
                            <SelectContent>
                              <SelectItem value="normal">🟢 Normal</SelectItem>
                              <SelectItem value="rush">🟠 Rush</SelectItem>
                              <SelectItem value="vip">⭐ VIP</SelectItem>
                            </SelectContent>
                          </Select>
                        </FormItem>
                      )}
                    />
                  </div>
                  {isNC && (
                    <div className="mt-3">
                      <FormField
                        control={form.control}
                        name="ncReason"
                        render={({ field }) => (
                          <FormItem>
                            <FormLabel className="text-[10px] font-bold text-amber-600 uppercase tracking-widest">
                              Non-Chargeable Reason *
                            </FormLabel>
                            <Select onValueChange={field.onChange} value={field.value || ""}>
                              <FormControl>
                                <SelectTrigger className="h-10 rounded-[10px] border-amber-200 bg-amber-50/70 text-sm font-medium">
                                  <SelectValue placeholder="Select NC reason..." />
                                </SelectTrigger>
                              </FormControl>
                              <SelectContent>
                                {NC_REASON_OPTIONS.map((opt) => (
                                  <SelectItem key={opt.value} value={opt.value}>
                                    {opt.label.trim()}
                                  </SelectItem>
                                ))}
                              </SelectContent>
                            </Select>
                          </FormItem>
                        )}
                      />
                    </div>
                  )}
                </div>
              </>
            )}

            {/* ── Special Instructions ── */}
            {editingOrder && (
              <FormField
                control={form.control}
                name="specialInstructions"
                render={({ field }) => (
                  <FormItem>
                    <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest flex items-center gap-1">
                      <FileText className="w-3 h-3" /> Special Instructions / Notes
                    </FormLabel>
                    <FormControl>
                      <Textarea
                        {...field}
                        placeholder="Any special instructions, notes, or NC reason..."
                        className="min-h-[60px] rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium placeholder:text-slate-300 focus:border-blue-300 focus:ring-2 focus:ring-blue-100 resize-none"
                      />
                    </FormControl>
                  </FormItem>
                )}
              />
            )}

            {/* ── Attendant ── */}
            <FormField
              control={form.control}
              name="attendant"
              render={({ field }) => (
                <FormItem>
                  <FormLabel className="text-[10px] font-bold text-slate-400 uppercase tracking-widest flex items-center gap-1">
                    <User className="w-3 h-3" /> Attendant
                  </FormLabel>
                  <Select onValueChange={field.onChange} value={field.value}>
                    <FormControl>
                      <SelectTrigger className="h-10 rounded-[10px] border-blue-100 bg-white/85 text-sm font-medium">
                        <SelectValue placeholder="Select attendant..." />
                      </SelectTrigger>
                    </FormControl>
                    <SelectContent>
                      {staffMembers?.map((staff) => {
                        const fullName = `${staff.first_name || ""} ${
                          staff.last_name || ""
                        }`.trim();
                        return (
                          <SelectItem
                            key={staff.id}
                            value={fullName || staff.id}
                          >
                            {staff.first_name} {staff.last_name}
                          </SelectItem>
                        );
                      })}
                    </SelectContent>
                  </Select>
                </FormItem>
              )}
            />
          </form>
        </Form>
      </div>

      {/* ═══ Modal Footer ═══ */}
      <div
        className="flex gap-2 px-4 md:px-6 py-3 md:py-4 flex-shrink-0"
        style={{
          borderTop: "1px solid rgba(29,78,216,0.09)",
          background: "rgba(255,255,255,0.65)",
          backdropFilter: "blur(20px)",
        }}
      >
        <button
          type="button"
          onClick={onCancel}
          disabled={loading}
          className="flex-1 flex items-center justify-center py-2.5 rounded-[10px] text-[12px] md:text-[13px] font-bold text-slate-500 bg-white/92 border-[1.5px] border-blue-100 transition-all hover:bg-white disabled:opacity-50"
        >
          Cancel
        </button>
        <button
          type="submit"
          form="order-form"
          disabled={loading || (!isNC && orderTotal === 0) || (isNC && subtotal <= 0)}
          className="flex-[1.5] flex items-center justify-center py-2.5 rounded-[10px] text-[12px] md:text-[13px] font-bold text-white transition-all hover:-translate-y-px disabled:opacity-50"
          style={{
            background: "linear-gradient(135deg, #1e3a8a 0%, #1d4ed8 40%, #f97316 100%)",
            boxShadow: "0 6px 20px rgba(29,78,216,0.35)",
          }}
        >
          {loading ? (
            <span className="flex items-center gap-2">
              <Loader2 className="w-4 h-4 animate-spin" />
              Processing...
            </span>
          ) : editingOrder ? (
            "Save changes"
          ) : (
            "Create Order"
          )}
        </button>
      </div>

      <ManagerPinCancelModal
        open={pendingCancelSubmit !== null}
        onOpenChange={(open) => {
          if (!open) {
            setPendingCancelSubmit(null);
            if (cancelSucceededRef.current) {
              cancelSucceededRef.current = false;
              onSuccess();
            }
          }
        }}
        restaurantId={pendingCancelSubmit?.restaurantId || activeRestaurantId || null}
        target={
          editingOrder && pendingCancelSubmit
            ? {
                orderId: pendingCancelSubmit.resolvedOrderId,
                kitchenOrderId: pendingCancelSubmit.resolvedKitchenOrderId,
                billNumber: editingOrder.customer_name || `#${editingOrder.id.slice(0, 6)}`,
                tableName: editingOrder.customer_name,
                customerName: editingOrder.customer_name,
                itemsSummary: formatItemsSummary(editingOrder.items),
                amount: Number(editingOrder.total) || Number(orderTotal) || 0,
                paymentMethod: editingOrder.payment_method || null,
                orderStatus: editingOrder.status,
                source: "orders",
              }
            : null
        }
        onAuthorizedCancel={executeAuthorizedFormCancel}
      />
    </div>
  );
};

export default ImprovedAddOrderForm;
