import React, { useState, useEffect, useRef, useCallback, useMemo } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useAuth } from "@/hooks/useAuth";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useToast } from "@/hooks/use-toast";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Textarea } from "@/components/ui/textarea";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import {
  Bell,
  BellOff,
  Check,
  CheckCircle2,
  Clock,
  Edit3,
  Loader2,
  Minus,
  Plus,
  QrCode,
  Sparkles,
  Trash2,
  Utensils,
  X,
  MessageSquare,
  Phone,
  BedDouble,
} from "lucide-react";

interface EditableQRItem {
  key: string;
  menuItemId?: string;
  name: string;
  quantity: number;
  price: number;
  modifiers: string[];
  specialInstructions: string;
}

interface QROrderRow {
  id: string;
  restaurant_id: string;
  customer_name: string;
  customer_phone?: string | null;
  entity_name?: string | null;
  order_type?: string | null;
  table_id?: string | null;
  room_id?: string | null;
  items: string[];
  kitchen_items?: unknown;
  delivery_notes?: string | null;
  total: number;
  status: string;
  kitchen_status?: string | null;
  is_qr_order?: boolean | null;
  created_at: string;
  updated_at?: string;
}

interface QROrderApprovalQueueProps {
  onOrderUpdated?: () => void;
}

const CHIME_STORAGE_KEY = "qr_approval_chime_enabled";

const REJECT_PRESETS = [
  "Item out of stock",
  "Kitchen unable to fulfill right now",
  "Duplicate order",
  "Invalid table / room number",
  "Restaurant closing soon",
];

function parseOrderItems(order: QROrderRow): EditableQRItem[] {
  if (Array.isArray(order.kitchen_items) && order.kitchen_items.length > 0) {
    return order.kitchen_items.map((raw, idx) => {
      const obj = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
      const menuItemId =
        typeof obj.menuItemId === "string"
          ? obj.menuItemId
          : typeof obj.id === "string"
            ? obj.id
            : undefined;
      const modifiers = Array.isArray(obj.modifiers)
        ? obj.modifiers.map((m) => String(m))
        : Array.isArray(obj.notes)
          ? obj.notes.map((n) => String(n))
          : [];
      return {
        key: `${menuItemId || "item"}-${idx}`,
        menuItemId,
        name: String(obj.name || "Item"),
        quantity: Math.max(1, Number(obj.quantity) || 1),
        price: Math.max(0, Number(obj.price) || 0),
        modifiers,
        specialInstructions:
          typeof obj.specialInstructions === "string" ? obj.specialInstructions : "",
      };
    });
  }

  const formatted = Array.isArray(order.items) ? order.items : [];
  return formatted.map((entry, idx) => {
    const raw = String(entry || "").trim();
    const match = raw.match(/^(\d+)x\s+(.+?)(?:\s*\(([^)]+)\))?(?:\s*@([\d.]+))?$/);
    if (match) {
      return {
        key: `parsed-${idx}`,
        name: match[2].trim(),
        quantity: Math.max(1, Number(match[1]) || 1),
        price: match[4] ? Math.max(0, Number(match[4])) : 0,
        modifiers: match[3]
          ? match[3]
              .split(",")
              .map((s) => s.trim())
              .filter(Boolean)
          : [],
        specialInstructions: "",
      };
    }
    return {
      key: `raw-${idx}`,
      name: raw || "Item",
      quantity: 1,
      price: 0,
      modifiers: [],
      specialInstructions: "",
    };
  });
}

function formatWaitDuration(createdAt: string, nowMs: number): {
  label: string;
  urgency: "normal" | "warn" | "urgent";
} {
  const diffSec = Math.max(0, Math.floor((nowMs - new Date(createdAt).getTime()) / 1000));
  const mins = Math.floor(diffSec / 60);
  const secs = diffSec % 60;
  const label = mins > 0 ? `${mins}m ${secs.toString().padStart(2, "0")}s` : `${secs}s`;
  const urgency = mins >= 5 ? "urgent" : mins >= 2 ? "warn" : "normal";
  return { label, urgency };
}

export const QROrderApprovalQueue: React.FC<QROrderApprovalQueueProps> = ({
  onOrderUpdated,
}) => {
  const { restaurantId } = useRestaurantId();
  const { user } = useAuth();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { toast } = useToast();
  const queryClient = useQueryClient();

  const [chimeEnabled, setChimeEnabled] = useState<boolean>(() => {
    try {
      const saved = localStorage.getItem(CHIME_STORAGE_KEY);
      return saved === null ? true : saved === "true";
    } catch {
      return true;
    }
  });
  const [nowMs, setNowMs] = useState(() => Date.now());
  const [busyOrderId, setBusyOrderId] = useState<string | null>(null);
  const [editingOrderId, setEditingOrderId] = useState<string | null>(null);
  const [editItems, setEditItems] = useState<EditableQRItem[]>([]);
  const [editNotes, setEditNotes] = useState<string>("");
  const [rejectTarget, setRejectTarget] = useState<QROrderRow | null>(null);
  const [rejectPreset, setRejectPreset] = useState<string>(REJECT_PRESETS[0]);
  const [customRejectReason, setCustomRejectReason] = useState<string>("");

  const audioCtxRef = useRef<AudioContext | null>(null);
  const seenPendingIdsRef = useRef<Set<string>>(new Set());
  const initialLoadDoneRef = useRef<boolean>(false);

  const playChime = useCallback(() => {
    if (!chimeEnabled) return;
    try {
      const AudioCtx =
        window.AudioContext ||
        (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (!AudioCtx) return;
      if (!audioCtxRef.current) {
        audioCtxRef.current = new AudioCtx();
      }
      const ctx = audioCtxRef.current;
      if (ctx.state === "suspended") {
        void ctx.resume();
      }

      const now = ctx.currentTime;
      const notes = [587.33, 880]; // D5 -> A5 chime
      notes.forEach((freq, i) => {
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.type = "triangle";
        osc.frequency.setValueAtTime(freq, now + i * 0.14);
        gain.gain.setValueAtTime(0.001, now + i * 0.14);
        gain.gain.exponentialRampToValueAtTime(0.18, now + i * 0.14 + 0.02);
        gain.gain.exponentialRampToValueAtTime(0.001, now + i * 0.14 + 0.38);
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(now + i * 0.14);
        osc.stop(now + i * 0.14 + 0.4);
      });
    } catch {
      // Ignore Web Audio errors when autoplay is blocked
    }
  }, [chimeEnabled]);

  const toggleChime = () => {
    const next = !chimeEnabled;
    setChimeEnabled(next);
    try {
      localStorage.setItem(CHIME_STORAGE_KEY, String(next));
    } catch {
      // Ignore storage errors
    }
    if (next) {
      // Unlock and preview chime on explicit user click
      try {
        const AudioCtx =
          window.AudioContext ||
          (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
        if (AudioCtx) {
          if (!audioCtxRef.current) audioCtxRef.current = new AudioCtx();
          if (audioCtxRef.current.state === "suspended") {
            void audioCtxRef.current.resume();
          }
          const now = audioCtxRef.current.currentTime;
          const osc = audioCtxRef.current.createOscillator();
          const gain = audioCtxRef.current.createGain();
          osc.type = "triangle";
          osc.frequency.setValueAtTime(784, now);
          gain.gain.setValueAtTime(0.001, now);
          gain.gain.exponentialRampToValueAtTime(0.12, now + 0.02);
          gain.gain.exponentialRampToValueAtTime(0.001, now + 0.22);
          osc.connect(gain);
          gain.connect(audioCtxRef.current.destination);
          osc.start(now);
          osc.stop(now + 0.25);
        }
      } catch {
        // Ignore audio errors
      }
    }
  };

  const queryKey = useMemo(
    () => ["qr-approval-queue", restaurantId],
    [restaurantId]
  );

  const { data: queueOrders = [], isLoading } = useQuery<QROrderRow[]>({
    queryKey,
    enabled: Boolean(restaurantId && user),
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("orders")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .eq("is_qr_order", true)
        .in("status", ["pending_approval", "ready"])
        .order("created_at", { ascending: true });

      if (error) throw error;
      return (data || []) as QROrderRow[];
    },
    staleTime: 0,
  });

  // Play chime when new pending_approval orders appear
  useEffect(() => {
    const pendingIds = queueOrders
      .filter((o) => o.status === "pending_approval")
      .map((o) => o.id);

    if (!initialLoadDoneRef.current) {
      if (!isLoading) {
        initialLoadDoneRef.current = true;
        pendingIds.forEach((id) => seenPendingIdsRef.current.add(id));
      }
      return;
    }

    let hasNewPending = false;
    for (const id of pendingIds) {
      if (!seenPendingIdsRef.current.has(id)) {
        seenPendingIdsRef.current.add(id);
        hasNewPending = true;
      }
    }

    if (hasNewPending) {
      playChime();
    }
  }, [queueOrders, isLoading, playChime]);

  // Realtime subscription to orders for current restaurant
  useEffect(() => {
    if (!restaurantId || !user) return;

    const channel = supabase
      .channel(`qr-approval-queue-${restaurantId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "orders",
          filter: `restaurant_id=eq.${restaurantId}`,
        },
        (payload) => {
          const nextRow = (payload.new || {}) as Partial<QROrderRow>;
          const prevRow = (payload.old || {}) as Partial<QROrderRow>;
          const touchesQR =
            Boolean(nextRow.is_qr_order) ||
            Boolean(prevRow.is_qr_order) ||
            nextRow.status === "pending_approval" ||
            nextRow.status === "ready" ||
            prevRow.status === "pending_approval" ||
            prevRow.status === "ready";

          if (!touchesQR) return;

          if (
            payload.eventType === "INSERT" &&
            nextRow.is_qr_order &&
            nextRow.status === "pending_approval" &&
            nextRow.id
          ) {
            if (!seenPendingIdsRef.current.has(nextRow.id)) {
              seenPendingIdsRef.current.add(nextRow.id);
              playChime();
              toast({
                title: `New QR Order · ${nextRow.entity_name || "Table"}`,
                description: `${nextRow.customer_name || "Guest"} placed an order awaiting approval.`,
              });
            }
          }

          queryClient.invalidateQueries({ queryKey });
          queryClient.invalidateQueries({ queryKey: ["all-orders"] });
        }
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [restaurantId, user, queryClient, queryKey, playChime, toast]);

  // Live wait timer tick only while queue has items
  useEffect(() => {
    if (queueOrders.length === 0) return;
    const timer = setInterval(() => setNowMs(Date.now()), 1000);
    return () => clearInterval(timer);
  }, [queueOrders.length]);

  const pendingOrders = useMemo(
    () => queueOrders.filter((o) => o.status === "pending_approval"),
    [queueOrders]
  );
  const readyOrders = useMemo(
    () => queueOrders.filter((o) => o.status === "ready"),
    [queueOrders]
  );

  const invalidateAllOrderViews = useCallback(() => {
    queryClient.invalidateQueries({ queryKey });
    queryClient.invalidateQueries({ queryKey: ["all-orders"] });
    queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
    queryClient.invalidateQueries({ queryKey: ["orders"] });
    onOrderUpdated?.();
  }, [queryClient, queryKey, onOrderUpdated]);

  const invokeManageQROrder = async (body: Record<string, unknown>) => {
    const { data, error } = await supabase.functions.invoke("manage-qr-order", {
      body,
    });
    if (error) {
      throw new Error(error.message || "Failed to update QR order");
    }
    if (!data?.success) {
      throw new Error(data?.error || "Failed to update QR order");
    }
    return data;
  };

  const handleAccept = async (order: QROrderRow, edited = false) => {
    setBusyOrderId(order.id);
    try {
      const payload: Record<string, unknown> = {
        action: "accept",
        orderId: order.id,
      };

      if (edited) {
        if (editItems.length === 0) {
          toast({
            variant: "destructive",
            title: "No items left",
            description: "Reject the order instead if all items are removed.",
          });
          setBusyOrderId(null);
          return;
        }
        payload.items = editItems.map((item) => ({
          menuItemId: item.menuItemId,
          id: item.menuItemId,
          name: item.name,
          quantity: item.quantity,
          price: item.price,
          modifiers: item.modifiers,
          specialInstructions: item.specialInstructions,
        }));
        payload.notes = editNotes.trim() || null;
      }

      await invokeManageQROrder(payload);
      toast({
        title: "Order Sent to Kitchen",
        description: `${order.entity_name || "QR Order"} for ${order.customer_name} confirmed.`,
      });
      if (edited) {
        setEditingOrderId(null);
        setEditItems([]);
        setEditNotes("");
      }
      invalidateAllOrderViews();
    } catch (err) {
      toast({
        variant: "destructive",
        title: "Accept Failed",
        description: err instanceof Error ? err.message : "Could not accept QR order",
      });
    } finally {
      setBusyOrderId(null);
    }
  };

  const handleRejectConfirm = async () => {
    if (!rejectTarget) return;
    const reason =
      rejectPreset === "Other"
        ? customRejectReason.trim() || "Rejected by staff"
        : customRejectReason.trim()
          ? `${rejectPreset}: ${customRejectReason.trim()}`
          : rejectPreset;

    setBusyOrderId(rejectTarget.id);
    try {
      await invokeManageQROrder({
        action: "reject",
        orderId: rejectTarget.id,
        reason,
        rejectedReason: reason,
      });
      toast({
        title: "QR Order Rejected",
        description: `Order for ${rejectTarget.customer_name} was rejected.`,
      });
      setRejectTarget(null);
      setCustomRejectReason("");
      invalidateAllOrderViews();
    } catch (err) {
      toast({
        variant: "destructive",
        title: "Reject Failed",
        description: err instanceof Error ? err.message : "Could not reject QR order",
      });
    } finally {
      setBusyOrderId(null);
    }
  };

  const handleMarkServed = async (order: QROrderRow) => {
    setBusyOrderId(order.id);
    try {
      await invokeManageQROrder({
        action: "mark_served",
        orderId: order.id,
      });
      toast({
        title: "Order Served",
        description: `${order.entity_name || "QR Order"} marked as served.`,
      });
      invalidateAllOrderViews();
    } catch (err) {
      toast({
        variant: "destructive",
        title: "Update Failed",
        description: err instanceof Error ? err.message : "Could not mark order served",
      });
    } finally {
      setBusyOrderId(null);
    }
  };

  const startEditing = (order: QROrderRow) => {
    setEditingOrderId(order.id);
    setEditItems(parseOrderItems(order));
    setEditNotes(order.delivery_notes || "");
  };

  const updateItemQty = (key: string, delta: number) => {
    setEditItems((prev) =>
      prev
        .map((item) =>
          item.key === key ? { ...item, quantity: item.quantity + delta } : item
        )
        .filter((item) => item.quantity > 0)
    );
  };

  const removeEditItem = (key: string) => {
    setEditItems((prev) => prev.filter((item) => item.key !== key));
  };

  if (!user || !restaurantId) return null;

  return (
    <div className="mb-5">
      {/* Compact Header Bar (always visible so staff can toggle sound chime) */}
      <div
        className={`rounded-2xl border backdrop-blur-xl transition-all ${
          pendingOrders.length > 0
            ? "bg-gradient-to-r from-amber-50/95 via-orange-50/95 to-rose-50/90 border-amber-300 shadow-lg shadow-amber-500/15"
            : readyOrders.length > 0
              ? "bg-gradient-to-r from-emerald-50/95 to-teal-50/90 border-emerald-200 shadow-md"
              : "bg-white/75 border-white/85 shadow-sm"
        }`}
      >
        <div className="flex flex-wrap items-center justify-between gap-2 px-4 py-3">
          <div className="flex items-center gap-2.5 min-w-0">
            <div
              className={`p-2 rounded-xl text-white shadow-sm flex-shrink-0 ${
                pendingOrders.length > 0
                  ? "bg-gradient-to-br from-amber-500 to-orange-600 animate-pulse"
                  : readyOrders.length > 0
                    ? "bg-gradient-to-br from-emerald-500 to-teal-600"
                    : "bg-gradient-to-br from-blue-600 to-indigo-600"
              }`}
            >
              <QrCode className="w-4 h-4" />
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2 flex-wrap">
                <h2 className="text-sm font-bold text-slate-800 tracking-tight">
                  QR Order Approval Queue
                </h2>
                {pendingOrders.length > 0 && (
                  <Badge className="bg-amber-600 hover:bg-amber-600 text-white text-[11px] font-bold px-2 py-0.5">
                    {pendingOrders.length} Awaiting Approval
                  </Badge>
                )}
                {readyOrders.length > 0 && (
                  <Badge className="bg-emerald-600 hover:bg-emerald-600 text-white text-[11px] font-bold px-2 py-0.5">
                    {readyOrders.length} Ready to Serve
                  </Badge>
                )}
                {pendingOrders.length === 0 && readyOrders.length === 0 && (
                  <span className="text-xs text-slate-500 font-medium">
                    Live · No pending QR orders
                  </span>
                )}
              </div>
              {pendingOrders.length > 0 && (
                <p className="text-[11px] text-amber-800/80 font-medium">
                  Any staff member can verify, edit items, or approve orders directly to Kitchen
                </p>
              )}
            </div>
          </div>

          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={toggleChime}
            className={`h-8 rounded-xl text-xs font-semibold gap-1.5 border ${
              chimeEnabled
                ? "bg-white/90 text-slate-700 border-slate-200 hover:bg-white"
                : "bg-slate-100 text-slate-500 border-slate-200"
            }`}
          >
            {chimeEnabled ? (
              <>
                <Bell className="w-3.5 h-3.5 text-amber-600" />
                Chime On
              </>
            ) : (
              <>
                <BellOff className="w-3.5 h-3.5 text-slate-400" />
                Muted
              </>
            )}
          </Button>
        </div>

        {/* Pending Approval Cards */}
        {pendingOrders.length > 0 && (
          <div className="px-4 pb-4 pt-1 grid grid-cols-1 lg:grid-cols-2 gap-3">
            {pendingOrders.map((order) => {
              const isEditing = editingOrderId === order.id;
              const isBusy = busyOrderId === order.id;
              const parsedItems = parseOrderItems(order);
              const displayItems = isEditing ? editItems : parsedItems;
              const wait = formatWaitDuration(order.created_at, nowMs);
              const previewTotal = isEditing
                ? editItems.reduce((sum, item) => sum + item.price * item.quantity, 0)
                : Number(order.total || 0);
              const isRoom = order.order_type === "room_service" || Boolean(order.room_id);

              return (
                <div
                  key={order.id}
                  className="bg-white rounded-xl border border-amber-200/90 shadow-sm p-3.5 flex flex-col justify-between gap-3"
                >
                  {/* Card Top Header */}
                  <div>
                    <div className="flex items-start justify-between gap-2 mb-2">
                      <div className="flex items-center gap-2 flex-wrap">
                        <Badge
                          variant="outline"
                          className="bg-indigo-50 text-indigo-700 border-indigo-200 font-bold text-xs px-2.5 py-0.5 flex items-center gap-1"
                        >
                          {isRoom ? (
                            <BedDouble className="w-3 h-3" />
                          ) : (
                            <Utensils className="w-3 h-3" />
                          )}
                          {order.entity_name || (isRoom ? "Room Order" : "Table Order")}
                        </Badge>
                        <span className="text-xs font-mono text-slate-400">
                          #{order.id.slice(0, 6).toUpperCase()}
                        </span>
                      </div>

                      <div
                        className={`inline-flex items-center gap-1 text-[11px] font-bold font-mono px-2 py-0.5 rounded-full ${
                          wait.urgency === "urgent"
                            ? "bg-red-100 text-red-700 animate-pulse"
                            : wait.urgency === "warn"
                              ? "bg-amber-100 text-amber-800"
                              : "bg-slate-100 text-slate-700"
                        }`}
                      >
                        <Clock className="w-3 h-3" />
                        {wait.label}
                      </div>
                    </div>

                    {/* Customer Info */}
                    <div className="flex items-center justify-between text-xs text-slate-600 mb-2">
                      <div className="flex items-center gap-2 min-w-0">
                        <span className="font-semibold text-slate-800 truncate">
                          {order.customer_name || "Guest"}
                        </span>
                        {order.customer_phone && (
                          <span className="inline-flex items-center gap-1 text-slate-500">
                            <Phone className="w-3 h-3" />
                            {order.customer_phone}
                          </span>
                        )}
                      </div>
                      <span className="text-sm font-extrabold font-mono text-slate-900">
                        {currencySymbol}
                        {previewTotal.toFixed(2)}
                      </span>
                    </div>

                    {/* Customer Notes */}
                    {isEditing ? (
                      <div className="mb-2.5">
                        <label className="text-[11px] font-semibold text-slate-500 block mb-1">
                          Order Note
                        </label>
                        <Input
                          value={editNotes}
                          onChange={(e) => setEditNotes(e.target.value)}
                          placeholder="Add or edit kitchen note..."
                          className="h-8 text-xs"
                        />
                      </div>
                    ) : (
                      order.delivery_notes && (
                        <div className="mb-2.5 flex items-start gap-1.5 rounded-lg bg-amber-50/80 border border-amber-200/70 px-2.5 py-1.5 text-xs text-amber-900">
                          <MessageSquare className="w-3.5 h-3.5 mt-0.5 flex-shrink-0 text-amber-600" />
                          <span>{order.delivery_notes}</span>
                        </div>
                      )
                    )}

                    {/* Items List */}
                    <div className="rounded-lg bg-slate-50/90 border border-slate-100 p-2 space-y-1.5 max-h-48 overflow-y-auto">
                      {displayItems.length === 0 ? (
                        <p className="text-xs text-red-600 font-medium text-center py-2">
                          All items removed — reject this order instead.
                        </p>
                      ) : (
                        displayItems.map((item) => (
                          <div
                            key={item.key}
                            className="flex items-center justify-between gap-2 text-xs py-0.5"
                          >
                            <div className="min-w-0 flex-1">
                              <div className="font-semibold text-slate-800 truncate">
                                {!isEditing && (
                                  <span className="text-orange-600 font-bold mr-1">
                                    {item.quantity}×
                                  </span>
                                )}
                                {item.name}
                              </div>
                              {(item.modifiers.length > 0 || item.specialInstructions) && (
                                <div className="text-[11px] text-slate-500 truncate">
                                  {[
                                    ...item.modifiers,
                                    item.specialInstructions
                                      ? `Note: ${item.specialInstructions}`
                                      : "",
                                  ]
                                    .filter(Boolean)
                                    .join(" · ")}
                                </div>
                              )}
                            </div>

                            {isEditing ? (
                              <div className="flex items-center gap-1 flex-shrink-0">
                                <button
                                  type="button"
                                  onClick={() => updateItemQty(item.key, -1)}
                                  className="w-6 h-6 rounded-md border border-slate-200 bg-white hover:bg-slate-100 flex items-center justify-center text-slate-700"
                                  aria-label="Decrease quantity"
                                >
                                  <Minus className="w-3 h-3" />
                                </button>
                                <span className="w-6 text-center font-bold font-mono text-slate-800">
                                  {item.quantity}
                                </span>
                                <button
                                  type="button"
                                  onClick={() => updateItemQty(item.key, 1)}
                                  className="w-6 h-6 rounded-md border border-slate-200 bg-white hover:bg-slate-100 flex items-center justify-center text-slate-700"
                                  aria-label="Increase quantity"
                                >
                                  <Plus className="w-3 h-3" />
                                </button>
                                <button
                                  type="button"
                                  onClick={() => removeEditItem(item.key)}
                                  className="w-6 h-6 rounded-md border border-red-200 bg-red-50 hover:bg-red-100 flex items-center justify-center text-red-600 ml-0.5"
                                  aria-label="Remove item"
                                >
                                  <Trash2 className="w-3 h-3" />
                                </button>
                              </div>
                            ) : (
                              <span className="font-mono font-semibold text-slate-700 flex-shrink-0">
                                {currencySymbol}
                                {(item.price * item.quantity).toFixed(0)}
                              </span>
                            )}
                          </div>
                        ))
                      )}
                    </div>
                  </div>

                  {/* Card Actions */}
                  <div className="flex flex-wrap items-center justify-between gap-2 pt-1 border-t border-slate-100">
                    {isEditing ? (
                      <>
                        <Button
                          type="button"
                          variant="ghost"
                          size="sm"
                          disabled={isBusy}
                          onClick={() => {
                            setEditingOrderId(null);
                            setEditItems([]);
                            setEditNotes("");
                          }}
                          className="h-8 text-xs text-slate-600"
                        >
                          Cancel
                        </Button>
                        <Button
                          type="button"
                          size="sm"
                          disabled={isBusy || editItems.length === 0}
                          onClick={() => handleAccept(order, true)}
                          className="h-8 text-xs bg-emerald-600 hover:bg-emerald-700 text-white font-semibold gap-1.5"
                        >
                          {isBusy ? (
                            <Loader2 className="w-3.5 h-3.5 animate-spin" />
                          ) : (
                            <Check className="w-3.5 h-3.5" />
                          )}
                          Save & Send to Kitchen
                        </Button>
                      </>
                    ) : (
                      <>
                        <div className="flex items-center gap-1.5">
                          <Button
                            type="button"
                            variant="outline"
                            size="sm"
                            disabled={isBusy}
                            onClick={() => startEditing(order)}
                            className="h-8 text-xs gap-1 border-slate-200 text-slate-700 hover:bg-slate-50"
                          >
                            <Edit3 className="w-3.5 h-3.5" />
                            Edit Items
                          </Button>
                          <Button
                            type="button"
                            variant="outline"
                            size="sm"
                            disabled={isBusy}
                            onClick={() => {
                              setRejectTarget(order);
                              setRejectPreset(REJECT_PRESETS[0]);
                              setCustomRejectReason("");
                            }}
                            className="h-8 text-xs gap-1 border-red-200 text-red-600 hover:bg-red-50 hover:text-red-700"
                          >
                            <X className="w-3.5 h-3.5" />
                            Reject
                          </Button>
                        </div>

                        <Button
                          type="button"
                          size="sm"
                          disabled={isBusy}
                          onClick={() => handleAccept(order, false)}
                          className="h-8 text-xs bg-gradient-to-r from-emerald-600 to-teal-600 hover:from-emerald-700 hover:to-teal-700 text-white font-semibold gap-1.5 shadow-sm"
                        >
                          {isBusy ? (
                            <Loader2 className="w-3.5 h-3.5 animate-spin" />
                          ) : (
                            <Sparkles className="w-3.5 h-3.5" />
                          )}
                          Accept → Kitchen
                        </Button>
                      </>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        )}

        {/* Ready QR Orders (Mark Served) */}
        {readyOrders.length > 0 && (
          <div className="px-4 pb-3.5 pt-1 space-y-2">
            <div className="text-[11px] font-bold uppercase tracking-wider text-emerald-800">
              Ready for Pickup / Table Service
            </div>
            <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-2.5">
              {readyOrders.map((order) => {
                const isBusy = busyOrderId === order.id;
                return (
                  <div
                    key={order.id}
                    className="flex items-center justify-between gap-2 bg-white rounded-xl border border-emerald-200 px-3 py-2.5 shadow-sm"
                  >
                    <div className="min-w-0">
                      <div className="flex items-center gap-1.5">
                        <Badge className="bg-emerald-100 text-emerald-800 hover:bg-emerald-100 text-[11px] font-bold">
                          {order.entity_name || "QR"}
                        </Badge>
                        <span className="text-xs font-bold text-slate-800 truncate">
                          {order.customer_name}
                        </span>
                      </div>
                      <p className="text-[11px] text-slate-500 truncate mt-0.5">
                        {Array.isArray(order.items) ? order.items.join(", ") : ""}
                      </p>
                    </div>
                    <Button
                      type="button"
                      size="sm"
                      disabled={isBusy}
                      onClick={() => handleMarkServed(order)}
                      className="h-8 text-xs bg-emerald-600 hover:bg-emerald-700 text-white font-semibold gap-1 flex-shrink-0"
                    >
                      {isBusy ? (
                        <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      ) : (
                        <CheckCircle2 className="w-3.5 h-3.5" />
                      )}
                      Mark Served
                    </Button>
                  </div>
                );
              })}
            </div>
          </div>
        )}
      </div>

      {/* Reject Reason Dialog */}
      <Dialog
        open={Boolean(rejectTarget)}
        onOpenChange={(open) => {
          if (!open) setRejectTarget(null);
        }}
      >
        <DialogContent className="sm:max-w-md">
          <DialogHeader>
            <DialogTitle>Reject QR Order</DialogTitle>
            <DialogDescription>
              {rejectTarget
                ? `Select or enter a reason for rejecting ${rejectTarget.entity_name || "QR"} order (${rejectTarget.customer_name}). The guest will see this reason.`
                : ""}
            </DialogDescription>
          </DialogHeader>

          <div className="space-y-3 py-2">
            <div className="flex flex-wrap gap-1.5">
              {[...REJECT_PRESETS, "Other"].map((preset) => (
                <button
                  key={preset}
                  type="button"
                  onClick={() => setRejectPreset(preset)}
                  className={`px-2.5 py-1.5 rounded-lg text-xs font-semibold border transition-colors ${
                    rejectPreset === preset
                      ? "bg-red-600 text-white border-red-600"
                      : "bg-slate-50 text-slate-700 border-slate-200 hover:bg-slate-100"
                  }`}
                >
                  {preset}
                </button>
              ))}
            </div>

            <div>
              <label className="text-xs font-semibold text-slate-600 block mb-1">
                {rejectPreset === "Other" ? "Reason (required)" : "Additional note (optional)"}
              </label>
              <Textarea
                rows={2}
                value={customRejectReason}
                onChange={(e) => setCustomRejectReason(e.target.value)}
                placeholder="e.g., Paneer Tikka is sold out today..."
                className="text-xs"
              />
            </div>
          </div>

          <DialogFooter className="gap-2 sm:gap-0">
            <Button
              type="button"
              variant="outline"
              onClick={() => setRejectTarget(null)}
            >
              Cancel
            </Button>
            <Button
              type="button"
              variant="destructive"
              disabled={
                Boolean(busyOrderId) ||
                (rejectPreset === "Other" && customRejectReason.trim().length === 0)
              }
              onClick={handleRejectConfirm}
            >
              {busyOrderId === rejectTarget?.id && (
                <Loader2 className="w-4 h-4 mr-1.5 animate-spin" />
              )}
              Reject Order
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  );
};

export default QROrderApprovalQueue;
