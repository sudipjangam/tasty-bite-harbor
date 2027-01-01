import React, { useState, useEffect, useCallback, useMemo, useRef } from "react";
import { useBillSharing } from "@/hooks/useBillSharing";
import { usePaymentStatus } from "@/hooks/usePaymentStatus";
import { useCRMSync } from "@/hooks/useCRMSync";
import { useSpeechAnnouncement } from "@/hooks/useSpeechAnnouncement";
import { usePaymentNotification } from "@/hooks/usePaymentNotification";
import { useAccessControl } from "@/hooks/useAccessControl";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { Dialog, DialogContent, DialogTitle } from "@/components/ui/dialog";
import { VisuallyHidden } from "@radix-ui/react-visually-hidden";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { useToast } from "@/hooks/use-toast";
import { ToastAction } from "@/components/ui/toast";
import { supabase } from "@/integrations/supabase/client";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import {
  Receipt,
  CreditCard,
  Wallet,
  QrCode,
  Check,
  Printer,
  Trash2,
  Plus,
  Search,
  Loader2,
  Share2,
  MessageSquare,
  Sparkles,
  Percent,
  Clock,
  ArrowLeft,
  Pencil,
  Building2,
  Gift,
  Star,
  Tag,
  Coins,
  ChevronDown,
  ChevronUp,
  WifiOff,
  User,
  Phone,
  X,
} from "lucide-react";

import type { OrderItem } from "@/types/orders";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useNetworkStatus } from "@/contexts/NetworkStatusContext";
import { thermalPrinterService } from "@/services/thermalPrinterService";
import { CustomItemDialog, CustomItem } from "./CustomItemDialog";
import { PaymentDialogProps } from "./PaymentDialog/types";
import { resolveInvoiceTemplate } from "@/utils/resolveInvoiceTemplate";
import { buildReceiptHtml } from "./PaymentDialog/utils/buildReceiptHtml";
import { calculateOrderTotals } from "./PaymentDialog/utils/paymentCalculations";
import {
  type GstRegistrationType,
  calculateBillTax,
  deriveGstConfigFromRestaurant,
  getDocumentTitle,
  isMeaningfulGstin,
  isValidGstin,
} from "@/utils/gstConfig";
import { BillPreviewStep } from "./PaymentDialog/steps/BillPreviewStep";
import { enqueueWrite } from "@/utils/syncManager";
import { useAuth } from "@/hooks/useAuth";
import {
  commitLocalOrderAndWritesAtomic,
  getCachedPaymentSettings,
  getCachedRestaurant,
  getLocalOrder,
  getLocalOrderByAnyId,
  saveLocalOrder,
} from "@/utils/offlineDB";
import { formatOrderItemString } from "@/lib/order-utils";
import { NC_REASON_OPTIONS } from "@/constants/ncReasons";

interface CustomerLoyaltyProfile {
  id: string;
  name: string;
  phone: string;
  loyalty_points: number;
  visit_count: number;
  total_spent: number;
}

const OPTIONAL_ORDER_GST_COLUMNS = [
  "tax_amount",
  "gst_rate",
  "prices_include_tax",
  "gst_registration_type",
  "buyer_gstin",
] as const;

const isMissingOrderGstColError = (err: any) =>
  err?.code === "42703" ||
  err?.code === "PGRST204" ||
  /column|schema cache/i.test(String(err?.message || ""));

const stripOptionalOrderGstColumns = (payload: Record<string, any>) => {
  const next = { ...payload };
  for (const col of OPTIONAL_ORDER_GST_COLUMNS) delete next[col];
  return next;
};

const hasOptionalOrderGstColumns = (payload: Record<string, any>) =>
  OPTIONAL_ORDER_GST_COLUMNS.some((col) =>
    Object.prototype.hasOwnProperty.call(payload, col),
  );

const updateOrderWithGstFallback = async (
  targetOrderId: string,
  payload: Record<string, any>,
) => {
  const res = await supabase
    .from("orders")
    .update(payload)
    .eq("id", targetOrderId);
  if (
    res.error &&
    isMissingOrderGstColError(res.error) &&
    hasOptionalOrderGstColumns(payload)
  ) {
    return await supabase
      .from("orders")
      .update(stripOptionalOrderGstColumns(payload))
      .eq("id", targetOrderId);
  }
  return res;
};

const snapGstRate = (rawPct: number) => {
  const nearest = [5, 12, 18, 28].find((s) => Math.abs(rawPct - s) <= 0.25);
  return nearest ?? Math.round((rawPct + Number.EPSILON) * 100) / 100;
};

const PaymentDialog = ({
  isOpen,
  onClose,
  orderItems: initialOrderItems,
  onSuccess,
  tableNumber = "",
  onEditOrder,
  orderId,
  linkedOrderId,
  onOrderUpdated,
  itemCompletionStatus: initialItemCompletionStatus,
  isNonChargeable = false,
  serverName,
  initialCustomerName = "",
  initialCustomerMobile = "",
  isSettledReprint = false,
  initialDiscountAmount,
  initialDiscountPercentage,
  initialTotal,
}: PaymentDialogProps) => {
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { isOnline } = useNetworkStatus();
  const { hasAccess } = useAccessControl();
  const { restaurantName: hookRestaurantName, restaurantId: hookRestaurantId } = useRestaurantId();
  const { user: authUser } = useAuth();
  const activeOrderIdRef = useRef<string | undefined>(orderId);
  activeOrderIdRef.current = orderId;
  const customerNameDirtyRef = useRef(false);
  const customerMobileDirtyRef = useRef(false);
  const buyerGstinDirtyRef = useRef(false);
  const discountsDirtyRef = useRef(false);
  const persistedByParentRef = useRef(false);
  const paymentAttemptRef = useRef(0);
  const autoCloseTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const reservationLookupSeqRef = useRef(0);
  const promoSeqRef = useRef(0);
  const qrRequestSeqRef = useRef(0);
  const latestTotalRef = useRef(0);
  const currentStepRef = useRef<"bill" | "checkout" | "qr" | "split" | "edit" | "success" | "pay_later">("bill");
  const pendingOfflineTxnIdRef = useRef<{ key: string; txnId: string } | null>(null);
  const isMigratingLegacyRef = useRef(false);
  const onlineSettlementRef = useRef<{
    orderId: string;
    attemptId: number;
    method: string;
    total: number;
    splitPayload?: Array<{ method: string; amount: number }>;
    koUpdated: boolean;
    orderUpdated: boolean;
    txnInserted: boolean;
    roomInserted: boolean;
    crmSynced: boolean;
    loyaltyDone: boolean;
    txnId: string;
  } | null>(null);
  const [settlementWasOffline, setSettlementWasOffline] = useState(false);
  const [lastSettlementMethod, setLastSettlementMethod] = useState<string | null>(null);

  // H-13: Refresh cached payment settings and restaurant info on reconnect
  const prevOnlineRef = useRef(isOnline);
  useEffect(() => {
    if (isOnline && !prevOnlineRef.current) {
      queryClient.invalidateQueries({ queryKey: ["payment-settings-pos"] });
      queryClient.invalidateQueries({ queryKey: ["restaurant-info-pos"] });
    }
    prevOnlineRef.current = isOnline;
  }, [isOnline, queryClient]);

  // Check if restaurant subscription plan includes rooms/hotel management
  const hasRoomsPlan = hasAccess("rooms") || hasAccess("hotel");

  // ─── Flow State ──────────────────────────────────────────────────────────
  const [currentStep, setCurrentStep] = useState<"bill" | "checkout" | "qr" | "split" | "edit" | "success" | "pay_later">("bill");
  currentStepRef.current = currentStep;
  const [isSendingWhatsApp, setIsSendingWhatsApp] = useState(false);
  const [isPrintingBill, setIsPrintingBill] = useState(false);

  // ─── Items & Custom Pricing State ────────────────────────────────────────
  const [orderItems, setOrderItems] = useState<(OrderItem & { customPrice?: number })[]>(initialOrderItems || []);
  const [customTotalOverride, setCustomTotalOverride] = useState<number | null>(null);
  const [editingItemIdx, setEditingItemIdx] = useState<number | null>(null);
  const [tempItemPrice, setTempItemPrice] = useState<string>("");
  const [isEditingTotal, setIsEditingTotal] = useState(false);
  const [tempTotalInput, setTempTotalInput] = useState<string>("");

  // ─── Customer Details & Sharing ──────────────────────────────────────────
  const [customerName, setCustomerName] = useState(initialCustomerName);
  const [customerMobile, setCustomerMobile] = useState(initialCustomerMobile);
  const [customerEmail, setCustomerEmail] = useState("");
  const [buyerGstin, setBuyerGstin] = useState("");
  const [loadedOrderGst, setLoadedOrderGst] = useState<{
    tax_amount?: number | null;
    gst_rate?: number | null;
    prices_include_tax?: boolean | null;
    gst_registration_type?: GstRegistrationType | null;
    buyer_gstin?: string | null;
  } | null>(null);
  const [sendBillToWhatsApp, setSendBillToWhatsApp] = useState(false);
  const [orderType, setOrderType] = useState<string | null>(null);

  // ─── Customer Loyalty State (Option 2) ───────────────────────────────────
  const [customerProfile, setCustomerProfile] = useState<CustomerLoyaltyProfile | null>(null);
  const [isLookingUpCustomer, setIsLookingUpCustomer] = useState(false);
  const [redeemedLoyaltyPoints, setRedeemedLoyaltyPoints] = useState<number>(0);

  // ─── Discounts & Promotions ──────────────────────────────────────────────
  const [promotionCode, setPromotionCode] = useState("");
  const [manualPromoInput, setManualPromoInput] = useState("");
  const [appliedPromotion, setAppliedPromotion] = useState<any>(null);
  const [manualDiscountPercent, setManualDiscountPercent] = useState<number>(0);
  const [manualDiscountCash, setManualDiscountCash] = useState<number>(0);
  const [isApplyingPromo, setIsApplyingPromo] = useState(false);
  const [ncReason, setNcReason] = useState<string>("");
  const [manualNcOverride, setManualNcOverride] = useState<boolean>(false);

  // ─── Tip / Gratuity State (Option 4) ─────────────────────────────────────
  const [tipAmount, setTipAmount] = useState<number>(0);
  const [isCustomTip, setIsCustomTip] = useState(false);
  const [customTipInput, setCustomTipInput] = useState<string>("");

  // ─── Taxes & Round-Off State (Option 5) ──────────────────────────────────
  const [isAutoRoundOff, setIsAutoRoundOff] = useState<boolean>(true);
  const [showTaxBreakdown, setShowTaxBreakdown] = useState<boolean>(false);

  // ─── Split Payment State ─────────────────────────────────────────────────
  const [splitCash, setSplitCash] = useState<string>("");
  const [splitUpi, setSplitUpi] = useState<string>("");
  const [splitCard, setSplitCard] = useState<string>("");

  // ─── Dynamic QR State ────────────────────────────────────────────────────
  const [qrCodeUrl, setQrCodeUrl] = useState("");
  const [paytmOrderId, setPaytmOrderId] = useState<string | null>(null);
  const [isPaytmQR, setIsPaytmQR] = useState(false);
  const [qrExpiresAt, setQrExpiresAt] = useState<string | null>(null);
  const [isGeneratingQR, setIsGeneratingQR] = useState(false);
  const [qrError, setQrError] = useState<string | null>(null);
  const [paymentAutoDetected, setPaymentAutoDetected] = useState(false);

  // ─── Edit Mode & Extras ──────────────────────────────────────────────────
  const [menuSearchQuery, setMenuSearchQuery] = useState("");
  const [newItemsBuffer, setNewItemsBuffer] = useState<OrderItem[]>([]);
  const [showCustomItemDialog, setShowCustomItemDialog] = useState(false);
  const [showDeleteConfirm, setShowDeleteConfirm] = useState(false);
  const [isSaving, setIsSaving] = useState(false);
  const [isProcessingPayment, setIsProcessingPayment] = useState(false);
  const [itemCompletionStatus, setItemCompletionStatus] = useState<boolean[]>(initialItemCompletionStatus || []);

  // ─── Reset dialog state whenever opened or switching orders ───────────────
  // IMPORTANT: keep initialOrderItems OUT of deps — its reference changes on
  // every parent render, which would reset redeemedLoyaltyPoints/customerProfile
  // immediately after the user clicks "Redeem Points".
  const prevOrderKeyRef = useRef<string>("");
  useEffect(() => {
    if (!isOpen) {
      if (autoCloseTimerRef.current) {
        clearTimeout(autoCloseTimerRef.current);
        autoCloseTimerRef.current = null;
      }
      prevOrderKeyRef.current = "";
      paymentAttemptRef.current += 1;
      promoSeqRef.current += 1;
      qrRequestSeqRef.current += 1;
      setIsApplyingPromo(false);
      setQrError(null);
      persistedByParentRef.current = false;
      onlineSettlementRef.current = null;
      setIsProcessingPayment(false);
      return;
    }
    const orderKey = `${orderId ?? ""}|${tableNumber ?? ""}`;
    const isNewOrder = orderKey !== prevOrderKeyRef.current;
    if (!isNewOrder && prevOrderKeyRef.current !== "") return; // already initialised this order
    prevOrderKeyRef.current = orderKey;
    paymentAttemptRef.current += 1;
    promoSeqRef.current += 1;
    qrRequestSeqRef.current += 1;
    setIsApplyingPromo(false);
    if (autoCloseTimerRef.current) {
      clearTimeout(autoCloseTimerRef.current);
      autoCloseTimerRef.current = null;
    }

    customerNameDirtyRef.current = false;
    customerMobileDirtyRef.current = false;
    buyerGstinDirtyRef.current = false;
    discountsDirtyRef.current = false;
    persistedByParentRef.current = false;
    onlineSettlementRef.current = null;
    setSettlementWasOffline(false);
    setLastSettlementMethod(null);
    setCurrentStep("bill");
    setIsSendingWhatsApp(false);
    setIsPrintingBill(false);
    setIsProcessingPayment(false);
    setCustomTotalOverride(null);
    setEditingItemIdx(null);
    setTempItemPrice("");
    setIsEditingTotal(false);
    setTempTotalInput("");
    setPromotionCode("");
    setManualPromoInput("");
    setAppliedPromotion(null);
    setManualDiscountPercent(
      isSettledReprint && initialDiscountPercentage ? initialDiscountPercentage : 0,
    );
    setManualDiscountCash(
      isSettledReprint && initialDiscountAmount ? initialDiscountAmount : 0,
    );
    setRedeemedLoyaltyPoints(0);
    setCustomerProfile(null);
    setDetectedReservation(null); // H-12: clear stale room reservation across dialog reuse
    pendingOfflineTxnIdRef.current = null;
    setTipAmount(0);
    setIsCustomTip(false);
    setCustomTipInput("");
    setShowTaxBreakdown(false);
    setBuyerGstin("");
    setLoadedOrderGst(null);
    setNcReason("");
    setManualNcOverride(false);
    setOrderType(null);
    setSplitCash("");
    setSplitUpi("");
    setSplitCard("");
    setQrCodeUrl("");
    setOrderItems(initialOrderItems || []);
    // Seed customer fields from the POS screen — only when a new order is opened
    setCustomerName(initialCustomerName || "");
    setCustomerMobile(initialCustomerMobile || "");
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isOpen, orderId, tableNumber, initialCustomerName, initialCustomerMobile]);

  // Cleanup auto-close timer on unmount
  useEffect(() => {
    return () => {
      paymentAttemptRef.current += 1;
      if (autoCloseTimerRef.current) {
        clearTimeout(autoCloseTimerRef.current);
      }
    };
  }, []);

  // Sync customer details whenever parent screen updates them
  useEffect(() => {
    if (initialCustomerName && !customerNameDirtyRef.current) {
      setCustomerName(initialCustomerName);
    }
  }, [initialCustomerName]);

  useEffect(() => {
    if (initialCustomerMobile && !customerMobileDirtyRef.current) {
      setCustomerMobile(initialCustomerMobile);
    }
  }, [initialCustomerMobile]);


  // ─── Hooks ───────────────────────────────────────────────────────────────
  const { announcePayment } = useSpeechAnnouncement();
  const { notifyPaymentSuccess, requestPermission } = usePaymentNotification();
  const { syncCustomerToCRM } = useCRMSync();
  const { getBillUrl, shareViaWhatsApp, shareViaWebShareAPI, isWebShareSupported } = useBillSharing();

  useEffect(() => {
    requestPermission();
  }, [requestPermission]);

  // ─── Migrate legacy localStorage payment queue once into IndexedDB writeQueue ──
  useEffect(() => {
    if (typeof localStorage === "undefined") return;
    let raw: string | null = null;
    try {
      raw = localStorage.getItem("pos_offline_payments_queue");
    } catch {
      return;
    }
    if (!raw) return;
    if (isMigratingLegacyRef.current) return;
    isMigratingLegacyRef.current = true;

    (async () => {
      try {
        const legacyQueue = JSON.parse(raw);
        if (!Array.isArray(legacyQueue) || legacyQueue.length === 0) {
          localStorage.removeItem("pos_offline_payments_queue");
          return;
        }
        // C-12: Don't remove the key before the loop — if the process crashes
        // mid-drain the items are lost forever. Remove only after all items
        // have been successfully migrated.
        const remaining: any[] = [];
        for (const item of legacyQueue) {
          if (!item?.orderId) continue;
          const nextItem = { ...item };
          try {
            const nowIso = new Date().toISOString();
            if (!nextItem._kitchenEnqueued) {
              await enqueueWrite(
                "kitchen_order",
                {
                  id: item.orderId,
                  status: "completed",
                  bumped_at: nowIso,
                  ...(item.customer_name && { customer_name: item.customer_name }),
                  ...(item.customer_phone && { customer_phone: item.customer_phone }),
                },
                "update",
              );
              nextItem._kitchenEnqueued = true;
            }
            if (!nextItem._orderEnqueued) {
              const isLegacyNc = item.payment_status === "nc";
              const legacySubtotal = Number(item.total_amount) || 0;
              await enqueueWrite(
                "order",
                {
                  id: item.orderId,
                  _resolveOrderIdFromKitchenOrderId: item.orderId,
                  status: isLegacyNc ? "nc" : "completed",
                  payment_status: item.payment_status,
                  payment_method: item.payment_method,
                  total: isLegacyNc ? 0 : item.total_amount,
                  ...(isLegacyNc && {
                    order_type: "non-chargeable",
                    original_subtotal: legacySubtotal,
                    discount_amount: legacySubtotal,
                    discount_percentage: 100,
                    discount_notes: "Non-Chargeable (100% off)",
                    ...(item.nc_reason && { nc_reason: item.nc_reason }),
                  }),
                  ...(item.customer_name && { customer_name: item.customer_name }),
                  ...(item.customer_phone && { customer_phone: item.customer_phone }),
                  updated_at: nowIso,
                },
                "update",
              );
              nextItem._orderEnqueued = true;
            }
          } catch {
            remaining.push(nextItem);
          }
        }
        // C-12: Only remove (or shrink) the key after the loop completes
        if (remaining.length > 0) {
          localStorage.setItem("pos_offline_payments_queue", JSON.stringify(remaining));
        } else {
          localStorage.removeItem("pos_offline_payments_queue");
        }
      } catch {
        // Ignore malformed legacy storage
      } finally {
        isMigratingLegacyRef.current = false;
      }
    })();
  }, [isOnline, isOpen]);

  // ─── Restaurant Info Query (with IDB offline fallback) ───────────────────
  const { data: restaurantInfo, isError: restaurantInfoError } = useQuery({
    queryKey: ["restaurant-info-pos", hookRestaurantId],
    networkMode: "always",
    queryFn: async () => {
      const offline =
        !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
      if (offline && hookRestaurantId) {
        return (await getCachedRestaurant(hookRestaurantId)) || null;
      }

      const fullSelect =
        "id, name, address, phone, email, gstin, logo_url, upi_id, social_media, gst_registration_type, default_gst_rate, prices_include_tax, state_code, show_buyer_gstin_on_pos";
      const legacySelect =
        "id, name, address, phone, email, gstin, logo_url, upi_id, social_media";
      const isMissingColErr = (err: any) =>
        err?.code === "42703" ||
        err?.code === "PGRST204" ||
        /column|schema cache/i.test(String(err?.message || ""));
      const fetchRestaurantById = async (id: string) => {
        const { data, error } = await supabase
          .from("restaurants")
          .select(fullSelect)
          .eq("id", id)
          .maybeSingle();
        if (!error) return { data, error: null };
        if (!isMissingColErr(error)) return { data: null, error };
        return await supabase
          .from("restaurants")
          .select(legacySelect)
          .eq("id", id)
          .maybeSingle();
      };

      try {
        if (hookRestaurantId) {
          const { data: rData, error } = await fetchRestaurantById(hookRestaurantId);
          if (error) throw error;
          if (rData) {
            if (rData.name) localStorage.setItem("cached_restaurant_name", rData.name);
            if ((rData as any).upi_id) {
              localStorage.setItem(`cached_restaurant_upi_id_${rData.id}`, (rData as any).upi_id);
            } else {
              localStorage.removeItem(`cached_restaurant_upi_id_${rData.id}`);
            }
            return rData;
          }
          return (await getCachedRestaurant(hookRestaurantId)) || null;
        }

        const { data: sessionData } = await supabase.auth.getSession();
        const sessionUser = sessionData?.session?.user;
        if (!sessionUser) return null;

        const { data: profile } = await supabase
          .from("profiles")
          .select("restaurant_id")
          .eq("id", sessionUser.id)
          .maybeSingle();

        if (profile?.restaurant_id) {
          const { data: rData } = await fetchRestaurantById(profile.restaurant_id);
          if (rData?.name) localStorage.setItem("cached_restaurant_name", rData.name);
          if ((rData as any)?.upi_id) {
            localStorage.setItem(`cached_restaurant_upi_id_${rData.id}`, (rData as any).upi_id);
          } else if (rData?.id) {
            localStorage.removeItem(`cached_restaurant_upi_id_${rData.id}`);
          }
          return rData;
        }
        return null;
      } catch {
        if (hookRestaurantId) {
          return (await getCachedRestaurant(hookRestaurantId)) || null;
        }
        return null;
      }
    },
    staleTime: 1000 * 60 * 10,
  });

  const resolvedRestaurantName = useMemo(() => {
    return (
      hookRestaurantName ||
      restaurantInfo?.name ||
      localStorage.getItem("active_branch_name") ||
      localStorage.getItem("restaurant_name") ||
      localStorage.getItem("cached_restaurant_name") ||
      "Tasty Bite Harbor"
    );
  }, [hookRestaurantName, restaurantInfo]);

  // ─── Payment Settings Query (with IDB offline fallback) ──────────────────
  const { data: paymentSettings, isError: paymentSettingsError } = useQuery({
    queryKey: ["payment-settings-pos", restaurantInfo?.id || hookRestaurantId],
    networkMode: "always",
    queryFn: async () => {
      const targetId = restaurantInfo?.id || hookRestaurantId;
      if (!targetId) return null;
      const offline =
        !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
      if (offline) {
        return (await getCachedPaymentSettings(targetId)) || null;
      }
      try {
        const { data, error } = await supabase
          .from("payment_settings")
          .select("*")
          .eq("restaurant_id", targetId)
          .maybeSingle();
        if (error) throw error;
        return data ?? null;
      } catch {
        return (await getCachedPaymentSettings(targetId)) || null;
      }
    },
    enabled: !!(restaurantInfo?.id || hookRestaurantId),
  });

  // ─── Active Promotions Query ─────────────────────────────────────────────
  const { data: activePromotions = [] } = useQuery({
    queryKey: ["active-promotions-pos", restaurantInfo?.id || hookRestaurantId],
    queryFn: async () => {
      const targetId = restaurantInfo?.id || hookRestaurantId;
      if (!targetId) return [];
      const today = new Date().toISOString().split("T")[0];
      const { data } = await supabase
        .from("promotions")
        .select("*")
        .eq("restaurant_id", targetId)
        .eq("is_active", true)
        .lte("start_date", today)
        .gte("end_date", today);
      return data || [];
    },
    enabled: !!(restaurantInfo?.id || hookRestaurantId),
  });

  // ─── Loyalty Program Settings Query ──────────────────────────────────────
  const { data: loyaltyProgram } = useQuery({
    queryKey: ["loyalty-program-pos", restaurantInfo?.id || hookRestaurantId],
    queryFn: async () => {
      const targetId = restaurantInfo?.id || hookRestaurantId;
      if (!targetId) return null;
      const { data, error } = await supabase
        .from("loyalty_programs")
        .select("is_enabled, points_per_amount, spend_threshold, amount_per_point, max_redemption_percentage, points_expiry_days")
        .eq("restaurant_id", targetId)
        .maybeSingle();
      if (error && error.code !== "PGRST116") {
        console.warn("Loyalty program fetch error:", error);
      }
      return data;
    },
    enabled: !!(restaurantInfo?.id || hookRestaurantId),
  });

  const isLoyaltyEnabled = loyaltyProgram?.is_enabled !== false;
  const amountPerPoint = Number(loyaltyProgram?.amount_per_point || 1);
  const maxRedemptionPct =
    loyaltyProgram?.max_redemption_percentage !== null &&
    loyaltyProgram?.max_redemption_percentage !== undefined
      ? Number(loyaltyProgram.max_redemption_percentage)
      : 100;

  // ─── Customer Loyalty Auto-Lookup (Option 2) ─────────────────────────────
  const lookupCustomerProfile = useCallback(
    async (phoneNum: string) => {
      const clean = phoneNum.trim().replace(/\D/g, "");
      const targetRestaurantId = restaurantInfo?.id || hookRestaurantId;
      if (clean.length < 10 || !targetRestaurantId) {
        setCustomerProfile(null);
        return;
      }

      setIsLookingUpCustomer(true);
      try {
        const { data, error } = await supabase
          .from("customers")
          .select("id, name, phone, loyalty_points, visit_count, total_spent")
          .eq("restaurant_id", targetRestaurantId)
          .eq("phone", clean)
          .order("created_at", { ascending: true })
          .limit(1);

        if (!error && data && data.length > 0) {
          const profile = data[0];
          setCustomerProfile({
            id: profile.id,
            name: profile.name || "",
            phone: profile.phone,
            loyalty_points: Number(profile.loyalty_points || 0),
            visit_count: Number(profile.visit_count || 1),
            total_spent: Number(profile.total_spent || 0),
          });
          if (!customerName.trim() && profile.name) {
            setCustomerName(profile.name);
          }
        } else {
          setCustomerProfile(null);
        }
      } catch (err) {
        console.warn("Customer lookup failed:", err);
      } finally {
        setIsLookingUpCustomer(false);
      }
    },
    [restaurantInfo, hookRestaurantId, customerName]
  );

  useEffect(() => {
    if (customerMobile.length >= 10) {
      lookupCustomerProfile(customerMobile);
    } else {
      setCustomerProfile(null);
      setRedeemedLoyaltyPoints(0);
    }
  }, [customerMobile, lookupCustomerProfile]);

  // ─── Hotel Reservation Check ─────────────────────────────────────────────
  const [detectedReservation, setDetectedReservation] = useState<{
    reservation_id: string;
    room_id: string;
    roomName: string;
    customerName: string;
  } | null>(null);

  const checkForActiveReservation = useCallback(async () => {
    if (!hasRoomsPlan) return;
    if (!customerName.trim() && !customerMobile.trim()) {
      setDetectedReservation(null);
      return;
    }
    const seq = ++reservationLookupSeqRef.current;
    try {
      let query = supabase
        .from("check_ins")
        .select(`
          id,
          customer_name,
          customer_phone,
          status,
          room_id,
          rooms:room_id (id, room_number)
        `)
        .eq("status", "checked_in");

      if (customerMobile.trim()) {
        query = query.eq("customer_phone", customerMobile.trim());
      } else if (customerName.trim()) {
        query = query.ilike("customer_name", `%${customerName.trim()}%`);
      }

      const { data } = await query.limit(1);
      if (seq !== reservationLookupSeqRef.current) return;
      if (data && data.length > 0) {
        const checkIn = data[0];
        setDetectedReservation({
          reservation_id: checkIn.id,
          room_id: checkIn.room_id,
          roomName: (checkIn.rooms as any)?.room_number || "Room",
          customerName: checkIn.customer_name,
        });
      } else {
        setDetectedReservation(null);
      }
    } catch {
      if (seq === reservationLookupSeqRef.current) {
        setDetectedReservation(null);
      }
    }
  }, [hasRoomsPlan, customerName, customerMobile]);

  useEffect(() => {
    reservationLookupSeqRef.current += 1;
    setDetectedReservation(null);
    if (customerMobile.length >= 10 || customerName.length >= 3) {
      checkForActiveReservation();
    }
  }, [customerMobile, customerName, checkForActiveReservation]);

  // ─── Load Existing Order Details ─────────────────────────────────────────
  useEffect(() => {
    if (!isOpen || !orderId) return;
    const loadOrderId = orderId;
    let cancelled = false;
    const isCurrentLoad = () => !cancelled && activeOrderIdRef.current === loadOrderId;
    const fetchOrder = async () => {
      const local = await getLocalOrderByAnyId(loadOrderId);
      if (!isCurrentLoad()) return;
      if (local) {
        const localAny = local as any;
        if (local.orderType) setOrderType(local.orderType);
        if (local.customerName && !customerNameDirtyRef.current) setCustomerName(local.customerName);
        if (local.customerPhone && !customerMobileDirtyRef.current) setCustomerMobile(local.customerPhone);
        const localBuyerGstin = localAny.buyer_gstin ?? localAny.buyerGstin;
        if (!buyerGstinDirtyRef.current && localBuyerGstin) {
          setBuyerGstin(String(localBuyerGstin).trim().toUpperCase());
        }
        if (
          localAny.tax_amount !== undefined ||
          localAny.gst_rate !== undefined ||
          localAny.prices_include_tax !== undefined ||
          localAny.gst_registration_type !== undefined ||
          localBuyerGstin !== undefined
        ) {
          const rawLocalMode = localAny.gst_registration_type;
          setLoadedOrderGst({
            tax_amount:
              localAny.tax_amount !== undefined && localAny.tax_amount !== null
                ? Number(localAny.tax_amount)
                : null,
            gst_rate:
              localAny.gst_rate !== undefined && localAny.gst_rate !== null
                ? Number(localAny.gst_rate)
                : null,
            prices_include_tax:
              typeof localAny.prices_include_tax === "boolean"
                ? localAny.prices_include_tax
                : null,
            gst_registration_type:
              rawLocalMode === "none" ||
              rawLocalMode === "composition" ||
              rawLocalMode === "regular"
                ? rawLocalMode
                : null,
            buyer_gstin: localBuyerGstin
              ? String(localBuyerGstin).trim().toUpperCase()
              : null,
          });
        }
        if (!discountsDirtyRef.current && local.discount !== undefined) {
          if (local.discountType === "percentage") {
            setManualDiscountPercent(local.discount);
            setManualDiscountCash(0);
          } else if (local.discountType === "amount") {
            setManualDiscountCash(local.discount);
            setManualDiscountPercent(0);
          }
        }
      }
      if (!isOnline || (typeof navigator !== "undefined" && !navigator.onLine)) {
        return;
      }
      try {
        const { data } = await supabase
          .from("kitchen_orders")
          .select("order_id, order_type, customer_name, customer_phone, manual_discount_percent, promotion_id, nc_reason")
          .eq("id", loadOrderId)
          .maybeSingle();

        if (!isCurrentLoad()) return;
        if (data) {
          if (data.order_type) setOrderType(data.order_type);
          if ((data as any).nc_reason) setNcReason((prev) => prev || (data as any).nc_reason);
          if (data.customer_name && !customerNameDirtyRef.current) setCustomerName(data.customer_name);
          if (data.customer_phone && !customerMobileDirtyRef.current) setCustomerMobile(data.customer_phone);
          if (data.manual_discount_percent && !discountsDirtyRef.current) {
            setManualDiscountPercent(data.manual_discount_percent);
          }
        }
        const targetOrderId = (data as any)?.order_id || linkedOrderId || local?.orderId;
        if (targetOrderId) {
          const fullOrderSelect =
            "order_type, customer_name, customer_phone, discount_percentage, discount_amount, nc_reason, tax_amount, gst_rate, prices_include_tax, gst_registration_type, buyer_gstin";
          const legacyOrderSelect =
            "order_type, customer_name, customer_phone, discount_percentage, discount_amount, nc_reason";
          let { data: orderData, error: orderFetchErr } = await supabase
            .from("orders")
            .select(fullOrderSelect)
            .eq("id", targetOrderId)
            .maybeSingle();
          if (orderFetchErr && isMissingOrderGstColError(orderFetchErr)) {
            ({ data: orderData } = await supabase
              .from("orders")
              .select(legacyOrderSelect)
              .eq("id", targetOrderId)
              .maybeSingle());
          }
          if (!isCurrentLoad()) return;
          if (orderData) {
            const oAny = orderData as any;
            if (oAny.order_type && !data?.order_type) {
              setOrderType(oAny.order_type);
            }
            if (oAny.nc_reason) {
              setNcReason((prev) => prev || oAny.nc_reason);
            }
            if (oAny.customer_name && !customerNameDirtyRef.current) {
              setCustomerName(oAny.customer_name);
            }
            if (oAny.customer_phone && !customerMobileDirtyRef.current) {
              setCustomerMobile(oAny.customer_phone);
            }
            if (!buyerGstinDirtyRef.current && oAny.buyer_gstin) {
              setBuyerGstin(String(oAny.buyer_gstin).trim().toUpperCase());
            }
            const rawMode = oAny.gst_registration_type;
            setLoadedOrderGst({
              tax_amount:
                oAny.tax_amount !== undefined && oAny.tax_amount !== null
                  ? Number(oAny.tax_amount)
                  : null,
              gst_rate:
                oAny.gst_rate !== undefined && oAny.gst_rate !== null
                  ? Number(oAny.gst_rate)
                  : null,
              prices_include_tax:
                typeof oAny.prices_include_tax === "boolean"
                  ? oAny.prices_include_tax
                  : null,
              gst_registration_type:
                rawMode === "none" ||
                rawMode === "composition" ||
                rawMode === "regular"
                  ? rawMode
                  : null,
              buyer_gstin: oAny.buyer_gstin
                ? String(oAny.buyer_gstin).trim().toUpperCase()
                : null,
            });
            if (!discountsDirtyRef.current) {
              const pct = Number(oAny.discount_percentage) || 0;
              const amt = Number(oAny.discount_amount) || 0;
              if (pct > 0) {
                setManualDiscountPercent(pct);
                setManualDiscountCash(0);
              } else if (amt > 0) {
                setManualDiscountCash(amt);
                setManualDiscountPercent(0);
              }
            }
          }
        }
      } catch (err) {
        console.warn("[PaymentDialog] fetchOrder skipped offline:", err);
      }
    };
    fetchOrder();
    return () => {
      cancelled = true;
    };
  }, [isOpen, orderId, linkedOrderId, isOnline]);

  // ─── Calculations Engine (Totals, Loyalty, Tip, Round-off, Taxes) ─────────
  const gstConfig = useMemo(
    () => deriveGstConfigFromRestaurant(restaurantInfo as any),
    [restaurantInfo]
  );
  const isRegularGst = gstConfig.registrationType === "regular";
  const hasVisibleGstin =
    gstConfig.registrationType !== "none" && isMeaningfulGstin(gstConfig.gstin);
  const gstPercent = isRegularGst ? gstConfig.defaultGstRate : 0;
  const documentTitle = getDocumentTitle(gstConfig.registrationType);
  const trimmedBuyerGstin =
    isRegularGst && gstConfig.showBuyerGstinOnPos
      ? buyerGstin.trim().toUpperCase()
      : "";
  const buyerGstinInvalid =
    trimmedBuyerGstin.length > 0 && !isValidGstin(trimmedBuyerGstin);
  const validBuyerGstin =
    trimmedBuyerGstin && !buyerGstinInvalid ? trimmedBuyerGstin : undefined;

  const isNcMode =
    isNonChargeable ||
    manualNcOverride ||
    orderType === "nc" ||
    orderType === "non-chargeable";

  const loyaltyDiscountRupees = redeemedLoyaltyPoints * amountPerPoint;

  const totals = useMemo(() => {
    return calculateOrderTotals({
      orderItems,
      appliedPromotion,
      manualDiscountPercent,
      manualDiscountCash,
      loyaltyDiscount: loyaltyDiscountRupees,
      tipAmount,
      isAutoRoundOff,
      registrationType: gstConfig.registrationType,
      gstPercent,
      isTaxInclusive: gstConfig.pricesIncludeTax,
      customTotalOverride,
      isNonChargeable: isNcMode,
    });
  }, [
    orderItems,
    appliedPromotion,
    manualDiscountPercent,
    manualDiscountCash,
    loyaltyDiscountRupees,
    tipAmount,
    isAutoRoundOff,
    gstConfig.registrationType,
    gstConfig.pricesIncludeTax,
    gstPercent,
    customTotalOverride,
    isNcMode,
  ]);

  const {
    subtotal,
    promotionDiscountAmount,
    manualDiscountAmount,
    loyaltyDiscountAmount,
    totalDiscountAmount,
    netTaxableAmount,
    taxAmount,
    cgstAmount,
    sgstAmount,
    roundOffAmount,
    customAdjustmentAmount,
    total,
  } = totals;
  latestTotalRef.current = total;

  // Net bill amount eligible for loyalty discount (after promo & manual discount)
  const eligibleBillForLoyalty = Math.max(
    0,
    subtotal - promotionDiscountAmount - manualDiscountAmount
  );
  // Max rupee discount allowed by max_redemption_percentage
  const maxAllowedLoyaltyDiscountRupees = Math.min(
    eligibleBillForLoyalty,
    (eligibleBillForLoyalty * maxRedemptionPct) / 100
  );
  // Max points that can be redeemed given the cap and customer's point balance
  const maxPointsCanRedeem = Math.min(
    customerProfile ? Number(customerProfile.loyalty_points || 0) : 0,
    Math.floor(maxAllowedLoyaltyDiscountRupees / (amountPerPoint > 0 ? amountPerPoint : 1))
  );

  // ─── Loyalty Points Redemption Handlers ──────────────────────────────────
  const handleRedeemMaxLoyalty = () => {
    if (!customerProfile) return;
    if (!isLoyaltyEnabled) {
      toast({ title: "Loyalty Program is currently paused" });
      return;
    }
    const availablePoints = Number(customerProfile.loyalty_points || 0);
    if (availablePoints <= 0) {
      toast({ title: "No loyalty points available" });
      return;
    }
    if (maxPointsCanRedeem <= 0) {
      toast({
        title: "Cannot redeem points",
        description: `Max ${maxRedemptionPct}% of bill can be paid using points (or bill already discounted)`,
      });
      return;
    }
    setRedeemedLoyaltyPoints(maxPointsCanRedeem);
    const discountAmt = maxPointsCanRedeem * amountPerPoint;
    toast({
      title: `⭐ ${maxPointsCanRedeem} Points Redeemed`,
      description: `Applied ${currencySymbol}${discountAmt.toFixed(2)} discount (${maxRedemptionPct}% max bill cap)`,
    });
  };

  const handleRemoveLoyalty = () => {
    setRedeemedLoyaltyPoints(0);
    toast({ title: "Loyalty redemption removed" });
  };

  // ─── Tip Selection Handlers (Option 4) ───────────────────────────────────
  const handleSelectTipPreset = (amount: number) => {
    setTipAmount(amount);
    setIsCustomTip(false);
    setCustomTipInput("");
  };

  const handleSelectTipPercent = (pct: number) => {
    const calculatedTip = Math.round((netTaxableAmount * pct) / 100);
    setTipAmount(calculatedTip);
    setIsCustomTip(false);
    setCustomTipInput("");
  };

  const handleCustomTipChange = (val: string) => {
    setCustomTipInput(val);
    const num = parseFloat(val);
    setTipAmount(!isNaN(num) && num >= 0 ? num : 0);
  };

  // ─── Promo Code Validation Handler ───────────────────────────────────────
  const handleApplyPromoCode = async (codeToUse: string) => {
    const code = codeToUse.trim();
    if (!code) {
      toast({ title: "Enter promo code", variant: "destructive" });
      return;
    }
    const seq = ++promoSeqRef.current;
    setIsApplyingPromo(true);
    try {
      const { data, error } = await supabase.functions.invoke("validate-promo-code", {
        body: { code, orderSubtotal: subtotal, restaurantId: restaurantInfo?.id || hookRestaurantId },
      });
      if (seq !== promoSeqRef.current) return;
      if (error) throw error;
      if (data?.valid && data?.promotion) {
        discountsDirtyRef.current = true;
        setAppliedPromotion(data.promotion);
        setPromotionCode(code);
        setManualDiscountPercent(0);
        setManualDiscountCash(0);
        toast({ title: `Promo Applied ✓`, description: `${data.promotion.name || code}` });
      } else {
        toast({
          title: "Invalid Promo Code",
          description: data?.error || "Code is not valid for this order",
          variant: "destructive",
        });
      }
    } catch (err: any) {
      if (seq !== promoSeqRef.current) return;
      toast({
        title: "Promo Validation Failed",
        description: err?.message || "Please try again",
        variant: "destructive",
      });
    } finally {
      if (seq === promoSeqRef.current) {
        setIsApplyingPromo(false);
      }
    }
  };

  // ─── Dynamic QR Generator ────────────────────────────────────────────────
  const generateQRCode = useCallback(async (): Promise<boolean> => {
    const reqSeq = ++qrRequestSeqRef.current;
    const sessionAtStart = paymentAttemptRef.current;
    const totalAtStart = total;
    const isRequestStillValid = () =>
      reqSeq === qrRequestSeqRef.current &&
      sessionAtStart === paymentAttemptRef.current &&
      Math.abs(latestTotalRef.current - totalAtStart) < 0.005 &&
      currentStepRef.current !== "success";

    setQrError(null);
    const rName = resolvedRestaurantName;
    const targetId = (restaurantInfo as any)?.id || hookRestaurantId;
    const isOfflineOrErrored =
      !isOnline ||
      (typeof navigator !== "undefined" && !navigator.onLine) ||
      restaurantInfoError ||
      paymentSettingsError;
    const upiId =
      paymentSettings?.upi_id ||
      (restaurantInfo as any)?.upi_id ||
      (isOfflineOrErrored && targetId
        ? localStorage.getItem(`cached_restaurant_upi_id_${targetId}`)
        : null);
    if (!upiId) {
      if (!isRequestStillValid()) return false;
      setQrCodeUrl("");
      setQrError("UPI ID is not configured or unavailable.");
      toast({
        title: "UPI settings unavailable",
        description:
          restaurantInfoError || paymentSettingsError
            ? "Failed to load UPI details. Please check connection."
            : "UPI ID is not configured for this restaurant.",
        variant: "destructive",
      });
      return false;
    }

    try {
      const { default: QRCodeLib } = await import("qrcode");
      const upiUrl = `upi://pay?pa=${upiId}&pn=${encodeURIComponent(rName)}&am=${totalAtStart.toFixed(2)}&cu=INR&tn=${encodeURIComponent(`Order ${tableNumber || "POS"}`)}`;
      const url = await QRCodeLib.toDataURL(upiUrl, { width: 300, margin: 2 });
      if (!isRequestStillValid()) return false;
      setQrCodeUrl(url);
      setQrError(null);
      return true;
    } catch (err) {
      if (!isRequestStillValid()) return false;
      console.error("QR Generation error:", err);
      setQrCodeUrl("");
      setQrError("Failed to generate UPI QR code.");
      toast({
        title: "QR Generation Failed",
        description: "Could not generate UPI QR code. Please try another method.",
        variant: "destructive",
      });
      return false;
    }
  }, [resolvedRestaurantName, paymentSettings, restaurantInfo, hookRestaurantId, total, tableNumber, isOnline, restaurantInfoError, paymentSettingsError, toast]);

  // ─── Direct Inline Price Editing Handlers ─────────────────────────────────
  const handleStartEditItemPrice = (idx: number, currentPrice: number) => {
    setEditingItemIdx(idx);
    setTempItemPrice(currentPrice.toString());
  };

  const handleSaveItemPrice = (idx: number) => {
    const val = parseFloat(tempItemPrice);
    if (!isNaN(val) && val >= 0) {
      setOrderItems((prev) => {
        const copy = [...prev];
        copy[idx] = { ...copy[idx], customPrice: val };
        return copy;
      });
    }
    setEditingItemIdx(null);
    setTempItemPrice("");
  };

  const handleStartEditTotal = () => {
    setIsEditingTotal(true);
    setTempTotalInput(total.toFixed(2));
  };

  const handleSaveTotal = () => {
    const val = parseFloat(tempTotalInput);
    if (!isNaN(val) && val >= 0) {
      setCustomTotalOverride(val);
      toast({
        title: "Total Price Overridden",
        description: `Order total set to ${currencySymbol}${val.toFixed(2)}`,
      });
    }
    setIsEditingTotal(false);
  };

  const handleResetPriceOverrides = () => {
    setCustomTotalOverride(null);
    setOrderItems((prev) =>
      prev.map((item) => {
        const { customPrice, ...rest } = item;
        return rest as OrderItem;
      })
    );
    toast({ title: "Prices reset to original menu rates" });
  };

  // ─── Printing & Thermal Support ──────────────────────────────────────────
  const resolveBillGstSnapshot = useCallback(() => {
    const receiptTotal =
      isSettledReprint && initialTotal !== undefined ? initialTotal : total;
    const round2 = (v: number) => Math.round((v + Number.EPSILON) * 100) / 100;
    let printMode: GstRegistrationType = isNcMode
      ? "none"
      : gstConfig.registrationType;
    let printGstRate = printMode === "regular" ? gstPercent : 0;
    let printCgst = cgstAmount;
    let printSgst = sgstAmount;
    let printBuyerGstin = validBuyerGstin;
    if (!isNcMode && isSettledReprint && loadedOrderGst) {
      const savedTax =
        loadedOrderGst.tax_amount !== null &&
        loadedOrderGst.tax_amount !== undefined &&
        Number.isFinite(loadedOrderGst.tax_amount)
          ? Math.max(0, loadedOrderGst.tax_amount)
          : null;
      if (loadedOrderGst.gst_registration_type) {
        printMode = loadedOrderGst.gst_registration_type;
      } else if (savedTax !== null && savedTax > 0) {
        printMode = "regular";
      }
      if (printMode === "regular") {
        if (savedTax !== null) {
          printCgst = round2(savedTax / 2);
          printSgst = round2(Math.max(0, savedTax - printCgst));
          printGstRate =
            loadedOrderGst.gst_rate && loadedOrderGst.gst_rate > 0
              ? loadedOrderGst.gst_rate
              : receiptTotal - savedTax > 0 && savedTax > 0
              ? snapGstRate((savedTax / (receiptTotal - savedTax)) * 100)
              : gstConfig.defaultGstRate;
        } else {
          const savedRate =
            loadedOrderGst.gst_rate && loadedOrderGst.gst_rate > 0
              ? loadedOrderGst.gst_rate
              : gstConfig.defaultGstRate;
          const calc = calculateBillTax({
            amount: receiptTotal,
            rate: savedRate,
            inclusive: true,
            registrationType: "regular",
          });
          printCgst = calc.cgst;
          printSgst = calc.sgst;
          printGstRate = savedRate;
        }
        printBuyerGstin =
          validBuyerGstin ||
          (isMeaningfulGstin(loadedOrderGst.buyer_gstin)
            ? loadedOrderGst.buyer_gstin!.trim().toUpperCase()
            : undefined);
      } else {
        printCgst = 0;
        printSgst = 0;
        printGstRate = 0;
        printBuyerGstin = undefined;
      }
    }
    const printDocTitle = getDocumentTitle(printMode);
    const printHasGstin =
      printMode !== "none" && isMeaningfulGstin(gstConfig.gstin);
    return {
      receiptTotal,
      printMode,
      printGstRate,
      printCgst,
      printSgst,
      printBuyerGstin,
      printDocTitle,
      printHasGstin,
    };
  }, [
    isSettledReprint,
    initialTotal,
    total,
    isNcMode,
    gstConfig,
    gstPercent,
    cgstAmount,
    sgstAmount,
    validBuyerGstin,
    loadedOrderGst,
  ]);

  const handlePrint = useCallback(async (options?: { forceBrowser?: boolean }): Promise<boolean> => {
    const {
      receiptTotal,
      printMode,
      printGstRate,
      printCgst,
      printSgst,
      printBuyerGstin,
      printDocTitle,
      printHasGstin,
    } = resolveBillGstSnapshot();

    try {
      if (thermalPrinterService.isConnected()) {
        await thermalPrinterService.printReceipt({
          restaurantName: resolvedRestaurantName,
          address: restaurantInfo?.address,
          phone: restaurantInfo?.phone,
          gstin: printHasGstin ? gstConfig.gstin : undefined,
          documentTitle: printDocTitle,
          gstRegistrationType: printMode,
          gstRate: printMode === "regular" ? printGstRate : 0,
          buyerGstin: printBuyerGstin,
          billNumber: `#${Date.now().toString().slice(-6)}`,
          date: new Date().toLocaleDateString("en-IN", { day: "2-digit", month: "short", year: "numeric" }),
          time: new Date().toLocaleTimeString("en-IN", { hour: "2-digit", minute: "2-digit" }),
          tableName: tableNumber || undefined,
          customerName: customerName || undefined,
          customerMobile: customerMobile || undefined,
          serverName: serverName || undefined,
          items: orderItems.map((i) => ({
            name: i.name,
            quantity: i.quantity,
            price: i.customPrice !== undefined ? i.customPrice : i.price,
          })),
          subtotal,
          cgst: printCgst,
          sgst: printSgst,
          discount: totalDiscountAmount,
          netAmount: receiptTotal,
          currencySymbol,
          upiId: paymentSettings?.upi_id,
        });
        toast({ title: "Bill printed via thermal printer ✓" });
        return true;
      }

      // If no thermal printer connected, only trigger browser print preview if explicitly requested (e.g. user clicked Print Preview button)
      if (!options?.forceBrowser) {
        console.log("[PaymentDialog] No thermal printer connected — skipping automatic browser print popup.");
        return true;
      }

      // Browser iframe print fallback with dynamic restaurant name
      const html = buildReceiptHtml({
        restaurantInfo: restaurantInfo
          ? { ...restaurantInfo, gstin: printHasGstin ? gstConfig.gstin : undefined }
          : null,
        restaurantId: restaurantInfo?.id || hookRestaurantId,
        restaurantName: resolvedRestaurantName,
        orderItems,
        subtotal,
        total: receiptTotal,
        currencySymbol,
        tableNumber,
        customerName,
        customerMobile,
        appliedPromotion,
        promotionDiscountAmount,
        manualDiscountPercent,
        manualDiscountAmount,
        loyaltyDiscountAmount,
        totalDiscountAmount,
        tipAmount,
        cgstAmount: printCgst,
        sgstAmount: printSgst,
        gstRegistrationType: printMode,
        documentTitle: printDocTitle,
        gstRate: printMode === "regular" ? printGstRate : 0,
        buyerGstin: printBuyerGstin,
        roundOffAmount,
        customAdjustmentAmount,
        paymentSettings,
        qrCodeUrl,
        serverName,
      });

      const stale = document.getElementById("_bill_print_frame");
      if (stale) stale.remove();

      const iframe = document.createElement("iframe");
      iframe.id = "_bill_print_frame";
      iframe.style.cssText =
        "position:fixed;top:-9999px;left:-9999px;width:58mm;height:1px;border:none;visibility:hidden;";
      document.body.appendChild(iframe);

      const iframeDoc = iframe.contentDocument || iframe.contentWindow?.document;
      if (!iframeDoc) {
        iframe.remove();
        toast({
          title: "Printing failed",
          description: "Unable to access print preview frame.",
          variant: "destructive",
        });
        return false;
      }

      iframeDoc.open();
      iframeDoc.write(html);
      iframeDoc.close();
      return await new Promise<boolean>((resolve) => {
        setTimeout(() => {
          let printed = false;
          try {
            iframe.contentWindow?.focus();
            iframe.contentWindow?.print();
            printed = true;
          } catch (e) {
            // Fallback: if iframe print is blocked, use window.print() with dialog
            console.warn("[PaymentDialog] iframe.print() blocked, falling back to window.print()", e);
            try {
              window.print();
              printed = true;
            } catch (fallbackErr: any) {
              console.error("Print error:", fallbackErr);
              toast({
                title: "Printing failed",
                description: fallbackErr?.message,
                variant: "destructive",
              });
            }
          }
          if (printed) {
            toast({ title: "Bill preview sent to printer ✓" });
          }
          setTimeout(() => iframe.remove(), 60000);
          resolve(printed);
        }, 300);
      });
    } catch (err: any) {
      console.error("Print error:", err);
      toast({ title: "Printing failed", description: err?.message, variant: "destructive" });
      return false;
    }
  }, [
    restaurantInfo,
    resolvedRestaurantName,
    orderItems,
    subtotal,
    total,
    isSettledReprint,
    initialTotal,
    currencySymbol,
    tableNumber,
    customerName,
    customerMobile,
    appliedPromotion,
    promotionDiscountAmount,
    manualDiscountPercent,
    manualDiscountAmount,
    loyaltyDiscountAmount,
    totalDiscountAmount,
    tipAmount,
    cgstAmount,
    sgstAmount,
    roundOffAmount,
    customAdjustmentAmount,
    paymentSettings,
    qrCodeUrl,
    serverName,
    hookRestaurantId,
    gstConfig,
    resolveBillGstSnapshot,
    toast,
  ]);

  // ─── WhatsApp Auto-Share ─────────────────────────────────────────────────
  const handleAutoSendWhatsApp = useCallback(async () => {
    if (!customerMobile) return;
    try {
      const billSnap = resolveBillGstSnapshot();
      const cleanPhone = customerMobile.replace(/[\+\-\s]/g, "");
      const phoneWithCode = cleanPhone.length === 10 ? "91" + cleanPhone : cleanPhone;
      const formattedAmount = `Rs.${billSnap.receiptTotal.toFixed(2)}`;
      const now = new Date();
      const formattedDate = `${now.toLocaleDateString("en-IN")} ${now.toLocaleTimeString("en-IN", {
        hour: "2-digit",
        minute: "2-digit",
        hour12: false,
      })}`;

      // Generate real bill URL (stored in shared_bills table)
      const billRestaurantId = restaurantInfo?.id || hookRestaurantId;
      const billUrl = await getBillUrl({
        restaurantId: billRestaurantId,
        restaurantName: resolvedRestaurantName,
        restaurantAddress: restaurantInfo?.address,
        restaurantPhone: restaurantInfo?.phone,
        gstin: billSnap.printHasGstin ? gstConfig.gstin : undefined,
        documentTitle: billSnap.printDocTitle,
        gstRegistrationType: billSnap.printMode,
        gstRate: billSnap.printMode === "regular" ? billSnap.printGstRate : 0,
        buyerGstin: billSnap.printBuyerGstin,
        cgst: billSnap.printCgst,
        sgst: billSnap.printSgst,
        logoUrl:
          restaurantInfo?.logo_url ||
          (billRestaurantId ? localStorage.getItem(`restaurant_logo_url_${billRestaurantId}`) : null) ||
          undefined,
        items: orderItems.map((i) => ({ name: i.name, quantity: i.quantity, price: i.customPrice ?? i.price })),
        subtotal,
        total: billSnap.receiptTotal,
        discount: totalDiscountAmount > 0 ? totalDiscountAmount : undefined,
        tableNumber: tableNumber || undefined,
        customerName: customerName || undefined,
        orderDate: now.toLocaleString("en-IN"),
        currencySymbol,
      } as any);

      const billUrlSuffix = billUrl
        ? (billUrl.split("/bill/").pop() ?? billUrl)
        : "pending";

      // Extract social links for smart template selection
      const rawIgUrl = (restaurantInfo?.social_media as any)?.instagram_url || "";
      const igHandle = rawIgUrl
        .replace(/^https?:\/\/(www\.)?instagram\.com\//, "")
        .replace(/\/$/, "") || "";
      const googleReviewUrl = (restaurantInfo?.social_media as any)?.google_review_url || "";
      const contactNumber = restaurantInfo?.phone || "-";

      const { templateName, variables, buttons } = resolveInvoiceTemplate({
        customerName: customerName || "Customer",
        restaurantName: resolvedRestaurantName,
        amount: formattedAmount,
        billDate: formattedDate,
        billUrlSuffix,
        igHandle,
        googleReviewUrl,
        contactNumber,
      });

      const { data: waResponse, error: waError } = await supabase.functions.invoke("send-whatsapp-unified", {
        body: {
          phoneNumber: phoneWithCode,
          restaurantId: restaurantInfo?.id || hookRestaurantId,
          templateName,
          variables,
          buttons,
        },
      });

      if (waError || !waResponse?.success) {
        throw new Error(waError?.message || waResponse?.error || "WhatsApp API failure");
      }

      toast({
        title: "Bill sent via WhatsApp ✓",
        description: `Bill sent to ${customerMobile}`,
      });
    } catch (e: any) {
      console.error("WhatsApp auto-send error:", e);
      toast({
        title: "WhatsApp Bill Failed",
        description: e?.message || "Could not send bill via WhatsApp. Please retry.",
        variant: "destructive",
      });
    }
  }, [customerMobile, restaurantInfo, hookRestaurantId, resolvedRestaurantName, customerName, orderItems, subtotal, totalDiscountAmount, tableNumber, currencySymbol, gstConfig, resolveBillGstSnapshot, getBillUrl, toast]);

  // ─── Mark Order as Payment Pending (bill sent/printed before payment) ────
  const handleMarkPaymentPending = useCallback(async () => {
    if (!orderId || isSettledReprint) return;
    const pendingTotal = isNcMode ? 0 : total;
    const pendingTaxAmount = isNcMode ? 0 : isRegularGst ? taxAmount : 0;
    const pendingGstRate = isNcMode ? 0 : isRegularGst ? gstPercent : 0;
    const pendingRegType: GstRegistrationType = isNcMode
      ? "none"
      : gstConfig.registrationType;
    const pendingBuyerGstin =
      !isNcMode && isRegularGst ? (validBuyerGstin ?? null) : null;
    const shouldWriteBuyerGstin =
      !isNcMode &&
      isRegularGst &&
      (buyerGstinDirtyRef.current || Boolean(validBuyerGstin));
    const isOffline =
      !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
    if (isOffline) {
      const local = await getLocalOrderByAnyId(orderId);
      const isDirectOrderId = Boolean(
        linkedOrderId && linkedOrderId === orderId && (!local || local.id !== orderId),
      );
      const targetOrderId =
        linkedOrderId || local?.orderId || (isDirectOrderId ? orderId : undefined);
      const canUpdatePendingAmounts =
        local?.paymentStatus !== "paid" && local?.paymentStatus !== "nc";
      const nextMirror =
        local && canUpdatePendingAmounts
          ? {
              ...local,
              paymentStatus: "pending",
              total: pendingTotal,
              ...(shouldWriteBuyerGstin && { buyerGstin: pendingBuyerGstin || undefined }),
              ...(customerName.trim() && { customerName: customerName.trim() }),
              ...(customerMobile.trim() && { customerPhone: customerMobile.trim() }),
              updatedAt: new Date().toISOString(),
            }
          : null;
      await commitLocalOrderAndWritesAtomic(nextMirror, [
        {
          type: "order",
          operation: "update",
          payload: {
            id: targetOrderId || orderId,
            ...(!targetOrderId && !isDirectOrderId && {
              _resolveOrderIdFromKitchenOrderId: orderId,
            }),
            ...(canUpdatePendingAmounts && {
              payment_status: "pending",
              total: pendingTotal,
              tax_amount: pendingTaxAmount,
              gst_rate: pendingGstRate,
              prices_include_tax: gstConfig.pricesIncludeTax,
              gst_registration_type: pendingRegType,
              _preserveExistingPaidStatus: true,
            }),
            ...(shouldWriteBuyerGstin && { buyer_gstin: pendingBuyerGstin }),
            ...(customerName.trim() && { customer_name: customerName.trim() }),
            ...(customerMobile.trim() && { customer_phone: customerMobile.trim() }),
          },
        },
      ]);
      queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
      queryClient.invalidateQueries({ queryKey: ["orders"] });
      return;
    }

    try {
      // Resolve kitchen_orders.id → orders.id
      const { data: ko, error: koErr } = await supabase
        .from("kitchen_orders")
        .select("order_id")
        .eq("id", orderId)
        .maybeSingle();

      if (koErr) throw koErr;

      const targetOrderId = ko?.order_id ?? linkedOrderId ?? orderId;
      if (!targetOrderId) return;

      // Only update payment_status to pending if not already paid
      const { data: existingOrder, error: fetchErr } = await supabase
        .from("orders")
        .select("payment_status")
        .eq("id", targetOrderId)
        .maybeSingle();

      if (fetchErr) throw fetchErr;

      const isAlreadyPaid = existingOrder?.payment_status === "paid" || currentStep === "success";

      const updatePayload: Record<string, any> = {
        updated_at: new Date().toISOString(),
        ...(shouldWriteBuyerGstin && { buyer_gstin: pendingBuyerGstin }),
        ...(customerName.trim() && { customer_name: customerName.trim() }),
        ...(customerMobile.trim() && { customer_phone: customerMobile.trim() }),
      };

      if (!isAlreadyPaid) {
        updatePayload.payment_status = "pending";
        updatePayload.total = pendingTotal;
        updatePayload.tax_amount = pendingTaxAmount;
        updatePayload.gst_rate = pendingGstRate;
        updatePayload.prices_include_tax = gstConfig.pricesIncludeTax;
        updatePayload.gst_registration_type = pendingRegType;
      }

      const { error: updateErr } = await updateOrderWithGstFallback(
        targetOrderId,
        updatePayload,
      );

      if (updateErr) {
        console.error("[PaymentDialog] handleMarkPaymentPending error:", updateErr);
        throw updateErr;
      }

      // Refresh active orders so it appears in the 💰 Unpaid filter immediately
      queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
      queryClient.invalidateQueries({ queryKey: ["orders"] });
    } catch (err) {
      console.warn("[PaymentDialog] handleMarkPaymentPending error:", err);
      throw err;
    }
  }, [orderId, linkedOrderId, isSettledReprint, isOnline, customerName, customerMobile, currentStep, isNcMode, isRegularGst, total, taxAmount, gstPercent, gstConfig.pricesIncludeTax, gstConfig.registrationType, validBuyerGstin, queryClient]);

  // ─── Bill-Preview WhatsApp: send + mark pending ───────────────────────────
  const handleSendBillWhatsApp = useCallback(async () => {
    setIsSendingWhatsApp(true);
    try {
      await handleAutoSendWhatsApp();
      await handleMarkPaymentPending();
    } finally {
      setIsSendingWhatsApp(false);
    }
  }, [handleAutoSendWhatsApp, handleMarkPaymentPending]);

  // ─── Bill-Preview Print: print + mark pending + close dialog ────────────
  const handlePrintBill = useCallback(async () => {
    setIsPrintingBill(true);
    try {
      const printed = await handlePrint({ forceBrowser: true });
      if (!printed) return;
      try {
        await handleMarkPaymentPending();
      } catch (saveErr: any) {
        const originatingSession = paymentAttemptRef.current;
        toast({
          title: "Bill printed, but status update failed",
          description: saveErr?.message || "Please retry marking payment pending.",
          variant: "destructive",
          action: (
            <ToastAction
              altText="Retry status update"
              onClick={async () => {
                if (originatingSession !== paymentAttemptRef.current) return;
                try {
                  await handleMarkPaymentPending();
                  if (originatingSession === paymentAttemptRef.current) {
                    setCurrentStep("bill");
                    onClose();
                  }
                } catch (retryErr: any) {
                  toast({
                    title: "Status update failed",
                    description: retryErr?.message || "Please retry marking payment pending.",
                    variant: "destructive",
                  });
                }
              }}
            >
              Retry
            </ToastAction>
          ),
        });
        return;
      }
      // Close dialog so staff can move on after handing the bill
      setCurrentStep("bill");
      onClose();
    } finally {
      setIsPrintingBill(false);
    }
  }, [handlePrint, handleMarkPaymentPending, onClose, toast]);

  // ─── 1-CLICK INSTANT PAYMENT EXECUTION ───────────────────────────────────
  const handleQuickPay = useCallback(

    async (
      method: "cash" | "upi" | "card" | "pay_later" | "room" | "nc",
      splitPayload?: Array<{ method: string; amount: number }>
    ) => {
      if (isSettledReprint) {
        toast({ title: "Order already settled" });
        return;
      }
      if (isProcessingPayment) return;
      const attemptId = ++paymentAttemptRef.current;
      setIsProcessingPayment(true);

      try {
        // Validate NC
        if (method === "nc" && !ncReason) {
          toast({
            title: "Select NC Reason",
            description: "Please select a reason for this complimentary order.",
            variant: "destructive",
          });
          setIsProcessingPayment(false);
          return;
        }

        // Validate Room Charge
        if (method === "room" && !detectedReservation) {
          toast({
            title: "No Checked-In Guest",
            description: "Select a checked-in room guest before charging to a room.",
            variant: "destructive",
          });
          setIsProcessingPayment(false);
          return;
        }

        // Validate Buyer GSTIN if enabled & entered
        if (method !== "nc" && buyerGstinInvalid) {
          toast({
            title: "Invalid Buyer GSTIN",
            description: "Enter a valid 15-character GSTIN or leave it blank.",
            variant: "destructive",
          });
          setIsProcessingPayment(false);
          return;
        }

        const targetRestaurantId = restaurantInfo?.id || hookRestaurantId;
        const isSplit = !!splitPayload && splitPayload.length > 0;
        const finalMethod = method === "nc" ? "nc" : isSplit ? "split" : method;
        const finalStatus = method === "nc" ? "nc" : method === "pay_later" ? "pending" : "paid";
        const finalAmount = method === "nc" ? 0 : total;
        const splitPaymentsJson = isSplit ? JSON.stringify(splitPayload) : null;

        // Check if offline & lock this attempt's settlement mode for success UI
        const isOffline =
          !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
        setSettlementWasOffline(isOffline);
        const nowIso = new Date().toISOString();
        const isNC = method === "nc";
        const effectiveTaxAmount = isNC ? 0 : isRegularGst ? taxAmount : 0;
        const effectiveGstRate = isNC ? 0 : isRegularGst ? gstPercent : 0;
        const effectiveGstRegistrationType: GstRegistrationType = isNC
          ? "none"
          : gstConfig.registrationType;
        const effectivePricesIncludeTax = gstConfig.pricesIncludeTax;
        const effectiveBuyerGstin =
          !isNC && isRegularGst ? (validBuyerGstin ?? null) : null;
        const shouldPersistBuyerGstin =
          !isNC &&
          isRegularGst &&
          (buyerGstinDirtyRef.current || Boolean(validBuyerGstin));
        const effectiveDiscountAmount = isNC ? subtotal : totalDiscountAmount;
        const effectiveDiscountPct = isNC
          ? 100
          : subtotal > 0 && totalDiscountAmount > 0
          ? Math.round((totalDiscountAmount / subtotal) * 100)
          : 0;
        const effectiveDiscountNotes = isNC ? "Non-Chargeable (100% off)" : undefined;

        const resultDetails = {
          method: finalMethod,
          paymentStatus: finalStatus,
          total: finalAmount,
          subtotal,
          tax_amount: effectiveTaxAmount,
          gst_rate: effectiveGstRate,
          gst_registration_type: effectiveGstRegistrationType,
          prices_include_tax: effectivePricesIncludeTax,
          buyer_gstin: effectiveBuyerGstin,
          discountAmount: effectiveDiscountAmount,
          discountPercentage: effectiveDiscountPct,
          ...(effectiveDiscountNotes && { discountNotes: effectiveDiscountNotes }),
          ncReason: isNC ? ncReason : undefined,
          splitPayments: splitPayload,
          customerName: customerName.trim() || undefined,
          customerMobile: customerMobile.trim() || undefined,
          items: orderItems,
          offlineQueued: isOffline,
          ...(redeemedLoyaltyPoints > 0 && {
            loyaltyPointsRedeemed: redeemedLoyaltyPoints,
            loyaltyCustomerId: customerProfile?.id,
            loyaltyDiscountAmount: loyaltyDiscountRupees,
          }),
          ...(method === "room" && detectedReservation && {
            roomId: detectedReservation.room_id,
          }),
        };

        if (isOffline) {
          if (orderId) {
            const localExisting = await getLocalOrderByAnyId(orderId);
            const isDirectOrderId = Boolean(
              linkedOrderId && linkedOrderId === orderId && (!localExisting || localExisting.id !== orderId),
            );
            const kitchenTargetId =
              localExisting && localExisting.id !== orderId
                ? localExisting.id
                : isDirectOrderId
                ? null
                : orderId;
            const targetOrderId =
              linkedOrderId || localExisting?.orderId || (isDirectOrderId ? orderId : null);
            const staffId = authUser?.id || null;

            const kitchenItems = orderItems.map((i) => ({
              name: i.name,
              quantity: i.quantity,
              price: i.customPrice !== undefined ? i.customPrice : i.price,
              menuItemId: (i as any).menuItemId,
              notes: i.notes
                ? Array.isArray(i.notes)
                  ? i.notes
                  : [i.notes]
                : [],
            }));
            const formattedOrderItems = orderItems.map((i) =>
              formatOrderItemString(
                i.quantity,
                i.name,
                i.customPrice !== undefined ? i.customPrice : i.price,
                i.notes,
              ),
            );

            if (kitchenTargetId) {
              await enqueueWrite(
                "kitchen_order",
                {
                  id: kitchenTargetId,
                  status: "completed",
                  bumped_at: nowIso,
                  items: kitchenItems,
                  ...(customerName.trim() && { customer_name: customerName.trim() }),
                  ...(customerMobile.trim() && { customer_phone: customerMobile.trim() }),
                  ...(method === "nc" && {
                    order_type: "nc",
                    nc_reason: ncReason,
                  }),
                },
                "update",
              );
            } else {
              await enqueueWrite(
                "kitchen_order",
                {
                  _updateByOrderId: orderId,
                  status: "completed",
                  bumped_at: nowIso,
                  items: kitchenItems,
                  ...(customerName.trim() && { customer_name: customerName.trim() }),
                  ...(customerMobile.trim() && { customer_phone: customerMobile.trim() }),
                  ...(method === "nc" && {
                    order_type: "nc",
                    nc_reason: ncReason,
                  }),
                },
                "update",
              );
            }

            await enqueueWrite(
              "order",
              {
                id: targetOrderId || orderId,
                ...(!targetOrderId && !isDirectOrderId && {
                  _resolveOrderIdFromKitchenOrderId: orderId,
                }),
                status: method === "nc" ? "nc" : "completed",
                payment_status: finalStatus,
                payment_method: finalMethod,
                total: finalAmount,
                tax_amount: effectiveTaxAmount,
                gst_rate: effectiveGstRate,
                prices_include_tax: effectivePricesIncludeTax,
                gst_registration_type: effectiveGstRegistrationType,
                ...(shouldPersistBuyerGstin && {
                  buyer_gstin: effectiveBuyerGstin,
                }),
                items: formattedOrderItems,
                discount_amount: effectiveDiscountAmount,
                discount_percentage: effectiveDiscountPct,
                ...(isNC && {
                  original_subtotal: subtotal,
                  order_type: "non-chargeable",
                  discount_notes: effectiveDiscountNotes,
                  nc_reason: ncReason,
                }),
                ...(isSplit && splitPayload && { split_payments: splitPayload }),
                ...(customerName.trim() && { customer_name: customerName.trim() }),
                ...(customerMobile.trim() && { customer_phone: customerMobile.trim() }),
              },
              "update",
            );

            if (method !== "nc" && targetRestaurantId) {
              const txnKey = `${orderId}|${finalMethod}`;
              const stableTxnId =
                pendingOfflineTxnIdRef.current?.key === txnKey
                  ? pendingOfflineTxnIdRef.current.txnId
                  : (() => {
                      const id = crypto.randomUUID();
                      pendingOfflineTxnIdRef.current = { key: txnKey, txnId: id };
                      return id;
                    })();
              await enqueueWrite(
                "pos_transaction",
                {
                  id: stableTxnId,
                  restaurant_id: targetRestaurantId,
                  order_id: targetOrderId,
                  ...(!targetOrderId && !isDirectOrderId && {
                    _resolveOrderIdFromKitchenOrderId: orderId,
                  }),
                  kitchen_order_id: kitchenTargetId,
                  amount: finalAmount,
                  payment_method: finalMethod,
                  status: method === "pay_later" ? "pending" : "completed",
                  customer_name: customerName.trim() || null,
                  customer_phone: customerMobile.trim() || null,
                  staff_id: staffId,
                  discount_amount: totalDiscountAmount,
                  ...(isSplit && splitPayload && { split_payments: splitPayload }),
                  created_at: nowIso,
                  updated_at: nowIso,
                },
                "insert",
              );
            }

            if (
              redeemedLoyaltyPoints > 0 &&
              (customerProfile?.id || customerMobile.trim()) &&
              targetRestaurantId
            ) {
              const loyaltyId = pendingOfflineTxnIdRef.current?.txnId
                ? `${pendingOfflineTxnIdRef.current.txnId}_loyalty`
                : crypto.randomUUID();
              await enqueueWrite(
                "loyalty_redemption",
                {
                  id: loyaltyId,
                  restaurant_id: targetRestaurantId,
                  customer_id: customerProfile?.id || null,
                  customer_phone: customerMobile.trim() || null,
                  transaction_type: "redeem",
                  source: "pos",
                  source_id: targetOrderId || null,
                  ...(!targetOrderId && !isDirectOrderId && {
                    _resolveOrderIdFromKitchenOrderId: orderId,
                  }),
                  points_redeemed: redeemedLoyaltyPoints,
                  notes: `Redeemed ${redeemedLoyaltyPoints} points for ${currencySymbol}${loyaltyDiscountRupees.toFixed(2)} discount`,
                  created_by: staffId,
                },
                "insert",
              );
            }

            if (method === "room" && detectedReservation) {
              await enqueueWrite(
                "room_food_order",
                {
                  room_id: detectedReservation.room_id,
                  restaurant_id: targetRestaurantId,
                  customer_name: customerName.trim() || "Room Guest",
                  order_id: targetOrderId || null,
                  ...(!targetOrderId && !isDirectOrderId && {
                    _resolveOrderIdFromKitchenOrderId: orderId,
                  }),
                  total: finalAmount,
                  status: "pending",
                },
                "insert",
              );
            }

            if (targetRestaurantId && (localExisting || !isDirectOrderId)) {
              const mirrorId = kitchenTargetId || orderId;
              await saveLocalOrder({
                ...(localExisting || {
                  id: mirrorId,
                  orderId: targetOrderId,
                  restaurant_id: targetRestaurantId,
                  source: tableNumber ? `QSR-Table ${tableNumber}` : "QSR-POS",
                  orderType: method === "nc" ? "nc" : tableNumber ? "dine_in" : "takeaway",
                  priority: "normal",
                  createdAt: nowIso,
                }),
                id: mirrorId,
                orderId: targetOrderId,
                status: "completed",
                items: kitchenItems,
                total: finalAmount,
                subtotal,
                discount: effectiveDiscountPct || totalDiscountAmount || undefined,
                discountType: effectiveDiscountPct ? "percentage" : totalDiscountAmount ? "amount" : undefined,
                customerName: customerName.trim() || localExisting?.customerName,
                customerPhone: customerMobile.trim() || localExisting?.customerPhone,
                attendant: serverName || localExisting?.attendant,
                paymentMethod: finalMethod,
                paymentStatus: finalStatus,
                splitPayments: splitPayload,
                updatedAt: nowIso,
                completedAt: nowIso,
                synced: false,
              });
            }
          }
        } else {
          const settlementScopeId = orderId || "__direct__";
          const prevSettlement = onlineSettlementRef.current;
          if (!prevSettlement || prevSettlement.orderId !== settlementScopeId) {
            onlineSettlementRef.current = {
              orderId: settlementScopeId,
              attemptId,
              method: finalMethod,
              total: finalAmount,
              splitPayload,
              koUpdated: false,
              orderUpdated: false,
              txnInserted: false,
              roomInserted: false,
              crmSynced: false,
              loyaltyDone: false,
              txnId: crypto.randomUUID(),
            };
          } else {
            const changed =
              prevSettlement.method !== finalMethod ||
              prevSettlement.total !== finalAmount ||
              JSON.stringify(prevSettlement.splitPayload) !== JSON.stringify(splitPayload);
            if (changed) {
              if (prevSettlement.txnInserted) {
                toast({
                  title: "Payment Already Recorded",
                  description: `A ${prevSettlement.method.toUpperCase()} transaction for ${currencySymbol}${prevSettlement.total.toFixed(2)} was already recorded. Retry with the original details or reconcile the transaction first.`,
                  variant: "destructive",
                });
                return;
              }
              prevSettlement.orderUpdated = false;
              prevSettlement.method = finalMethod;
              prevSettlement.total = finalAmount;
              prevSettlement.splitPayload = splitPayload;
            }
            prevSettlement.attemptId = attemptId;
          }
          const settlement = onlineSettlementRef.current;

          if (
            customerMobile.trim() &&
            targetRestaurantId &&
            redeemedLoyaltyPoints > 0 &&
            customerProfile?.id &&
            !settlement.loyaltyDone
          ) {
            const { error: loyaltyErr } = await supabase.rpc(
              "redeem_loyalty_points_atomic" as never,
              {
                p_tx_id: `${settlement.txnId}_loyalty`,
                p_restaurant_id: targetRestaurantId,
                p_customer_id: customerProfile.id,
                p_customer_phone: customerMobile.trim(),
                p_points: redeemedLoyaltyPoints,
                p_transaction_type: "redeem",
                p_source: "pos",
                p_source_id: linkedOrderId || orderId || null,
                p_notes: `Redeemed ${redeemedLoyaltyPoints} points for ${currencySymbol}${loyaltyDiscountRupees.toFixed(2)} discount`,
                p_created_by: authUser?.id || null,
              } as never,
            );
            if (attemptId !== paymentAttemptRef.current) return;
            if (loyaltyErr) {
              toast({
                title: "Loyalty Redemption Failed",
                description:
                  loyaltyErr.message ||
                  "Could not redeem loyalty points. Retry or remove the discount.",
                variant: "destructive",
              });
              return;
            }
            settlement.loyaltyDone = true;
          }

          // 2. Update kitchen order, orders, and pos_transaction in parallel if orderId exists
          let resolvedOrderId: string | null = linkedOrderId ?? null;
          let isKitchenOrderId = false;
          if (orderId) {
            if (linkedOrderId && linkedOrderId !== orderId) {
              // Caller already supplied both kitchen_orders.id (orderId) and orders.id (linkedOrderId)
              resolvedOrderId = linkedOrderId;
              isKitchenOrderId = true;
            } else {
              // Fallback lookup only when linkedOrderId is unknown
              const { data: ko, error: koLookupErr } = await supabase
                .from("kitchen_orders")
                .select("order_id")
                .eq("id", orderId)
                .maybeSingle();
              if (koLookupErr) throw koLookupErr;
              if (attemptId !== paymentAttemptRef.current) return;

              isKitchenOrderId = Boolean(ko);
              resolvedOrderId = ko?.order_id ?? linkedOrderId ?? (ko ? null : orderId);
            }
            const targetOrderId = resolvedOrderId ?? orderId;
            const nowPaidIso = new Date().toISOString();

            const koUpdatePromise = !settlement.koUpdated
              ? (isKitchenOrderId
                  ? supabase
                      .from("kitchen_orders")
                      .update({
                        status: "completed",
                        bumped_at: nowPaidIso,
                        ...(customerName.trim() && { customer_name: customerName.trim() }),
                        ...(customerMobile.trim() && { customer_phone: customerMobile.trim() }),
                        ...(isNC && {
                          order_type: "nc",
                          nc_reason: ncReason,
                        }),
                      })
                      .eq("id", orderId)
                  : supabase
                      .from("kitchen_orders")
                      .update({
                        status: "completed",
                        bumped_at: nowPaidIso,
                        ...(customerName.trim() && { customer_name: customerName.trim() }),
                        ...(customerMobile.trim() && { customer_phone: customerMobile.trim() }),
                        ...(isNC && {
                          order_type: "nc",
                          nc_reason: ncReason,
                        }),
                      })
                      .eq("order_id", orderId))
              : null;

            const orderUpdatePromise =
              targetOrderId && !settlement.orderUpdated
                ? updateOrderWithGstFallback(targetOrderId, {
                    status: isNC ? "nc" : "completed",
                    payment_status: finalStatus,
                    payment_method: finalMethod,
                    total: finalAmount,
                    tax_amount: effectiveTaxAmount,
                    gst_rate: effectiveGstRate,
                    prices_include_tax: effectivePricesIncludeTax,
                    gst_registration_type: effectiveGstRegistrationType,
                    ...(shouldPersistBuyerGstin && {
                      buyer_gstin: effectiveBuyerGstin,
                    }),
                    discount_amount: effectiveDiscountAmount,
                    discount_percentage: effectiveDiscountPct,
                    ...(isNC && {
                      original_subtotal: subtotal,
                      order_type: "non-chargeable",
                      discount_notes: effectiveDiscountNotes,
                      nc_reason: ncReason,
                    }),
                    updated_at: nowPaidIso,
                    ...(isSplit && splitPayload && { split_payments: splitPayload }),
                    ...(customerName.trim() && { customer_name: customerName.trim() }),
                    ...(customerMobile.trim() && { customer_phone: customerMobile.trim() }),
                  })
                : null;

            const txnInsertPromise =
              method !== "nc" && !isOffline && !settlement.txnInserted
                ? supabase.from("pos_transactions").insert({
                    id: settlement.txnId,
                    restaurant_id: targetRestaurantId,
                    order_id: targetOrderId || null,
                    kitchen_order_id: isKitchenOrderId ? orderId : null,
                    amount: finalAmount,
                    payment_method: finalMethod,
                    status: method === "pay_later" ? "pending" : "completed",
                    customer_name: customerName.trim() || null,
                    customer_phone: customerMobile.trim() || null,
                    staff_id: authUser?.id || null,
                    discount_amount: totalDiscountAmount,
                    ...(isSplit && splitPayload && { split_payments: splitPayload }),
                  })
                : null;

            const [koRes, orderRes, txnRes] = await Promise.all([
              koUpdatePromise,
              orderUpdatePromise,
              txnInsertPromise,
            ]);

            if (koRes) {
              if (koRes.error) throw koRes.error;
              settlement.koUpdated = true;
            }
            if (orderRes) {
              if (orderRes.error) throw orderRes.error;
              settlement.orderUpdated = true;
            }
            if (txnRes) {
              if (txnRes.error) throw txnRes.error;
              settlement.txnInserted = true;
            }
            if (attemptId !== paymentAttemptRef.current) return;
          }

          // 3. Room Charge handler (only when orderId exists; !orderId delegates to parent after order creation)
          if (orderId && method === "room" && detectedReservation && !settlement.roomInserted) {
            const { error: roomErr } = await supabase.from("room_food_orders").insert({
              room_id: detectedReservation.room_id,
              order_id: resolvedOrderId,
              restaurant_id: targetRestaurantId,
              customer_name: customerName.trim() || "Room Guest",
              total: finalAmount,
              status: "pending",
            });
            if (roomErr) throw roomErr;
            if (attemptId !== paymentAttemptRef.current) return;
            settlement.roomInserted = true;
          }

          // Sync CRM customer details in the background so it never blocks payment UI or printing
          if (customerMobile.trim() && targetRestaurantId && !settlement.crmSynced) {
            settlement.crmSynced = true;
            void syncCustomerToCRM({
              customerName: customerName.trim() || customerMobile.trim(),
              customerPhone: customerMobile.trim(),
              orderTotal: finalAmount,
              orderId: orderId,
              source: "pos",
            }).catch((err) => {
              settlement.crmSynced = false;
              console.warn("CRM Sync warning:", err);
            });
          }
        }

        pendingOfflineTxnIdRef.current = null;
        if (attemptId !== paymentAttemptRef.current) return;

        // Wait for parent persistence when there is no orderId BEFORE printing/announcing success
        if (!orderId) {
          persistedByParentRef.current = true;
          await Promise.resolve(
            onSuccess({ ...resultDetails, deferParentClose: true }),
          );
          if (attemptId !== paymentAttemptRef.current) return;
        }

        // ── FIX #3: Trigger inventory deduction for POS orders that bypass the KDS.
        // (The edge function has an idempotency guard, so calling it twice is always safe.)
        if (orderId && method !== "pay_later" && !isOffline) {
          (async () => {
            try {
              // Resolve kitchen_orders.id — edge fn needs this, not orders.id.
              // Perform a fresh lookup here so we don't depend on `ko` which is
              // scoped inside the earlier if (orderId) block.
              let kitchenOrderId: string | null = null;

              // Try orderId as a kitchen_orders.id first
              const { data: koById } = await supabase
                .from("kitchen_orders")
                .select("id")
                .eq("id", orderId)
                .maybeSingle();

              if (koById) {
                kitchenOrderId = koById.id;
              } else {
                // orderId is an orders.id — find the linked kitchen_order
                const { data: koByOrderId } = await supabase
                  .from("kitchen_orders")
                  .select("id")
                  .eq("order_id", orderId)
                  .maybeSingle();
                kitchenOrderId = koByOrderId?.id ?? null;
              }

              if (kitchenOrderId) {
                // Fix #2: capture result and log any error field
                const { data: deductResult, error: deductError } =
                  await supabase.functions.invoke("deduct-inventory-on-prep", {
                    body: { order_id: kitchenOrderId },
                    // No Authorization header — edge fn uses SERVICE_ROLE_KEY internally
                  });
                if (deductError) {
                  console.warn("[PaymentDialog] Inventory deduction error:", deductError.message);
                } else if (deductResult && !deductResult.success && !deductResult.skipped) {
                  console.warn("[PaymentDialog] Inventory deduction warning:", deductResult.message || deductResult.errors);
                }
              }
            } catch (invErr) {
              console.warn("[PaymentDialog] Inventory deduction (non-blocking):", invErr);
            }
          })();
        }


        // 4. Invalidate all POS queries

        queryClient.invalidateQueries({ queryKey: ["kitchen-orders"] });
        queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
        queryClient.invalidateQueries({ queryKey: ["active-orders"] });
        queryClient.invalidateQueries({ queryKey: ["qs-active-orders"] });
        queryClient.invalidateQueries({ queryKey: ["all-orders"] });
        queryClient.invalidateQueries({ queryKey: ["orders"] });
        queryClient.invalidateQueries({ queryKey: ["dashboard-orders"] });
        queryClient.invalidateQueries({ queryKey: ["qsr-tables"] });

        // 5. Soundbox announcement & local popup notification
        if (method !== "nc" && method !== "pay_later") {
          announcePayment({
            amount: finalAmount,
            tableNumber: tableNumber || undefined,
            language: (paymentSettings as any)?.voice_announcement_language === "hi" ? "hi" : "en",
          });
          notifyPaymentSuccess({
            amount: finalAmount,
            tableNumber: tableNumber || undefined,
            currencySymbol,
          });
        }
        if (onlineSettlementRef.current?.attemptId === attemptId) {
          onlineSettlementRef.current = null;
        }

        // 6. Auto-print bill (forceBrowser: true ensures browser print dialog fires when no thermal printer is connected)
        handlePrint({ forceBrowser: true }).catch(console.warn);

        // 7. Auto-send WhatsApp if checkbox enabled (only when online)
        if (!isOffline && sendBillToWhatsApp && customerMobile.trim()) {
          handleAutoSendWhatsApp();
        }

        toast({
          title: isOffline
            ? "Offline Mode: Saved locally ✓"
            : method === "nc"
            ? "🎁 Order Marked Complimentary"
            : method === "pay_later"
            ? "🕒 Pay Later Recorded"
            : method === "room"
            ? "🏨 Charged to Room"
            : "✅ Payment Successful",
          description: isOffline
            ? `${currencySymbol}${finalAmount.toFixed(2)} queued (${method.toUpperCase()}). Will auto-sync when online.`
            : method === "pay_later"
            ? `${currencySymbol}${finalAmount.toFixed(2)} recorded as pending collection`
            : method === "nc"
            ? "Order marked complimentary"
            : `${currencySymbol}${finalAmount.toFixed(2)} settled via ${method.toUpperCase()}`,
        });

        // 8. Success transition & quick auto-close
        setLastSettlementMethod(method);
        setCurrentStep("success");
        autoCloseTimerRef.current = setTimeout(() => {
          autoCloseTimerRef.current = null;
          if (attemptId !== paymentAttemptRef.current) return;
          setCurrentStep("checkout");
          if (!persistedByParentRef.current) {
            onSuccess(resultDetails);
          }
          onClose();
        }, 1800);
      } catch (err: any) {
        if (attemptId !== paymentAttemptRef.current) return;
        persistedByParentRef.current = false;
        console.error("Payment processing error:", err);
        toast({
          title: "Payment Failed",
          description: err?.message || "Please try again.",
          variant: "destructive",
        });
      } finally {
        if (attemptId === paymentAttemptRef.current) {
          setIsProcessingPayment(false);
        }
      }
    },
    [
      isProcessingPayment,
      isOnline,
      authUser,
      ncReason,
      restaurantInfo,
      hookRestaurantId,
      isSettledReprint,
      buyerGstinInvalid,
      validBuyerGstin,
      isRegularGst,
      taxAmount,
      gstPercent,
      gstConfig.pricesIncludeTax,
      gstConfig.registrationType,
      subtotal,
      totalDiscountAmount,
      total,
      customerMobile,
      customerName,
      orderId,
      linkedOrderId,
      orderItems,
      serverName,
      detectedReservation,
      tableNumber,
      paymentSettings,
      currencySymbol,
      sendBillToWhatsApp,
      syncCustomerToCRM,
      redeemedLoyaltyPoints,
      loyaltyDiscountRupees,
      customerProfile,
      queryClient,
      announcePayment,
      notifyPaymentSuccess,
      handlePrint,
      handleAutoSendWhatsApp,
      onSuccess,
      onClose,
      toast,
    ]
  );

  // ─── Split Payment Confirmation ──────────────────────────────────────────
  const handleConfirmSplit = async () => {
    const cash = parseFloat(splitCash) || 0;
    const upi = parseFloat(splitUpi) || 0;
    const card = parseFloat(splitCard) || 0;
    const sum = cash + upi + card;

    if (Math.abs(sum - total) > 0.05) {
      toast({
        title: "Split Amount Mismatch",
        description: `Split total (${currencySymbol}${sum.toFixed(2)}) must equal Total Due (${currencySymbol}${total.toFixed(2)})`,
        variant: "destructive",
      });
      return;
    }

    const payload = [
      { method: "cash", amount: cash },
      { method: "upi", amount: upi },
      { method: "card", amount: card },
    ].filter((p) => p.amount > 0);

    await handleQuickPay("cash", payload);
  };

  // ─── Global Keyboard Shortcuts ───────────────────────────────────────────
  useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
      if (["INPUT", "TEXTAREA", "SELECT"].includes((document.activeElement as HTMLElement)?.tagName)) {
        return;
      }
      if (!isOpen || (currentStep !== "checkout" && currentStep !== "bill")) return;

      if (e.key === "Enter" || e.code === "Space") {
        e.preventDefault();
        handleQuickPay("cash");
      } else if (e.key.toLowerCase() === "u") {
        e.preventDefault();
        const reqSession = paymentAttemptRef.current;
        const reqQrSeq = ++qrRequestSeqRef.current;
        const reqStep = currentStepRef.current;
        const reqTotal = total;
        generateQRCode().then((ok) => {
          if (
            ok &&
            reqSession === paymentAttemptRef.current &&
            reqQrSeq === qrRequestSeqRef.current &&
            currentStepRef.current === reqStep &&
            Math.abs(latestTotalRef.current - reqTotal) < 0.005
          ) {
            setCurrentStep("qr");
          }
        });
      } else if (e.key.toLowerCase() === "c") {
        e.preventDefault();
        handleQuickPay("card");
      } else if (e.key.toLowerCase() === "p") {
        e.preventDefault();
        handlePrint({ forceBrowser: true });
      }
    };

    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [isOpen, currentStep, handleQuickPay, generateQRCode, handlePrint]);

  const hasCustomOverrides = customTotalOverride !== null || orderItems.some((i) => i.customPrice !== undefined);

  // ─────────────────────────────────────────────────────────────────────────
  // RENDER
  // ─────────────────────────────────────────────────────────────────────────
  return (
    <>
      <Dialog
        open={isOpen}
        onOpenChange={(open) => {
          if (!open) {
            setCurrentStep("bill");
            onClose();
          }
        }}
      >
        <DialogContent className="max-w-4xl p-0 max-h-[92vh] sm:max-h-[90vh] flex flex-col overflow-hidden bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-850 shadow-2xl rounded-2xl">
          <VisuallyHidden>
            <DialogTitle>Quick POS Payment Settlement</DialogTitle>
          </VisuallyHidden>

          {!isOnline && (
            <div className="px-4 py-1.5 bg-amber-500 text-white text-xs font-semibold flex items-center justify-center gap-1.5 shrink-0">
              <WifiOff className="w-3.5 h-3.5" />
              <span>Offline Mode — Payment will save locally and sync when connected</span>
            </div>
          )}

          {/* ════════════════════════════════════════════════════════════════ */}
          {/* STEP 1: SUCCESS ANIMATION SCREEN                                 */}
          {/* ════════════════════════════════════════════════════════════════ */}
          {currentStep === "success" && (
            <div className="p-10 flex flex-col items-center justify-center text-center space-y-4 bg-white dark:bg-slate-900">
              <div className="w-20 h-20 rounded-full bg-emerald-500 flex items-center justify-center shadow-lg shadow-emerald-500/30 animate-bounce">
                <Check className="w-10 h-10 text-white stroke-[3]" />
              </div>
              <h2 className="text-2xl font-bold text-slate-900 dark:text-white">
                {settlementWasOffline
                  ? "Saved Offline!"
                  : lastSettlementMethod === "pay_later"
                  ? "Pay Later Recorded!"
                  : lastSettlementMethod === "nc"
                  ? "Marked Complimentary!"
                  : lastSettlementMethod === "room"
                  ? "Charged to Room!"
                  : "Payment Completed!"}
              </h2>
              {settlementWasOffline && (
                <p className="text-xs font-medium text-amber-600 dark:text-amber-400">
                  Queued locally — will sync automatically when network returns
                </p>
              )}
              <p className="text-slate-500 text-sm">
                Table {tableNumber || "Order"}{" "}
                {lastSettlementMethod === "pay_later"
                  ? "pending collection for"
                  : lastSettlementMethod === "nc"
                  ? "marked complimentary ("
                  : "settled for"}{" "}
                {currencySymbol}
                {total.toFixed(2)}
                {lastSettlementMethod === "nc" ? ")" : ""}
              </p>
              <div className="flex gap-2 pt-2">
                <Button onClick={() => handlePrint({ forceBrowser: true })} variant="outline" size="sm" className="gap-2">
                  <Printer className="w-4 h-4" /> Print Again
                </Button>
                {customerMobile && (
                  <Button onClick={handleAutoSendWhatsApp} variant="outline" size="sm" className="gap-2 text-emerald-600">
                    <Share2 className="w-4 h-4" /> Resend WhatsApp
                  </Button>
                )}
              </div>
            </div>
          )}

          {/* ════════════════════════════════════════════════════════════════ */}
          {/* STEP 2: DYNAMIC UPI QR POPUP SCREEN                              */}
          {/* ════════════════════════════════════════════════════════════════ */}
          {currentStep === "qr" && (
            <div className="p-4 sm:p-6 space-y-4 sm:space-y-5 bg-white dark:bg-slate-900 flex-1 min-h-0 overflow-y-auto">
              <div className="flex items-center justify-between border-b border-slate-200 dark:border-slate-800 pb-3">
                <Button variant="ghost" size="sm" onClick={() => setCurrentStep("checkout")} className="gap-1.5">
                  <ArrowLeft className="w-4 h-4" /> Back to Payment
                </Button>
                <Badge variant="outline" className="font-mono text-xs">
                  {tableNumber ? `Table ${tableNumber}` : "POS Quick Pay"}
                </Badge>
              </div>

              <div className="flex flex-col items-center justify-center p-4 bg-slate-100/80 dark:bg-slate-850 rounded-2xl border border-slate-200 dark:border-slate-800">
                {qrCodeUrl ? (
                  <img src={qrCodeUrl} alt="UPI QR Code" className="w-56 h-56 rounded-xl shadow-md bg-white p-2" />
                ) : qrError ? (
                  <div className="w-56 h-56 flex flex-col items-center justify-center gap-2 p-4 text-center text-rose-500">
                    <QrCode className="w-8 h-8 opacity-60" />
                    <span className="text-xs font-medium">{qrError}</span>
                  </div>
                ) : (
                  <div className="w-56 h-56 flex flex-col items-center justify-center gap-2 text-slate-400">
                    <Loader2 className="w-8 h-8 animate-spin text-indigo-600" />
                    <span className="text-xs">Generating Dynamic UPI QR...</span>
                  </div>
                )}
                <p className="text-xs text-slate-600 dark:text-slate-400 mt-3 flex items-center gap-1.5 font-medium">
                  <Sparkles className="w-3.5 h-3.5 text-indigo-500" /> Customer can scan with GPay, PhonePe, Paytm, BHIM
                </p>
                <div className="text-2xl font-extrabold text-slate-900 dark:text-white mt-1">
                  {currencySymbol}
                  {total.toFixed(2)}
                </div>
              </div>

              <div className="grid grid-cols-2 gap-3">
                <Button
                  onClick={() => handleQuickPay("upi")}
                  disabled={isProcessingPayment || !qrCodeUrl || !!qrError}
                  className="w-full bg-emerald-600 hover:bg-emerald-700 text-white font-bold h-11"
                >
                  {isProcessingPayment ? <Loader2 className="w-4 h-4 animate-spin mr-2" /> : <Check className="w-4 h-4 mr-2" />}
                  Confirm Received
                </Button>
                <Button variant="outline" onClick={() => setCurrentStep("checkout")} className="h-11">
                  Cancel
                </Button>
              </div>
            </div>
          )}

          {/* ════════════════════════════════════════════════════════════════ */}
          {/* STEP 3: SPLIT BILL SCREEN                                        */}
          {/* ════════════════════════════════════════════════════════════════ */}
          {currentStep === "split" && (
            <div className="p-4 sm:p-6 space-y-4 bg-white dark:bg-slate-900 flex-1 overflow-y-auto">
              <div className="flex items-center justify-between border-b border-slate-200 dark:border-slate-800 pb-3">
                <Button variant="ghost" size="sm" onClick={() => setCurrentStep("checkout")} className="gap-1.5">
                  <ArrowLeft className="w-4 h-4" /> Back to Payment
                </Button>
                <div className="text-right">
                  <span className="text-xs text-slate-400 block">Total Due</span>
                  <span className="text-lg font-bold text-slate-900 dark:text-white">
                    {currencySymbol}
                    {total.toFixed(2)}
                  </span>
                </div>
              </div>

              <div className="space-y-3 pt-2">
                <div className="p-3.5 rounded-xl border border-emerald-200 dark:border-emerald-900/40 bg-emerald-50/50 dark:bg-emerald-950/20 flex items-center justify-between">
                  <span className="text-xs font-bold text-emerald-800 dark:text-emerald-400 flex items-center gap-1.5">
                    <Wallet className="w-4 h-4" /> Cash Share
                  </span>
                  <div className="flex items-center gap-1">
                    <span className="text-xs font-bold text-slate-500">{currencySymbol}</span>
                    <Input
                      type="number"
                      placeholder="0.00"
                      value={splitCash}
                      onChange={(e) => setSplitCash(e.target.value)}
                      className="w-28 h-8 text-right font-bold text-xs bg-white dark:bg-slate-900"
                    />
                  </div>
                </div>

                <div className="p-3.5 rounded-xl border border-purple-200 dark:border-purple-900/40 bg-purple-50/50 dark:bg-purple-950/20 flex items-center justify-between">
                  <span className="text-xs font-bold text-purple-800 dark:text-purple-400 flex items-center gap-1.5">
                    <QrCode className="w-4 h-4" /> UPI / QR Share
                  </span>
                  <div className="flex items-center gap-1">
                    <span className="text-xs font-bold text-slate-500">{currencySymbol}</span>
                    <Input
                      type="number"
                      placeholder="0.00"
                      value={splitUpi}
                      onChange={(e) => setSplitUpi(e.target.value)}
                      className="w-28 h-8 text-right font-bold text-xs bg-white dark:bg-slate-900"
                    />
                  </div>
                </div>

                <div className="p-3.5 rounded-xl border border-blue-200 dark:border-blue-900/40 bg-blue-50/50 dark:bg-blue-950/20 flex items-center justify-between">
                  <span className="text-xs font-bold text-blue-800 dark:text-blue-400 flex items-center gap-1.5">
                    <CreditCard className="w-4 h-4" /> Card Share
                  </span>
                  <div className="flex items-center gap-1">
                    <span className="text-xs font-bold text-slate-500">{currencySymbol}</span>
                    <Input
                      type="number"
                      placeholder="0.00"
                      value={splitCard}
                      onChange={(e) => setSplitCard(e.target.value)}
                      className="w-28 h-8 text-right font-bold text-xs bg-white dark:bg-slate-900"
                    />
                  </div>
                </div>
              </div>

              {/* Split Summary */}
              {(() => {
                const c = parseFloat(splitCash) || 0;
                const u = parseFloat(splitUpi) || 0;
                const cd = parseFloat(splitCard) || 0;
                const sum = c + u + cd;
                const diff = total - sum;
                return (
                  <div className="p-4 rounded-xl bg-slate-900 text-white flex justify-between items-center text-xs">
                    <div>
                      <span className="text-xs text-slate-400">Entered: </span>
                      <span className="font-bold">
                        {currencySymbol}
                        {sum.toFixed(2)}
                      </span>
                    </div>
                    <div>
                      <span className="text-xs text-slate-400">Remaining: </span>
                      <span className={`font-bold ${Math.abs(diff) < 0.05 ? "text-emerald-400" : "text-amber-400"}`}>
                        {currencySymbol}
                        {diff.toFixed(2)}
                      </span>
                    </div>
                  </div>
                );
              })()}

              <div className="grid grid-cols-2 gap-3 pt-2">
                <Button
                  onClick={handleConfirmSplit}
                  disabled={isProcessingPayment}
                  className="bg-indigo-600 hover:bg-indigo-700 text-white font-bold h-11"
                >
                  {isProcessingPayment ? <Loader2 className="w-4 h-4 animate-spin mr-2" /> : <Check className="w-4 h-4 mr-2" />}
                  Settle Split
                </Button>
                <Button variant="outline" onClick={() => setCurrentStep("checkout")} className="h-11">
                  Cancel
                </Button>
              </div>
            </div>
          )}

          {/* ════════════════════════════════════════════════════════════════ */}
          {/* STEP: PAY LATER CUSTOMER DETAILS SCREEN                         */}
          {/* ════════════════════════════════════════════════════════════════ */}
          {currentStep === "pay_later" && (
            <div className="p-4 sm:p-6 space-y-4 sm:space-y-5 bg-white dark:bg-slate-900 flex-1 overflow-y-auto">
              <div className="flex items-center justify-between border-b border-slate-200 dark:border-slate-800 pb-3">
                <Button variant="ghost" size="sm" onClick={() => setCurrentStep("checkout")} className="gap-1.5">
                  <ArrowLeft className="w-4 h-4" /> Back to Payment
                </Button>
                <Badge variant="outline" className="font-mono text-xs text-amber-600 border-amber-300 bg-amber-50 dark:bg-amber-950/40">
                  ⏳ Pay Later (Credit Due)
                </Badge>
              </div>

              <div className="p-4 bg-amber-50/70 dark:bg-amber-950/20 rounded-2xl border border-amber-200 dark:border-amber-900/50 space-y-4">
                <div className="flex items-center justify-between">
                  <div>
                    <h3 className="text-base font-bold text-slate-900 dark:text-white flex items-center gap-2">
                      <Clock className="w-5 h-5 text-amber-600" />
                      Payer & Contact Details
                    </h3>
                    <p className="text-xs text-slate-500 mt-0.5">
                      Enter the name and contact details of the person who will pay later.
                    </p>
                  </div>
                  <div className="text-right">
                    <span className="text-[10px] uppercase font-bold text-slate-400 block">Due Amount</span>
                    <span className="text-xl font-extrabold font-mono text-amber-600 dark:text-amber-400">
                      {currencySymbol}{total.toFixed(2)}
                    </span>
                  </div>
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 pt-2">
                  <div className="space-y-1.5">
                    <Label className="text-xs font-bold text-slate-700 dark:text-slate-300 flex items-center gap-1">
                      <User className="w-3.5 h-3.5 text-indigo-500" />
                      Person Name <span className="text-rose-500">*</span>
                    </Label>
                    <Input
                      autoFocus
                      value={customerName}
                      onChange={(e) => {
                        customerNameDirtyRef.current = true;
                        setCustomerName(e.target.value);
                      }}
                      placeholder="e.g. Rahul Sharma"
                      className="h-10 text-sm font-semibold bg-white dark:bg-slate-900"
                    />
                  </div>

                  <div className="space-y-1.5">
                    <Label className="text-xs font-bold text-slate-700 dark:text-slate-300 flex items-center gap-1">
                      <Phone className="w-3.5 h-3.5 text-indigo-500" />
                      Contact Number <span className="text-rose-500">*</span>
                    </Label>
                    <Input
                      value={customerMobile}
                      onChange={(e) => {
                        customerMobileDirtyRef.current = true;
                        setCustomerMobile(e.target.value);
                      }}
                      placeholder="e.g. 9876543210"
                      type="tel"
                      className="h-10 text-sm font-semibold bg-white dark:bg-slate-900"
                    />
                  </div>
                </div>
              </div>

              <div className="grid grid-cols-2 gap-3">
                <Button
                  onClick={async () => {
                    if (!customerName.trim()) {
                      toast({
                        title: "Person Name Required",
                        description: "Please enter the name of the person who is going to pay later.",
                        variant: "destructive",
                      });
                      return;
                    }
                    if (!customerMobile.trim()) {
                      toast({
                        title: "Contact Number Required",
                        description: "Please enter the contact number for Pay Later tracking.",
                        variant: "destructive",
                      });
                      return;
                    }
                    await handleQuickPay("pay_later");
                  }}
                  disabled={isProcessingPayment}
                  className="w-full bg-amber-600 hover:bg-amber-700 text-white font-bold h-11 shadow-lg shadow-amber-600/20"
                >
                  {isProcessingPayment ? <Loader2 className="w-4 h-4 animate-spin mr-2" /> : <Check className="w-4 h-4 mr-2" />}
                  Confirm Pay Later
                </Button>
                <Button variant="outline" onClick={() => setCurrentStep("checkout")} className="h-11">
                  Cancel
                </Button>
              </div>
            </div>
          )}

          {/* ════════════════════════════════════════════════════════════════ */}
          {/* STEP 0: BILL PREVIEW — send/print before payment                 */}
          {/* ════════════════════════════════════════════════════════════════ */}
          {currentStep === "bill" && (
            <BillPreviewStep
              orderItems={orderItems}
              subtotal={subtotal}
              totalDiscountAmount={totalDiscountAmount}
              promotionDiscountAmount={promotionDiscountAmount}
              manualDiscountAmount={manualDiscountAmount}
              loyaltyDiscountAmount={loyaltyDiscountAmount}
              total={total}
              currencySymbol={currencySymbol}
              tableNumber={tableNumber}
              restaurantName={resolvedRestaurantName}
              appliedPromotion={appliedPromotion}
              manualDiscountPercent={manualDiscountPercent}
              customerName={customerName}
              setCustomerName={(val: string) => {
                customerNameDirtyRef.current = true;
                setCustomerName(val);
              }}
              customerMobile={customerMobile}
              setCustomerMobile={(val: string) => {
                customerMobileDirtyRef.current = true;
                setCustomerMobile(val);
              }}
              onPrint={handlePrintBill}
              onSendWhatsApp={handleSendBillWhatsApp}
              onContinue={() => setCurrentStep("checkout")}
              isSendingWhatsApp={isSendingWhatsApp}
              isPrinting={isPrintingBill}
            />
          )}

          {/* ════════════════════════════════════════════════════════════════ */}
          {/* STEP 4: MAIN 1-CLICK CHECKOUT INTERFACE                          */}
          {/* ════════════════════════════════════════════════════════════════ */}
          {currentStep === "checkout" && (
            <div className="relative flex-1 overflow-y-auto overscroll-contain">
              <div className="grid grid-cols-1 md:grid-cols-12 min-h-0 md:min-h-[560px]">
                {/* ──────────────────────────────────────────────────────────── */}
                {/* LEFT HALF (50%): BILL PREVIEW & INLINE EDITABLE PRICES        */}
                {/* ──────────────────────────────────────────────────────────── */}
                <div className="md:col-span-6 p-3.5 sm:p-5 border-b md:border-b-0 md:border-r border-slate-300 dark:border-slate-800 flex flex-col justify-between bg-slate-100/90 dark:bg-slate-950/80">
                  <div className="space-y-3">
                    {/* Dynamic Restaurant / Branch Header */}
                    <div className="flex items-center justify-between pb-2.5 border-b border-slate-300/80 dark:border-slate-800">
                      <div>
                        <h2 className="text-base font-bold text-slate-900 dark:text-white flex items-center gap-1.5">
                          <Receipt className="w-4 h-4 text-indigo-600 dark:text-indigo-400" />
                          <span>{resolvedRestaurantName}</span>
                        </h2>
                        <span className="text-[11px] font-semibold text-slate-700 dark:text-slate-400">
                          {tableNumber ? `Table: ${tableNumber}` : "Quick Order"} • {orderItems.length} items
                        </span>
                      </div>

                      {hasCustomOverrides && (
                        <button
                          onClick={handleResetPriceOverrides}
                          title="Reset all prices to original menu rates"
                          className="text-[11px] font-bold text-rose-600 hover:text-rose-700 dark:text-rose-400 underline"
                        >
                          Reset Prices
                        </button>
                      )}
                    </div>

                    {/* Compact Item Table Header */}
                    <div className="grid grid-cols-12 text-[10px] font-bold uppercase text-slate-600 dark:text-slate-400 px-2 tracking-wider">
                      <span className="col-span-7">Item</span>
                      <span className="col-span-2 text-center">Qty</span>
                      <span className="col-span-3 text-right">Price (Edit)</span>
                    </div>

                    {/* Scrollable Items List with Inline Click-to-Edit Price */}
                    <div className="space-y-1.5 max-h-[135px] sm:max-h-[170px] overflow-y-auto pr-1">
                      {orderItems.map((item, idx) => {
                        const unitPrice = item.customPrice !== undefined ? item.customPrice : item.price;
                        const isEditingThis = editingItemIdx === idx;

                        return (
                          <div
                            key={`${item.id || idx}-${idx}`}
                            className="grid grid-cols-12 items-center text-xs py-2 px-2.5 rounded-lg bg-white dark:bg-slate-900 border border-slate-300/90 dark:border-slate-700/80 shadow-2xs hover:border-indigo-400 dark:hover:border-indigo-500 transition-colors"
                          >
                            <div className="col-span-7 truncate font-semibold text-slate-900 dark:text-slate-100">
                              {item.name}
                            </div>
                            <div className="col-span-2 text-center text-slate-600 dark:text-slate-400 font-bold">
                              ×{item.quantity}
                            </div>
                            <div className="col-span-3 text-right">
                              {isEditingThis ? (
                                <div className="flex items-center justify-end gap-1">
                                  <span className="text-[10px] text-slate-500 font-bold">{currencySymbol}</span>
                                  <input
                                    type="number"
                                    step="0.01"
                                    inputMode="decimal"
                                    autoFocus
                                    value={tempItemPrice}
                                    onChange={(e) => setTempItemPrice(e.target.value)}
                                    onBlur={() => handleSaveItemPrice(idx)}
                                    onKeyDown={(e) => {
                                      if (e.key === "Enter") {
                                        e.preventDefault();
                                        e.stopPropagation();
                                        handleSaveItemPrice(idx);
                                      }
                                      if (e.key === "Escape") {
                                        e.preventDefault();
                                        e.stopPropagation();
                                        setEditingItemIdx(null);
                                      }
                                    }}
                                    className="w-16 px-1.5 py-0.5 text-right font-bold text-xs bg-indigo-50 dark:bg-indigo-950/60 border-2 border-indigo-500 rounded outline-none text-slate-900 dark:text-white [appearance:textfield] [&::-webkit-outer-spin-button]:appearance-none [&::-webkit-inner-spin-button]:appearance-none"
                                  />
                                </div>
                              ) : (
                                <button
                                  onClick={() => handleStartEditItemPrice(idx, unitPrice)}
                                  title="Click to edit price for this order"
                                  className="group inline-flex items-center gap-1 font-bold text-slate-900 dark:text-slate-100 hover:text-indigo-600 dark:hover:text-indigo-400"
                                >
                                  {item.customPrice !== undefined && (
                                    <span className="text-[9px] px-1 rounded bg-amber-100 dark:bg-amber-900/40 text-amber-700 dark:text-amber-300 font-bold">
                                      edited
                                    </span>
                                  )}
                                  <span>
                                    {currencySymbol}
                                    {(unitPrice * item.quantity).toFixed(2)}
                                  </span>
                                  <Pencil className="w-3 h-3 opacity-40 group-hover:opacity-100 text-indigo-600 dark:text-indigo-400 transition-opacity" />
                                </button>
                              )}
                            </div>
                          </div>
                        );
                      })}
                    </div>

                    {/* Subtotal & Breakdown */}
                    <div className="pt-2 border-t border-slate-300/80 dark:border-slate-800 space-y-1 text-xs">
                      <div className="flex justify-between text-slate-700 dark:text-slate-300 font-medium">
                        <span>Subtotal</span>
                        <span className="font-bold">
                          {currencySymbol}
                          {subtotal.toFixed(2)}
                        </span>
                      </div>

                      {promotionDiscountAmount > 0 && (
                        <div className="flex justify-between text-emerald-700 dark:text-emerald-400 font-semibold">
                          <span>Promo Discount ({appliedPromotion?.name || appliedPromotion?.promotion_code})</span>
                          <span>
                            -{currencySymbol}
                            {promotionDiscountAmount.toFixed(2)}
                          </span>
                        </div>
                      )}

                      {manualDiscountAmount > 0 && (
                        <div className="flex justify-between text-emerald-700 dark:text-emerald-400 font-semibold">
                          <span>
                            Manual Discount {manualDiscountPercent > 0 ? `(${manualDiscountPercent}%)` : `(Cash Off)`}
                          </span>
                          <span>
                            -{currencySymbol}
                            {manualDiscountAmount.toFixed(2)}
                          </span>
                        </div>
                      )}

                      {loyaltyDiscountAmount > 0 && (
                        <div className="flex justify-between text-amber-700 dark:text-amber-400 font-semibold">
                          <span className="flex items-center gap-1">
                            <Star className="w-3 h-3 fill-amber-500 text-amber-500" /> Loyalty Redemption ({redeemedLoyaltyPoints} pts)
                          </span>
                          <span>
                            -{currencySymbol}
                            {loyaltyDiscountAmount.toFixed(2)}
                          </span>
                        </div>
                      )}

                      {tipAmount > 0 && (
                        <div className="flex justify-between text-indigo-700 dark:text-indigo-400 font-semibold">
                          <span>Tip / Gratuity</span>
                          <span>
                            +{currencySymbol}
                            {tipAmount.toFixed(2)}
                          </span>
                        </div>
                      )}

                      {customAdjustmentAmount !== 0 && (
                        <div className="flex justify-between text-indigo-700 dark:text-indigo-400 font-bold">
                          <span>{customAdjustmentAmount > 0 ? "Custom Adjustment (+)" : "Manual Price Adjustment (-)"}</span>
                          <span>
                            {customAdjustmentAmount > 0 ? "+" : ""}
                            {currencySymbol}
                            {customAdjustmentAmount.toFixed(2)}
                          </span>
                        </div>
                      )}

                      {/* Tax & Round-off breakdown expandable drawer (Option 5) */}
                      <div className="pt-1">
                        <button
                          type="button"
                          onClick={() => setShowTaxBreakdown(!showTaxBreakdown)}
                          className="text-[11px] font-bold text-slate-500 hover:text-indigo-600 flex items-center gap-1 transition-colors"
                        >
                          {showTaxBreakdown ? <ChevronUp className="w-3 h-3" /> : <ChevronDown className="w-3 h-3" />}
                          <span>
                            {isRegularGst && gstPercent > 0
                              ? `Taxes (GST ${gstPercent}% ${gstConfig.pricesIncludeTax ? "Incl." : "Excl."}) & Round-Off Details`
                              : gstConfig.registrationType === "composition"
                              ? "Composition (No Tax) & Round-Off Details"
                              : "Round-Off Details"}
                          </span>
                        </button>

                        {showTaxBreakdown && (
                          <div className="mt-1 p-2 rounded-lg bg-white/80 dark:bg-slate-900/80 border border-slate-200 dark:border-slate-800 space-y-1 text-[11px] text-slate-600 dark:text-slate-400">
                            {isRegularGst && gstPercent > 0 && (
                              <>
                                <div className="flex justify-between">
                                  <span>CGST ({(gstPercent / 2).toFixed(1)}%)</span>
                                  <span>
                                    {currencySymbol}
                                    {cgstAmount.toFixed(2)}
                                  </span>
                                </div>
                                <div className="flex justify-between">
                                  <span>SGST ({(gstPercent / 2).toFixed(1)}%)</span>
                                  <span>
                                    {currencySymbol}
                                    {sgstAmount.toFixed(2)}
                                  </span>
                                </div>
                                <div className="text-[10px] text-slate-500 dark:text-slate-500">
                                  {gstConfig.pricesIncludeTax
                                    ? `Prices inclusive of ${gstPercent}% GST (${documentTitle})`
                                    : `Prices exclusive of ${gstPercent}% GST (${documentTitle})`}
                                </div>
                              </>
                            )}
                            {gstConfig.registrationType === "composition" && (
                              <div className="text-[10px] text-amber-700 dark:text-amber-400">
                                {documentTitle} — Composition taxable person (0% tax charged)
                              </div>
                            )}
                            <div className={`flex justify-between items-center ${(isRegularGst && gstPercent > 0) || gstConfig.registrationType === "composition" ? "pt-1 border-t border-slate-200 dark:border-slate-800" : ""}`}>
                              <label className="flex items-center gap-1.5 cursor-pointer select-none">
                                <input
                                  type="checkbox"
                                  checked={isAutoRoundOff}
                                  onChange={(e) => setIsAutoRoundOff(e.target.checked)}
                                  className="w-3 h-3 text-indigo-600 rounded"
                                />
                                <span className="font-semibold text-slate-700 dark:text-slate-300">Auto Round-Off</span>
                              </label>
                              <span className="font-mono">
                                {roundOffAmount !== 0 ? (roundOffAmount > 0 ? `+${currencySymbol}${roundOffAmount.toFixed(2)}` : `-${currencySymbol}${Math.abs(roundOffAmount).toFixed(2)}`) : `${currencySymbol}0.00`}
                              </span>
                            </div>
                          </div>
                        )}
                      </div>
                    </div>
                  </div>

                  {/* Net Total Card with Click-to-Edit Total */}
                  <div className="mt-3 pt-2 border-t border-slate-300/80 dark:border-slate-800 space-y-2">
                    <div className="p-3 rounded-xl bg-slate-900 dark:bg-indigo-950 text-white shadow-md flex items-center justify-between border border-slate-800 dark:border-indigo-900">
                      <div>
                        <span className="text-[11px] font-bold text-slate-300 uppercase tracking-wider block">
                          {isNcMode ? "Complimentary Order" : "Net Total (Click to override)"}
                        </span>
                        <span className="text-[11px] text-indigo-300 font-medium">
                          {isNcMode ? "No payment collected" : "Tap amount to type custom price"}
                        </span>
                      </div>

                      <div>
                        {isNcMode ? (
                          <span className="text-2xl font-extrabold text-emerald-400">{currencySymbol}0.00</span>
                        ) : isEditingTotal ? (
                          <div className="flex items-center gap-1.5">
                            <span className="text-sm font-bold text-slate-400">{currencySymbol}</span>
                            <input
                              type="number"
                              step="0.01"
                              inputMode="decimal"
                              autoFocus
                              value={tempTotalInput}
                              onChange={(e) => setTempTotalInput(e.target.value)}
                              onBlur={handleSaveTotal}
                              onKeyDown={(e) => {
                                if (e.key === "Enter") {
                                  e.preventDefault();
                                  e.stopPropagation();
                                  handleSaveTotal();
                                }
                                if (e.key === "Escape") {
                                  e.preventDefault();
                                  e.stopPropagation();
                                  setIsEditingTotal(false);
                                }
                              }}
                              className="w-28 px-2 py-1 text-right font-extrabold text-xl bg-white dark:bg-slate-800 text-slate-900 dark:text-white rounded-lg border-2 border-indigo-400 outline-none [appearance:textfield] [&::-webkit-outer-spin-button]:appearance-none [&::-webkit-inner-spin-button]:appearance-none"
                            />
                          </div>
                        ) : (
                          <button
                            onClick={handleStartEditTotal}
                            title="Click to directly override final total"
                            className="group inline-flex items-center gap-2 hover:scale-105 transition-transform"
                          >
                            <span className="text-2xl font-extrabold text-white tracking-tight">
                              {currencySymbol}
                              {total.toFixed(2)}
                            </span>
                            <Pencil className="w-4 h-4 text-indigo-300 opacity-60 group-hover:opacity-100" />
                          </button>
                        )}
                      </div>
                    </div>

                    {/* Bill Bottom Helper Actions */}
                    <div className="flex gap-2">
                      <Button
                        onClick={() => handlePrint({ forceBrowser: true })}
                        variant="outline"
                        size="sm"
                        className="flex-1 text-xs gap-1.5 h-8 bg-white dark:bg-slate-900 border-slate-300 dark:border-slate-700 text-slate-800 dark:text-slate-200 font-semibold shadow-2xs hover:bg-slate-100"
                      >
                        <Printer className="w-3.5 h-3.5 text-indigo-600 dark:text-indigo-400" /> Print Preview (P)
                      </Button>
                      {onEditOrder && (
                        <Button
                          onClick={onEditOrder}
                          variant="ghost"
                          size="sm"
                          className="text-xs text-slate-600 dark:text-slate-400 font-semibold h-8 hover:bg-slate-200 dark:hover:bg-slate-800"
                        >
                          Edit Items
                        </Button>
                      )}
                    </div>
                  </div>
                </div>

                {/* ──────────────────────────────────────────────────────────── */}
                {/* RIGHT HALF (50%): 1-CLICK PAYMENT ACTIONS & CUSTOMER PANEL   */}
                {/* ──────────────────────────────────────────────────────────── */}
                <div className="md:col-span-6 p-3 sm:p-4 flex flex-col justify-between space-y-2 sm:space-y-2.5 bg-white dark:bg-slate-900">
                  <div className="space-y-2 sm:space-y-2.5">
                    {/* Customer Phone & Loyalty Badge (Option 2) */}
                    <div className="p-2.5 sm:p-3 rounded-xl border border-slate-200 dark:border-slate-800 bg-slate-50/80 dark:bg-slate-850/60 space-y-2 shadow-2xs">
                      <div className="grid grid-cols-2 gap-2">
                        <div>
                          <span className="text-[10px] font-bold text-slate-500 uppercase tracking-wider block mb-0.5">
                            Mobile {isLookingUpCustomer && <Loader2 className="inline w-2.5 h-2.5 animate-spin ml-1 text-indigo-500" />}
                          </span>
                          <Input
                            value={customerMobile}
                            onChange={(e) => {
                              customerMobileDirtyRef.current = true;
                              setCustomerMobile(e.target.value);
                            }}
                            placeholder="Phone (10 digits)"
                            type="tel"
                            className="h-8 text-xs bg-white dark:bg-slate-900 border-slate-300 dark:border-slate-700 text-slate-900 dark:text-white"
                          />
                        </div>
                        <div>
                          <span className="text-[10px] font-bold text-slate-500 uppercase tracking-wider block mb-0.5">
                            Customer Name
                          </span>
                          <Input
                            value={customerName}
                            onChange={(e) => {
                              customerNameDirtyRef.current = true;
                              setCustomerName(e.target.value);
                            }}
                            placeholder="Name (Optional)"
                            className="h-8 text-xs bg-white dark:bg-slate-900 border-slate-300 dark:border-slate-700 text-slate-900 dark:text-white"
                          />
                        </div>
                      </div>

                      {isRegularGst && gstConfig.showBuyerGstinOnPos && (
                        <div>
                          <span className="text-[10px] font-bold text-slate-500 uppercase tracking-wider block mb-0.5">
                            Buyer GSTIN (Optional)
                          </span>
                          <Input
                            value={buyerGstin}
                            onChange={(e) => {
                              buyerGstinDirtyRef.current = true;
                              setBuyerGstin(e.target.value.toUpperCase());
                            }}
                            maxLength={15}
                            placeholder="e.g. 27ABCDE1234F1Z5"
                            className={`h-8 text-xs font-mono bg-white dark:bg-slate-900 text-slate-900 dark:text-white ${
                              buyerGstinInvalid
                                ? "border-rose-500 focus-visible:ring-rose-500"
                                : "border-slate-300 dark:border-slate-700"
                            }`}
                          />
                          {buyerGstinInvalid && (
                            <p className="text-[10px] text-rose-600 dark:text-rose-400 mt-0.5">
                              Enter a valid 15-character GSTIN or leave blank.
                            </p>
                          )}
                        </div>
                      )}

                      {/* Loyalty Profile Banner (Option 2) */}
                      {customerProfile && (
                        <div className="p-2.5 rounded-xl bg-indigo-50 dark:bg-indigo-950/40 border border-indigo-200 dark:border-indigo-800/60 flex items-center justify-between gap-2">
                          <div className="text-[11px] min-w-0">
                            <span className="font-bold text-indigo-900 dark:text-indigo-200 flex items-center gap-1">
                              <Star className="w-3.5 h-3.5 fill-amber-400 text-amber-500 shrink-0" />
                              {customerProfile.loyalty_points} Loyalty Pts
                            </span>
                            <span className="text-[10px] text-indigo-700 dark:text-indigo-400 block truncate">
                              Visit #{customerProfile.visit_count} • Spent: {currencySymbol}
                              {customerProfile.total_spent.toFixed(0)}
                            </span>
                            {maxRedemptionPct < 100 && (
                              <span className="text-[9px] text-indigo-500 dark:text-indigo-400 font-medium block">
                                (1 pt = {currencySymbol}{amountPerPoint} · Max {maxRedemptionPct}% of bill)
                              </span>
                            )}
                          </div>

                          {customerProfile.loyalty_points > 0 && (
                            redeemedLoyaltyPoints > 0 ? (
                              <button
                                type="button"
                                onClick={handleRemoveLoyalty}
                                className="px-2.5 py-1.5 rounded-lg bg-rose-100 hover:bg-rose-200 text-rose-700 dark:bg-rose-950 dark:text-rose-300 text-[11px] font-bold transition-colors shrink-0 flex items-center gap-1"
                              >
                                ✕ Remove (-{currencySymbol}{loyaltyDiscountRupees.toFixed(0)})
                              </button>
                            ) : (
                              <button
                                type="button"
                                onClick={handleRedeemMaxLoyalty}
                                disabled={maxPointsCanRedeem <= 0}
                                className="px-2.5 py-1.5 rounded-lg bg-indigo-600 hover:bg-indigo-700 disabled:bg-slate-300 disabled:dark:bg-slate-800 disabled:text-slate-500 disabled:cursor-not-allowed text-white text-[11px] font-bold shadow-2xs transition-colors flex items-center gap-1 shrink-0"
                              >
                                <Sparkles className="w-3 h-3" />
                                {maxPointsCanRedeem > 0
                                  ? `Redeem ${maxPointsCanRedeem} pts (-${currencySymbol}${(maxPointsCanRedeem * amountPerPoint).toFixed(0)})`
                                  : "Redeem Points"}
                              </button>
                            )
                          )}
                        </div>
                      )}

                      <label className="flex items-center gap-2 cursor-pointer pt-1 border-t border-slate-200 dark:border-slate-700/80 select-none">
                        <input
                          type="checkbox"
                          checked={sendBillToWhatsApp}
                          onChange={(e) => setSendBillToWhatsApp(e.target.checked)}
                          className="w-3.5 h-3.5 rounded text-emerald-600 focus:ring-emerald-500 cursor-pointer"
                        />
                        <span className="text-xs font-bold text-slate-700 dark:text-slate-300 flex items-center gap-1">
                          📲 Auto-send WhatsApp Bill upon payment
                        </span>
                      </label>
                    </div>

                    {/* ──────────────────────────────────────────────────────── */}
                    {/* PROMO & DISCOUNT SECTION (Dropdown + Code Input + Cash)  */}
                    {/* ──────────────────────────────────────────────────────── */}
                    <div className="p-2.5 sm:p-3 rounded-xl border border-slate-200 dark:border-slate-800 bg-slate-50/80 dark:bg-slate-850/60 space-y-2 shadow-2xs">
                      <div className="flex items-center justify-between text-xs font-bold text-slate-800 dark:text-slate-200">
                        <span className="flex items-center gap-1">
                          <Tag className="w-3.5 h-3.5 text-indigo-600 dark:text-indigo-400" /> Promo & Discounts
                        </span>
                        {appliedPromotion && (
                          <button
                            onClick={() => {
                              discountsDirtyRef.current = true;
                              setAppliedPromotion(null);
                              setPromotionCode("");
                              setManualPromoInput("");
                            }}
                            className="text-[11px] font-bold text-rose-600 hover:underline flex items-center gap-0.5"
                          >
                            <X className="w-3 h-3" /> Remove Promo
                          </button>
                        )}
                      </div>

                      {/* Promo Dropdown & Manual Input */}
                      <div className="space-y-1.5">
                        {activePromotions.length > 0 && (
                          <Select
                            value={promotionCode}
                            onValueChange={(code) => {
                              const promo = activePromotions.find((p: any) => p.promotion_code === code);
                              if (promo) {
                                discountsDirtyRef.current = true;
                                setAppliedPromotion(promo);
                                setPromotionCode(code);
                                setManualPromoInput(code);
                                setManualDiscountPercent(0);
                                setManualDiscountCash(0);
                              }
                            }}
                          >
                            <SelectTrigger className="h-7 text-xs bg-white dark:bg-slate-900 border-slate-300 dark:border-slate-700 text-slate-900 dark:text-white">
                              <SelectValue placeholder="Select active promo code..." />
                            </SelectTrigger>
                            <SelectContent>
                              {activePromotions.map((p: any) => (
                                <SelectItem key={p.id} value={p.promotion_code}>
                                  <div className="flex items-center justify-between gap-2">
                                    <span className="font-bold">{p.promotion_code}</span>
                                    <span className="text-[11px] text-emerald-600 font-bold">
                                      ({p.discount_percentage ? `${p.discount_percentage}% off` : `${currencySymbol}${p.discount_amount} off`})
                                    </span>
                                  </div>
                                </SelectItem>
                              ))}
                            </SelectContent>
                          </Select>
                        )}

                        <div className="flex gap-1.5">
                          <Input
                            value={manualPromoInput}
                            onChange={(e) => setManualPromoInput(e.target.value)}
                            placeholder="Enter promo code"
                            className="h-7 text-xs bg-white dark:bg-slate-900 border-slate-300 dark:border-slate-700 text-slate-900 dark:text-white flex-1"
                          />
                          <Button
                            type="button"
                            size="sm"
                            disabled={isApplyingPromo || !manualPromoInput.trim()}
                            onClick={() => handleApplyPromoCode(manualPromoInput)}
                            className="h-7 px-3 text-xs bg-slate-900 hover:bg-slate-800 text-white dark:bg-slate-700 dark:hover:bg-slate-600 font-bold"
                          >
                            {isApplyingPromo ? <Loader2 className="w-3 h-3 animate-spin" /> : "Apply"}
                          </Button>
                        </div>
                      </div>

                      {/* Manual Discounts: DISCOUNT % and CASH OFF (₹) */}
                      <div className="pt-1.5 border-t border-slate-200 dark:border-slate-700/80 grid grid-cols-2 gap-2">
                        <div>
                          <span className="text-[10px] font-bold text-slate-600 dark:text-slate-400 uppercase tracking-wider block mb-0.5">
                            Discount %
                          </span>
                          <div className="relative">
                            <input
                              type="number"
                              inputMode="decimal"
                              min="0"
                              max="100"
                              value={manualDiscountPercent > 0 ? manualDiscountPercent : ""}
                              onChange={(e) => {
                                const val = parseFloat(e.target.value) || 0;
                                discountsDirtyRef.current = true;
                                setManualDiscountPercent(Math.min(100, Math.max(0, val)));
                                setManualDiscountCash(0);
                              }}
                              placeholder="0"
                              className="w-full h-7 px-2.5 pr-6 text-right font-bold text-xs bg-white dark:bg-slate-900 border border-slate-300 dark:border-slate-700 rounded-lg outline-none text-slate-900 dark:text-white focus:border-indigo-500 [appearance:textfield] [&::-webkit-outer-spin-button]:appearance-none [&::-webkit-inner-spin-button]:appearance-none"
                            />
                            <span className="absolute right-2 top-1.5 text-[11px] font-bold text-slate-400 pointer-events-none">%</span>
                          </div>
                        </div>

                        <div>
                          <span className="text-[10px] font-bold text-slate-600 dark:text-slate-400 uppercase tracking-wider block mb-0.5">
                            Cash Off ({currencySymbol})
                          </span>
                          <div className="relative">
                            <input
                              type="number"
                              inputMode="decimal"
                              min="0"
                              value={manualDiscountCash > 0 ? manualDiscountCash : ""}
                              onChange={(e) => {
                                const val = parseFloat(e.target.value) || 0;
                                discountsDirtyRef.current = true;
                                setManualDiscountCash(Math.max(0, val));
                                setManualDiscountPercent(0);
                              }}
                              placeholder="0"
                              className="w-full h-7 px-2.5 pr-6 text-right font-bold text-xs bg-white dark:bg-slate-900 border border-slate-300 dark:border-slate-700 rounded-lg outline-none text-slate-900 dark:text-white focus:border-indigo-500 [appearance:textfield] [&::-webkit-outer-spin-button]:appearance-none [&::-webkit-inner-spin-button]:appearance-none"
                            />
                            <span className="absolute right-2 top-1.5 text-[11px] font-bold text-slate-400 pointer-events-none">{currencySymbol}</span>
                          </div>
                        </div>
                      </div>

                      {/* Quick Discount Shortcut Chips */}
                      <div className="flex items-center gap-1 flex-wrap pt-0.5">
                        {[
                          { label: "None", pct: 0 },
                          { label: "5%", pct: 5 },
                          { label: "10%", pct: 10 },
                          { label: "15%", pct: 15 },
                          { label: "20%", pct: 20 },
                        ].map((d) => (
                          <button
                            key={d.pct}
                            type="button"
                            onClick={() => {
                              discountsDirtyRef.current = true;
                              setManualDiscountPercent(d.pct);
                              setManualDiscountCash(0);
                            }}
                            className={`px-2 py-0.5 rounded text-[10px] font-bold transition-all ${
                              manualDiscountPercent === d.pct && manualDiscountCash === 0 && !appliedPromotion
                                ? "bg-indigo-600 text-white shadow-2xs"
                                : "bg-slate-200/80 dark:bg-slate-800 text-slate-700 dark:text-slate-300 hover:bg-slate-300 dark:hover:bg-slate-700"
                            }`}
                          >
                            {d.label}
                          </button>
                        ))}
                      </div>
                    </div>

                    {/* ──────────────────────────────────────────────────────── */}
                    {/* TIP / GRATUITY QUICK CHIPS (Option 4)                    */}
                    {/* ──────────────────────────────────────────────────────── */}
                    <div className="p-2.5 rounded-xl border border-slate-200 dark:border-slate-800 bg-slate-50/80 dark:bg-slate-850/60 space-y-1.5 shadow-2xs">
                      <div className="flex items-center justify-between text-xs font-bold text-slate-800 dark:text-slate-200">
                        <span className="flex items-center gap-1">
                          <Coins className="w-3.5 h-3.5 text-amber-500" /> Tip / Gratuity
                        </span>
                        {tipAmount > 0 && (
                          <span className="text-[11px] font-bold text-emerald-600">
                            +{currencySymbol}{tipAmount.toFixed(2)}
                          </span>
                        )}
                      </div>

                      <div className="flex items-center gap-1 flex-wrap">
                        <button
                          type="button"
                          onClick={() => handleSelectTipPreset(0)}
                          className={`px-2 py-0.5 rounded text-[10px] font-bold ${
                            tipAmount === 0 && !isCustomTip
                              ? "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900"
                              : "bg-slate-200/80 dark:bg-slate-800 text-slate-700 dark:text-slate-300"
                          }`}
                        >
                          None
                        </button>
                        {[20, 50, 100].map((amt) => (
                          <button
                            key={amt}
                            type="button"
                            onClick={() => handleSelectTipPreset(amt)}
                            className={`px-2 py-0.5 rounded text-[10px] font-bold ${
                              tipAmount === amt && !isCustomTip
                                ? "bg-amber-500 text-white shadow-2xs"
                                : "bg-slate-200/80 dark:bg-slate-800 text-slate-700 dark:text-slate-300"
                            }`}
                          >
                            +{currencySymbol}{amt}
                          </button>
                        ))}
                        {[5, 10].map((pct) => (
                          <button
                            key={`${pct}pct`}
                            type="button"
                            onClick={() => handleSelectTipPercent(pct)}
                            className={`px-2 py-0.5 rounded text-[10px] font-bold ${
                              tipAmount > 0 && Math.abs(tipAmount - Math.round((netTaxableAmount * pct) / 100)) < 1 && !isCustomTip
                                ? "bg-amber-500 text-white shadow-2xs"
                                : "bg-slate-200/80 dark:bg-slate-800 text-slate-700 dark:text-slate-300"
                            }`}
                          >
                            {pct}%
                          </button>
                        ))}
                        {isCustomTip ? (
                          <input
                            type="number"
                            inputMode="decimal"
                            autoFocus
                            placeholder="Amt"
                            value={customTipInput}
                            onChange={(e) => handleCustomTipChange(e.target.value)}
                            className="w-14 h-5 px-1 text-right text-[10px] font-bold bg-white dark:bg-slate-900 border border-amber-400 rounded outline-none"
                          />
                        ) : (
                          <button
                            type="button"
                            onClick={() => setIsCustomTip(true)}
                            className="px-1.5 py-0.5 rounded text-[10px] font-bold text-amber-600 hover:underline"
                          >
                            Custom
                          </button>
                        )}
                      </div>
                    </div>

                    {/* NC Reason (If complimentary order) */}
                    {isNcMode && (
                      <div className="p-3 rounded-xl border border-amber-300 bg-amber-50 dark:bg-amber-950/20 space-y-1.5">
                        <div className="flex items-center justify-between">
                          <span className="text-xs font-bold text-amber-900 dark:text-amber-300 flex items-center gap-1">
                            🎁 NC Reason <span className="text-rose-500">*</span>
                          </span>
                          {manualNcOverride && !isNonChargeable && (
                            <button
                              type="button"
                              onClick={() => setManualNcOverride(false)}
                              className="text-[10px] font-semibold text-amber-700 dark:text-amber-300 underline"
                            >
                              Back to payment methods
                            </button>
                          )}
                        </div>
                        <Select value={ncReason} onValueChange={setNcReason}>
                          <SelectTrigger className="h-7 text-xs bg-white dark:bg-slate-900 border-amber-300">
                            <SelectValue placeholder="Select complimentary reason..." />
                          </SelectTrigger>
                          <SelectContent>
                            {NC_REASON_OPTIONS.map((opt) => (
                              <SelectItem key={opt.value} value={opt.value}>
                                {opt.label.trim()}
                              </SelectItem>
                            ))}
                            <SelectItem value="owner_complimentary">Owner Complimentary</SelectItem>
                            <SelectItem value="customer_complaint">Customer Complaint</SelectItem>
                            <SelectItem value="promotional_giveaway">Promotional Giveaway</SelectItem>
                            <SelectItem value="wastage">Wastage / Quality Check</SelectItem>
                          </SelectContent>
                        </Select>
                      </div>
                    )}

                    {/* Hotel Room Guest Indicator (Only if hotel plan is active & guest detected) */}
                    {hasRoomsPlan && detectedReservation && (
                      <div className="p-2 rounded-xl border border-emerald-300 bg-emerald-50 dark:bg-emerald-950/20 flex items-center justify-between">
                        <div className="flex items-center gap-2 text-xs">
                          <Building2 className="w-4 h-4 text-emerald-600" />
                          <div>
                            <span className="font-bold text-emerald-900 dark:text-emerald-200">
                              In-House Guest: {detectedReservation.customerName}
                            </span>
                            <span className="text-[10px] text-emerald-700 block">{detectedReservation.roomName}</span>
                          </div>
                        </div>
                        <Button
                          size="sm"
                          onClick={() => handleQuickPay("room")}
                          className="h-7 text-xs bg-emerald-600 hover:bg-emerald-700 text-white font-bold"
                        >
                          Charge Room
                        </Button>
                      </div>
                    )}
                  </div>

                  {/* ──────────────────────────────────────────────────────────── */}
                  {/* 1-CLICK DIRECT PAYMENT ACTIONS GRID                          */}
                  {/* ──────────────────────────────────────────────────────────── */}
                  <div className="space-y-1.5 pt-1.5 border-t border-slate-200 dark:border-slate-800">
                    <span className="text-[10px] font-bold text-slate-500 dark:text-slate-400 uppercase tracking-wider block">
                      ⚡ 1-Click Settlement (Choose Method)
                    </span>

                    {isNcMode ? (
                      <Button
                        onClick={() => handleQuickPay("nc")}
                        disabled={isProcessingPayment || !ncReason}
                        className="w-full py-5 bg-gradient-to-r from-purple-600 to-rose-600 hover:from-purple-700 hover:to-rose-700 text-white font-bold text-base shadow-lg"
                      >
                        {isProcessingPayment ? <Loader2 className="w-5 h-5 animate-spin mr-2" /> : <Gift className="w-5 h-5 mr-2" />}
                        Complete Complimentary Order (₹0.00)
                      </Button>
                    ) : (
                      <>
                        {/* Big 1-Click Primary Buttons */}
                        <div className="grid grid-cols-3 gap-1.5 sm:gap-2">
                          {/* CASH BUTTON */}
                          <button
                            onClick={() => handleQuickPay("cash")}
                            disabled={isProcessingPayment}
                            className="flex flex-col items-center justify-center p-2 sm:p-2.5 rounded-xl bg-gradient-to-br from-emerald-500 to-emerald-600 hover:from-emerald-600 hover:to-emerald-700 text-white shadow-md shadow-emerald-500/20 active:scale-[0.98] transition-all disabled:opacity-50 group cursor-pointer"
                          >
                            <Wallet className="w-5 h-5 mb-0.5 group-hover:scale-110 transition-transform" />
                            <span className="font-bold text-xs">Cash</span>
                            <span className="text-[11px] font-semibold opacity-95">
                              {currencySymbol}
                              {total.toFixed(2)}
                            </span>
                            <span className="text-[8px] opacity-80 font-mono">[Enter]</span>
                          </button>

                          {/* UPI / QR BUTTON */}
                          <button
                            onClick={async () => {
                              const reqSession = paymentAttemptRef.current;
                              const reqQrSeq = ++qrRequestSeqRef.current;
                              const reqStep = currentStepRef.current;
                              const reqTotal = total;
                              const ok = await generateQRCode();
                              if (
                                ok &&
                                reqSession === paymentAttemptRef.current &&
                                reqQrSeq === qrRequestSeqRef.current &&
                                currentStepRef.current === reqStep &&
                                Math.abs(latestTotalRef.current - reqTotal) < 0.005
                              ) {
                                setCurrentStep("qr");
                              }
                            }}
                            disabled={isProcessingPayment}
                            className="flex flex-col items-center justify-center p-2 sm:p-2.5 rounded-xl bg-gradient-to-br from-indigo-600 to-violet-600 hover:from-indigo-700 hover:to-violet-700 text-white shadow-md shadow-indigo-500/20 active:scale-[0.98] transition-all disabled:opacity-50 group cursor-pointer"
                          >
                            <QrCode className="w-5 h-5 mb-0.5 group-hover:scale-110 transition-transform" />
                            <span className="font-bold text-xs">UPI / QR</span>
                            <span className="text-[11px] font-semibold opacity-95">
                              {currencySymbol}
                              {total.toFixed(2)}
                            </span>
                            <span className="text-[8px] opacity-80 font-mono">[U]</span>
                          </button>

                          {/* CARD BUTTON */}
                          <button
                            onClick={() => handleQuickPay("card")}
                            disabled={isProcessingPayment}
                            className="flex flex-col items-center justify-center p-2 sm:p-2.5 rounded-xl bg-gradient-to-br from-blue-600 to-cyan-600 hover:from-blue-700 hover:to-cyan-700 text-white shadow-md shadow-blue-500/20 active:scale-[0.98] transition-all disabled:opacity-50 group cursor-pointer"
                          >
                            <CreditCard className="w-5 h-5 mb-0.5 group-hover:scale-110 transition-transform" />
                            <span className="font-bold text-xs">Card</span>
                            <span className="text-[11px] font-semibold opacity-95">
                              {currencySymbol}
                              {total.toFixed(2)}
                            </span>
                            <span className="text-[8px] opacity-80 font-mono">[C]</span>
                          </button>
                        </div>

                        {/* Secondary Quick Action Row - Conditioned on Hotel Plan */}
                        <div className={`grid gap-1.5 pt-0.5 ${hasRoomsPlan ? "grid-cols-4" : "grid-cols-3"}`}>
                          <button
                            onClick={() => {
                              qrRequestSeqRef.current += 1;
                              setCurrentStep("split");
                            }}
                            className="py-1.5 px-2 rounded-lg border border-slate-300 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-[11px] font-bold text-slate-800 dark:text-slate-200 hover:bg-slate-100 dark:hover:bg-slate-700 text-center active:scale-95 transition-all cursor-pointer shadow-2xs"
                          >
                            ✂️ Split Bill
                          </button>
                          <button
                            onClick={() => {
                              qrRequestSeqRef.current += 1;
                              setCurrentStep("pay_later");
                            }}
                            className="py-1.5 px-2 rounded-lg border border-slate-300 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-[11px] font-bold text-slate-800 dark:text-slate-200 hover:bg-slate-100 dark:hover:bg-slate-700 text-center active:scale-95 transition-all cursor-pointer shadow-2xs"
                          >
                            ⏳ Pay Later
                          </button>
                          <button
                            type="button"
                            onClick={() => {
                              qrRequestSeqRef.current += 1;
                              setManualNcOverride(true);
                            }}
                            className="py-1.5 px-2 rounded-lg border border-amber-300 dark:border-amber-700 bg-amber-50 dark:bg-amber-950/30 text-[11px] font-bold text-amber-800 dark:text-amber-300 hover:bg-amber-100 dark:hover:bg-amber-900/40 text-center active:scale-95 transition-all cursor-pointer shadow-2xs"
                          >
                            🎁 NC
                          </button>
                          {hasRoomsPlan && (
                            <button
                              onClick={() => {
                                if (detectedReservation) {
                                  handleQuickPay("room");
                                } else {
                                  toast({ title: "No checked-in guest detected for this order" });
                                }
                              }}
                              className="py-1.5 px-2 rounded-lg border border-slate-300 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-[11px] font-bold text-slate-800 dark:text-slate-200 hover:bg-slate-100 dark:hover:bg-slate-700 text-center active:scale-95 transition-all cursor-pointer shadow-2xs"
                            >
                              🏨 Room
                            </button>
                          )}
                        </div>
                      </>
                    )}
                  </div>
                </div>
              </div>
            </div>
          )}
        </DialogContent>
      </Dialog>
    </>
  );
};

export default PaymentDialog;
