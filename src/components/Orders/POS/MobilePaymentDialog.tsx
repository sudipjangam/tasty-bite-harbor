/**
 * MobilePaymentDialog.tsx
 *
 * Android-APK-only payment flow. Shown instead of PaymentDialog on native platform.
 * Uses the same Supabase logic, CRM sync, WhatsApp, and thermal printing — but in a
 * touch-optimised, bottom-sheet style UI designed for small screen POS devices.
 *
 * PaymentDialog.tsx is UNTOUCHED — this is a completely separate component.
 *
 * FEATURES:
 *  - All payment methods: Cash, Card, UPI/QR, Split, Pay Later, NC
 *  - UPI QR code display step (gap #2 fixed)
 *  - Auto-lookup customer by phone → pre-fill name + loyalty points (gap #3 fixed)
 *  - Loyalty points redemption UI → deducts from total + inserts loyalty_transactions (gap #3 fixed)
 *  - Inline printer quick-connect modal (gap #4 fixed)
 *  - Native Android share sheet via Web Share API (gap #5 fixed)
 */

import React, { useState, useEffect, useCallback, useMemo, useRef } from "react";
import { Capacitor } from "@capacitor/core";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useAuth } from "@/hooks/useAuth";
import { useCRMSync } from "@/hooks/useCRMSync";
import { useBillSharing } from "@/hooks/useBillSharing";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useNetworkStatus } from "@/contexts/NetworkStatusContext";
import { useToast } from "@/hooks/use-toast";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { thermalPrinterService } from "@/services/thermalPrinterService";
import { nativePrinterBridge } from "@/services/nativePrinterBridge";
import { resolveInvoiceTemplate } from "@/utils/resolveInvoiceTemplate";
import {
  type GstRegistrationType,
  calculateBillTax,
  deriveGstConfigFromRestaurant,
  getDocumentTitle,
  isMeaningfulGstin,
  isValidGstin,
} from "@/utils/gstConfig";
import { enqueueWrite } from "@/utils/syncManager";
import {
  cachePaymentSettings,
  commitLocalOrderAndWritesAtomic,
  getCachedByRestaurant,
  getCachedPaymentSettings,
  getCachedRestaurant,
  getLocalOrder,
  getLocalOrderByAnyId,
  saveLocalOrder,
} from "@/utils/offlineDB";
import { formatOrderItemString } from "@/lib/order-utils";
import { NC_REASON_OPTIONS } from "@/constants/ncReasons";
import type {
  PaymentDialogProps,
  PaymentSuccessDetails,
} from "@/components/Orders/POS/PaymentDialog/types";
import type { OrderItem } from "@/types/orders";
import {
  X,
  Check,
  Printer,
  Wallet,
  CreditCard,
  QrCode,
  User,
  Phone,
  Tag,
  ChevronRight,
  Loader2,
  MessageSquare,
  ArrowLeft,
  Split,
  Clock,
  Star,
  Bluetooth,
  Wifi,
  WifiOff,
  Share2,
  Gift,
  AlertCircle,
  Pencil,
  Plus,
  Minus,
  Trash2,
  Search,
} from "lucide-react";
import QRCode from "qrcode";

// ─── Types ────────────────────────────────────────────────────────────────────

type MobilePayStep = "confirm" | "method" | "qr" | "split" | "success";

interface CustomerRecord {
  id: string;
  name: string;
  phone: string;
  loyalty_points: number;
  loyalty_enrolled: boolean;
  loyalty_tier_id?: string | null;
}

// ─── Helper: calculate total with discounts ───────────────────────────────────

function calcTotal(
  subtotal: number,
  promoDiscount: number,
  manualPct: number,
  manualCash: number,
  loyaltyDiscount: number
) {
  const manualPctAmt = (subtotal * manualPct) / 100;
  const totalDiscount = promoDiscount + manualPctAmt + manualCash + loyaltyDiscount;
  return { totalDiscount, total: Math.max(0, subtotal - totalDiscount) };
}

// ─── Inline Printer Quick-Connect Modal ──────────────────────────────────────

interface PrinterModalProps {
  onConnected: () => void;
  onDismiss: () => void;
}

const PrinterQuickConnectModal: React.FC<PrinterModalProps> = ({ onConnected, onDismiss }) => {
  const { toast } = useToast();
  const [tab, setTab] = useState<"bt" | "wifi">("bt");
  const [btDevices, setBtDevices] = useState<Array<{ name: string; address: string }>>([]);
  const [scanning, setScanning] = useState(false);
  const [lanIp, setLanIp] = useState(localStorage.getItem("native_printer_lan_ip") ?? "");
  const [lanPort, setLanPort] = useState(localStorage.getItem("native_printer_lan_port") ?? "9100");
  const [connecting, setConnecting] = useState<string | null>(null);

  const scanBT = async () => {
    setScanning(true);
    setBtDevices([]);
    try {
      const devices = await nativePrinterBridge.discoverBluetooth();
      setBtDevices(devices);
      if (devices.length === 0) {
        toast({ title: "No paired BT devices found", description: "Pair printer in Android Settings first" });
      }
    } catch (e: any) {
      toast({ title: "Bluetooth scan failed", description: e?.message, variant: "destructive" });
    } finally {
      setScanning(false);
    }
  };

  const connectBT = async (device: { name: string; address: string }) => {
    setConnecting(device.address);
    try {
      const ok = await nativePrinterBridge.connectBluetooth(device.address, device.name);
      if (ok) { onConnected(); } else {
        toast({ title: "BT connect failed", variant: "destructive" });
      }
    } catch (e: any) {
      toast({ title: "BT error", description: e?.message, variant: "destructive" });
    } finally {
      setConnecting(null);
    }
  };

  const connectWiFi = async () => {
    if (!lanIp.trim()) { toast({ title: "Enter printer IP", variant: "destructive" }); return; }
    setConnecting("wifi");
    try {
      const ok = await nativePrinterBridge.connectLAN(lanIp.trim(), parseInt(lanPort, 10));
      if (ok) { onConnected(); } else {
        toast({ title: "WiFi connect failed", description: "Check IP and ensure printer is on same network", variant: "destructive" });
      }
    } catch (e: any) {
      toast({ title: "WiFi error", description: e?.message, variant: "destructive" });
    } finally {
      setConnecting(null);
    }
  };

  return (
    <div className="fixed inset-0 z-[60] flex items-end">
      <div className="absolute inset-0 bg-black/50" onClick={onDismiss} />
      <div className="relative w-full bg-card rounded-t-2xl px-4 pt-4 pb-8 space-y-4 max-h-[75vh] overflow-y-auto">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-2">
            <Printer className="h-5 w-5 text-primary" />
            <h2 className="text-base font-semibold text-foreground">Connect Printer</h2>
          </div>
          <button onClick={onDismiss} className="p-1.5 rounded-full hover:bg-muted">
            <X className="h-5 w-5 text-muted-foreground" />
          </button>
        </div>

        {/* Tab pills */}
        <div className="flex gap-2 p-1 bg-muted rounded-xl">
          {(["bt", "wifi"] as const).map((t) => (
            <button
              key={t}
              onClick={() => setTab(t)}
              className={`flex-1 flex items-center justify-center gap-1.5 py-2 rounded-lg text-xs font-medium transition-colors ${
                tab === t ? "bg-card text-foreground shadow-sm" : "text-muted-foreground"
              }`}
            >
              {t === "bt" ? <Bluetooth className="h-3.5 w-3.5" /> : <Wifi className="h-3.5 w-3.5" />}
              {t === "bt" ? "Bluetooth" : "WiFi / LAN"}
            </button>
          ))}
        </div>

        {tab === "bt" && (
          <div className="space-y-3">
            <button
              onClick={scanBT}
              disabled={scanning}
              className="w-full flex items-center justify-center gap-2 py-2.5 rounded-xl border border-border bg-muted/50 text-sm font-medium"
            >
              {scanning ? <Loader2 className="h-4 w-4 animate-spin" /> : <Bluetooth className="h-4 w-4" />}
              {scanning ? "Scanning…" : "Scan Paired Devices"}
            </button>
            {btDevices.length > 0 && (
              <div className="rounded-xl border border-border divide-y divide-border">
                {btDevices.map((d) => (
                  <div key={d.address} className="flex items-center justify-between p-3">
                    <div>
                      <p className="text-sm font-medium text-foreground">{d.name || "Unknown"}</p>
                      <p className="text-xs text-muted-foreground font-mono">{d.address}</p>
                    </div>
                    <button
                      onClick={() => connectBT(d)}
                      disabled={connecting === d.address}
                      className="px-3 py-1.5 rounded-lg bg-primary text-primary-foreground text-xs font-medium disabled:opacity-50"
                    >
                      {connecting === d.address ? "Connecting…" : "Connect"}
                    </button>
                  </div>
                ))}
              </div>
            )}
          </div>
        )}

        {tab === "wifi" && (
          <div className="space-y-3">
            <div className="space-y-2">
              <input
                type="text"
                value={lanIp}
                onChange={(e) => setLanIp(e.target.value)}
                placeholder="Printer IP (e.g. 192.168.1.100)"
                inputMode="numeric"
                className="w-full rounded-xl border border-border bg-muted/30 px-3 py-2.5 text-sm text-foreground outline-none placeholder:text-muted-foreground"
              />
              <input
                type="number"
                value={lanPort}
                onChange={(e) => setLanPort(e.target.value)}
                placeholder="Port (default 9100)"
                className="w-full rounded-xl border border-border bg-muted/30 px-3 py-2.5 text-sm text-foreground outline-none placeholder:text-muted-foreground"
              />
            </div>
            <button
              onClick={connectWiFi}
              disabled={connecting === "wifi"}
              className="w-full flex items-center justify-center gap-2 py-3 rounded-xl bg-primary text-primary-foreground text-sm font-semibold disabled:opacity-50"
            >
              {connecting === "wifi" ? <Loader2 className="h-4 w-4 animate-spin" /> : <Wifi className="h-4 w-4" />}
              {connecting === "wifi" ? "Connecting…" : "Connect via WiFi"}
            </button>
          </div>
        )}
      </div>
    </div>
  );
};

// ─── Main Component ───────────────────────────────────────────────────────────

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

const isGstMode = (value: unknown): value is GstRegistrationType =>
  value === "none" || value === "composition" || value === "regular";

const snapGstRate = (rawPct: number) => {
  const nearest = [5, 12, 18, 28].find((s) => Math.abs(rawPct - s) <= 0.25);
  return nearest ?? Math.round((rawPct + Number.EPSILON) * 100) / 100;
};

type ExtendedPaymentSuccessDetails = PaymentSuccessDetails & {
  tax_amount?: number;
  gst_rate?: number;
  gst_registration_type?: GstRegistrationType;
  prices_include_tax?: boolean;
  buyer_gstin?: string | null;
};

const MobilePaymentDialog: React.FC<PaymentDialogProps> = ({
  isOpen,
  onClose,
  orderItems,
  onSuccess,
  tableNumber = "",
  orderId,
  linkedOrderId,
  isNonChargeable = false,
  serverName,
  onEditOrder,
  onOrderUpdated,
  initialCustomerName = "",
  initialCustomerMobile = "",
  isSettledReprint = false,
  initialDiscountAmount,
  initialDiscountPercentage,
  initialTotal,
}) => {
  // ── Step state ────────────────────────────────────────────────────────────
  const [step, setStep] = useState<MobilePayStep>("confirm");

  // ── Local Items state (for inline editing price & adding items) ───────────
  const [localItems, setLocalItems] = useState<OrderItem[]>(orderItems || []);
  const [editingItemIdx, setEditingItemIdx] = useState<number | null>(null);
  const [tempItemPrice, setTempItemPrice] = useState<string>("");
  const [showAddItemModal, setShowAddItemModal] = useState(false);
  const [menuSearchQuery, setMenuSearchQuery] = useState("");
  const [customItemName, setCustomItemName] = useState("");
  const [customItemPrice, setCustomItemPrice] = useState("");
  const [customItemQty, setCustomItemQty] = useState(1);
  const [addItemTab, setAddItemTab] = useState<"menu" | "custom">("menu");

  // ── Net Total Override state (like web app) ──────────────────────────────
  const [customTotalOverride, setCustomTotalOverride] = useState<number | null>(null);
  const [isEditingTotal, setIsEditingTotal] = useState(false);
  const [tempTotalInput, setTempTotalInput] = useState<string>("");

  // ── Customer state ────────────────────────────────────────────────────────
  const [customerName, setCustomerName] = useState(initialCustomerName);
  const [customerMobile, setCustomerMobile] = useState(initialCustomerMobile);
  const [customerRecord, setCustomerRecord] = useState<CustomerRecord | null>(null);
  const [isLookingUp, setIsLookingUp] = useState(false);
  const [buyerGstin, setBuyerGstin] = useState("");
  const [loadedOrderGst, setLoadedOrderGst] = useState<{
    tax_amount?: number | null;
    gst_rate?: number | null;
    prices_include_tax?: boolean | null;
    gst_registration_type?: GstRegistrationType | null;
    buyer_gstin?: string | null;
  } | null>(null);
  const buyerGstinDirtyRef = useRef(false);

  // ── Discount state ────────────────────────────────────────────────────────
  const [promoCode, setPromoCode] = useState("");
  const [appliedPromo, setAppliedPromo] = useState<any>(null);
  const [manualDiscountPct, setManualDiscountPct] = useState(0);
  const [manualCash, setManualCash] = useState(0);
  const [pointsToRedeem, setPointsToRedeem] = useState(0);

  // ── NC state ──────────────────────────────────────────────────────────────
  const [ncReason, setNcReason] = useState("");
  const [orderType, setOrderType] = useState<string | null>(null);
  const [manualNcOverride, setManualNcOverride] = useState(false);

  // ── Split state ───────────────────────────────────────────────────────────
  const [splitCash, setSplitCash] = useState("");
  const [splitUpi, setSplitUpi] = useState("");
  const [splitCard, setSplitCard] = useState("");

  // ── UI state ──────────────────────────────────────────────────────────────
  const [isSaving, setIsSaving] = useState(false);
  const [isPrinting, setIsPrinting] = useState(false);
  const [isSendingWA, setIsSendingWA] = useState(false);
  const [loyaltyPointsAwarded, setLoyaltyPointsAwarded] = useState<number | null>(null);
  const [showPrinterModal, setShowPrinterModal] = useState(false);
  const [pendingPrintAfterConnect, setPendingPrintAfterConnect] = useState(false);
  const autoCloseTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const lastPaymentDetailsRef = useRef<ExtendedPaymentSuccessDetails | null>(null);
  const hasPrintedRef = useRef<string | null>(null);
  // C-3: stable txnId for offline pos_transaction idempotency across retries
  const pendingOfflineTxnIdRef = useRef<{ key: string; attemptId: number; txnId: string } | null>(null);

  const { user: authUser } = useAuth();
  const activeOrderIdRef = useRef<string | undefined>(orderId);
  activeOrderIdRef.current = orderId;
  const customerNameDirtyRef = useRef(false);
  const customerMobileDirtyRef = useRef(false);
  const discountsDirtyRef = useRef(false); // H-8: protect user-edited discounts on network toggle
  const persistedByParentRef = useRef(false);
  const paymentAttemptRef = useRef(0); // H-7: scope persistedByParentRef & auto-close per attempt
  const onlineSettlementRef = useRef<{
    orderId: string;
    attemptId: number;
    method: string;
    total: number;
    splitData?: Array<{ method: string; amount: number }>;
    koUpdated: boolean;
    orderUpdated: boolean;
    txnInserted: boolean;
    txnId: string;
  } | null>(null);
  const { symbol: currencySymbol } = useCurrencyContext();
  const { isOnline } = useNetworkStatus();
  const { toast } = useToast();
  const queryClient = useQueryClient();

  // H-13: Invalidate cached payment settings / restaurant info on reconnect
  const prevOnlineRef = useRef(isOnline);
  useEffect(() => {
    if (isOnline && !prevOnlineRef.current) {
      queryClient.invalidateQueries({ queryKey: ["payment-settings"] });
      queryClient.invalidateQueries({ queryKey: ["restaurant-info"] });
    }
    prevOnlineRef.current = isOnline;
  }, [isOnline, queryClient]);
  const { syncCustomerToCRM } = useCRMSync();
  const { getBillUrl } = useBillSharing();

  // ── Restaurant ID hook (handles branch switches & franchise) ─────────────
  const { restaurantId: currentRestaurantId, restaurantName: currentRestaurantName } = useRestaurantId();

  // ── Queries (with IDB offline fallback) ───────────────────────────────────
  const { data: restaurantInfo } = useQuery({
    queryKey: ["restaurant-info", currentRestaurantId],
    networkMode: "always",
    queryFn: async () => {
      const offline = !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
      if (offline && currentRestaurantId) {
        return (await getCachedRestaurant(currentRestaurantId)) || null;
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
        if (currentRestaurantId) {
          const { data, error } = await fetchRestaurantById(currentRestaurantId);
          if (error) throw error;
          return data || (await getCachedRestaurant(currentRestaurantId)) || null;
        }
        const { data: { session } } = await supabase.auth.getSession();
        const user = session?.user;
        if (!user) return null;
        const { data: profile } = await supabase
          .from("profiles").select("restaurant_id").eq("id", user.id).maybeSingle();
        if (!profile?.restaurant_id) return null;
        const { data } = await fetchRestaurantById(profile.restaurant_id);
        return data;
      } catch {
        if (currentRestaurantId) {
          return (await getCachedRestaurant(currentRestaurantId)) || null;
        }
        return null;
      }
    },
    enabled: isOpen,
  });

  const activeRestaurantId = currentRestaurantId || restaurantInfo?.id;

  // ── Cache restaurant info scoped by restaurantId so print/UPI stays isolated per branch ──
  useEffect(() => {
    const targetId = activeRestaurantId;
    if (targetId && (restaurantInfo?.name || currentRestaurantName)) {
      try {
        const name = currentRestaurantName || restaurantInfo?.name || "";
        localStorage.setItem("cached_restaurant_name", name);
        localStorage.setItem(`cached_restaurant_name_${targetId}`, name);
        if (restaurantInfo) {
          const rAny = restaurantInfo as any;
          localStorage.setItem(`cached_restaurant_address_${targetId}`, restaurantInfo.address || "");
          localStorage.setItem(`cached_restaurant_phone_${targetId}`, restaurantInfo.phone || "");
          localStorage.setItem(`cached_restaurant_gstin_${targetId}`, restaurantInfo.gstin || "");
          localStorage.setItem(`cached_restaurant_upi_id_${targetId}`, rAny?.upi_id || "");
          const hasKey = (k: string) => Object.prototype.hasOwnProperty.call(rAny, k);
          if (hasKey("gst_registration_type")) {
            if (rAny.gst_registration_type) {
              localStorage.setItem(`cached_restaurant_gst_registration_type_${targetId}`, String(rAny.gst_registration_type));
            } else if (rAny.gst_registration_type === null || rAny.gst_registration_type === "") {
              localStorage.removeItem(`cached_restaurant_gst_registration_type_${targetId}`);
            }
          }
          if (hasKey("default_gst_rate")) {
            if (rAny.default_gst_rate !== undefined && rAny.default_gst_rate !== null) {
              localStorage.setItem(`cached_restaurant_default_gst_rate_${targetId}`, String(rAny.default_gst_rate));
            } else if (rAny.default_gst_rate === null) {
              localStorage.removeItem(`cached_restaurant_default_gst_rate_${targetId}`);
            }
          }
          if (hasKey("prices_include_tax")) {
            if (typeof rAny.prices_include_tax === "boolean") {
              localStorage.setItem(`cached_restaurant_prices_include_tax_${targetId}`, String(rAny.prices_include_tax));
            } else if (rAny.prices_include_tax === null) {
              localStorage.removeItem(`cached_restaurant_prices_include_tax_${targetId}`);
            }
          }
          if (hasKey("state_code")) {
            if (rAny.state_code) {
              localStorage.setItem(`cached_restaurant_state_code_${targetId}`, String(rAny.state_code));
            } else if (rAny.state_code === null || rAny.state_code === "") {
              localStorage.removeItem(`cached_restaurant_state_code_${targetId}`);
            }
          }
          if (hasKey("show_buyer_gstin_on_pos")) {
            if (typeof rAny.show_buyer_gstin_on_pos === "boolean") {
              localStorage.setItem(`cached_restaurant_show_buyer_gstin_on_pos_${targetId}`, String(rAny.show_buyer_gstin_on_pos));
            } else if (rAny.show_buyer_gstin_on_pos === null) {
              localStorage.removeItem(`cached_restaurant_show_buyer_gstin_on_pos_${targetId}`);
            }
          }
        }
      } catch {
        /* ignore storage quota errors */
      }
    }
  }, [activeRestaurantId, restaurantInfo, currentRestaurantName]);

  const { data: paymentSettings } = useQuery({
    queryKey: ["payment-settings", activeRestaurantId],
    networkMode: "always",
    queryFn: async () => {
      if (!activeRestaurantId) return null;
      const offline = !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
      if (offline) {
        return (await getCachedPaymentSettings(activeRestaurantId)) || null;
      }
      try {
        const { data, error } = await supabase
          .from("payment_settings")
          .select("*")
          .eq("restaurant_id", activeRestaurantId)
          .eq("is_active", true)
          .order("created_at", { ascending: false })
          .limit(1)
          .maybeSingle();
        if (error) throw error;
        if (data) {
          await cachePaymentSettings(activeRestaurantId, data).catch(() => {});
          if (data.upi_id) {
            try {
              localStorage.setItem(`cached_restaurant_upi_id_${activeRestaurantId}`, data.upi_id);
            } catch {
              /* ignore */
            }
          }
        }
        return data ?? null;
      } catch {
        return (await getCachedPaymentSettings(activeRestaurantId)) || null;
      }
    },
    enabled: !!activeRestaurantId,
  });

  const { data: activePromotions = [] } = useQuery({
    queryKey: ["active-promotions", activeRestaurantId],
    queryFn: async () => {
      if (!activeRestaurantId) return [];
      const today = new Date().toISOString().split("T")[0];
      const { data } = await supabase
        .from("promotion_campaigns")
        .select("*")
        .eq("restaurant_id", activeRestaurantId)
        .eq("is_active", true)
        .not("promotion_code", "is", null)
        .lte("start_date", today)
        .gte("end_date", today);
      return data || [];
    },
    enabled: !!activeRestaurantId,
  });

  // ── Loyalty program settings ──────────────────────────────────────────────
  const { data: loyaltyProgram } = useQuery({
    queryKey: ["loyalty-program", activeRestaurantId],
    queryFn: async () => {
      if (!activeRestaurantId) return null;
      const { data } = await supabase
        .from("loyalty_programs")
        .select("*")
        .eq("restaurant_id", activeRestaurantId)
        .eq("is_enabled", true)
        .maybeSingle();
      return data;
    },
    enabled: !!activeRestaurantId,
  });

  // ── Points to currency conversion (1 point = ₹0.10 default) ─────────────
  const pointsValue = (loyaltyProgram as any)?.redemption_value_per_point ?? 0.1;
  const loyaltyDiscount = Math.min(
    pointsToRedeem * pointsValue,
    customerRecord?.loyalty_points ? customerRecord.loyalty_points * pointsValue : 0
  );

  // ── Menu items query for adding items on the fly (with IDB offline fallback) ──
  const { data: menuItems = [] } = useQuery({
    queryKey: ["qsr-menu-items", activeRestaurantId],
    networkMode: "always",
    queryFn: async () => {
      if (!activeRestaurantId) return [];
      const offline = !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
      if (offline) {
        const cached = await getCachedByRestaurant<any>("menuItems", activeRestaurantId);
        return cached.filter((m) => m.is_available !== false);
      }
      try {
        const { data, error } = await supabase
          .from("menu_items")
          .select("id, name, price, category, is_available")
          .eq("restaurant_id", activeRestaurantId)
          .eq("is_available", true)
          .order("name");
        if (error) throw error;
        return data || [];
      } catch {
        const cached = await getCachedByRestaurant<any>("menuItems", activeRestaurantId);
        return cached.filter((m) => m.is_available !== false);
      }
    },
    enabled: isOpen && !!activeRestaurantId,
    staleTime: 1000 * 60 * 5,
  });

  const filteredMenuItems = useMemo(() => {
    if (!menuSearchQuery.trim()) return menuItems.slice(0, 20);
    const q = menuSearchQuery.toLowerCase();
    return menuItems.filter((m: any) =>
      m.name.toLowerCase().includes(q) || (m.category && m.category.toLowerCase().includes(q))
    ).slice(0, 30);
  }, [menuItems, menuSearchQuery]);

  // ── Item edit handlers ───────────────────────────────────────────────────
  const getItemUnitPrice = useCallback((item: OrderItem) => {
    if (item.customPrice !== undefined && item.customPrice !== null) return Number(item.customPrice);
    if ((item as any).calculatedPrice !== undefined && (item as any).calculatedPrice !== null) return Number((item as any).calculatedPrice);
    return Number(item.price);
  }, []);

  const handleStartEditItemPrice = (idx: number, currentPrice: number) => {
    setEditingItemIdx(idx);
    setTempItemPrice(currentPrice.toString());
  };

  const handleSaveItemPrice = (idx: number) => {
    const val = parseFloat(tempItemPrice);
    if (!isNaN(val) && val >= 0) {
      setLocalItems((prev) => {
        const copy = [...prev];
        copy[idx] = { ...copy[idx], customPrice: val, price: val };
        return copy;
      });
      // Clear custom total override so subtotal and net total dynamically reflect new price!
      setCustomTotalOverride(null);
      toast({ title: "Price updated ✓" });
    }
    setEditingItemIdx(null);
    setTempItemPrice("");
  };

  const handleUpdateQuantity = (idx: number, delta: number) => {
    setLocalItems((prev) => {
      const copy = [...prev];
      const newQty = copy[idx].quantity + delta;
      if (newQty <= 0) {
        return copy.filter((_, i) => i !== idx);
      }
      copy[idx] = { ...copy[idx], quantity: newQty };
      return copy;
    });
    setCustomTotalOverride(null);
  };

  const handleRemoveItem = (idx: number) => {
    setLocalItems((prev) => prev.filter((_, i) => i !== idx));
    setCustomTotalOverride(null);
    toast({ title: "Item removed from bill" });
  };

  const handleAddMenuItem = (item: { id: string; name: string; price: number }) => {
    setLocalItems((prev) => {
      const existingIdx = prev.findIndex((i) => i.name.toLowerCase() === item.name.toLowerCase());
      if (existingIdx >= 0) {
        const copy = [...prev];
        copy[existingIdx] = { ...copy[existingIdx], quantity: copy[existingIdx].quantity + 1 };
        return copy;
      }
      return [
        ...prev,
        {
          id: crypto.randomUUID(),
          menuItemId: item.id,
          name: item.name,
          price: Number(item.price),
          quantity: 1,
        },
      ];
    });
    setCustomTotalOverride(null);
    toast({ title: `Added ${item.name} ✓` });
  };

  const handleAddCustomItem = () => {
    const name = customItemName.trim();
    const price = parseFloat(customItemPrice);
    if (!name) {
      toast({ title: "Enter item name", variant: "destructive" });
      return;
    }
    if (isNaN(price) || price < 0) {
      toast({ title: "Enter valid price", variant: "destructive" });
      return;
    }
    setLocalItems((prev) => [
      ...prev,
      {
        id: crypto.randomUUID(),
        name,
        price,
        quantity: Math.max(1, customItemQty),
        isCustomExtra: true,
      },
    ]);
    setCustomTotalOverride(null);
    setCustomItemName("");
    setCustomItemPrice("");
    setCustomItemQty(1);
    setShowAddItemModal(false);
    toast({ title: `Added ${name} ✓` });
  };

  const handleStartEditTotal = () => {
    setIsEditingTotal(true);
    setTempTotalInput(finalTotal.toFixed(2));
  };

  const handleSaveTotal = () => {
    const trimmed = tempTotalInput.trim();
    if (!trimmed) {
      setCustomTotalOverride(null);
      setIsEditingTotal(false);
      return;
    }
    const val = parseFloat(trimmed);
    if (!isNaN(val) && val >= 0) {
      setCustomTotalOverride(val);
      toast({
        title: "Total Price Overridden",
        description: `Bill total set to ${currencySymbol}${val.toFixed(2)}`,
      });
    }
    setIsEditingTotal(false);
  };

  // ── Totals ────────────────────────────────────────────────────────────────
  const subtotal = useMemo(() =>
    localItems.reduce((sum, item) => {
      const unitP = getItemUnitPrice(item);
      return sum + unitP * item.quantity;
    }, 0),
    [localItems, getItemUnitPrice]
  );

  const promoDiscountAmt = useMemo(() =>
    appliedPromo
      ? appliedPromo.discount_percentage
        ? (subtotal * appliedPromo.discount_percentage) / 100
        : appliedPromo.discount_amount || 0
      : 0,
    [appliedPromo, subtotal]
  );

  const { totalDiscount, total } = useMemo(
    () => calcTotal(subtotal, promoDiscountAmt, manualDiscountPct, manualCash, loyaltyDiscount),
    [subtotal, promoDiscountAmt, manualDiscountPct, manualCash, loyaltyDiscount]
  );

  const gstConfig = useMemo(() => {
    const scope = activeRestaurantId || "";
    const rAny = restaurantInfo as any;
    let lsGstin: string | null = null;
    let lsRegType: string | null = null;
    let lsRate: string | null = null;
    let lsPrices: boolean | null = null;
    let lsState: string | null = null;
    let lsShowBuyer = false;
    if (scope) {
      try {
        lsGstin = localStorage.getItem(`cached_restaurant_gstin_${scope}`);
        lsRegType = localStorage.getItem(`cached_restaurant_gst_registration_type_${scope}`);
        lsRate = localStorage.getItem(`cached_restaurant_default_gst_rate_${scope}`);
        const incRaw = localStorage.getItem(`cached_restaurant_prices_include_tax_${scope}`);
        lsPrices = incRaw === "true" ? true : incRaw === "false" ? false : null;
        lsState = localStorage.getItem(`cached_restaurant_state_code_${scope}`);
        lsShowBuyer =
          localStorage.getItem(`cached_restaurant_show_buyer_gstin_on_pos_${scope}`) === "true";
      } catch {
        /* ignore storage errors */
      }
    }
    if (!rAny && !scope) return deriveGstConfigFromRestaurant(null);
    const hasGstSchema =
      Boolean(rAny) &&
      Object.prototype.hasOwnProperty.call(rAny, "gst_registration_type") &&
      rAny.gst_registration_type !== undefined;
    return deriveGstConfigFromRestaurant({
      gstin: hasGstSchema
        ? rAny.gstin ?? null
        : isMeaningfulGstin(rAny?.gstin)
        ? rAny.gstin
        : lsGstin ?? rAny?.gstin ?? null,
      gst_registration_type:
        rAny?.gst_registration_type !== undefined && rAny?.gst_registration_type !== null
          ? rAny.gst_registration_type
          : lsRegType,
      default_gst_rate:
        rAny?.default_gst_rate !== undefined && rAny?.default_gst_rate !== null
          ? rAny.default_gst_rate
          : lsRate,
      prices_include_tax:
        typeof rAny?.prices_include_tax === "boolean"
          ? rAny.prices_include_tax
          : lsPrices,
      state_code:
        rAny?.state_code !== undefined && rAny?.state_code !== null
          ? rAny.state_code
          : lsState,
      show_buyer_gstin_on_pos:
        typeof rAny?.show_buyer_gstin_on_pos === "boolean"
          ? rAny.show_buyer_gstin_on_pos
          : lsShowBuyer,
    });
  }, [restaurantInfo, activeRestaurantId]);

  const isRegularGst = gstConfig.registrationType === "regular";
  const hasVisibleGstin =
    gstConfig.registrationType !== "none" && isMeaningfulGstin(gstConfig.gstin);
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

  const billTax = useMemo(
    () =>
      calculateBillTax({
        amount: isNcMode ? 0 : total,
        rate: isRegularGst ? gstConfig.defaultGstRate : 0,
        inclusive: gstConfig.pricesIncludeTax,
        registrationType: isNcMode ? "none" : gstConfig.registrationType,
      }),
    [
      isNcMode,
      total,
      isRegularGst,
      gstConfig.defaultGstRate,
      gstConfig.pricesIncludeTax,
      gstConfig.registrationType,
    ]
  );

  const finalTotal = isNcMode
    ? 0
    : customTotalOverride !== null
    ? customTotalOverride
    : billTax.total;

  const activeBillTax = useMemo(() => {
    if (isNcMode) {
      return calculateBillTax({
        amount: 0,
        rate: 0,
        inclusive: true,
        registrationType: "none",
      });
    }
    if (customTotalOverride !== null) {
      return calculateBillTax({
        amount: customTotalOverride,
        rate: isRegularGst ? gstConfig.defaultGstRate : 0,
        inclusive: true,
        registrationType: gstConfig.registrationType,
      });
    }
    return billTax;
  }, [
    isNcMode,
    customTotalOverride,
    isRegularGst,
    gstConfig.defaultGstRate,
    gstConfig.registrationType,
    billTax,
  ]);

  // ── Build UPI QR URL ──────────────────────────────────────────────────────
  const upiQrUrl = useMemo(() => {
    const upiId =
      (paymentSettings as any)?.upi_id ||
      (restaurantInfo as any)?.upi_id ||
      (activeRestaurantId
        ? localStorage.getItem(`cached_restaurant_upi_id_${activeRestaurantId}`)
        : null);
    if (!upiId) return null;
    const name = encodeURIComponent(
      restaurantInfo?.name ||
        currentRestaurantName ||
        (activeRestaurantId
          ? localStorage.getItem(`cached_restaurant_name_${activeRestaurantId}`)
          : null) ||
        "Restaurant",
    );
    const amount = finalTotal.toFixed(2);
    return `upi://pay?pa=${upiId}&pn=${name}&am=${amount}&cu=INR`;
  }, [paymentSettings, restaurantInfo, activeRestaurantId, currentRestaurantName, finalTotal]);

  // ── Generate QR code data URL locally (replaces dead Google Charts API) ────
  const [qrDataUrl, setQrDataUrl] = useState<string>("");
  useEffect(() => {
    if (!upiQrUrl) { setQrDataUrl(""); return; }
    QRCode.toDataURL(upiQrUrl, { width: 280, margin: 2, color: { dark: "#1e1b4b", light: "#ffffff" } })
      .then((url) => setQrDataUrl(url))
      .catch((err) => { console.error("QR generation failed:", err); setQrDataUrl(""); });
  }, [upiQrUrl]);


  // ── Load existing order details ───────────────────────────────────────────
  useEffect(() => {
    if (!isOpen || !orderId) return;
    const loadOrderId = orderId;
    let cancelled = false;
    const isCurrentLoad = () => !cancelled && activeOrderIdRef.current === loadOrderId;
    const applyLoadedCustomer = (name?: string | null, phone?: string | null) => {
      if (!isCurrentLoad()) return;
      if (
        name &&
        !["nc", "delivery", "takeaway", "dine-in"].includes(name.toLowerCase()) &&
        !customerNameDirtyRef.current
      ) {
        setCustomerName(name);
      }
      if (phone && !customerMobileDirtyRef.current) {
        setCustomerMobile(String(phone));
      }
    };

    (async () => {
      try {
        const local = await getLocalOrderByAnyId(loadOrderId);
        if (!isCurrentLoad()) return;
        if (local) {
          if (local.orderType) setOrderType(local.orderType);
          applyLoadedCustomer(local.customerName, local.customerPhone);
          const localAny = local as any;
          if (!buyerGstinDirtyRef.current && (localAny.buyerGstin || localAny.buyer_gstin)) {
            setBuyerGstin(String(localAny.buyerGstin || localAny.buyer_gstin).trim().toUpperCase());
          }
          if (
            localAny.tax_amount !== undefined ||
            localAny.gst_rate !== undefined ||
            localAny.gst_registration_type !== undefined
          ) {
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
              gst_registration_type: isGstMode(localAny.gst_registration_type)
                ? localAny.gst_registration_type
                : null,
              buyer_gstin: localAny.buyer_gstin || localAny.buyerGstin || null,
            });
          }
          if (!discountsDirtyRef.current && local.discount !== undefined) {
            if (local.discountType === "percentage") {
              setManualDiscountPct(local.discount);
              setManualCash(0);
            } else if (local.discountType === "amount") {
              setManualCash(local.discount);
              setManualDiscountPct(0);
            }
          }
          // H-11: Do not return early when online — still hydrate server discounts & promo
        }
        if (!isOnline || (typeof navigator !== "undefined" && !navigator.onLine)) {
          return;
        }
        const { data: ko, error: koLookupErr } = await supabase
          .from("kitchen_orders")
          .select("order_id, order_type, nc_reason, customer_name, customer_phone")
          .eq("id", loadOrderId)
          .maybeSingle();

        if (koLookupErr) throw koLookupErr;
        if (!isCurrentLoad()) return;
        if ((ko as any)?.order_type) setOrderType((ko as any).order_type);
        if ((ko as any)?.nc_reason) setNcReason((prev) => prev || (ko as any).nc_reason);
        applyLoadedCustomer(ko?.customer_name, (ko as any)?.customer_phone);

        const targetOrderId =
          ko?.order_id ||
          (linkedOrderId === loadOrderId ? loadOrderId : linkedOrderId) ||
          local?.orderId ||
          null;
        if (targetOrderId) {
          const fullOrderSelect =
            "order_type, nc_reason, customer_name, customer_phone, discount_percentage, discount_amount, promotion_code, promotion_name, tax_amount, gst_rate, prices_include_tax, gst_registration_type, buyer_gstin";
          const legacyOrderSelect =
            "order_type, nc_reason, customer_name, customer_phone, discount_percentage, discount_amount, promotion_code, promotion_name";
          let { data: order, error: orderFetchErr } = await supabase
            .from("orders")
            .select(fullOrderSelect)
            .eq("id", targetOrderId)
            .maybeSingle();
          if (orderFetchErr && isMissingOrderGstColError(orderFetchErr)) {
            ({ data: order } = await supabase
              .from("orders")
              .select(legacyOrderSelect)
              .eq("id", targetOrderId)
              .maybeSingle());
          }

          if (!isCurrentLoad()) return;
          if (order) {
            const oAny = order as any;
            if (oAny.order_type && !(ko as any)?.order_type) {
              setOrderType(oAny.order_type);
            }
            if (oAny.nc_reason) {
              setNcReason((prev) => prev || oAny.nc_reason);
            }
            applyLoadedCustomer(oAny.customer_name, oAny.customer_phone);
            if (!buyerGstinDirtyRef.current && oAny.buyer_gstin) {
              setBuyerGstin(String(oAny.buyer_gstin).trim().toUpperCase());
            }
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
              gst_registration_type: isGstMode(oAny.gst_registration_type)
                ? oAny.gst_registration_type
                : null,
              buyer_gstin: oAny.buyer_gstin
                ? String(oAny.buyer_gstin).trim().toUpperCase()
                : null,
            });
            // H-8 & H-9: Only hydrate discounts if user hasn't modified them mid-flow,
            // and never apply stored discount_percentage to BOTH appliedPromo and manualDiscountPct.
            if (!discountsDirtyRef.current) {
              const pct = parseFloat((order as any).discount_percentage) || 0;
              const amt = parseFloat((order as any).discount_amount) || 0;
              if ((order as any).promotion_code) {
                setPromoCode((order as any).promotion_code);
                setAppliedPromo({
                  name: (order as any).promotion_name || "Applied Promotion",
                  code: (order as any).promotion_code,
                  promotion_code: (order as any).promotion_code,
                  discount_percentage: pct,
                });
                setManualDiscountPct(0);
                setManualCash(0);
              } else if (pct > 0) {
                setManualDiscountPct(pct);
                setManualCash(0);
                setAppliedPromo(null);
              } else if (amt > 0) {
                setManualCash(amt);
                setManualDiscountPct(0);
                setAppliedPromo(null);
              } else {
                setManualDiscountPct(0);
                setManualCash(0);
                setAppliedPromo(null);
              }
            }
          }
        }
      } catch (e) {
        console.error("MobilePaymentDialog: load order details failed", e);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, [isOpen, orderId, linkedOrderId, isOnline]);

  // ── Sync and Reset Lifecycle ───────────────────────────────────────────────
  const prevIsOpenRef = useRef(false);
  const prevOrderKeyRef = useRef<string>("");

  useEffect(() => {
    if (!isOpen) {
      // Cancel auto-close timer if dialog is closed before it fires
      if (autoCloseTimerRef.current) {
        clearTimeout(autoCloseTimerRef.current);
        autoCloseTimerRef.current = null;
      }
      paymentAttemptRef.current += 1;
      prevIsOpenRef.current = false;
      persistedByParentRef.current = false;
      onlineSettlementRef.current = null;
      return;
    }

    const orderKey = `${orderId || ""}_${tableNumber || ""}`;
    const justOpened = !prevIsOpenRef.current;
    const switchedOrder = orderKey !== prevOrderKeyRef.current;

    if (justOpened || switchedOrder) {
      paymentAttemptRef.current += 1;
      prevIsOpenRef.current = true;
      prevOrderKeyRef.current = orderKey;
      customerNameDirtyRef.current = false;
      customerMobileDirtyRef.current = false;
      buyerGstinDirtyRef.current = false;
      discountsDirtyRef.current = false;
      persistedByParentRef.current = false;
      pendingOfflineTxnIdRef.current = null;
      onlineSettlementRef.current = null;
      lastPaymentDetailsRef.current = null;
      setLocalItems(orderItems || []);
      setCustomTotalOverride(null);
      setEditingItemIdx(null);
      setTempItemPrice("");
      setIsEditingTotal(false);
      setTempTotalInput("");
      setStep("confirm");
      setCustomerName(initialCustomerName || "");
      setCustomerMobile(initialCustomerMobile || "");
      setBuyerGstin("");
      setLoadedOrderGst(null);
      setCustomerRecord(null);
      setPromoCode("");
      setAppliedPromo(null);
      setManualDiscountPct(
        isSettledReprint && initialDiscountPercentage ? initialDiscountPercentage : 0,
      );
      setManualCash(
        isSettledReprint && initialDiscountAmount ? initialDiscountAmount : 0,
      );
      setPointsToRedeem(0);
      setNcReason("");
      setOrderType(null);
      setManualNcOverride(false);
      setSplitCash("");
      setSplitUpi("");
      setSplitCard("");
      setIsSaving(false);
      setLoyaltyPointsAwarded(null);
      setShowPrinterModal(false);
      setPendingPrintAfterConnect(false);
      hasPrintedRef.current = null;
      setShowAddItemModal(false);
      setMenuSearchQuery("");
      setCustomItemName("");
      setCustomItemPrice("");
      setCustomItemQty(1);
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [isOpen, orderId, tableNumber, initialCustomerName, initialCustomerMobile]);

  // Sync customer details whenever parent screen updates them
  useEffect(() => {
    if (initialCustomerName && !customerNameDirtyRef.current) {
      setCustomerName(initialCustomerName);
    }
  }, [initialCustomerName]);

  // Cleanup timer on component unmount
  useEffect(() => {
    return () => {
      paymentAttemptRef.current += 1;
      if (autoCloseTimerRef.current) {
        clearTimeout(autoCloseTimerRef.current);
      }
    };
  }, []);

  // ── Auto-lookup customer by phone ─────────────────────────────────────────
  const lookupCustomer = useCallback(async (phoneStr: string) => {
    if (!phoneStr) return;
    const phone = phoneStr.trim();
    if (phone.length < 10) return;
    setIsLookingUp(true);
    try {
      let query = supabase
        .from("customers")
        .select("id, name, phone, loyalty_points, loyalty_enrolled, loyalty_tier_id")
        .eq("phone", phone);
        
      if (restaurantInfo?.id) {
        query = query.eq("restaurant_id", restaurantInfo.id);
      }
      
      const { data: customer, error } = await query.maybeSingle();
      
      if (error) {
        console.error("Customer lookup query error:", error);
      }

      if (customer) {
        setCustomerRecord(customer as CustomerRecord);
        if (!customerName && !customerNameDirtyRef.current && customer.name) {
          setCustomerName(customer.name);
        }
        if (customer.loyalty_enrolled && (customer.loyalty_points ?? 0) > 0) {
          toast({
            title: `Welcome back, ${customer.name}! 🎉`,
            description: `You have ${customer.loyalty_points} loyalty points (≈ ${currencySymbol}${(customer.loyalty_points * pointsValue).toFixed(2)})`,
          });
        }
      } else {
        setCustomerRecord(null);
      }
    } catch (e) {
      console.error("Customer lookup failed:", e);
    } finally {
      setIsLookingUp(false);
    }
  }, [customerName, toast, currencySymbol, pointsValue, restaurantInfo?.id]);

  const handlePhoneBlur = useCallback(() => lookupCustomer(customerMobile), [lookupCustomer, customerMobile]);

  useEffect(() => {
    if (initialCustomerMobile && !customerMobileDirtyRef.current) {
      setCustomerMobile(initialCustomerMobile);
      lookupCustomer(initialCustomerMobile);
    }
  }, [initialCustomerMobile, lookupCustomer]);

  useEffect(() => {
    const phone = customerMobile.trim();
    if (phone.length >= 10) {
      lookupCustomer(customerMobile);
    } else if (phone.length < 10 && customerRecord) {
      // Clear customer record if they start deleting the phone number
      setCustomerRecord(null);
      if (!customerNameDirtyRef.current) {
        setCustomerName("");
      }
    }
  }, [customerMobile, lookupCustomer]);


  // ── Invalidate queries helper ─────────────────────────────────────────────
  const invalidateQueries = useCallback(() => {
    queryClient.invalidateQueries({ queryKey: ["all-orders"] });
    queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
    queryClient.invalidateQueries({ queryKey: ["qs-active-orders"] });
    queryClient.invalidateQueries({ queryKey: ["active-orders"] });
    queryClient.invalidateQueries({ queryKey: ["kitchen-orders"] });
    queryClient.invalidateQueries({ queryKey: ["orders"] });
    queryClient.invalidateQueries({ queryKey: ["dashboard-orders"] });
    queryClient.invalidateQueries({ queryKey: ["qsr-tables"] });
  }, [queryClient]);

  // ── Apply promo ───────────────────────────────────────────────────────────
  const handleApplyPromo = useCallback(async (code?: string) => {
    const codeToUse = (code ?? promoCode).trim();
    if (!codeToUse) {
      toast({ title: "Enter promo code", variant: "destructive" });
      return;
    }
    try {
      const { data, error } = await supabase.functions.invoke("validate-promo-code", {
        body: { code: codeToUse, orderSubtotal: subtotal, restaurantId: restaurantInfo?.id },
      });
      if (error) throw error;
      if (data.valid && data.promotion) {
        discountsDirtyRef.current = true;
        setPromoCode(codeToUse);
        setAppliedPromo(data.promotion);
        toast({ title: `${data.promotion.name} applied ✓` });
      } else {
        toast({ title: "Invalid code", description: data.error, variant: "destructive" });
      }
    } catch {
      toast({ title: "Validation error", variant: "destructive" });
    }
  }, [promoCode, subtotal, restaurantInfo, toast]);

  // ── Mark order as payment pending (when printing or sending bill before payment) ──
  const handleMarkPaymentPending = useCallback(async () => {
    if (!orderId || isSettledReprint) return;
    const pendingTotal = isNcMode ? 0 : finalTotal;
    const pendingTaxAmount = isNcMode ? 0 : isRegularGst ? activeBillTax.tax : 0;
    const pendingGstRate = isNcMode ? 0 : isRegularGst ? gstConfig.defaultGstRate : 0;
    const pendingRegType: GstRegistrationType = isNcMode
      ? "none"
      : gstConfig.registrationType;
    const pendingBuyerGstin =
      !isNcMode && isRegularGst ? (validBuyerGstin ?? null) : null;
    const shouldWriteBuyerGstin =
      !isNcMode &&
      isRegularGst &&
      (buyerGstinDirtyRef.current || Boolean(validBuyerGstin));
    const isOffline = !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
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
              tax_amount: pendingTaxAmount,
              gst_rate: pendingGstRate,
              prices_include_tax: gstConfig.pricesIncludeTax,
              gst_registration_type: pendingRegType,
              ...(shouldWriteBuyerGstin && { buyer_gstin: pendingBuyerGstin }),
              ...(customerName.trim() && { customerName: customerName.trim() }),
              ...(customerMobile.trim() && { customerPhone: customerMobile.trim() }),
              updatedAt: new Date().toISOString(),
            }
          : null;
      await commitLocalOrderAndWritesAtomic(nextMirror as any, [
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
      let targetOrderId: string | null = linkedOrderId ?? orderId;
      if (!(linkedOrderId && linkedOrderId !== orderId)) {
        const { data: ko, error: koErr } = await supabase
          .from("kitchen_orders")
          .select("order_id")
          .eq("id", orderId)
          .maybeSingle();

        if (koErr) throw koErr;
        targetOrderId = ko?.order_id ?? linkedOrderId ?? orderId;
      }
      if (!targetOrderId) return;

      // Only set payment_status to pending if not already paid
      const { data: existingOrder, error: fetchErr } = await supabase
        .from("orders")
        .select("payment_status")
        .eq("id", targetOrderId)
        .maybeSingle();

      if (fetchErr) throw fetchErr;

      const isAlreadyPaid = existingOrder?.payment_status === "paid" || step === "success";

      const updatePayload: Record<string, any> = {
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
        console.error("[MobilePaymentDialog] handleMarkPaymentPending error:", updateErr);
        throw updateErr;
      }

      queryClient.invalidateQueries({ queryKey: ["active-kitchen-orders"] });
      queryClient.invalidateQueries({ queryKey: ["orders"] });
    } catch (err) {
      console.warn("[MobilePaymentDialog] handleMarkPaymentPending error:", err);
      throw err;
    }
  }, [orderId, linkedOrderId, isSettledReprint, isOnline, customerName, customerMobile, step, isNcMode, isRegularGst, finalTotal, activeBillTax.tax, gstConfig.defaultGstRate, gstConfig.pricesIncludeTax, gstConfig.registrationType, validBuyerGstin, queryClient]);

  // ── Print bill ────────────────────────────────────────────────────────────
  const isPrintingRef = useRef(false);
  
  const handlePrint = useCallback(async () => {
    if (isPrintingRef.current) return;
    
    const connected = nativePrinterBridge.getStatus().connected || thermalPrinterService.isConnected();
    if (!connected) {
      setPendingPrintAfterConnect(true);
      setShowPrinterModal(true);
      return;
    }
    
    isPrintingRef.current = true;
    setIsPrinting(true);
    try {
      const snapshot = step === "success" ? lastPaymentDetailsRef.current : null;
      const printItems = snapshot?.items || localItems;
      const printSubtotal = snapshot?.subtotal ?? subtotal;
      const printDiscount = snapshot?.discountAmount ?? totalDiscount;
      const printTotal =
        isSettledReprint && initialTotal !== undefined
          ? initialTotal
          : (snapshot?.total ?? finalTotal);

      // Resolve restaurant metadata: live/IDB query > tenant-scoped localStorage cache > fallback
      const scope = activeRestaurantId || "";
      const cachedName = (scope ? localStorage.getItem(`cached_restaurant_name_${scope}`) : null) || "";
      const cachedAddress = (scope ? localStorage.getItem(`cached_restaurant_address_${scope}`) : null) || "";
      const cachedPhone = (scope ? localStorage.getItem(`cached_restaurant_phone_${scope}`) : null) || "";
      const cachedGstin = (scope ? localStorage.getItem(`cached_restaurant_gstin_${scope}`) : null) || "";
      const cachedUpiId = (scope ? localStorage.getItem(`cached_restaurant_upi_id_${scope}`) : null) || "";

      const rName = restaurantInfo?.name || cachedName || "Restaurant";
      const rAddress = restaurantInfo?.address || cachedAddress || undefined;
      const rPhone = restaurantInfo?.phone || cachedPhone || undefined;
      const round2 = (v: number) => Math.round((v + Number.EPSILON) * 100) / 100;
      const rawGstin = gstConfig.gstin || cachedGstin || "";
      const upiId = (paymentSettings as any)?.upi_id || (restaurantInfo as any)?.upi_id || cachedUpiId || undefined;
      let printMode: GstRegistrationType = isNcMode
        ? "none"
        : gstConfig.registrationType;
      let printGstRate = printMode === "regular" ? gstConfig.defaultGstRate : 0;
      let printBuyerGstin = validBuyerGstin;
      let printTax = activeBillTax;

      if (isNcMode) {
        printTax = calculateBillTax({
          amount: 0,
          rate: 0,
          inclusive: true,
          registrationType: "none",
        });
      } else if (snapshot && snapshot.tax_amount !== undefined) {
        printMode = isGstMode(snapshot.gst_registration_type)
          ? snapshot.gst_registration_type
          : snapshot.tax_amount > 0
          ? "regular"
          : gstConfig.registrationType;
        printGstRate =
          printMode === "regular"
            ? snapshot.gst_rate ?? gstConfig.defaultGstRate
            : 0;
        const snapTax = printMode === "regular" ? Math.max(0, snapshot.tax_amount) : 0;
        const snapCgst = round2(snapTax / 2);
        const snapSgst = round2(Math.max(0, snapTax - snapCgst));
        printTax = {
          taxable: round2(Math.max(0, printTotal - snapTax)),
          tax: snapTax,
          cgst: snapCgst,
          sgst: snapSgst,
          total: printTotal,
        };
        printBuyerGstin =
          printMode === "regular" && isMeaningfulGstin(snapshot.buyer_gstin)
            ? snapshot.buyer_gstin!.trim().toUpperCase()
            : validBuyerGstin;
      } else if (isSettledReprint && loadedOrderGst) {
        const savedTax =
          loadedOrderGst.tax_amount !== null &&
          loadedOrderGst.tax_amount !== undefined &&
          Number.isFinite(loadedOrderGst.tax_amount)
            ? Math.max(0, loadedOrderGst.tax_amount)
            : null;
        printMode = isGstMode(loadedOrderGst.gst_registration_type)
          ? loadedOrderGst.gst_registration_type
          : savedTax !== null && savedTax > 0
          ? "regular"
          : gstConfig.registrationType;
        if (printMode === "regular") {
          if (savedTax !== null) {
            const savedCgst = round2(savedTax / 2);
            const savedSgst = round2(Math.max(0, savedTax - savedCgst));
            printGstRate =
              loadedOrderGst.gst_rate && loadedOrderGst.gst_rate > 0
                ? loadedOrderGst.gst_rate
                : savedTax > 0 && printTotal - savedTax > 0
                ? snapGstRate((savedTax / (printTotal - savedTax)) * 100)
                : gstConfig.defaultGstRate;
            printTax = {
              taxable: round2(Math.max(0, printTotal - savedTax)),
              tax: savedTax,
              cgst: savedCgst,
              sgst: savedSgst,
              total: printTotal,
            };
          } else {
            printGstRate =
              loadedOrderGst.gst_rate && loadedOrderGst.gst_rate > 0
                ? loadedOrderGst.gst_rate
                : gstConfig.defaultGstRate;
            printTax = calculateBillTax({
              amount: printTotal,
              rate: printGstRate,
              inclusive: true,
              registrationType: "regular",
            });
          }
          printBuyerGstin =
            validBuyerGstin ||
            (isMeaningfulGstin(loadedOrderGst.buyer_gstin)
              ? loadedOrderGst.buyer_gstin!.trim().toUpperCase()
              : undefined);
        } else {
          printGstRate = 0;
          printBuyerGstin = undefined;
          printTax = calculateBillTax({
            amount: printTotal,
            rate: 0,
            inclusive: true,
            registrationType: printMode,
          });
        }
      } else if (
        (isSettledReprint && initialTotal !== undefined) ||
        step === "success" ||
        customTotalOverride !== null
      ) {
        printTax = calculateBillTax({
          amount: printTotal,
          rate: isRegularGst ? gstConfig.defaultGstRate : 0,
          inclusive: true,
          registrationType: gstConfig.registrationType,
        });
      }

      const rGstin =
        printMode !== "none" && isMeaningfulGstin(rawGstin)
          ? rawGstin.trim().toUpperCase()
          : undefined;
      const printDocTitle = getDocumentTitle(printMode);

      const billSignature = JSON.stringify({
        items: printItems.map((i) => [i.name, i.quantity, getItemUnitPrice(i)]),
        subtotal: printSubtotal,
        discount: printDiscount,
        cgst: printTax.cgst,
        sgst: printTax.sgst,
        total: printTotal,
        customerName,
        customerMobile,
        buyerGstin: printBuyerGstin || "",
        tableNumber,
      });

      const shouldPrint = hasPrintedRef.current !== billSignature;
      const receiptData = {
        restaurantName: rName,
        address: rAddress,
        phone: rPhone,
        gstin: rGstin,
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
        items: printItems.map((i) => ({
          ...i,
          price: getItemUnitPrice(i),
        })),
        subtotal: printSubtotal,
        cgst: printTax.cgst,
        sgst: printTax.sgst,
        discount: printDiscount,
        netAmount: printTotal,
        currencySymbol,
        upiId,
      };

      const markPendingPromise = step !== "success" ? handleMarkPaymentPending() : null;

      if (shouldPrint) {
        hasPrintedRef.current = billSignature;
        // Fire-and-forget Bluetooth/thermal print so UI closes immediately without stalling 2–6s
        void thermalPrinterService
          .printReceipt(receiptData)
          .catch((printErr: any) => {
            hasPrintedRef.current = "";
            toast({ title: "Print failed", description: printErr?.message, variant: "destructive" });
          })
          .finally(() => {
            isPrintingRef.current = false;
            setIsPrinting(false);
          });
      }

      if (markPendingPromise) {
        await markPendingPromise;
        toast({ title: "Bill printed ✓" });
        onClose();
      } else {
        toast({ title: "Receipt printing..." });
      }
      if (!shouldPrint) {
        isPrintingRef.current = false;
        setIsPrinting(false);
      }
    } catch (err: any) {
      isPrintingRef.current = false;
      setIsPrinting(false);
      toast({ title: "Print failed", description: err?.message, variant: "destructive" });
    }
  }, [activeRestaurantId, restaurantInfo, paymentSettings, tableNumber, customerName, customerMobile, serverName, localItems, getItemUnitPrice, subtotal, totalDiscount, finalTotal, currencySymbol, step, isNcMode, isSettledReprint, initialTotal, customTotalOverride, gstConfig, isRegularGst, activeBillTax, validBuyerGstin, loadedOrderGst, handleMarkPaymentPending, onClose, toast]);

  // ── After printer connects inline ─────────────────────────────────────────
  const handlePrinterConnected = useCallback(async () => {
    setShowPrinterModal(false);
    toast({ title: "Printer connected ✓" });
    if (pendingPrintAfterConnect) {
      setPendingPrintAfterConnect(false);
      await handlePrint();
    }
  }, [pendingPrintAfterConnect, handlePrint, toast]);

  const handleSendWhatsApp = useCallback(async () => {
    if (!customerMobile) {
      toast({ title: "Enter customer mobile number", variant: "destructive" });
      return;
    }
    if (!restaurantInfo) {
      toast({ title: "Restaurant data loading...", description: "Please try again in a few seconds", variant: "destructive" });
      return;
    }
    setIsSendingWA(true);
    try {
      const snapshot = step === "success" ? lastPaymentDetailsRef.current : null;
      const waItems = snapshot?.items || localItems;
      const waSubtotal = snapshot?.subtotal ?? subtotal;
      const waDiscount = snapshot?.discountAmount ?? totalDiscount;
      const waTotal = snapshot?.total ?? finalTotal;
      const round2 = (v: number) => Math.round((v + Number.EPSILON) * 100) / 100;
      let waMode: GstRegistrationType = isNcMode ? "none" : gstConfig.registrationType;
      let waRate = waMode === "regular" ? gstConfig.defaultGstRate : 0;
      let waBuyerGstin = validBuyerGstin;
      let waTax = calculateBillTax({
        amount: waTotal,
        rate: waRate,
        inclusive: true,
        registrationType: waMode,
      });
      if (!isNcMode && snapshot && snapshot.tax_amount !== undefined) {
        waMode = isGstMode(snapshot.gst_registration_type)
          ? snapshot.gst_registration_type
          : snapshot.tax_amount > 0
          ? "regular"
          : gstConfig.registrationType;
        waRate = waMode === "regular" ? snapshot.gst_rate ?? gstConfig.defaultGstRate : 0;
        const snapTax = waMode === "regular" ? Math.max(0, snapshot.tax_amount) : 0;
        const snapCgst = round2(snapTax / 2);
        waTax = {
          taxable: round2(Math.max(0, waTotal - snapTax)),
          tax: snapTax,
          cgst: snapCgst,
          sgst: round2(Math.max(0, snapTax - snapCgst)),
          total: waTotal,
        };
        waBuyerGstin =
          waMode === "regular" && isMeaningfulGstin(snapshot.buyer_gstin)
            ? snapshot.buyer_gstin!.trim().toUpperCase()
            : validBuyerGstin;
      } else if (!isNcMode && isSettledReprint && loadedOrderGst) {
        const savedTax =
          loadedOrderGst.tax_amount !== null &&
          loadedOrderGst.tax_amount !== undefined &&
          Number.isFinite(loadedOrderGst.tax_amount)
            ? Math.max(0, loadedOrderGst.tax_amount)
            : null;
        waMode = isGstMode(loadedOrderGst.gst_registration_type)
          ? loadedOrderGst.gst_registration_type
          : savedTax !== null && savedTax > 0
          ? "regular"
          : gstConfig.registrationType;
        if (waMode === "regular" && savedTax !== null) {
          const savedCgst = round2(savedTax / 2);
          waRate =
            loadedOrderGst.gst_rate && loadedOrderGst.gst_rate > 0
              ? loadedOrderGst.gst_rate
              : savedTax > 0 && waTotal - savedTax > 0
              ? snapGstRate((savedTax / (waTotal - savedTax)) * 100)
              : gstConfig.defaultGstRate;
          waTax = {
            taxable: round2(Math.max(0, waTotal - savedTax)),
            tax: savedTax,
            cgst: savedCgst,
            sgst: round2(Math.max(0, savedTax - savedCgst)),
            total: waTotal,
          };
          waBuyerGstin =
            validBuyerGstin ||
            (isMeaningfulGstin(loadedOrderGst.buyer_gstin)
              ? loadedOrderGst.buyer_gstin!.trim().toUpperCase()
              : undefined);
        } else if (waMode === "regular") {
          waRate =
            loadedOrderGst.gst_rate && loadedOrderGst.gst_rate > 0
              ? loadedOrderGst.gst_rate
              : gstConfig.defaultGstRate;
          waTax = calculateBillTax({
            amount: waTotal,
            rate: waRate,
            inclusive: true,
            registrationType: "regular",
          });
        } else {
          waRate = 0;
          waBuyerGstin = undefined;
          waTax = calculateBillTax({
            amount: waTotal,
            rate: 0,
            inclusive: true,
            registrationType: waMode,
          });
        }
      }
      const waHasVisibleGstin =
        waMode !== "none" && isMeaningfulGstin(gstConfig.gstin);
      const billUrl = await getBillUrl({
        restaurantId: restaurantInfo?.id,
        restaurantName: restaurantInfo?.name || "Restaurant",
        restaurantAddress: restaurantInfo?.address,
        restaurantPhone: restaurantInfo?.phone,
        gstin: waHasVisibleGstin ? gstConfig.gstin : undefined,
        documentTitle: getDocumentTitle(waMode),
        gstRegistrationType: waMode,
        gstRate: waMode === "regular" ? waRate : 0,
        buyerGstin: waBuyerGstin,
        cgst: waTax.cgst,
        sgst: waTax.sgst,
        logoUrl: (restaurantInfo as any)?.logo_url || ((restaurantInfo as any)?.id ? localStorage.getItem(`restaurant_logo_url_${(restaurantInfo as any).id}`) : null) || undefined,
        items: waItems.map((i) => ({ name: i.name, quantity: i.quantity, price: getItemUnitPrice(i) })),
        subtotal: waSubtotal,
        total: waTotal,
        discount: waDiscount > 0 ? waDiscount : undefined,
        tableNumber: tableNumber || undefined,
        customerName: customerName || undefined,
        orderDate: new Date().toLocaleString("en-IN"),
        currencySymbol,
      } as any);

      const billUrlSuffix = billUrl ? billUrl.split("/bill/").pop() ?? billUrl : undefined;
      const formattedAmount = `Rs.${waTotal.toFixed(2)}`;
      const now = new Date();
      const formattedDate = `${now.toLocaleDateString("en-IN")} ${now.toLocaleTimeString("en-IN", { hour: "2-digit", minute: "2-digit", hour12: false })}`;
      const cleanPhone = customerMobile.replace(/[\+\-\s]/g, "");
      const phoneWithCountryCode = cleanPhone.length === 10 ? "91" + cleanPhone : cleanPhone;

      const igHandle = ((restaurantInfo as any)?.social_media as any)?.instagram_url?.replace(/^https?:\/\/(www\.)?instagram\.com\//, "").replace(/\/$/, "") || "";
      const googleReviewUrl = ((restaurantInfo as any)?.social_media as any)?.google_review_url || "";
      const contactNumber = (restaurantInfo as any)?.phone || "-";

      const { templateName, variables, buttons } = resolveInvoiceTemplate({
        customerName: customerName || "Customer",
        restaurantName: restaurantInfo?.name || "Restaurant",
        amount: formattedAmount,
        billDate: formattedDate,
        billUrlSuffix: billUrlSuffix || "pending",
        igHandle,
        googleReviewUrl,
        contactNumber,
      });

      const { data: waResp, error: waErr } = await supabase.functions.invoke("send-whatsapp-unified", {
        body: { phoneNumber: phoneWithCountryCode, restaurantId: restaurantInfo?.id, templateName, variables, buttons },
      });

      // Log full response for diagnostics
      console.log("[WhatsApp] Response:", JSON.stringify(waResp));
      if (waErr) console.error("[WhatsApp] Edge function error:", waErr);

      if (waErr || !waResp?.success) {
        const errMsg = waErr?.message
          || waResp?.error
          || (waResp?.details?.error?.message ? `Meta: ${waResp.details.error.message}` : null)
          || "WhatsApp API failure. Check console for details.";
        throw new Error(errMsg);
      }
      await handleMarkPaymentPending();
      toast({ title: "Bill sent via WhatsApp ✓", description: `Sent to ${customerMobile}` });
    } catch (err: any) {
      console.error("[WhatsApp] Sending error:", err);
      toast({
        title: "WhatsApp Failed",
        description: err?.message || "Unknown error. Check browser console for details.",
        variant: "destructive",
        // Show longer so staff can read the actual reason
        duration: 8000,
      });
    } finally {
      setIsSendingWA(false);
    }
  }, [customerMobile, customerName, restaurantInfo, localItems, getItemUnitPrice, subtotal, finalTotal, totalDiscount, tableNumber, currencySymbol, step, isNcMode, isSettledReprint, loadedOrderGst, gstConfig, isRegularGst, validBuyerGstin, getBillUrl, handleMarkPaymentPending, toast]);

  // ── Native share sheet ────────────────────────────────────────────────────
  const handleNativeShare = useCallback(async () => {
    if (!navigator.share) {
      toast({ title: "Share not available on this device", variant: "destructive" });
      return;
    }
    try {
      const snapshot = step === "success" ? lastPaymentDetailsRef.current : null;
      const shareItems = snapshot?.items || localItems;
      const shareDiscount = snapshot?.discountAmount ?? totalDiscount;
      const shareTotal = snapshot?.total ?? finalTotal;
      const text = [
        `*${restaurantInfo?.name || "Restaurant"} — Bill*`,
        tableNumber ? `Table: ${tableNumber}` : "",
        customerName ? `Customer: ${customerName}` : "",
        "",
        ...shareItems.map((i) => `${i.name} ×${i.quantity} — ${currencySymbol}${(getItemUnitPrice(i) * i.quantity).toFixed(2)}`),
        "",
        shareDiscount > 0 ? `Discount: -${currencySymbol}${shareDiscount.toFixed(2)}` : "",
        `*Total: ${currencySymbol}${shareTotal.toFixed(2)}*`,
      ].filter(Boolean).join("\n");

      await navigator.share({ title: "Bill", text });
    } catch (e: any) {
      if (e?.name !== "AbortError") {
        toast({ title: "Share failed", description: e?.message, variant: "destructive" });
      }
    }
  }, [restaurantInfo, tableNumber, customerName, localItems, getItemUnitPrice, currencySymbol, totalDiscount, finalTotal, toast]);

  // ── Core payment processing ───────────────────────────────────────────────
  const processPayment = useCallback(async (
    paymentMethod: string,
    splitData?: Array<{ method: string; amount: number }>
  ) => {
    if (isSettledReprint) {
      toast({ title: "Order already settled" });
      return;
    }
    const attemptId = ++paymentAttemptRef.current; // H-7: scope attempt flags
    persistedByParentRef.current = false;
    setIsSaving(true);
    try {
      const restaurantId = activeRestaurantId;
      const isOffline =
        !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
      const effectiveIsNC = isNcMode || paymentMethod === "nc";

      if (effectiveIsNC && !ncReason.trim()) {
        toast({
          title: "Select NC Reason",
          description: "Please select a reason for this non-chargeable order.",
          variant: "destructive",
        });
        setManualNcOverride(true);
        setStep("confirm");
        setIsSaving(false);
        return;
      }

      if (!effectiveIsNC && buyerGstinInvalid) {
        toast({
          title: "Invalid Buyer GSTIN",
          description: "Enter a valid 15-character GSTIN or leave it blank.",
          variant: "destructive",
        });
        setIsSaving(false);
        return;
      }

      const finalPaymentMethod = effectiveIsNC ? "nc" : paymentMethod;
      const finalPaymentStatus = effectiveIsNC
        ? "nc"
        : paymentMethod === "pay_later"
        ? "pending"
        : "paid";
      const finalTotalAmount = effectiveIsNC ? 0 : finalTotal;
      const finalTaxAmount = effectiveIsNC ? 0 : isRegularGst ? activeBillTax.tax : 0;
      const effectiveGstRate = effectiveIsNC
        ? 0
        : isRegularGst
        ? gstConfig.defaultGstRate
        : 0;
      const effectiveGstRegistrationType: GstRegistrationType = effectiveIsNC
        ? "none"
        : gstConfig.registrationType;
      const effectivePricesIncludeTax = gstConfig.pricesIncludeTax;
      const effectiveBuyerGstin =
        !effectiveIsNC && isRegularGst ? (validBuyerGstin ?? null) : null;
      const shouldPersistBuyerGstin =
        !effectiveIsNC &&
        isRegularGst &&
        (buyerGstinDirtyRef.current || Boolean(validBuyerGstin));

      const effectiveDiscountPct = subtotal > 0 && totalDiscount > 0
        ? Math.round((totalDiscount / subtotal) * 100) : 0;

      const discountParts: string[] = [];
      if (manualDiscountPct > 0) discountParts.push(`${manualDiscountPct}%`);
      if (manualCash > 0) discountParts.push(`₹${manualCash}`);
      if (appliedPromo) discountParts.push(appliedPromo.name || "Promo");
      if (loyaltyDiscount > 0) discountParts.push(`${pointsToRedeem} pts`);
      const discountNotes = discountParts.join(" + ");

      const finalDiscountAmount = effectiveIsNC ? subtotal : totalDiscount;
      const finalDiscountPct = effectiveIsNC ? 100 : effectiveDiscountPct;
      const finalDiscountNotes = effectiveIsNC
        ? discountNotes
          ? `Non-Chargeable (100% off) — ${discountNotes}`
          : "Non-Chargeable (100% off)"
        : discountNotes || undefined;
      const trimmedNcReason = ncReason.trim();

      // Use cached authUser directly so checkout never stalls on a session refresh network call
      const user = authUser;

      const serializedItems = localItems.map((i) => ({
        id: i.id || crypto.randomUUID(),
        name: i.name,
        quantity: i.quantity,
        price: getItemUnitPrice(i),
        menuItemId: i.menuItemId,
        ...(i.customPrice !== undefined && { customPrice: i.customPrice }),
        ...(i.notes && { notes: i.notes }),
        ...(i.modifiers && { modifiers: i.modifiers }),
      }));

      const formattedOrderItems = localItems.map((i) =>
        formatOrderItemString(i.quantity, i.name, getItemUnitPrice(i), i.notes),
      );

      const resultDetails: ExtendedPaymentSuccessDetails = {
        method: finalPaymentMethod,
        paymentStatus: finalPaymentStatus,
        total: finalTotalAmount,
        subtotal,
        tax_amount: finalTaxAmount,
        gst_rate: effectiveGstRate,
        gst_registration_type: effectiveGstRegistrationType,
        prices_include_tax: effectivePricesIncludeTax,
        buyer_gstin: effectiveBuyerGstin,
        discountAmount: finalDiscountAmount,
        discountPercentage: finalDiscountPct,
        discountNotes: finalDiscountNotes,
        ncReason: effectiveIsNC ? trimmedNcReason || undefined : undefined,
        splitPayments: splitData,
        customerName: customerName.trim() || undefined,
        customerMobile: customerMobile.trim() || undefined,
        items: serializedItems as any,
        offlineQueued: isOffline,
        ...(pointsToRedeem > 0 && {
          loyaltyPointsRedeemed: pointsToRedeem,
          loyaltyCustomerId: customerRecord?.id,
          loyaltyDiscountAmount: loyaltyDiscount,
        }),
      };

      if (isOffline) {
        const nowIso = new Date().toISOString();

        if (orderId) {
          const localExisting = await getLocalOrderByAnyId(orderId);
          if (attemptId !== paymentAttemptRef.current) return;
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

          const offlineWrites: Array<{
            type: "kitchen_order" | "order" | "pos_transaction" | "loyalty_redemption";
            operation: "insert" | "update";
            payload: Record<string, unknown>;
          }> = [];

          if (kitchenTargetId) {
            offlineWrites.push({
              type: "kitchen_order",
              operation: "update",
              payload: {
                id: kitchenTargetId,
                status: "completed",
                bumped_at: nowIso,
                items: serializedItems,
                ...(customerName.trim() && { customer_name: customerName.trim() }),
                ...(customerMobile && { customer_phone: customerMobile }),
                ...(effectiveIsNC && {
                  order_type: "nc",
                  nc_reason: trimmedNcReason,
                }),
              },
            });
          } else {
            offlineWrites.push({
              type: "kitchen_order",
              operation: "update",
              payload: {
                _updateByOrderId: orderId,
                status: "completed",
                bumped_at: nowIso,
                items: serializedItems,
                ...(customerName.trim() && { customer_name: customerName.trim() }),
                ...(customerMobile && { customer_phone: customerMobile }),
                ...(effectiveIsNC && {
                  order_type: "nc",
                  nc_reason: trimmedNcReason,
                }),
              },
            });
          }

          offlineWrites.push({
            type: "order",
            operation: "update",
            payload: {
              id: targetOrderId || orderId,
              ...(!targetOrderId && !isDirectOrderId && {
                _resolveOrderIdFromKitchenOrderId: orderId,
              }),
              payment_status: finalPaymentStatus,
              payment_method: finalPaymentMethod,
              status: effectiveIsNC ? "nc" : "completed",
              total: finalTotalAmount,
              tax_amount: finalTaxAmount,
              gst_rate: effectiveGstRate,
              prices_include_tax: effectivePricesIncludeTax,
              gst_registration_type: effectiveGstRegistrationType,
              ...(shouldPersistBuyerGstin && {
                buyer_gstin: effectiveBuyerGstin,
              }),
              items: formattedOrderItems,
              discount_amount: finalDiscountAmount,
              discount_percentage: finalDiscountPct,
              promotion_code: effectiveIsNC
                ? null
                : appliedPromo?.promotion_code || appliedPromo?.code || null,
              promotion_name: effectiveIsNC ? null : appliedPromo?.name || null,
              ...(finalDiscountNotes && {
                discount_notes: finalDiscountNotes,
              }),
              ...(effectiveIsNC && {
                original_subtotal: subtotal,
                order_type: "non-chargeable",
                nc_reason: trimmedNcReason,
              }),
              ...(splitData && { split_payments: splitData }),
              ...(customerName.trim() && { customer_name: customerName.trim() }),
              ...(customerMobile && { customer_phone: customerMobile }),
            },
          });

          if (!effectiveIsNC && restaurantId) {
            // C-3: stable txnId across retries — keyed on orderId + method + attemptId
            const txnKey = `${orderId}|${finalPaymentMethod}`;
            const stableTxnId =
              pendingOfflineTxnIdRef.current?.key === txnKey &&
              pendingOfflineTxnIdRef.current?.attemptId === attemptId
                ? pendingOfflineTxnIdRef.current.txnId
                : (() => {
                    const id = crypto.randomUUID();
                    pendingOfflineTxnIdRef.current = { key: txnKey, attemptId, txnId: id };
                    return id;
                  })();
            offlineWrites.push({
              type: "pos_transaction",
              operation: "insert",
              payload: {
                id: stableTxnId,
                restaurant_id: restaurantId,
                order_id: targetOrderId,
                ...(!targetOrderId && !isDirectOrderId && {
                  _resolveOrderIdFromKitchenOrderId: orderId,
                }),
                kitchen_order_id: kitchenTargetId,
                amount: finalTotal,
                payment_method: finalPaymentMethod,
                status: finalPaymentMethod === "pay_later" ? "pending" : "completed",
                customer_name: customerName || null,
                customer_phone: customerMobile || null,
                staff_id: user?.id || null,
                discount_amount: totalDiscount,
                promotion_id: appliedPromo?.id || null,
                ...(splitData && { split_payments: splitData }),
                created_at: nowIso,
                updated_at: nowIso,
              },
            });
          }

          if (pointsToRedeem > 0 && (customerRecord?.id || customerMobile.trim()) && restaurantId) {
            const loyaltyId =
              pendingOfflineTxnIdRef.current?.attemptId === attemptId
                ? `${pendingOfflineTxnIdRef.current.txnId}_loyalty`
                : crypto.randomUUID();
            offlineWrites.push({
              type: "loyalty_redemption",
              operation: "insert",
              payload: {
                id: loyaltyId,
                restaurant_id: restaurantId,
                customer_id: customerRecord?.id || null,
                customer_phone: customerMobile.trim() || null,
                transaction_type: "redeem",
                source: tableNumber ? "pos" : "qsr",
                source_id: targetOrderId || null,
                ...(!targetOrderId && !isDirectOrderId && {
                  _resolveOrderIdFromKitchenOrderId: orderId,
                }),
                points_redeemed: pointsToRedeem,
                notes: `Redeemed at checkout — ${currencySymbol}${loyaltyDiscount.toFixed(2)} off`,
                created_by: user?.id || null,
              },
            });
          }

          const mirrorObj =
            restaurantId && (localExisting || !isDirectOrderId)
              ? {
                  ...(localExisting || {
                    id: kitchenTargetId || orderId,
                    orderId: targetOrderId,
                    restaurant_id: restaurantId,
                    source: tableNumber ? `QSR-Table ${tableNumber}` : "QSR-POS",
                    orderType: effectiveIsNC ? "nc" : tableNumber ? "dine_in" : "takeaway",
                    priority: "normal",
                    createdAt: nowIso,
                  }),
                  id: kitchenTargetId || orderId,
                  orderId: targetOrderId,
                  orderType: effectiveIsNC ? "nc" : (localExisting?.orderType || (tableNumber ? "dine_in" : "takeaway")),
                  status: "completed" as const,
                  items: serializedItems as any,
                  total: finalTotalAmount,
                  subtotal,
                  tax_amount: finalTaxAmount,
                  gst_rate: effectiveGstRate,
                  prices_include_tax: effectivePricesIncludeTax,
                  gst_registration_type: effectiveGstRegistrationType,
                  ...(shouldPersistBuyerGstin && {
                    buyer_gstin: effectiveBuyerGstin,
                  }),
                  discount: finalDiscountPct || finalDiscountAmount || undefined,
                  discountType: finalDiscountPct ? ("percentage" as const) : finalDiscountAmount ? ("amount" as const) : undefined,
                  customerName: customerName.trim() || localExisting?.customerName,
                  customerPhone: customerMobile.trim() || localExisting?.customerPhone,
                  attendant: serverName || localExisting?.attendant,
                  paymentMethod: finalPaymentMethod,
                  paymentStatus: finalPaymentStatus,
                  splitPayments: splitData,
                  updatedAt: nowIso,
                  completedAt: nowIso,
                  synced: false,
                }
              : null;

          await commitLocalOrderAndWritesAtomic(mirrorObj, offlineWrites);
          if (attemptId !== paymentAttemptRef.current) return;

          onOrderUpdated?.();
          if (pendingOfflineTxnIdRef.current?.attemptId === attemptId) {
            pendingOfflineTxnIdRef.current = null;
          }
        } else {
          persistedByParentRef.current = true;
          await Promise.resolve(
            onSuccess({ ...resultDetails, deferParentClose: true }),
          );
        }
        if (attemptId !== paymentAttemptRef.current) return;

        toast({
          title: "Saved Offline ✓",
          description: "Payment queued and will sync automatically when online.",
        });
      } else {
        if (orderId) {
          const prevSettlement = onlineSettlementRef.current;
          if (!prevSettlement || prevSettlement.orderId !== orderId) {
            onlineSettlementRef.current = {
              orderId,
              attemptId,
              method: finalPaymentMethod,
              total: finalTotal,
              splitData,
              koUpdated: false,
              orderUpdated: false,
              txnInserted: false,
              txnId: crypto.randomUUID(),
            };
          } else {
            const paymentChanged =
              prevSettlement.method !== finalPaymentMethod ||
              prevSettlement.total !== finalTotal ||
              JSON.stringify(prevSettlement.splitData) !== JSON.stringify(splitData);
            if (paymentChanged) {
              prevSettlement.orderUpdated = false;
              prevSettlement.method = finalPaymentMethod;
              prevSettlement.total = finalTotal;
              prevSettlement.splitData = splitData;
            }
            prevSettlement.attemptId = attemptId;
          }
          const settlement = onlineSettlementRef.current;

          let isKitchenOrderId = false;
          let targetOrderId: string | null = linkedOrderId ?? orderId;
          if (linkedOrderId && linkedOrderId !== orderId) {
            isKitchenOrderId = true;
            targetOrderId = linkedOrderId;
          } else {
            // First try: treat orderId as a kitchen_orders.id
            const { data: ko, error: koLookupErr } = await supabase
              .from("kitchen_orders")
              .select("order_id")
              .eq("id", orderId)
              .maybeSingle();
            if (koLookupErr) throw koLookupErr;
            if (attemptId !== paymentAttemptRef.current) return;

            isKitchenOrderId = Boolean(ko);
            // orderId may be kitchen_orders.id (POS/QSR) OR orders.id (Orders Management).
            targetOrderId = ko?.order_id ?? linkedOrderId ?? orderId;
          }

          const nowPaidIso = new Date().toISOString();

          const koUpdatePromise = !settlement.koUpdated
            ? (isKitchenOrderId
                ? supabase
                    .from("kitchen_orders")
                    .update({
                      status: "completed",
                      bumped_at: nowPaidIso,
                      items: serializedItems,
                      ...(customerName.trim() && { customer_name: customerName.trim() }),
                      ...(customerMobile && { customer_phone: customerMobile }),
                      ...(effectiveIsNC && {
                        order_type: "nc",
                        nc_reason: trimmedNcReason,
                      }),
                    })
                    .eq("id", orderId)
                : supabase
                    .from("kitchen_orders")
                    .update({
                      status: "completed",
                      bumped_at: nowPaidIso,
                      items: serializedItems,
                      ...(customerName.trim() && { customer_name: customerName.trim() }),
                      ...(customerMobile && { customer_phone: customerMobile }),
                      ...(effectiveIsNC && {
                        order_type: "nc",
                        nc_reason: trimmedNcReason,
                      }),
                    })
                    .eq("order_id", orderId))
            : null;

          const orderUpdatePromise =
            targetOrderId && !settlement.orderUpdated
              ? updateOrderWithGstFallback(targetOrderId, {
                  payment_status: finalPaymentStatus,
                  payment_method: finalPaymentMethod,
                  status: effectiveIsNC ? "nc" : "completed",
                  total: finalTotalAmount,
                  tax_amount: finalTaxAmount,
                  gst_rate: effectiveGstRate,
                  prices_include_tax: effectivePricesIncludeTax,
                  gst_registration_type: effectiveGstRegistrationType,
                  ...(shouldPersistBuyerGstin && {
                    buyer_gstin: effectiveBuyerGstin,
                  }),
                  items: formattedOrderItems,
                  updated_at: nowPaidIso,
                  discount_amount: finalDiscountAmount,
                  discount_percentage: finalDiscountPct,
                  promotion_code: effectiveIsNC ? null : (appliedPromo?.promotion_code || appliedPromo?.code || null),
                  promotion_name: effectiveIsNC ? null : (appliedPromo?.name || null),
                  ...(finalDiscountNotes && { discount_notes: finalDiscountNotes }),
                  ...(effectiveIsNC && {
                    original_subtotal: subtotal,
                    order_type: "non-chargeable",
                    nc_reason: trimmedNcReason,
                  }),
                  ...(splitData && { split_payments: splitData }),
                  ...(customerName.trim() && { customer_name: customerName.trim() }),
                  ...(customerMobile && { customer_phone: customerMobile }),
                })
              : null;

          const txnInsertPromise =
            !effectiveIsNC && restaurantId && !settlement.txnInserted
              ? supabase.from("pos_transactions").insert({
                  id: settlement.txnId,
                  restaurant_id: restaurantId,
                  order_id: targetOrderId || null,
                  kitchen_order_id: isKitchenOrderId ? orderId : null,
                  amount: finalTotal,
                  payment_method: finalPaymentMethod,
                  status: finalPaymentMethod === "pay_later" ? "pending" : "completed",
                  customer_name: customerName || null,
                  customer_phone: customerMobile || null,
                  staff_id: user?.id || null,
                  discount_amount: totalDiscount,
                  promotion_id: appliedPromo?.id || null,
                  ...(splitData && { split_payments: splitData }),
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

          onOrderUpdated?.();
          pendingOfflineTxnIdRef.current = null; // C-3: clear on success

          // Fire-and-forget promo usage logging so it never blocks Payment Received screen
          if (appliedPromo && restaurantId) {
            void supabase.functions
              .invoke("log-promotion-usage", {
                body: {
                  orderId,
                  promotionId: appliedPromo.id,
                  restaurantId,
                  customerName: customerName || "Walk-in Customer",
                  customerPhone: customerMobile || null,
                  orderTotal: finalTotal,
                  discountAmount: promoDiscountAmt,
                },
              })
              .catch(console.error);
          }
          if (onlineSettlementRef.current?.attemptId === attemptId) {
            onlineSettlementRef.current = null;
          }
        } else {
          persistedByParentRef.current = true;
          await Promise.resolve(
            onSuccess({ ...resultDetails, deferParentClose: true }),
          );
          if (attemptId !== paymentAttemptRef.current) return;
        }

        // ── Background CRM sync & loyalty redemption (non-blocking) ─────────
        if (customerName.trim()) {
          void syncCustomerToCRM({
            customerName: customerName.trim(),
            customerPhone: customerMobile || undefined,
            orderTotal: finalTotal,
            orderId: orderId || undefined,
            source: tableNumber ? "pos" : "qsr",
          })
            .then((pts) => {
              if (attemptId === paymentAttemptRef.current && (pts as any)?.pointsAwarded) {
                setLoyaltyPointsAwarded((pts as any).pointsAwarded);
              }
            })
            .catch(() => null);
        }

        if (pointsToRedeem > 0 && customerRecord?.id && restaurantId) {
          void Promise.all([
            supabase.from("loyalty_transactions").insert({
              customer_id: customerRecord.id,
              restaurant_id: restaurantId,
              transaction_type: "redeem",
              points: -pointsToRedeem,
              order_id: orderId || null,
              notes: `Redeemed at checkout — ${currencySymbol}${loyaltyDiscount.toFixed(2)} off`,
            }),
            supabase
              .from("customers")
              .update({ loyalty_points: (customerRecord.loyalty_points || 0) - pointsToRedeem })
              .eq("id", customerRecord.id),
          ]).catch((err) => {
            console.warn("MobilePaymentDialog: loyalty redemption background error", err);
          });
        }
      }

      if (attemptId !== paymentAttemptRef.current) return;
      lastPaymentDetailsRef.current = resultDetails;

      invalidateQueries();

      setStep("success");

      // Auto-close after 5s — stored in ref so it can be cancelled on unmount / early close
      autoCloseTimerRef.current = setTimeout(() => {
        autoCloseTimerRef.current = null;
        if (attemptId !== paymentAttemptRef.current) return;
        if (!persistedByParentRef.current) {
          onSuccess(resultDetails);
        }
        onClose();
      }, 5000);
    } catch (err: any) {
      if (attemptId !== paymentAttemptRef.current) return;
      persistedByParentRef.current = false;
      console.error("MobilePaymentDialog: payment processing failed", err);
      toast({ title: "Payment failed", description: err?.message, variant: "destructive" });
    } finally {
      if (attemptId === paymentAttemptRef.current) {
        setIsSaving(false);
      }
    }
  }, [
    activeRestaurantId, authUser, isOnline, orderId, linkedOrderId, isNcMode,
    customerName, customerMobile, customerRecord, serverName,
    localItems, getItemUnitPrice, onOrderUpdated,
    subtotal, totalDiscount, finalTotal, manualDiscountPct, manualCash,
    isSettledReprint,
    buyerGstinInvalid, validBuyerGstin, isRegularGst, activeBillTax.tax,
    gstConfig.defaultGstRate, gstConfig.pricesIncludeTax, gstConfig.registrationType,
    appliedPromo, promoDiscountAmt, ncReason, tableNumber, pointsToRedeem, loyaltyDiscount,
    currencySymbol, syncCustomerToCRM, invalidateQueries, onSuccess, onClose, toast,
  ]);

  // ── Split payment ─────────────────────────────────────────────────────────
  const handleSplitPay = useCallback(async () => {
    const cash = parseFloat(splitCash) || 0;
    const upi = parseFloat(splitUpi) || 0;
    const card = parseFloat(splitCard) || 0;
    const splitSum = cash + upi + card;

    if (Math.abs(splitSum - finalTotal) > 1) {
      toast({
        title: "Split amounts don't match",
        description: `Total ${currencySymbol}${finalTotal.toFixed(2)} ≠ Split ${currencySymbol}${splitSum.toFixed(2)}`,
        variant: "destructive",
      });
      return;
    }

    const splitData = [
      ...(cash > 0 ? [{ method: "cash", amount: cash }] : []),
      ...(upi > 0 ? [{ method: "upi", amount: upi }] : []),
      ...(card > 0 ? [{ method: "card", amount: card }] : []),
    ];
    await processPayment("split", splitData);
  }, [splitCash, splitUpi, splitCard, finalTotal, currencySymbol, processPayment, toast]);

  // ── Collect Payment click — moves to payment method selection (no auto-print) ──
  const handleCollectPayment = useCallback(() => {
    if (isNcMode && !ncReason.trim()) {
      toast({
        title: "Select NC Reason",
        description: "Please select a reason for this non-chargeable order.",
        variant: "destructive",
      });
      return;
    }
    setStep("method");
  }, [isNcMode, ncReason, toast]);

  if (!isOpen) return null;

  // ─── Render ───────────────────────────────────────────────────────────────
  return (
    <>
      {/* Outer Solid Wrapper - z-[9999] and solid color inline style to guarantee it blocks the background */}
      <div 
        className="fixed inset-0 z-[9999] flex flex-col overflow-hidden" 
        style={{ backgroundColor: '#f8fafc' }}
      >
        
        {/* Offline indicator banner */}
        {!isOnline && (
          <div className="px-4 py-1.5 bg-amber-500 text-white text-xs font-semibold flex items-center justify-center gap-1.5 z-20 shrink-0">
            <WifiOff className="h-3.5 w-3.5" />
            <span>Offline Mode — Payment saves locally & syncs on reconnect</span>
          </div>
        )}

        {/* ─── CONFIRM STEP ──────────────────────────────────────────────── */}
        {step === "confirm" && (
          <>
            {/* Header - Solid */}
            <div className="flex items-center justify-between px-4 py-3.5 bg-white dark:bg-slate-900 border-b border-slate-200 dark:border-slate-800 shadow-sm z-10">
              <h1 className="text-base font-medium text-slate-900 dark:text-white">
                {tableNumber ? (tableNumber.toLowerCase().includes("table") ? tableNumber : `Table ${tableNumber}`) : "Checkout"}
              </h1>
              <button onClick={onClose} className="p-2 rounded-full hover:bg-slate-100 dark:hover:bg-slate-800 border border-slate-200 dark:border-slate-700 transition-colors">
                <X className="h-5 w-5 text-slate-600 dark:text-slate-400" />
              </button>
            </div>

            {/* Scrollable body */}
            <div className="flex-1 overflow-y-auto px-4 py-5" style={{ backgroundColor: '#f8fafc' }}>
              
              {/* Order Summary - Solid Card with Inline Price Edit & Add Items */}
              <div className="mb-4 relative z-10 rounded-2xl border border-blue-200 dark:border-blue-900/50 bg-white dark:bg-slate-900 shadow-md overflow-hidden">
                {/* Header with Title, Reset button & Add Item button */}
                <div className="px-4 py-2.5 bg-blue-50 dark:bg-blue-950/40 border-b border-blue-200 dark:border-blue-900/40 flex items-center justify-between">
                  <div className="flex items-center gap-2">
                    <p className="text-xs font-bold text-blue-700 dark:text-blue-300 tracking-wider uppercase">Order Summary</p>
                    <span className="text-[10px] font-semibold px-1.5 py-0.5 rounded-full bg-blue-100 dark:bg-blue-900/60 text-blue-700 dark:text-blue-300">
                      {localItems.reduce((acc, it) => acc + it.quantity, 0)} items
                    </span>
                  </div>
                  <div className="flex items-center gap-2">
                    {(customTotalOverride !== null || localItems.some((i) => i.customPrice !== undefined)) && (
                      <button
                        onClick={() => {
                          setLocalItems(orderItems);
                          setCustomTotalOverride(null);
                          toast({ title: "Reset prices to original" });
                        }}
                        className="text-[11px] font-semibold text-amber-600 dark:text-amber-400 hover:underline"
                      >
                        Reset Prices
                      </button>
                    )}
                    <button
                      onClick={() => setShowAddItemModal(true)}
                      className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-indigo-600 text-white text-xs font-semibold shadow-xs hover:bg-indigo-700 active:scale-95 transition-all"
                    >
                      <Plus className="h-3.5 w-3.5" />
                      Add Item
                    </button>
                  </div>
                </div>

                {/* Table Header: Item | Qty | Price (Edit) */}
                <div className="grid grid-cols-12 text-[10px] font-bold uppercase text-slate-500 dark:text-slate-400 px-3.5 py-1.5 bg-slate-50 dark:bg-slate-800/60 border-b border-slate-200/80 dark:border-slate-800 tracking-wider">
                  <span className="col-span-6">Item</span>
                  <span className="col-span-3 text-center">Qty</span>
                  <span className="col-span-3 text-right">Price (Edit)</span>
                </div>

                {/* Items List */}
                <div className="divide-y divide-slate-100 dark:divide-slate-800 max-h-[220px] overflow-y-auto">
                  {localItems.length === 0 ? (
                    <div className="py-6 text-center text-xs text-slate-400">
                      No items in order. Tap &quot;+ Add Item&quot; to add items.
                    </div>
                  ) : (
                    localItems.map((item, idx) => {
                      const unitPrice = getItemUnitPrice(item);
                      const isEditingThis = editingItemIdx === idx;

                      return (
                        <div key={`${item.id || idx}-${idx}`} className="grid grid-cols-12 items-center px-3.5 py-2.5 hover:bg-slate-50/80 dark:hover:bg-slate-800/40 transition-colors">
                          {/* Item name + badges */}
                          <div className="col-span-6 min-w-0 pr-1">
                            <p className="text-xs font-semibold text-slate-800 dark:text-slate-100 truncate">
                              {item.name}
                            </p>
                            <div className="flex items-center gap-1 mt-0.5 flex-wrap">
                              {item.customPrice !== undefined && (
                                <span className="text-[9px] font-bold px-1 rounded bg-amber-100 dark:bg-amber-900/40 text-amber-700 dark:text-amber-300">
                                  edited
                                </span>
                              )}
                              {(item as any).isCustomExtra && (
                                <span className="text-[9px] font-bold px-1 rounded bg-emerald-100 dark:bg-emerald-900/40 text-emerald-700 dark:text-emerald-300">
                                  extra
                                </span>
                              )}
                              <span className="text-[10px] text-slate-400 font-medium">
                                @{currencySymbol}{unitPrice.toFixed(2)}
                              </span>
                            </div>
                          </div>

                          {/* Quantity control */}
                          <div className="col-span-3 flex items-center justify-center gap-1">
                            <button
                              onClick={() => handleUpdateQuantity(idx, -1)}
                              className="h-6 w-6 rounded-md flex items-center justify-center bg-slate-100 dark:bg-slate-800 text-slate-600 dark:text-slate-300 hover:bg-slate-200 active:scale-95 transition-all"
                              title="Decrease quantity"
                            >
                              {item.quantity === 1 ? (
                                <Trash2 className="h-3 w-3 text-rose-500" />
                              ) : (
                                <Minus className="h-3 w-3" />
                              )}
                            </button>
                            <span className="text-xs font-bold text-slate-800 dark:text-slate-200 min-w-[18px] text-center">
                              {item.quantity}
                            </span>
                            <button
                              onClick={() => handleUpdateQuantity(idx, 1)}
                              className="h-6 w-6 rounded-md flex items-center justify-center bg-slate-100 dark:bg-slate-800 text-slate-600 dark:text-slate-300 hover:bg-slate-200 active:scale-95 transition-all"
                              title="Increase quantity"
                            >
                              <Plus className="h-3 w-3" />
                            </button>
                          </div>

                          {/* Price with inline edit */}
                          <div className="col-span-3 text-right">
                            {isEditingThis ? (
                              <div className="flex items-center justify-end gap-1">
                                <span className="text-[10px] font-bold text-slate-500">{currencySymbol}</span>
                                <input
                                  type="number"
                                  step="0.01"
                                  inputMode="decimal"
                                  autoFocus
                                  value={tempItemPrice}
                                  onChange={(e) => setTempItemPrice(e.target.value)}
                                  onKeyDown={(e) => {
                                    if (e.key === "Enter") {
                                      e.preventDefault();
                                      handleSaveItemPrice(idx);
                                    }
                                    if (e.key === "Escape") {
                                      setEditingItemIdx(null);
                                    }
                                  }}
                                  className="w-16 px-1.5 py-1 text-right font-bold text-xs bg-indigo-50 dark:bg-indigo-950/60 border-2 border-indigo-500 rounded-md outline-none text-slate-900 dark:text-white"
                                />
                                <button
                                  type="button"
                                  onMouseDown={(e) => e.preventDefault()}
                                  onTouchStart={(e) => {
                                    e.preventDefault();
                                    handleSaveItemPrice(idx);
                                  }}
                                  onClick={() => handleSaveItemPrice(idx)}
                                  className="p-1 bg-emerald-500 hover:bg-emerald-600 rounded-md text-white shadow-xs active:scale-90"
                                  title="Save price"
                                >
                                  <Check className="h-3.5 w-3.5" />
                                </button>
                                <button
                                  type="button"
                                  onMouseDown={(e) => e.preventDefault()}
                                  onTouchStart={(e) => {
                                    e.preventDefault();
                                    setEditingItemIdx(null);
                                  }}
                                  onClick={() => setEditingItemIdx(null)}
                                  className="p-1 bg-slate-200 dark:bg-slate-700 hover:bg-slate-300 rounded-md text-slate-700 dark:text-slate-300 active:scale-90"
                                  title="Cancel"
                                >
                                  <X className="h-3.5 w-3.5" />
                                </button>
                              </div>
                            ) : (
                              <button
                                type="button"
                                onClick={() => handleStartEditItemPrice(idx, unitPrice)}
                                className="group inline-flex items-center gap-1 font-bold text-xs text-slate-800 dark:text-slate-100 hover:text-indigo-600 dark:hover:text-indigo-400 active:scale-95 transition-transform"
                                title="Click to edit price"
                              >
                                <span>
                                  {currencySymbol}{(unitPrice * item.quantity).toFixed(2)}
                                </span>
                                <Pencil className="h-3 w-3 text-indigo-500 opacity-60 group-hover:opacity-100 transition-opacity" />
                              </button>
                            )}
                          </div>
                        </div>
                      );
                    })
                  )}
                </div>

                {/* Subtotal and Quick Add footer */}
                <div className="p-3 bg-slate-50 dark:bg-slate-850 border-t border-slate-200/80 dark:border-slate-800 flex items-center justify-between">
                  <button
                    onClick={() => setShowAddItemModal(true)}
                    className="flex items-center gap-1 text-xs font-semibold text-indigo-600 dark:text-indigo-400 hover:underline"
                  >
                    <Plus className="h-3.5 w-3.5" />
                    Add bottle, drinks or extras...
                  </button>
                  <p className="text-xs font-bold text-slate-700 dark:text-slate-300">
                    Subtotal: <span className="text-slate-900 dark:text-white">{currencySymbol}{subtotal.toFixed(2)}</span>
                  </p>
                </div>
              </div>

              {/* Customer Details - Solid Card */}
              <div className="mb-4 relative z-10 rounded-2xl border border-emerald-200 dark:border-emerald-900/50 bg-emerald-50/40 dark:bg-emerald-950/20 shadow-md p-4 flex flex-col gap-3">
                <div className="flex items-center justify-between mb-1">
                  <p className="text-xs font-medium text-emerald-700 dark:text-emerald-400 tracking-wider uppercase">Customer Details</p>
                  {isLookingUp && <Loader2 className="h-3.5 w-3.5 animate-spin text-primary" />}
                </div>

                <div className="flex items-center gap-3 bg-slate-50 dark:bg-slate-800/40 border border-slate-200/65 dark:border-slate-800 px-3.5 py-2.5 rounded-xl">
                  <User className="h-4 w-4 text-slate-400 shrink-0" />
                  <input
                    type="text"
                    value={customerName}
                    onChange={(e) => {
                      customerNameDirtyRef.current = true;
                      setCustomerName(e.target.value);
                    }}
                    placeholder="Customer Name (Optional)"
                    className="flex-1 bg-transparent text-sm font-semibold text-slate-800 dark:text-slate-100 placeholder:text-slate-400 outline-none"
                  />
                </div>

                <div className="flex items-center gap-3 bg-slate-50 dark:bg-slate-800/40 border border-slate-200/65 dark:border-slate-800 px-3.5 py-2.5 rounded-xl">
                  <Phone className="h-4 w-4 text-slate-400 shrink-0" />
                  <input
                    type="tel"
                    value={customerMobile}
                    onChange={(e) => {
                      customerMobileDirtyRef.current = true;
                      setCustomerMobile(e.target.value);
                    }}
                    onBlur={handlePhoneBlur}
                    placeholder="Mobile number (auto-lookup)"
                    className="flex-1 bg-transparent text-sm font-semibold text-slate-800 dark:text-slate-100 placeholder:text-slate-400 outline-none"
                    inputMode="numeric"
                  />
                </div>

                {isRegularGst && gstConfig.showBuyerGstinOnPos && (
                  <div className="space-y-1">
                    <div
                      className={`flex items-center gap-3 bg-slate-50 dark:bg-slate-800/40 border px-3.5 py-2.5 rounded-xl ${
                        buyerGstinInvalid
                          ? "border-rose-500"
                          : "border-slate-200/65 dark:border-slate-800"
                      }`}
                    >
                      <Tag className="h-4 w-4 text-slate-400 shrink-0" />
                      <input
                        type="text"
                        value={buyerGstin}
                        maxLength={15}
                        onChange={(e) => {
                          buyerGstinDirtyRef.current = true;
                          setBuyerGstin(e.target.value.toUpperCase());
                        }}
                        placeholder="Buyer GSTIN (Optional)"
                        className="flex-1 bg-transparent text-sm font-mono font-semibold text-slate-800 dark:text-slate-100 placeholder:text-slate-400 placeholder:font-sans outline-none uppercase"
                      />
                    </div>
                    {buyerGstinInvalid && (
                      <p className="text-[11px] font-medium text-rose-600 dark:text-rose-400 pl-1">
                        Enter a valid 15-character GSTIN or leave blank.
                      </p>
                    )}
                  </div>
                )}

                {/* Customer loyalty badge */}
                {customerRecord && (
                  <div className="flex items-start gap-2.5 rounded-xl bg-indigo-50 dark:bg-indigo-950/20 border border-indigo-100 dark:border-indigo-900/40 px-3.5 py-2.5 mt-2">
                    <Star className="h-4 w-4 text-indigo-600 dark:text-indigo-400 mt-0.5 shrink-0" />
                    <div className="flex-1 min-w-0">
                      <p className="text-xs font-medium text-indigo-900 dark:text-indigo-300 truncate">Customer: {customerRecord.name}</p>
                      {customerRecord.loyalty_enrolled && (
                        <p className="text-[11px] font-semibold text-indigo-700 dark:text-indigo-400 mt-0.5">{customerRecord.loyalty_points} pts available (≈ {currencySymbol}{(customerRecord.loyalty_points * pointsValue).toFixed(2)})</p>
                      )}
                    </div>
                  </div>
                )}
              </div>

              {/* Loyalty Redemption */}
              {customerRecord?.loyalty_enrolled && (customerRecord.loyalty_points ?? 0) > 0 && (
                <div className="mb-4 relative z-10 rounded-2xl border border-amber-200 dark:border-amber-900/50 bg-amber-50 dark:bg-amber-950/10 shadow-md overflow-hidden">
                  <div className="px-4 py-2.5 bg-amber-100/50 dark:bg-amber-950/30 border-b border-amber-200 dark:border-amber-900/40">
                    <p className="text-xs font-medium text-amber-800 dark:text-amber-400 tracking-wider uppercase flex items-center gap-1.5">
                      <Gift className="h-4 w-4" />
                      Redeem Loyalty
                    </p>
                  </div>
                  <div className="p-4 space-y-3">
                    <div className="flex items-center justify-between gap-3">
                      <div className="flex-1 min-w-0">
                        <p className="text-xs font-medium text-amber-900 dark:text-amber-300">{customerRecord.loyalty_points} pts available</p>
                        <p className="text-[11px] font-semibold text-amber-700 dark:text-amber-500 mt-0.5">Value: {currencySymbol}{(customerRecord.loyalty_points * pointsValue).toFixed(2)}</p>
                      </div>
                      <div className="flex items-center gap-1.5 shrink-0">
                        <input
                          type="number"
                          value={pointsToRedeem || ""}
                          onChange={(e) => {
                            const val = Math.max(0, Math.min(customerRecord.loyalty_points, parseInt(e.target.value) || 0));
                            setPointsToRedeem(val);
                          }}
                          placeholder="0"
                          min={0}
                          max={customerRecord.loyalty_points}
                          className="w-20 text-center rounded-xl border border-amber-200 dark:border-amber-900 bg-white dark:bg-slate-900 px-2 py-1.5 text-sm font-medium text-amber-950 dark:text-amber-100 outline-none"
                          inputMode="numeric"
                        />
                        <p className="text-xs font-semibold text-amber-800">pts</p>
                      </div>
                    </div>
                    {loyaltyDiscount > 0 && (
                      <div className="pt-2 border-t border-amber-200/50">
                        <p className="text-xs font-medium text-emerald-600 dark:text-emerald-400 flex items-center justify-between">
                          <span>Discount Applied</span>
                          <span>-{currencySymbol}{loyaltyDiscount.toFixed(2)}</span>
                        </p>
                      </div>
                    )}
                  </div>
                </div>
              )}

              {/* Discounts & Promos - Solid Card */}
              <div className="mb-4 relative z-10 rounded-2xl border border-amber-200 dark:border-amber-900/50 bg-amber-50/40 dark:bg-amber-950/20 shadow-md p-4 flex flex-col gap-4">
                <p className="text-xs font-medium text-amber-700 dark:text-amber-500 tracking-wider uppercase">Discounts & Promos</p>
                
                {/* Promo code input */}
                <div className="flex gap-2 w-full">
                  <div className="flex items-center gap-2 flex-1 min-w-0 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/80 px-3 py-2">
                    <Tag className="h-4 w-4 text-slate-400 shrink-0" />
                    <input
                      type="text"
                      value={promoCode}
                      onChange={(e) => setPromoCode(e.target.value.toUpperCase())}
                      placeholder="Promo code"
                      className="flex-1 min-w-0 bg-transparent text-sm font-medium text-slate-800 dark:text-slate-100 placeholder:text-slate-400 outline-none uppercase"
                    />
                  </div>
                  <button
                    onClick={() => handleApplyPromo()}
                    className="px-4 py-2 rounded-xl bg-indigo-600 text-white text-xs font-medium shadow hover:bg-indigo-700 active:scale-95 transition-all shrink-0"
                  >
                    Apply
                  </button>
                </div>

                {/* Quick-select promotions */}
                {activePromotions.length > 0 && !appliedPromo && (
                  <div className="flex gap-2 overflow-x-auto pb-1">
                    {activePromotions.map((p: any) => (
                      <button
                        key={p.id}
                        onClick={() => { setPromoCode(p.promotion_code); handleApplyPromo(p.promotion_code); }}
                        className="flex-shrink-0 px-3 py-1.5 rounded-lg border border-indigo-150 bg-indigo-50/50 text-indigo-700 text-xs font-medium hover:bg-indigo-100 transition-colors"
                      >
                        {p.name}
                      </button>
                    ))}
                  </div>
                )}

                {appliedPromo && (
                  <div className="flex items-center justify-between rounded-xl bg-emerald-50 dark:bg-emerald-950/20 border border-emerald-150 dark:border-emerald-900/30 px-3.5 py-2.5">
                    <div className="min-w-0">
                      <p className="text-xs font-medium text-emerald-800 dark:text-emerald-400 truncate">{appliedPromo.name}</p>
                      <p className="text-[11px] font-semibold text-emerald-600 mt-0.5">
                        {appliedPromo.discount_percentage ? `${appliedPromo.discount_percentage}% off` : `${currencySymbol}${appliedPromo.discount_amount} off`}
                      </p>
                    </div>
                    <button onClick={() => { discountsDirtyRef.current = true; setAppliedPromo(null); setPromoCode(""); }} className="text-[10px] font-medium text-rose-600 px-2 py-1 bg-rose-50 rounded-lg hover:bg-rose-100 transition-colors shrink-0">Remove</button>
                  </div>
                )}

                {/* Manual discounts fields */}
                <div className="grid grid-cols-2 gap-3 pt-1">
                  <div className="space-y-1">
                    <label className="text-[11px] font-medium text-slate-500 pl-0.5">Discount %</label>
                    <div className="relative">
                      <input
                        type="number"
                        value={manualDiscountPct || ""}
                        onChange={(e) => { discountsDirtyRef.current = true; setManualDiscountPct(Math.min(100, Math.max(0, parseFloat(e.target.value) || 0))); }}
                        placeholder="0"
                        min={0} max={100}
                        className="w-full rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/80 pl-3 pr-8 py-2 text-sm font-medium text-slate-800 dark:text-slate-100 outline-none"
                        inputMode="decimal"
                      />
                      <span className="absolute right-3 top-1/2 -translate-y-1/2 text-xs font-medium text-slate-400">%</span>
                    </div>
                  </div>
                  <div className="space-y-1">
                    <label className="text-[11px] font-medium text-slate-500 pl-0.5">Cash Off</label>
                    <div className="relative">
                      <span className="absolute left-3 top-1/2 -translate-y-1/2 text-xs font-medium text-slate-400">{currencySymbol}</span>
                      <input
                        type="number"
                        value={manualCash || ""}
                        onChange={(e) => { discountsDirtyRef.current = true; setManualCash(Math.max(0, parseFloat(e.target.value) || 0)); }}
                        placeholder="0"
                        min={0}
                        className="w-full rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/80 pl-6 pr-3 py-2 text-sm font-medium text-slate-800 dark:text-slate-100 outline-none"
                        inputMode="decimal"
                      />
                    </div>
                  </div>
                </div>
              </div>

              {/* NC reason */}
              {isNcMode && (
                <div className="rounded-2xl border border-orange-200 dark:border-orange-900 bg-orange-50 dark:bg-orange-950/20 p-4 space-y-2.5">
                  <div className="flex items-center justify-between">
                    <p className="text-xs font-medium text-orange-700 dark:text-orange-400 flex items-center gap-1.5">
                      <AlertCircle className="h-4 w-4" />
                      Non-Chargeable Reason <span className="text-rose-500">*</span>
                    </p>
                    {manualNcOverride && !isNonChargeable && (
                      <button
                        type="button"
                        onClick={() => setManualNcOverride(false)}
                        className="text-[11px] font-semibold text-orange-700 dark:text-orange-300 underline"
                      >
                        Cancel NC
                      </button>
                    )}
                  </div>
                  <div className="grid grid-cols-2 gap-2">
                    {NC_REASON_OPTIONS.map((opt) => (
                      <button
                        key={opt.value}
                        type="button"
                        onClick={() => setNcReason(opt.value)}
                        className={`rounded-xl border px-3 py-2 text-left text-xs font-semibold transition-all ${
                          ncReason === opt.value
                            ? "border-orange-500 bg-orange-100 dark:bg-orange-900/40 text-orange-800 dark:text-orange-200"
                            : "border-slate-200 dark:border-slate-700 bg-white dark:bg-slate-800 text-slate-700 dark:text-slate-200"
                        }`}
                      >
                        {opt.label.trim()}
                      </button>
                    ))}
                  </div>
                </div>
              )}

              {/* Bill summary - Solid Dark Card with Net Total Override */}
              <div className="mb-4 relative z-10 rounded-2xl bg-slate-900 dark:bg-slate-900 p-5 flex flex-col gap-2.5 shadow-lg border border-slate-800">
                <div className="flex justify-between text-xs font-semibold text-slate-300">
                  <span>Subtotal</span>
                  <span>{currencySymbol}{subtotal.toFixed(2)}</span>
                </div>
                {totalDiscount > 0 && (
                  <div className="flex justify-between text-xs font-medium text-emerald-400">
                    <span>Discount</span>
                    <span>-{currencySymbol}{totalDiscount.toFixed(2)}</span>
                  </div>
                )}
                {loyaltyDiscount > 0 && (
                  <div className="flex justify-between text-xs font-medium text-amber-400">
                    <span>Loyalty Redeem</span>
                    <span>-{currencySymbol}{loyaltyDiscount.toFixed(2)}</span>
                  </div>
                )}
                {isRegularGst && activeBillTax.tax > 0 && (
                  <div className="pt-1 space-y-1 border-t border-slate-800/80 text-[11px] text-slate-300">
                    <div className="flex justify-between">
                      <span>CGST ({(gstConfig.defaultGstRate / 2).toFixed(1)}%)</span>
                      <span>{currencySymbol}{activeBillTax.cgst.toFixed(2)}</span>
                    </div>
                    <div className="flex justify-between">
                      <span>SGST ({(gstConfig.defaultGstRate / 2).toFixed(1)}%)</span>
                      <span>{currencySymbol}{activeBillTax.sgst.toFixed(2)}</span>
                    </div>
                    <div className="text-[10px] text-slate-400">
                      {gstConfig.pricesIncludeTax && customTotalOverride === null
                        ? `Incl. ${gstConfig.defaultGstRate}% GST (${documentTitle})`
                        : customTotalOverride !== null
                        ? `Incl. ${gstConfig.defaultGstRate}% GST on custom total`
                        : `Excl. ${gstConfig.defaultGstRate}% GST added (${documentTitle})`}
                    </div>
                  </div>
                )}
                {gstConfig.registrationType === "composition" && (
                  <div className="text-[10px] text-amber-300">
                    {documentTitle} — Composition (0% tax charged)
                  </div>
                )}
                <div className="h-px bg-slate-800 my-2" />
                <div className="flex justify-between items-end text-white">
                  <div>
                    <span className="text-xs font-medium uppercase tracking-wider text-slate-400 block">
                      {isNcMode ? "Amount (NC)" : "Net Total (Tap to override)"}
                    </span>
                    {!isNcMode && (
                      <span className="text-[10px] text-indigo-300 font-medium">
                        Tap amount to type custom price
                      </span>
                    )}
                  </div>

                  <div>
                    {isNcMode ? (
                      <span className="text-2xl font-bold text-emerald-400">{currencySymbol}0.00</span>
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
                          onKeyDown={(e) => {
                            if (e.key === "Enter") handleSaveTotal();
                            if (e.key === "Escape") setIsEditingTotal(false);
                          }}
                          className="w-24 px-2 py-1 text-right font-extrabold text-xl bg-white text-slate-900 rounded-lg outline-none"
                        />
                        <button
                          type="button"
                          onMouseDown={(e) => e.preventDefault()}
                          onTouchStart={(e) => e.preventDefault()}
                          onClick={handleSaveTotal}
                          className="p-1.5 bg-emerald-500 rounded-lg text-white active:scale-90 transition-transform"
                          aria-label="Confirm total"
                        >
                          <Check className="h-4 w-4" />
                        </button>
                        <button
                          type="button"
                          onMouseDown={(e) => e.preventDefault()}
                          onTouchStart={(e) => e.preventDefault()}
                          onClick={() => setIsEditingTotal(false)}
                          className="p-1.5 bg-slate-700 hover:bg-slate-600 rounded-lg text-slate-300 active:scale-90 transition-transform"
                          aria-label="Cancel total edit"
                        >
                          <X className="h-4 w-4" />
                        </button>
                      </div>
                    ) : (
                      <button
                        onClick={handleStartEditTotal}
                        className="inline-flex items-center gap-1.5 group active:scale-95 transition-transform"
                      >
                        <span className="text-3xl font-bold leading-none text-white">
                          {currencySymbol}{finalTotal.toFixed(2)}
                        </span>
                        {!isNcMode && <Pencil className="h-4 w-4 text-indigo-400 opacity-70 group-hover:opacity-100" />}
                      </button>
                    )}
                  </div>
                </div>

                {customTotalOverride !== null && (
                  <div className="flex items-center justify-between pt-1 border-t border-slate-800 text-[11px] text-amber-400">
                    <span>Custom price override active</span>
                    <button
                      onClick={() => setCustomTotalOverride(null)}
                      className="underline hover:text-amber-300 font-semibold"
                    >
                      Reset to calculated
                    </button>
                  </div>
                )}
              </div>
            </div>

            {/* Action bar - Solid Footer */}
            <div className="px-4 pt-3.5 pb-6 bg-white dark:bg-slate-900 border-t border-slate-200 dark:border-slate-800 flex flex-col gap-3 shadow-md z-10">
              <div className="flex gap-3">
                <button
                  onClick={handlePrint}
                  disabled={isPrinting}
                  className="flex-1 flex items-center justify-center gap-2 py-3.5 rounded-xl border border-slate-200 dark:border-slate-750 bg-slate-50 dark:bg-slate-800 text-xs font-medium text-slate-700 dark:text-slate-200 hover:bg-slate-100 transition-colors disabled:opacity-50"
                >
                  {isPrinting ? <Loader2 className="h-4 w-4 animate-spin" /> : <Printer className="h-4 w-4" />}
                  {isPrinting ? "Printing..." : "Print Bill"}
                </button>

                {customerMobile && (
                  <button
                    onClick={handleSendWhatsApp}
                    disabled={isSendingWA}
                    className="flex-1 flex items-center justify-center gap-2 py-3.5 rounded-xl border border-emerald-250 bg-emerald-50 dark:bg-emerald-950/20 text-xs font-medium text-emerald-700 dark:text-emerald-400 hover:bg-emerald-100 transition-colors disabled:opacity-50"
                  >
                    {isSendingWA ? <Loader2 className="h-4 w-4 animate-spin" /> : <MessageSquare className="h-4 w-4" />}
                    {isSendingWA ? "Sending..." : "WhatsApp"}
                  </button>
                )}
              </div>

              <button
                onClick={handleCollectPayment}
                className="w-full flex items-center justify-center gap-1.5 py-4 rounded-xl bg-indigo-600 text-white text-sm font-medium shadow-md hover:bg-indigo-700 transition-all active:scale-[0.99]"
              >
                Collect Payment <ChevronRight className="h-4 w-4" />
              </button>
            </div>
          </>
        )}

        {/* ─── PAYMENT METHOD STEP ───────────────────────────────────────── */}
        {step === "method" && (
          <>
            {/* Header - Solid */}
            <div className="flex items-center gap-3 px-4 py-3.5 bg-white dark:bg-slate-900 border-b border-slate-200 dark:border-slate-800 shadow-sm z-10">
              <button onClick={() => setStep("confirm")} className="p-2 rounded-full hover:bg-slate-100 dark:hover:bg-slate-800 border border-slate-200 dark:border-slate-700 transition-colors active:scale-95">
                <ArrowLeft className="h-5 w-5 text-slate-600 dark:text-slate-400" />
              </button>
              <div className="flex-1">
                <h1 className="text-base font-medium text-slate-900 dark:text-white">Payment Method</h1>
                <p className="text-xs font-medium text-indigo-600 dark:text-indigo-400">{currencySymbol}{finalTotal.toFixed(2)} to collect</p>
              </div>
            </div>

            <div className="flex-1 overflow-y-auto px-4 py-5 space-y-3">
              {[
                { id: "cash", icon: Wallet, label: "Cash", desc: "Receive physical cash", bg: "bg-emerald-500/10 dark:bg-emerald-500/20", iconColor: "text-emerald-600 dark:text-emerald-400" },
                { id: "card", icon: CreditCard, label: "Card / POS", desc: "Debit, credit, swipe", bg: "bg-blue-500/10 dark:bg-blue-500/20", iconColor: "text-blue-600 dark:text-blue-400" },
                { id: "upi", icon: QrCode, label: "UPI / QR", desc: "GPay, PhonePe, Paytm", bg: "bg-violet-500/10 dark:bg-violet-500/20", iconColor: "text-violet-600 dark:text-violet-400" },
                { id: "split", icon: Split, label: "Split Payment", desc: "Multiple methods", bg: "bg-amber-500/10 dark:bg-amber-500/20", iconColor: "text-amber-600 dark:text-amber-400" },
                { id: "pay_later", icon: Clock, label: "Pay Later", desc: "Customer name required", bg: "bg-rose-500/10 dark:bg-rose-500/20", iconColor: "text-rose-600 dark:text-rose-400" },
              ].map(({ id, icon: Icon, label, desc, bg, iconColor }) => (
                <button
                  key={id}
                  onClick={() => {
                    if (id === "split") {
                      setSplitCash(""); setSplitUpi(""); setSplitCard("");
                      setStep("split");
                    } else if (id === "upi") {
                      setStep("qr");
                    } else if (id === "pay_later" && (!customerName.trim() || !customerMobile.trim())) {
                      toast({
                        title: "Customer Name & Phone Required",
                        description: "Please enter customer name and phone number before selecting Pay Later.",
                        variant: "destructive",
                      });
                      setStep("confirm");
                    } else {
                      processPayment(id);
                    }
                  }}
                  disabled={isSaving}
                  className="w-full flex items-center gap-4 px-4 py-3.5 rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 shadow-sm hover:bg-slate-50 dark:hover:bg-slate-850 active:scale-[0.99] transition-all disabled:opacity-50"
                >
                  <div className={`h-11 w-11 rounded-xl ${bg} flex items-center justify-center shrink-0`}>
                    <Icon className={`h-5 w-5 ${iconColor}`} />
                  </div>
                  <div className="text-left flex-1">
                    <p className="text-sm font-medium text-slate-800 dark:text-slate-100">{label}</p>
                    <p className="text-xs font-semibold text-slate-500 dark:text-slate-400 mt-0.5">{desc}</p>
                  </div>
                  {isSaving ? (
                    <Loader2 className="h-4 w-4 animate-spin text-slate-400" />
                  ) : (
                    <ChevronRight className="h-4 w-4 text-slate-400" />
                  )}
                </button>
              ))}

              <button
                onClick={() => processPayment("nc")}
                disabled={isSaving}
                className="w-full flex items-center gap-4 px-4 py-3.5 rounded-2xl border border-orange-200 dark:border-orange-900 bg-white dark:bg-slate-900 shadow-sm hover:bg-orange-50 active:scale-[0.99] transition-all disabled:opacity-50"
              >
                <div className="h-11 w-11 rounded-xl bg-orange-500/10 flex items-center justify-center shrink-0">
                  <X className="h-5 w-5 text-orange-600 dark:text-orange-400" />
                </div>
                <div className="text-left flex-1">
                  <p className="text-sm font-medium text-orange-600 dark:text-orange-400">Non-Chargeable</p>
                  <p className="text-xs font-semibold text-slate-500 mt-0.5">Mark as NC — no payment collected</p>
                </div>
                <ChevronRight className="h-4 w-4 text-slate-400" />
              </button>
            </div>
          </>
        )}

        {/* ─── UPI QR STEP ───────────────────────────────────────────────── */}
        {step === "qr" && (
          <>
            {/* Header - Solid */}
            <div className="flex items-center gap-3 px-4 py-3.5 bg-white dark:bg-slate-900 border-b border-slate-200 dark:border-slate-800 shadow-sm z-10">
              <button onClick={() => setStep("method")} className="p-2 rounded-full hover:bg-slate-100 dark:hover:bg-slate-800 border border-slate-200 dark:border-slate-700 transition-colors active:scale-95">
                <ArrowLeft className="h-5 w-5 text-slate-600 dark:text-slate-400" />
              </button>
              <div className="flex-1">
                <h1 className="text-base font-medium text-slate-900 dark:text-white">UPI / QR Payment</h1>
                <p className="text-xs font-medium text-violet-600 dark:text-violet-400">{currencySymbol}{finalTotal.toFixed(2)} to collect</p>
              </div>
            </div>

            <div className="flex-1 flex flex-col items-center justify-center px-6 gap-6">
              {qrDataUrl ? (
                <>
                  {/* QR Card - Solid */}
                  <div className="rounded-2xl border border-slate-200 dark:border-slate-850 bg-white dark:bg-slate-900 p-5 shadow-sm text-center">
                    <div className="bg-slate-50 dark:bg-slate-950 rounded-xl p-3 inline-block border border-slate-100 dark:border-slate-850">
                      <img
                        src={qrDataUrl}
                        alt="UPI QR Code"
                        width={250}
                        height={250}
                        className="block rounded-lg"
                      />
                    </div>
                  </div>

                  {/* Amount & UPI ID */}
                  <div className="text-center space-y-2">
                    <p className="text-3xl font-bold text-slate-900 dark:text-white tracking-tight">{currencySymbol}{finalTotal.toFixed(2)}</p>
                    <p className="text-xs font-medium text-slate-500 dark:text-slate-400 uppercase tracking-wider">Scan with any UPI app</p>
                    {(paymentSettings as any)?.upi_id && (
                      <p className="text-xs font-mono font-medium text-indigo-600 dark:text-indigo-400 bg-indigo-50 dark:bg-indigo-950/40 px-3 py-1.5 rounded-xl inline-block border border-indigo-100/50">{(paymentSettings as any).upi_id}</p>
                    )}
                  </div>
                </>
              ) : upiQrUrl ? (
                /* QR Generating - Solid */
                <div className="flex flex-col items-center gap-3">
                  <div className="h-48 w-48 rounded-2xl bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 flex items-center justify-center shadow">
                    <Loader2 className="h-8 w-8 animate-spin text-indigo-600" />
                  </div>
                  <p className="text-xs font-medium text-slate-500">Generating QR code...</p>
                </div>
              ) : (
                /* No UPI Configured - Solid */
                <div className="rounded-2xl border border-slate-200 dark:border-slate-850 bg-white dark:bg-slate-900 shadow-sm p-6 text-center space-y-3.5 max-w-xs">
                  <div className="h-14 w-14 rounded-full bg-orange-500/10 flex items-center justify-center mx-auto">
                    <AlertCircle className="h-7 w-7 text-orange-500" />
                  </div>
                  <p className="text-sm font-medium text-slate-900 dark:text-white">No UPI ID configured</p>
                  <p className="text-xs font-semibold text-slate-500 dark:text-slate-400 leading-relaxed">Add your UPI ID in Settings → Payment Settings to show a QR code here.</p>
                </div>
              )}
            </div>

            {/* Bottom confirm bar - Solid */}
            <div className="px-4 pt-3.5 pb-6 bg-white dark:bg-slate-900 border-t border-slate-200 dark:border-slate-800 z-10">
              <button
                onClick={() => processPayment("upi")}
                disabled={isSaving}
                className="w-full flex items-center justify-center gap-2 py-4 rounded-xl bg-indigo-600 text-white text-sm font-medium shadow-md hover:bg-indigo-700 transition-all active:scale-[0.99] disabled:opacity-50"
              >
                {isSaving ? <Loader2 className="h-4 w-4 animate-spin" /> : <Check className="h-4 w-4" />}
                {isSaving ? "Processing..." : "Customer Has Paid — Confirm"}
              </button>
            </div>
          </>
        )}

        {/* ─── SPLIT PAYMENT STEP ────────────────────────────────────────── */}
        {step === "split" && (
          <>
            {/* Header - Solid */}
            <div className="flex items-center gap-3 px-4 py-3.5 bg-white dark:bg-slate-900 border-b border-slate-200 dark:border-slate-800 shadow-sm z-10">
              <button onClick={() => setStep("method")} className="p-2 rounded-full hover:bg-slate-100 dark:hover:bg-slate-800 border border-slate-200 dark:border-slate-700 transition-colors active:scale-95">
                <ArrowLeft className="h-5 w-5 text-slate-600 dark:text-slate-400" />
              </button>
              <div>
                <h1 className="text-base font-medium text-slate-900 dark:text-white">Split Payment</h1>
                <p className="text-xs font-medium text-amber-600 dark:text-amber-400">Total: {currencySymbol}{finalTotal.toFixed(2)}</p>
              </div>
            </div>

            <div className="flex-1 overflow-y-auto px-4 py-5 space-y-4">
              {[
                { label: "Cash", state: splitCash, setter: setSplitCash, icon: Wallet, iconColor: "text-emerald-600 dark:text-emerald-400", bg: "bg-emerald-500/10" },
                { label: "UPI", state: splitUpi, setter: setSplitUpi, icon: QrCode, iconColor: "text-violet-600 dark:text-violet-400", bg: "bg-violet-500/10" },
                { label: "Card", state: splitCard, setter: setSplitCard, icon: CreditCard, iconColor: "text-blue-600 dark:text-blue-400", bg: "bg-blue-500/10" },
              ].map(({ label, state, setter, icon: Icon, iconColor, bg }) => (
                <div key={label} className="flex items-center gap-3.5 rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 shadow-sm px-4 py-3.5">
                  <div className={`h-10 w-10 rounded-xl ${bg} flex items-center justify-center shrink-0`}>
                    <Icon className={`h-5 w-5 ${iconColor}`} />
                  </div>
                  <p className="text-sm font-medium text-slate-700 dark:text-slate-200 w-12">{label}</p>
                  <div className="flex items-center gap-1.5 flex-1 min-w-0">
                    <span className="text-sm font-medium text-slate-400 shrink-0">{currencySymbol}</span>
                    <input
                      type="number"
                      value={state}
                      onChange={(e) => setter(e.target.value)}
                      placeholder="0.00"
                      min={0}
                      className="w-full min-w-0 flex-1 bg-slate-50 dark:bg-slate-800 px-3 py-2 rounded-xl text-sm font-medium text-slate-800 dark:text-slate-100 outline-none text-right placeholder:text-slate-400 border border-slate-200 dark:border-slate-700"
                      inputMode="decimal"
                    />
                  </div>
                </div>
              ))}

              {/* Running total - Solid Dark Card */}
              <div className="rounded-2xl bg-slate-900 dark:bg-slate-900 p-5 space-y-2.5 shadow-md border border-slate-850">
                <div className="flex justify-between text-xs font-semibold text-slate-350">
                  <span>Split total</span>
                  <span className={`${Math.abs((parseFloat(splitCash)||0)+(parseFloat(splitUpi)||0)+(parseFloat(splitCard)||0) - finalTotal) < 0.01 ? "text-emerald-400" : "text-white"}`}>
                    {currencySymbol}{((parseFloat(splitCash)||0)+(parseFloat(splitUpi)||0)+(parseFloat(splitCard)||0)).toFixed(2)}
                  </span>
                </div>
                <div className="h-px bg-slate-800 my-2" />
                <div className="flex justify-between text-xs font-medium text-slate-400">
                  <span>Remaining</span>
                  <span className="font-bold text-white text-base">
                    {currencySymbol}{Math.max(0, finalTotal - (parseFloat(splitCash)||0) - (parseFloat(splitUpi)||0) - (parseFloat(splitCard)||0)).toFixed(2)}
                  </span>
                </div>
              </div>
            </div>

            {/* Bottom confirm bar - Solid */}
            <div className="px-4 pt-3.5 pb-6 bg-white dark:bg-slate-900 border-t border-slate-200 dark:border-slate-800 z-10">
              <button
                onClick={handleSplitPay}
                disabled={isSaving}
                className="w-full flex items-center justify-center gap-2 py-4 rounded-xl bg-indigo-600 text-white text-sm font-medium shadow-md hover:bg-indigo-700 transition-all active:scale-[0.99] disabled:opacity-50"
              >
                {isSaving ? <Loader2 className="h-4 w-4 animate-spin" /> : <Check className="h-4 w-4" />}
                {isSaving ? "Processing..." : "Confirm Split Payment"}
              </button>
            </div>
          </>
        )}

        {/* ─── SUCCESS STEP ──────────────────────────────────────────────── */}
        {step === "success" && (
          <div className="flex-1 flex flex-col items-center justify-center px-6 text-center gap-6">
            <div className="relative">
              <div className="h-20 w-20 rounded-full bg-emerald-500 flex items-center justify-center shadow-lg">
                <Check className="h-10 w-10 text-white" strokeWidth={3} />
              </div>
            </div>

            {/* Payment info (H-14: accurate copy for pay_later and NC) */}
            <div className="space-y-1.5">
              <h1 className="text-xl font-medium text-slate-900 dark:text-white tracking-tight">
                {lastPaymentDetailsRef.current?.offlineQueued
                  ? "Saved Offline!"
                  : lastPaymentDetailsRef.current?.method === "nc"
                  ? "Marked Non-Chargeable"
                  : lastPaymentDetailsRef.current?.method === "pay_later"
                  ? "Pay Later Recorded"
                  : "Payment Received!"}
              </h1>
              <p className="text-base font-medium text-indigo-600 dark:text-indigo-400">
                {currencySymbol}{(lastPaymentDetailsRef.current?.total ?? finalTotal).toFixed(2)}{" "}
                {lastPaymentDetailsRef.current?.offlineQueued
                  ? "queued for sync"
                  : lastPaymentDetailsRef.current?.method === "nc"
                  ? "complimentary"
                  : lastPaymentDetailsRef.current?.method === "pay_later"
                  ? "pending collection"
                  : "collected"}
              </p>
              {loyaltyPointsAwarded && loyaltyPointsAwarded > 0 && (
                <div className="inline-flex items-center gap-1.5 px-3 py-1 rounded-lg bg-indigo-50 dark:bg-indigo-950/20 border border-indigo-150">
                  <Star className="h-3.5 w-3.5 text-indigo-500" />
                  <p className="text-[11px] font-medium text-indigo-600">+{loyaltyPointsAwarded} loyalty points awarded 🎉</p>
                </div>
              )}
              {pointsToRedeem > 0 && (
                <div className="inline-flex items-center gap-1.5 px-3 py-1 rounded-lg bg-amber-55 border border-amber-100">
                  <Gift className="h-3.5 w-3.5 text-amber-500" />
                  <p className="text-xs font-medium text-amber-600 dark:text-amber-400">{pointsToRedeem} pts redeemed</p>
                </div>
              )}
            </div>

            {/* Action buttons */}
            <div className="flex gap-3 w-full flex-wrap">
              <button
                onClick={handlePrint}
                disabled={isPrinting}
                className="flex-1 flex items-center justify-center gap-2 py-3.5 rounded-2xl border border-slate-200 dark:border-white/10 bg-white dark:bg-slate-900  text-sm font-medium text-slate-700 dark:text-slate-300 shadow-lg hover:bg-white dark:hover:bg-slate-800 active:scale-[0.97] transition-all min-w-[100px] disabled:opacity-50"
              >
                <Printer className="h-4 w-4" />
                {isPrinting ? "Printing..." : "Print"}
              </button>
              {customerMobile && (
                <button
                  onClick={handleSendWhatsApp}
                  disabled={isSendingWA}
                  className="flex-1 flex items-center justify-center gap-2 py-3.5 rounded-2xl border border-emerald-200 dark:border-emerald-500/20 bg-emerald-50 dark:bg-emerald-900  text-sm font-medium text-emerald-700 dark:text-emerald-400 shadow-lg hover:bg-emerald-100 dark:hover:bg-emerald-900/40 active:scale-[0.97] transition-all min-w-[100px] disabled:opacity-50"
                >
                  <MessageSquare className="h-4 w-4" />
                  {isSendingWA ? "Sending..." : "WhatsApp"}
                </button>
              )}
              {typeof navigator !== "undefined" && !!navigator.share && (
                <button
                  onClick={handleNativeShare}
                  className="flex-1 flex items-center justify-center gap-2 py-3.5 rounded-2xl border border-slate-200 dark:border-white/10 bg-white dark:bg-slate-900  text-sm font-medium text-slate-700 dark:text-slate-300 shadow-lg hover:bg-white dark:hover:bg-slate-800 active:scale-[0.97] transition-all min-w-[100px]"
                >
                  <Share2 className="h-4 w-4" />
                  Share
                </button>
              )}
            </div>

            <button
              onClick={() => {
                if (autoCloseTimerRef.current) {
                  clearTimeout(autoCloseTimerRef.current);
                  autoCloseTimerRef.current = null;
                }
                const detailsToPass = lastPaymentDetailsRef.current || {
                  method: "cash",
                  paymentStatus: "completed",
                  total: finalTotal,
                  customerName: customerName.trim() || undefined,
                  customerMobile: customerMobile.trim() || undefined,
                  items: localItems as any,
                };
                if (!persistedByParentRef.current) {
                  onSuccess(detailsToPass);
                }
                onClose();
              }}
              className="w-full py-4 rounded-2xl bg-gradient-to-r from-indigo-600 to-purple-600 text-white text-base font-bold shadow-xl shadow-indigo-600/30 dark:shadow-none hover:shadow-2xl hover:scale-[1.01] active:scale-[0.98] transition-all"
            >
              Back to POS
            </button>
          </div>
        )}
      </div>

      {/* ─── ADD ITEM MODAL / BOTTOM SHEET ───────────────────────────── */}
      {showAddItemModal && (
        <div className="fixed inset-0 z-[10000] flex items-end sm:items-center justify-center bg-black/60 backdrop-blur-xs p-0 sm:p-4">
          <div className="w-full sm:max-w-md bg-white dark:bg-slate-900 rounded-t-3xl sm:rounded-2xl border border-slate-200 dark:border-slate-800 shadow-2xl flex flex-col max-h-[85vh] overflow-hidden animate-in slide-in-from-bottom duration-200">
            {/* Modal Header */}
            <div className="px-4 py-3.5 border-b border-slate-200 dark:border-slate-800 flex items-center justify-between">
              <h2 className="text-sm font-bold text-slate-900 dark:text-white">Add Item to Bill</h2>
              <button
                onClick={() => setShowAddItemModal(false)}
                className="p-1.5 rounded-full hover:bg-slate-100 dark:hover:bg-slate-800 text-slate-500"
              >
                <X className="h-4 w-4" />
              </button>
            </div>

            {/* Tabs: From Menu vs Custom Item */}
            <div className="grid grid-cols-2 p-1.5 bg-slate-100 dark:bg-slate-800/80 mx-4 mt-3 rounded-xl gap-1">
              <button
                onClick={() => setAddItemTab("menu")}
                className={`py-2 text-xs font-semibold rounded-lg transition-all ${
                  addItemTab === "menu"
                    ? "bg-white dark:bg-slate-900 text-indigo-600 dark:text-indigo-400 shadow-xs"
                    : "text-slate-600 dark:text-slate-400"
                }`}
              >
                From Menu
              </button>
              <button
                onClick={() => setAddItemTab("custom")}
                className={`py-2 text-xs font-semibold rounded-lg transition-all ${
                  addItemTab === "custom"
                    ? "bg-white dark:bg-slate-900 text-indigo-600 dark:text-indigo-400 shadow-xs"
                    : "text-slate-600 dark:text-slate-400"
                }`}
              >
                Custom / Extra Item
              </button>
            </div>

            {/* Tab 1: Menu Items Search & Add */}
            {addItemTab === "menu" && (
              <div className="flex-1 flex flex-col overflow-hidden p-4 gap-3">
                <div className="flex items-center gap-2 px-3 py-2 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800">
                  <Search className="h-4 w-4 text-slate-400 shrink-0" />
                  <input
                    type="text"
                    value={menuSearchQuery}
                    onChange={(e) => setMenuSearchQuery(e.target.value)}
                    placeholder="Search water, drinks, dessert..."
                    className="flex-1 bg-transparent text-xs font-semibold text-slate-800 dark:text-slate-100 outline-none placeholder:text-slate-400"
                    autoFocus
                  />
                  {menuSearchQuery && (
                    <button onClick={() => setMenuSearchQuery("")} className="text-slate-400 hover:text-slate-600">
                      <X className="h-3.5 w-3.5" />
                    </button>
                  )}
                </div>

                <div className="flex-1 overflow-y-auto divide-y divide-slate-100 dark:divide-slate-800 pr-1">
                  {filteredMenuItems.length === 0 ? (
                    <div className="py-8 text-center text-xs text-slate-400">
                      No matching menu items found.
                    </div>
                  ) : (
                    filteredMenuItems.map((item: any) => (
                      <div
                        key={item.id}
                        className="py-2.5 flex items-center justify-between hover:bg-slate-50 dark:hover:bg-slate-800/40 px-2 rounded-lg transition-colors"
                      >
                        <div className="min-w-0 flex-1 pr-2">
                          <p className="text-xs font-bold text-slate-800 dark:text-slate-100 truncate">{item.name}</p>
                          <p className="text-[11px] font-semibold text-slate-500">
                            {currencySymbol}{Number(item.price).toFixed(2)}
                            {item.category && <span className="ml-1.5 text-slate-400">({item.category})</span>}
                          </p>
                        </div>
                        <button
                          onClick={() => handleAddMenuItem(item)}
                          className="px-3 py-1.5 rounded-lg bg-indigo-50 dark:bg-indigo-950/40 border border-indigo-200 dark:border-indigo-800 text-indigo-600 dark:text-indigo-400 text-xs font-bold hover:bg-indigo-100 active:scale-95 transition-all flex items-center gap-1"
                        >
                          <Plus className="h-3.5 w-3.5" />
                          Add
                        </button>
                      </div>
                    ))
                  )}
                </div>
              </div>
            )}

            {/* Tab 2: Custom / Quick Extra (e.g. Water bottle, Special Request) */}
            {addItemTab === "custom" && (
              <div className="p-4 flex flex-col gap-3">
                <div>
                  <label className="text-[11px] font-bold text-slate-600 dark:text-slate-400 uppercase tracking-wider block mb-1">
                    Item Name
                  </label>
                  <input
                    type="text"
                    value={customItemName}
                    onChange={(e) => setCustomItemName(e.target.value)}
                    placeholder="e.g. Water Bottle 1L, Cold Drink..."
                    className="w-full px-3 py-2 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-xs font-semibold text-slate-800 dark:text-slate-100 outline-none focus:border-indigo-500"
                    autoFocus
                  />
                </div>

                <div className="grid grid-cols-2 gap-3">
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 dark:text-slate-400 uppercase tracking-wider block mb-1">
                      Price ({currencySymbol})
                    </label>
                    <input
                      type="number"
                      step="0.01"
                      inputMode="decimal"
                      value={customItemPrice}
                      onChange={(e) => setCustomItemPrice(e.target.value)}
                      placeholder="0.00"
                      className="w-full px-3 py-2 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-xs font-semibold text-slate-800 dark:text-slate-100 outline-none focus:border-indigo-500"
                    />
                  </div>
                  <div>
                    <label className="text-[11px] font-bold text-slate-600 dark:text-slate-400 uppercase tracking-wider block mb-1">
                      Quantity
                    </label>
                    <div className="flex items-center gap-1 border border-slate-200 dark:border-slate-700 rounded-xl bg-slate-50 dark:bg-slate-800 px-2 py-1">
                      <button
                        onClick={() => setCustomItemQty((q) => Math.max(1, q - 1))}
                        className="h-6 w-6 rounded bg-slate-200 dark:bg-slate-700 flex items-center justify-center"
                      >
                        <Minus className="h-3 w-3" />
                      </button>
                      <input
                        type="number"
                        min={1}
                        value={customItemQty}
                        onChange={(e) => setCustomItemQty(Math.max(1, parseInt(e.target.value) || 1))}
                        className="flex-1 text-center bg-transparent font-bold text-xs text-slate-800 dark:text-slate-100 outline-none"
                      />
                      <button
                        onClick={() => setCustomItemQty((q) => q + 1)}
                        className="h-6 w-6 rounded bg-slate-200 dark:bg-slate-700 flex items-center justify-center"
                      >
                        <Plus className="h-3 w-3" />
                      </button>
                    </div>
                  </div>
                </div>

                {/* Quick suggestions chips */}
                <div>
                  <p className="text-[10px] font-bold text-slate-400 uppercase tracking-wider mb-1.5">Quick Suggestions</p>
                  <div className="flex flex-wrap gap-1.5">
                    {[
                      { name: "Water Bottle (1L)", price: "20" },
                      { name: "Soft Drink / Can", price: "40" },
                      { name: "Disposable Packaging", price: "10" },
                      { name: "Extra Dip / Sauce", price: "15" },
                    ].map((s) => (
                      <button
                        key={s.name}
                        onClick={() => {
                          setCustomItemName(s.name);
                          setCustomItemPrice(s.price);
                        }}
                        className="text-[11px] px-2.5 py-1 rounded-lg bg-slate-100 dark:bg-slate-800 text-slate-700 dark:text-slate-300 hover:bg-indigo-50 dark:hover:bg-indigo-950/40 hover:text-indigo-600 transition-colors font-medium border border-slate-200/60 dark:border-slate-700/60"
                      >
                        {s.name} ({currencySymbol}{s.price})
                      </button>
                    ))}
                  </div>
                </div>

                <button
                  onClick={handleAddCustomItem}
                  disabled={!customItemName.trim() || !customItemPrice}
                  className="mt-2 w-full py-3 rounded-xl bg-indigo-600 text-white font-bold text-xs shadow-md hover:bg-indigo-700 active:scale-95 transition-all disabled:opacity-50"
                >
                  Add Custom Item to Bill
                </button>
              </div>
            )}
          </div>
        </div>
      )}

      {/* ─── INLINE PRINTER QUICK-CONNECT MODAL ────────────────────────── */}
      {showPrinterModal && (
        <PrinterQuickConnectModal
          onConnected={handlePrinterConnected}
          onDismiss={() => { setShowPrinterModal(false); setPendingPrintAfterConnect(false); }}
        />
      )}
    </>
  );
};

export default MobilePaymentDialog;
