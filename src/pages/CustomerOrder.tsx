import { useParams } from "react-router-dom";
import { useEffect, useState, useCallback, useRef } from "react";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import {
  Loader2,
  ShoppingCart,
  CheckCircle2,
  ArrowRight,
  Receipt,
  UtensilsCrossed,
  Clock,
} from "lucide-react";
import { CartProvider, useCart, CartItem } from "@/contexts/CartContext";
import { MenuBrowser, isCategoryActiveNow } from "@/components/CustomerOrder/MenuBrowser";
import { CartDrawer } from "@/components/CustomerOrder/CartDrawer";
import { CheckoutForm } from "@/components/CustomerOrder/CheckoutForm";
import { supabase } from "@/integrations/supabase/client";
import { OrderTracker } from "@/components/CustomerOrder/OrderTracker";
import { DynamicUPIQRCode } from "@/components/CustomerOrder/DynamicUPIQRCode";
import { WelcomeScreen } from "@/components/CustomerOrder/WelcomeScreen";
import { TableServiceActions } from "@/components/CustomerOrder/TableServiceActions";
import {
  RunningBillModal,
  ActiveTableOrder,
} from "@/components/CustomerOrder/RunningBillModal";
import { ItemCustomizationSheet } from "@/components/CustomerOrder/ItemCustomizationSheet";
import { CustomerMenuItem } from "@/components/CustomerOrder/MenuItemCard";
import {
  VenueCategory,
  VenueConfig,
  VenueRestaurantInfo,
  resolveVenueTheme,
} from "@/components/CustomerOrder/venueTheme";
import {
  GuestLang,
  getGuestTranslations,
} from "@/components/CustomerOrder/venueI18n";
import { fireVenueEvent } from "@/components/CustomerOrder/venueAnalytics";
import { formatEntityLabel } from "@/components/CustomerOrder/entityLabel";

type OrderStep = "welcome" | "menu" | "checkout" | "success";

interface OrderData {
  restaurantId: string;
  entityType: string;
  entityId: string;
  entityName: string;
  token?: string;
  encodedData?: string;
  restaurantLogo?: string;
  sessionId?: string;
  qrCodeId?: string;
}

interface CustomerInfo {
  name: string;
  phone: string;
  specialInstructions?: string;
  paymentPreference?: "room_bill" | "upi";
}

const VALID_LANGS: GuestLang[] = ["en", "hi", "mr"];

function normalizeEnabledLanguages(raw?: unknown): GuestLang[] {
  if (!Array.isArray(raw)) return ["en", "hi", "mr"];
  const filtered = raw.filter(
    (code): code is GuestLang =>
      typeof code === "string" && VALID_LANGS.includes(code as GuestLang),
  );
  return filtered.length > 0 ? filtered : ["en", "hi", "mr"];
}

function mapRawMenuItem(item: any): CustomerMenuItem {
  let dietary: "veg" | "non_veg" | "egg" | undefined;
  if (item.is_veg === true) dietary = "veg";
  else if (item.is_veg === false) dietary = "non_veg";
  else if (item.is_vegetarian === true) dietary = "veg";
  else if (item.is_vegetarian === false) dietary = "non_veg";

  const tags: string[] = Array.isArray(item.dietary_tags)
    ? item.dietary_tags.filter((t: unknown): t is string => typeof t === "string")
    : [];

  const rawVariants = Array.isArray(item.variants) ? item.variants : [];
  const variants = rawVariants
    .filter((v: any) => v && v.id && v.name && v.is_available !== false)
    .map((v: any) => ({
      id: String(v.id),
      menu_item_id: v.menu_item_id ? String(v.menu_item_id) : String(item.id),
      name: String(v.name),
      price: Number(v.price) || 0,
      is_available: v.is_available !== false,
      sort_order: typeof v.sort_order === "number" ? v.sort_order : null,
    }))
    .sort((a, b) => (a.sort_order ?? 0) - (b.sort_order ?? 0));

  return {
    id: item.id,
    name: item.name,
    description: item.description || "",
    price: Number(item.price) || 0,
    category: item.category || "Other",
    image: item.image_url || undefined,
    is_available: item.is_available !== false,
    dietary,
    is_bestseller: Boolean(
      item.is_bestseller ||
        tags.some((t) => t.toLowerCase() === "bestseller"),
    ),
    is_special: Boolean(item.is_special),
    dietary_tags: tags,
    translations:
      item.translations && typeof item.translations === "object"
        ? item.translations
        : null,
    variants,
  };
}

const CustomerOrderContent = ({
  orderData,
  onServiceChargeChange,
}: {
  orderData: OrderData;
  onServiceChargeChange: (pct: number) => void;
}) => {
  const [currentStep, setCurrentStep] = useState<OrderStep>("welcome");
  const [menuItems, setMenuItems] = useState<CustomerMenuItem[]>([]);
  const [categoriesMeta, setCategoriesMeta] = useState<VenueCategory[]>([]);
  const [restaurantInfo, setRestaurantInfo] = useState<VenueRestaurantInfo>({
    id: orderData.restaurantId,
    name: "Restaurant",
    logo_url: orderData.restaurantLogo || null,
  });
  const [venueConfig, setVenueConfig] = useState<VenueConfig>({});
  const [qrCodeId, setQrCodeId] = useState<string | undefined>(orderData.qrCodeId);

  // Language state (persisted per restaurant)
  const enabledLanguages = normalizeEnabledLanguages(venueConfig.enabled_languages);
  const [lang, setLang] = useState<GuestLang>(() => {
    if (typeof window !== "undefined") {
      const saved = localStorage.getItem(`guest_lang_${orderData.restaurantId}`);
      if (saved && VALID_LANGS.includes(saved as GuestLang)) {
        return saved as GuestLang;
      }
    }
    return "en";
  });

  useEffect(() => {
    if (!enabledLanguages.includes(lang)) {
      setLang(enabledLanguages[0] || "en");
    }
  }, [enabledLanguages, lang]);

  const handleChangeLang = (nextLang: GuestLang) => {
    setLang(nextLang);
    try {
      localStorage.setItem(`guest_lang_${orderData.restaurantId}`, nextLang);
    } catch {
      // ignore storage errors
    }
  };

  const theme = resolveVenueTheme(venueConfig.theme_preset);
  const t = getGuestTranslations(lang);

  // Tracks authoritative session ID
  const [effectiveSessionId, setEffectiveSessionId] = useState<string | undefined>(
    orderData.sessionId ||
      (typeof window !== "undefined"
        ? sessionStorage.getItem(`table_session_${orderData.entityId}`) || undefined
        : undefined),
  );
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  // Modals & Sheets
  const [isCartOpen, setIsCartOpen] = useState(false);
  const [isCallWaiterOpen, setIsCallWaiterOpen] = useState(false);
  const [isRequestBillOpen, setIsRequestBillOpen] = useState(false);
  const [isViewBillOpen, setIsViewBillOpen] = useState(false);
  const [customizingItem, setCustomizingItem] = useState<CustomerMenuItem | null>(
    null,
  );
  const [editingCartItem, setEditingCartItem] = useState<CartItem | null>(null);
  const [orderNote, setOrderNote] = useState("");

  // Active Table Orders & Running Tab
  const [activeTableOrders, setActiveTableOrders] = useState<ActiveTableOrder[]>([]);
  const [activeOrdersLoaded, setActiveOrdersLoaded] = useState(false);
  const [runningTotal, setRunningTotal] = useState(0);
  const [upiPaymentData, setUpiPaymentData] = useState<{
    upiId: string;
    payeeName: string;
  } | null>(null);

  // Completed Single Order State
  const [orderId, setOrderId] = useState<string | null>(null);
  const [paymentData, setPaymentData] = useState<any>(null);
  const [placedOrderDetails, setPlacedOrderDetails] = useState<{
    items: any[];
    total: number;
  } | null>(null);
  const [lastPaymentPreference, setLastPaymentPreference] = useState<"room_bill" | "upi" | null>(
    null,
  );
  const [lastFolioLinked, setLastFolioLinked] = useState<boolean | undefined>(undefined);
  const [showUpiNow, setShowUpiNow] = useState(false);

  const isRoom = orderData.entityType === "room";
  const entityLabel = formatEntityLabel(
    orderData.entityType,
    orderData.entityName,
    t.room,
    t.table,
  );
  const savedGuestInfo = (() => {
    if (typeof window === "undefined") return { name: "", phone: "" };
    try {
      const raw = sessionStorage.getItem(`guest_info_${orderData.entityId}`);
      if (!raw) return { name: "", phone: "" };
      const parsed = JSON.parse(raw);
      return {
        name: typeof parsed?.name === "string" ? parsed.name : "",
        phone: typeof parsed?.phone === "string" ? parsed.phone : "",
      };
    } catch {
      return { name: "", phone: "" };
    }
  })();

  const initialLandingEvaluatedRef = useRef(false);
  const { itemCount, clearCart, items, total, addItem, removeItem } = useCart();

  // Clear cart when switching to a different table/room
  useEffect(() => {
    const currentEntityKey = `${orderData.restaurantId}-${orderData.entityType}-${orderData.entityId}`;
    const storedEntityKey = localStorage.getItem("qr_order_entity");

    if (storedEntityKey && storedEntityKey !== currentEntityKey) {
      clearCart();
    }
    localStorage.setItem("qr_order_entity", currentEntityKey);
  }, [
    orderData.restaurantId,
    orderData.entityType,
    orderData.entityId,
    clearCart,
  ]);

  // Fetch active orders for this table/room to maintain running tab
  const fetchActiveTableOrders = useCallback(async () => {
    if (!orderData.entityId) return;

    const entityCol = orderData.entityType === "room" ? "room_id" : "table_id";

    try {
      let ordersQuery = supabase
        .from("orders")
        .select("id, status, total, items, created_at, payment_status, qr_session_id")
        .eq(entityCol, orderData.entityId);

      const sessionIdentifier =
        effectiveSessionId ||
        orderData.sessionId ||
        (typeof window !== "undefined"
          ? sessionStorage.getItem(`table_session_${orderData.entityId}`)
          : null);

      const currentBillOrderIds: string[] = [];
      if (orderId) {
        currentBillOrderIds.push(orderId);
      }
      if (typeof window !== "undefined") {
        try {
          const scopedKey = sessionIdentifier
            ? `table_bill_orders_${orderData.entityId}_${sessionIdentifier}`
            : `table_bill_orders_${orderData.entityId}`;
          const stored = sessionStorage.getItem(scopedKey);
          const scopedIds: string[] = [];
          if (stored) {
            const parsed = JSON.parse(stored);
            if (Array.isArray(parsed)) {
              scopedIds.push(...parsed);
              currentBillOrderIds.push(...parsed);
            }
          }

          if (sessionIdentifier) {
            const legacyKey = `table_bill_orders_${orderData.entityId}`;
            const legacyStored = sessionStorage.getItem(legacyKey);
            if (legacyStored) {
              const legacyParsed = JSON.parse(legacyStored);
              if (Array.isArray(legacyParsed) && legacyParsed.length > 0) {
                const { data: legacyRows } = await supabase
                  .from("orders")
                  .select("id")
                  .eq(entityCol, orderData.entityId)
                  .in("id", legacyParsed)
                  .or("payment_status.eq.pending,payment_status.eq.unpaid,payment_status.is.null")
                  .neq("status", "cancelled");

                if (legacyRows && legacyRows.length > 0) {
                  const eligibleIds = legacyRows.map((r: { id: string }) => r.id);
                  const merged = Array.from(new Set([...scopedIds, ...eligibleIds]));
                  sessionStorage.setItem(scopedKey, JSON.stringify(merged));
                  currentBillOrderIds.push(...eligibleIds);
                }

                sessionStorage.removeItem(legacyKey);
              }
            }
          }
        } catch {
          // ignore parsing error
        }
      }
      const uniqueBillOrderIds = Array.from(new Set(currentBillOrderIds)).filter(Boolean);

      if (sessionIdentifier) {
        if (uniqueBillOrderIds.length > 0) {
          ordersQuery = ordersQuery.or(
            `qr_session_id.eq.${sessionIdentifier},id.in.(${uniqueBillOrderIds.join(",")})`,
          );
        } else {
          ordersQuery = ordersQuery.eq("qr_session_id", sessionIdentifier);
        }
      } else if (uniqueBillOrderIds.length > 0) {
        ordersQuery = ordersQuery.in("id", uniqueBillOrderIds);
      }

      const { data, error: ordersError } = await ordersQuery
        .neq("status", "cancelled")
        .or("payment_status.eq.pending,payment_status.eq.unpaid,payment_status.is.null")
        .order("created_at", { ascending: false });

      if (ordersError) {
        console.warn("Could not fetch table active orders (RLS or network):", ordersError.message);
        return;
      }

      if (data) {
        setActiveTableOrders(data as ActiveTableOrder[]);
        const sum = data.reduce(
          (acc, o) => acc + (Number(o.total) || 0),
          0,
        );
        setRunningTotal(sum);
      }
    } catch (e) {
      console.warn("Could not fetch table active orders:", e);
    } finally {
      setActiveOrdersLoaded(true);
    }
  }, [orderData.entityId, orderData.entityType, orderData.sessionId, orderId, effectiveSessionId]);

  // Subscribe to table/room orders via Supabase Realtime
  useEffect(() => {
    fetchActiveTableOrders();

    if (!orderData.entityId) return;

    const entityCol = orderData.entityType === "room" ? "room_id" : "table_id";

    const channel = supabase
      .channel(`entity-orders-${orderData.entityType}-${orderData.entityId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "orders",
          filter: `${entityCol}=eq.${orderData.entityId}`,
        },
        () => {
          fetchActiveTableOrders();
        },
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [orderData.entityId, orderData.entityType, fetchActiveTableOrders]);

  // Fetch venue profile, venue_config, categories, menu items, and payment settings
  useEffect(() => {
    let cancelled = false;

    const fetchMenuAndVenue = async () => {
      try {
        let apiPayload: any = null;

        // 1. Fetch from customer-menu-api (GET ?token= for /order/:encodedData, POST for /qr/:slug/:table)
        if (orderData.encodedData) {
          try {
            const supabaseUrl = import.meta.env.VITE_SUPABASE_URL;
            const anonKey =
              import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY ||
              import.meta.env.VITE_SUPABASE_ANON_KEY;
            if (supabaseUrl) {
              const res = await fetch(
                `${supabaseUrl}/functions/v1/customer-menu-api?token=${encodeURIComponent(orderData.encodedData)}`,
                {
                  headers: anonKey
                    ? { apikey: anonKey, Authorization: `Bearer ${anonKey}` }
                    : undefined,
                },
              );
              if (res.ok) {
                const json = await res.json();
                if (json?.success) {
                  apiPayload = json;
                }
              }
            }
          } catch {
            // Fallback seamlessly to direct public Supabase queries below
          }
        } else {
          try {
            const { data: fnPayload } = await supabase.functions.invoke(
              "customer-menu-api",
              {
                body: {
                  restaurantId: orderData.restaurantId,
                  entityType: orderData.entityType,
                  entityId: orderData.entityId,
                  entityName: orderData.entityName,
                },
              },
            );
            if (fnPayload?.success) {
              apiPayload = fnPayload;
            }
          } catch {
            // Fallback seamlessly to direct public Supabase queries below
          }
        }

        // 2. Fetch full public restaurant profile via Supabase
        const { data: restaurant, error: restaurantError } = await (supabase as any)
          .from("restaurants")
          .select(
            "id, name, logo_url, description, phone, whatsapp_phone_number, address, website, current_location_link, operating_hours, weekly_schedule, social_media, rating, total_reviews, cuisine_types, qr_ordering_enabled, qr_service_charge_percent, qr_payment_required",
          )
          .eq("id", orderData.restaurantId)
          .maybeSingle();

        const resolvedRest = restaurant || apiPayload?.restaurant;
        if ((restaurantError && !apiPayload?.restaurant) || !resolvedRest) {
          throw new Error("Restaurant not found");
        }

        if (cancelled) return;

        const mergedRest: VenueRestaurantInfo = {
          ...(apiPayload?.restaurant || {}),
          ...(restaurant || {}),
        };
        setRestaurantInfo(mergedRest);
        onServiceChargeChange(Number(mergedRest.qr_service_charge_percent) || 0);

        // 3. Venue Config (from customer-menu-api or restaurant_settings.venue_config)
        let resolvedVenueConfig: VenueConfig =
          apiPayload?.venue_config || apiPayload?.restaurant?.venue_config || {};

        if (!resolvedVenueConfig || Object.keys(resolvedVenueConfig).length === 0) {
          try {
            const { data: settingsRow, error: settingsErr } = await (supabase as any)
              .from("restaurant_settings")
              .select("venue_config")
              .eq("restaurant_id", orderData.restaurantId)
              .maybeSingle();
            if (!settingsErr && settingsRow?.venue_config) {
              resolvedVenueConfig = settingsRow.venue_config;
            }
          } catch {
            // Gracefully continue with default empty venueConfig
          }
        }
        if (!cancelled) {
          setVenueConfig(resolvedVenueConfig || {});
        }

        // 4. Payment settings
        if (apiPayload?.payment?.upi_id) {
          setUpiPaymentData({
            upiId: apiPayload.payment.upi_id,
            payeeName: apiPayload.payment.upi_name || mergedRest.name,
          });
        } else {
          try {
            const { data: paymentSettings, error: payError } = await supabase
              .from("payment_settings")
              .select("upi_id, upi_name")
              .eq("restaurant_id", orderData.restaurantId)
              .eq("is_active", true)
              .maybeSingle();

            if (!payError && paymentSettings?.upi_id && !cancelled) {
              setUpiPaymentData({
                upiId: paymentSettings.upi_id,
                payeeName: paymentSettings.upi_name || mergedRest.name,
              });
            }
          } catch {
            // Anonymous read may be blocked by RLS
          }
        }

        // 5. Categories (with menu_type, active_start_time, active_end_time)
        let resolvedCategories: VenueCategory[] = [];
        if (Array.isArray(apiPayload?.categories)) {
          resolvedCategories = apiPayload.categories;
        } else if (Array.isArray(apiPayload?.menu?.categoryDetails)) {
          resolvedCategories = apiPayload.menu.categoryDetails;
        } else if (Array.isArray(apiPayload?.menu?.categories_meta)) {
          resolvedCategories = apiPayload.menu.categories_meta;
        } else if (
          Array.isArray(apiPayload?.menu?.categories) &&
          typeof apiPayload.menu.categories[0] === "object"
        ) {
          resolvedCategories = apiPayload.menu.categories;
        } else {
          const { data: catData, error: catErr } = await (supabase as any)
            .from("categories")
            .select("id, name, menu_type, active_start_time, active_end_time")
            .eq("restaurant_id", orderData.restaurantId);
          if (!catErr && Array.isArray(catData)) {
            resolvedCategories = catData;
          } else {
            const { data: fallbackCats } = await supabase
              .from("categories")
              .select("id, name")
              .eq("restaurant_id", orderData.restaurantId);
            if (Array.isArray(fallbackCats)) {
              resolvedCategories = fallbackCats;
            }
          }
        }
        if (!cancelled) setCategoriesMeta(resolvedCategories);

        // 6. Menu Items (with dietary_tags & translations, safe fallback)
        let rawItems: any[] = [];
        if (Array.isArray(apiPayload?.menu?.items) && apiPayload.menu.items.length > 0) {
          rawItems = apiPayload.menu.items;
        } else {
          const { data: extMenuData, error: extMenuErr } = await (supabase as any)
            .from("menu_items")
            .select(
              "id, name, description, price, category, image_url, is_available, is_veg, is_special, dietary_tags, translations",
            )
            .eq("restaurant_id", orderData.restaurantId)
            .eq("is_available", true)
            .order("category")
            .order("name");

          if (!extMenuErr && extMenuData) {
            rawItems = extMenuData;
          } else {
            const { data: baseMenuData, error: baseMenuErr } = await supabase
              .from("menu_items")
              .select(
                "id, name, description, price, category, image_url, is_available, is_veg, is_special",
              )
              .eq("restaurant_id", orderData.restaurantId)
              .eq("is_available", true)
              .order("category")
              .order("name");

            if (baseMenuErr) {
              throw new Error("Failed to fetch menu items");
            }
            rawItems = baseMenuData || [];
          }
        }

        // Attach real DB menu_item_variants if API didn't include them (e.g. direct fallback or older edge deploy)
        const apiProvidedVariants = rawItems.some((it) => Array.isArray(it?.variants));
        if (!apiProvidedVariants && rawItems.length > 0) {
          try {
            const { data: variantRows, error: variantErr } = await supabase
              .from("menu_item_variants")
              .select("id, menu_item_id, name, price, is_available, sort_order")
              .eq("restaurant_id", orderData.restaurantId)
              .eq("is_available", true)
              .order("sort_order", { ascending: true });

            if (!variantErr && Array.isArray(variantRows)) {
              const variantsByItem = new Map<string, any[]>();
              for (const v of variantRows) {
                const list = variantsByItem.get(v.menu_item_id) || [];
                list.push(v);
                variantsByItem.set(v.menu_item_id, list);
              }
              rawItems = rawItems.map((it) => ({
                ...it,
                variants: variantsByItem.get(it.id) || [],
              }));
            }
          } catch {
            // Gracefully continue if anon RLS restricts direct variant read
          }
        }

        if (!cancelled) {
          setMenuItems(rawItems.map(mapRawMenuItem));
        }

        // 7. Resolve qr_code_id for analytics tracking if not already present
        const apiQrCodeId =
          apiPayload?.entity?.qr_code_id || apiPayload?.qr_code_id;
        if (apiQrCodeId && !cancelled) {
          setQrCodeId(apiQrCodeId);
        } else if (!orderData.qrCodeId) {
          try {
            const { data: qrRow } = await supabase
              .from("qr_codes")
              .select("id")
              .eq("restaurant_id", orderData.restaurantId)
              .eq("entity_type", orderData.entityType)
              .eq("entity_id", orderData.entityId)
              .eq("is_active", true)
              .maybeSingle();
            if (qrRow?.id && !cancelled) {
              setQrCodeId(qrRow.id);
            }
          } catch {
            // Non-critical if blocked
          }
        }

        if (!cancelled) setLoading(false);
      } catch (err: any) {
        console.error("Error fetching menu:", err);
        if (!cancelled) {
          setError(err.message || "Failed to load menu. Please try again.");
          setLoading(false);
        }
      }
    };

    fetchMenuAndVenue();
    return () => {
      cancelled = true;
    };
  }, [
    orderData.restaurantId,
    orderData.entityType,
    orderData.entityId,
    orderData.encodedData,
    orderData.qrCodeId,
    onServiceChargeChange,
  ]);

  // Table dine-in goes straight to Menu (WelcomeScreen stays 1 tap away via back arrow).
  // Hotel rooms stay on the Swadeshi Navy Room Hospitality hub by default.
  useEffect(() => {
    if (loading || !activeOrdersLoaded || initialLandingEvaluatedRef.current) return;
    initialLandingEvaluatedRef.current = true;

    const shouldSkipLanding =
      (!isRoom && venueConfig.venue_landing_first !== true) ||
      (venueConfig.venue_landing_first === false &&
        activeTableOrders.length === 0 &&
        !orderId);

    if (shouldSkipLanding && !orderId) {
      setCurrentStep("menu");
    }
  }, [loading, activeOrdersLoaded, isRoom, venueConfig.venue_landing_first, activeTableOrders.length, orderId]);

  // Fire non-blocking page_view once per session
  useEffect(() => {
    if (loading || error) return;
    fireVenueEvent({
      restaurantId: orderData.restaurantId,
      entityType: orderData.entityType,
      entityId: orderData.entityId,
      qrCodeId,
      eventType: "page_view",
      onceKey: "page_view",
    });
  }, [loading, error, orderData.restaurantId, orderData.entityType, orderData.entityId, qrCodeId]);

  // Fire non-blocking menu_view once per session when entering menu
  useEffect(() => {
    if (loading || error || currentStep !== "menu") return;
    fireVenueEvent({
      restaurantId: orderData.restaurantId,
      entityType: orderData.entityType,
      entityId: orderData.entityId,
      qrCodeId,
      eventType: "menu_view",
      onceKey: "menu_view",
    });
  }, [loading, error, currentStep, orderData.restaurantId, orderData.entityType, orderData.entityId, qrCodeId]);

  const handleTrackButtonClick = useCallback(
    (target: string) => {
      fireVenueEvent({
        restaurantId: orderData.restaurantId,
        entityType: orderData.entityType,
        entityId: orderData.entityId,
        qrCodeId,
        eventType: "button_click",
        target,
      });
    },
    [orderData.restaurantId, orderData.entityType, orderData.entityId, qrCodeId],
  );

  const handleEditCartItem = (cartItem: CartItem) => {
    const baseItem = menuItems.find((m) => m.id === cartItem.menuItemId);
    if (!baseItem) return;
    setIsCartOpen(false);
    setEditingCartItem(cartItem);
    setCustomizingItem(baseItem);
  };

  const handleCheckout = () => {
    setCurrentStep("checkout");
  };

  const handleSubmitOrder = async (customerInfo: CustomerInfo) => {
    try {
      const effectivePaymentPref: "room_bill" | "upi" = isRoom
        ? customerInfo.paymentPreference === "upi"
          ? "upi"
          : "room_bill"
        : "upi";

      const resolvedSessionId =
        effectiveSessionId ||
        orderData.sessionId ||
        (typeof window !== "undefined"
          ? sessionStorage.getItem(`table_session_${orderData.entityId}`) || undefined
          : undefined);

      const { data, error: submitError } = await supabase.functions.invoke(
        "submit-qr-order",
        {
          body: {
            restaurantId: orderData.restaurantId,
            entityType: orderData.entityType,
            entityId: orderData.entityId,
            customerName: customerInfo.name,
            customerPhone: customerInfo.phone,
            specialInstructions:
              customerInfo.specialInstructions || orderNote || undefined,
            paymentPreference: effectivePaymentPref,
            sessionId: resolvedSessionId,
            items: items.map((item) => ({
              menuItemId: item.menuItemId,
              variantId: item.variantId || undefined,
              variantName: item.variantName || undefined,
              quantity: item.quantity,
              price: item.price,
              modifiers: item.modifiers || [],
              specialInstructions: item.specialInstructions || undefined,
            })),
            totalAmount: total,
          },
        },
      );

      if (submitError) throw submitError;

      if (typeof window !== "undefined") {
        try {
          sessionStorage.setItem(
            `guest_info_${orderData.entityId}`,
            JSON.stringify({
              name: customerInfo.name.trim(),
              phone: customerInfo.phone.trim(),
            }),
          );
        } catch {
          // ignore storage errors
        }
      }

      setOrderId(data.orderId);
      setPaymentData(data.payment);
      setLastFolioLinked(data?.folioLinked);
      setLastPaymentPreference(
        data?.payment?.method === "room_bill" ? "room_bill" : effectivePaymentPref,
      );
      setShowUpiNow(false);

      if (data.orderId && typeof window !== "undefined") {
        try {
          const resolvedSession =
            data?.sessionId || resolvedSessionId;
          const key = resolvedSession
            ? `table_bill_orders_${orderData.entityId}_${resolvedSession}`
            : `table_bill_orders_${orderData.entityId}`;
          const existing = JSON.parse(sessionStorage.getItem(key) || "[]");
          if (!existing.includes(data.orderId)) {
            existing.push(data.orderId);
            sessionStorage.setItem(key, JSON.stringify(existing));
          }
        } catch (e) {
          console.warn("Could not record bill order ID:", e);
        }
      }

      if (data?.sessionId && typeof window !== "undefined") {
        sessionStorage.setItem(`table_session_${orderData.entityId}`, data.sessionId);
        if (data.sessionId !== effectiveSessionId) {
          setEffectiveSessionId(data.sessionId);
        }
      }

      if (data?.payment?.upi?.id) {
        setUpiPaymentData({
          upiId: data.payment.upi.id,
          payeeName: data.payment.upi.name || restaurantInfo.name,
        });
      }

      setPlacedOrderDetails({
        items: [...items],
        total: total,
      });

      setOrderNote("");
      clearCart();
      setCurrentStep("success");
      fetchActiveTableOrders();
    } catch (err: any) {
      throw new Error(err.message || "Failed to submit order");
    }
  };

  if (loading) {
    return (
      <div className="min-h-screen bg-stone-950 flex items-center justify-center p-6 text-white">
        <div className="text-center space-y-4">
          <Loader2 className="w-10 h-10 animate-spin text-amber-500 mx-auto" />
          <p className="text-sm font-bold tracking-wide text-stone-300">
            Loading Menu for {entityLabel}...
          </p>
        </div>
      </div>
    );
  }

  if (error) {
    return (
      <div className="min-h-screen bg-stone-950 flex items-center justify-center p-4">
        <Card className="w-full max-w-md border-red-500/30 bg-stone-900 text-white rounded-3xl p-6 text-center space-y-3">
          <div className="w-12 h-12 rounded-2xl bg-red-500/20 text-red-400 flex items-center justify-center mx-auto">
            <UtensilsCrossed className="w-6 h-6" />
          </div>
          <h3 className="font-bold text-lg text-white">Menu Unavailable</h3>
          <p className="text-xs text-stone-400">{error}</p>
        </Card>
      </div>
    );
  }

  return (
    <div
      className={`min-h-screen ${theme.pageBg} transition-colors duration-300`}
      style={theme.cssVars as React.CSSProperties}
    >
      {/* 1. Venue Microsite Welcome Screen */}
      {currentStep === "welcome" && (
        <WelcomeScreen
          restaurant={restaurantInfo}
          venueConfig={venueConfig}
          theme={theme}
          lang={lang}
          enabledLanguages={enabledLanguages}
          onChangeLang={handleChangeLang}
          tableName={orderData.entityName}
          entityType={orderData.entityType as "table" | "room"}
          activeOrdersCount={activeTableOrders.length}
          runningTotal={runningTotal}
          hasActiveTracker={Boolean(orderId || activeTableOrders[0]?.id)}
          guestName={savedGuestInfo.name || undefined}
          onStartOrder={() => setCurrentStep("menu")}
          onViewBill={() => setIsViewBillOpen(true)}
          onCallWaiter={() => setIsCallWaiterOpen(true)}
          onQuickRoomRequest={async (reasonKey) => {
            const { error: insertError } = await supabase
              .from("owner_notifications")
              .insert({
                restaurant_id: orderData.restaurantId,
                title: `🔔 Room Service • ${entityLabel}`,
                message: `${entityLabel} requested: ${reasonKey}`,
                type: "table_call_waiter",
                staff_name: `Guest (${entityLabel})`,
                reference_id: orderData.entityId || null,
                action_url: "/rooms",
              });
            if (insertError) throw insertError;
          }}
          onTrackLatestOrder={() => {
            const latest = activeTableOrders[0];
            if (!orderId && latest?.id) {
              setOrderId(latest.id);
              setPlacedOrderDetails({
                items: Array.isArray(latest.items)
                  ? latest.items.map((it: any) =>
                      typeof it === "string"
                        ? { name: it, quantity: 1, price: 0 }
                        : {
                            name: it?.name || "Item",
                            quantity: Number(it?.quantity) || 1,
                            price: Number(it?.price) || 0,
                          },
                    )
                  : [],
                total: Number(latest.total) || 0,
              });
              setLastPaymentPreference(null);
              setLastFolioLinked(undefined);
              setPaymentData(null);
              setShowUpiNow(false);
            }
            setCurrentStep("success");
          }}
          onTrackClick={handleTrackButtonClick}
        />
      )}

      {/* 2. Multi-Menu Browser Step */}
      {currentStep === "menu" && (
        <div className="max-w-2xl mx-auto px-4 pt-3 pb-[calc(7.5rem+env(safe-area-inset-bottom))]">
          <MenuBrowser
            menuItems={menuItems}
            categoriesMeta={categoriesMeta}
            restaurantName={restaurantInfo.name}
            tableName={orderData.entityName}
            entityType={orderData.entityType as "table" | "room"}
            activeOrdersCount={activeTableOrders.length}
            theme={theme}
            lang={lang}
            enabledLanguages={enabledLanguages}
            onChangeLang={handleChangeLang}
            onBackToVenue={() => setCurrentStep("welcome")}
            onCustomize={(item) => {
              setEditingCartItem(null);
              setCustomizingItem(item);
            }}
            onCallWaiter={() => setIsCallWaiterOpen(true)}
            onViewBill={() => setIsViewBillOpen(true)}
          />

          {/* Floating Safe-Area Bottom Cart Bar */}
          {itemCount > 0 && (
            <div
              className={`fixed bottom-0 left-0 right-0 px-4 pt-3 pb-[calc(0.75rem+env(safe-area-inset-bottom))] ${theme.stickyBg} border-t ${theme.border} z-40 shadow-2xl`}
            >
              <div className="max-w-2xl mx-auto flex items-center justify-between gap-4">
                <div className="flex items-center gap-3 min-w-0">
                  <div className={`relative p-2.5 ${theme.accentSoftBg} rounded-2xl ${theme.accentText} shrink-0`}>
                    <ShoppingCart className="w-5 h-5" />
                    <Badge className={`absolute -top-1.5 -right-1.5 ${theme.accentBg} font-extrabold text-[10px] h-5 min-w-[20px] px-1 flex items-center justify-center rounded-full border-2 border-white`}>
                      {itemCount}
                    </Badge>
                  </div>
                  <div className="min-w-0">
                    <span className={`text-[11px] font-bold ${theme.textMuted} block uppercase tracking-wider truncate`}>
                      {itemCount}{" "}
                      {itemCount === 1
                        ? t.itemsAddedSingular
                        : t.itemsAddedPlural}
                    </span>
                    <span className={`text-base font-black ${theme.textPrimary}`}>
                      ₹{total.toFixed(2)}
                    </span>
                  </div>
                </div>

                <Button
                  onClick={() => setIsCartOpen(true)}
                  className={`${theme.ctaGradient} font-extrabold text-xs py-5 px-5 rounded-2xl flex items-center gap-2 shrink-0`}
                >
                  <span>{t.viewCart}</span>
                  <ArrowRight className="w-4 h-4" />
                </Button>
              </div>
            </div>
          )}

          <CartDrawer
            isOpen={isCartOpen}
            onClose={() => setIsCartOpen(false)}
            onCheckout={handleCheckout}
            theme={theme}
            lang={lang}
            orderNote={orderNote}
            onOrderNoteChange={setOrderNote}
            onEditCartItem={handleEditCartItem}
            variantItemIds={
              new Set(
                menuItems
                  .filter((m) => (m.variants?.length || 0) > 0)
                  .map((m) => m.id),
              )
            }
            upsellItems={menuItems
              .filter((m) => {
                if (!m.is_available) return false;
                const meta = categoriesMeta.find(
                  (c) => c?.name?.trim().toLowerCase() === m.category.trim().toLowerCase(),
                );
                if (!isCategoryActiveNow(meta?.active_start_time, meta?.active_end_time)) {
                  return false;
                }
                const cat = m.category.toLowerCase();
                const isAddOnCat =
                  cat.includes("beverage") ||
                  cat.includes("drink") ||
                  cat.includes("dessert") ||
                  cat.includes("sweet");
                const alreadyInCart = items.some((ci) => ci.menuItemId === m.id);
                return isAddOnCat && !alreadyInCart;
              })
              .slice(0, 4)}
            onQuickAddUpsell={(upsell) => {
              if ((upsell.variants?.length || 0) > 0) {
                setIsCartOpen(false);
                setEditingCartItem(null);
                setCustomizingItem(upsell);
              } else {
                addItem({
                  menuItemId: upsell.id,
                  name: upsell.name,
                  price: upsell.price,
                  quantity: 1,
                  image: upsell.image,
                  modifiers: [],
                });
              }
            }}
          />
        </div>
      )}

      {/* 3. Checkout Form Step */}
      {currentStep === "checkout" && (
        <div className="max-w-2xl mx-auto p-4">
          <CheckoutForm
            orderData={orderData}
            onBack={() => setCurrentStep("menu")}
            onSubmit={handleSubmitOrder}
            theme={theme}
            lang={lang}
            initialOrderNote={orderNote}
            initialCustomerName={savedGuestInfo.name}
            initialCustomerPhone={savedGuestInfo.phone}
            onOrderNoteChange={setOrderNote}
          />
        </div>
      )}

      {/* 4. Success & Live Order Tracker Step */}
      {currentStep === "success" && orderId && (
        <div className="max-w-2xl mx-auto p-4 pb-[calc(5rem+env(safe-area-inset-bottom))] space-y-4">
          <OrderTracker
            orderId={orderId}
            sessionId={effectiveSessionId || orderData.sessionId}
            entityType={orderData.entityType as "table" | "room"}
            theme={theme}
            lang={lang}
            onCancelled={() => fetchActiveTableOrders()}
          />

          <Card className={`border ${theme.accentBorder} ${theme.surface} rounded-3xl shadow-sm`}>
            <CardContent className="pt-6 text-center space-y-3">
              <div className={`inline-flex p-3 ${theme.accentSoftBg} ${theme.accentText} rounded-full`}>
                <Clock className="w-8 h-8" />
              </div>
              <h2 className={`text-xl font-black ${theme.textPrimary}`}>
                {t.orderSubmittedTitle}
              </h2>
              <p className={`text-xs ${theme.textMuted}`}>
                {t.orderSubmittedPendingDesc}{" "}
                <span className={`font-extrabold ${theme.textPrimary}`}>
                  {entityLabel}
                </span>
                .
              </p>

              {placedOrderDetails && (
                <div className={`${theme.surfaceElevated} rounded-2xl p-4 border ${theme.border} text-left space-y-2 mt-3`}>
                  <h3 className={`font-black text-xs uppercase tracking-wider ${theme.textMuted}`}>
                    {t.orderSummary}
                  </h3>
                  {placedOrderDetails.items.map((item, idx) => (
                    <div
                      key={idx}
                      className="flex justify-between items-center text-xs gap-2"
                    >
                      <span className={`${theme.textSecondary} font-medium truncate`}>
                        {item.quantity}x {item.name}
                      </span>
                      <span className={`font-bold ${theme.textPrimary} shrink-0`}>
                        ₹{(item.price * item.quantity).toFixed(2)}
                      </span>
                    </div>
                  ))}
                  <div className={`pt-2 border-t ${theme.border} flex justify-between items-center`}>
                    <span className={`font-black text-xs ${theme.textPrimary}`}>
                      {t.totalAmount}
                    </span>
                    <span className={`text-base font-black ${theme.accentText}`}>
                      ₹{placedOrderDetails.total.toFixed(2)}
                    </span>
                  </div>
                </div>
              )}
            </CardContent>
          </Card>

          {!isRoom && (
            <Button
              onClick={() => setCurrentStep("menu")}
              className="w-full bg-[#ea580c] hover:bg-[#c2410c] text-white font-extrabold py-5 rounded-2xl text-xs shadow-md"
              style={{ color: "#ffffff" }}
            >
              + {t.addMoreToTable} ({entityLabel})
            </Button>
          )}

          {isRoom && lastPaymentPreference === "room_bill" && !showUpiNow ? (
            <Card className="border border-emerald-500/35 bg-emerald-50/90 dark:bg-emerald-950/40 rounded-3xl shadow-sm">
              <CardContent className="p-5 text-center space-y-2.5">
                <div className="inline-flex p-2.5 rounded-full bg-emerald-600/15 text-emerald-700 dark:text-emerald-300">
                  <CheckCircle2 className="w-6 h-6" />
                </div>
                <h3 className="font-black text-sm text-emerald-900 dark:text-emerald-100">
                  {lastFolioLinked === false
                    ? "Order Received — Reception Will Link Folio"
                    : `Added to ${entityLabel} Folio`}
                </h3>
                <p className="text-xs text-emerald-800/85 dark:text-emerald-200/80 max-w-sm mx-auto">
                  {lastFolioLinked === false
                    ? "Your order is saved and our front desk will link it to your room folio before checkout."
                    : "No payment needed right now. Settle your room stay, food orders, and extras together at checkout."}
                </p>
                {(paymentData?.upi?.id || (upiPaymentData?.upiId && (placedOrderDetails?.total || 0) > 0)) && (
                  <Button
                    type="button"
                    variant="outline"
                    size="sm"
                    onClick={() => setShowUpiNow(true)}
                    className="mt-1 rounded-xl text-[11px] font-bold border-emerald-600/35 text-emerald-800 dark:text-emerald-200 hover:bg-emerald-600/10"
                  >
                    Pay now via UPI instead
                  </Button>
                )}
              </CardContent>
            </Card>
          ) : !isRoom && !showUpiNow && (paymentData?.upi?.id || (upiPaymentData?.upiId && (placedOrderDetails?.total || 0) > 0)) ? (
            <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm`}>
              <CardContent className="p-4 space-y-3">
                <div className="flex items-center justify-between gap-2">
                  <div>
                    <p className={`text-[11px] font-bold uppercase tracking-wider ${theme.textMuted}`}>
                      {t.runningTableTab}
                    </p>
                    <p className={`text-lg font-black tabular-nums ${theme.textPrimary}`}>
                      ₹{runningTotal.toFixed(2)}
                    </p>
                  </div>
                  <span className="px-2.5 py-1 rounded-xl bg-emerald-500/15 text-emerald-600 dark:text-emerald-300 text-[11px] font-bold">
                    {t.payAfterMeal}
                  </span>
                </div>
                <Button
                  type="button"
                  variant="outline"
                  onClick={() => setShowUpiNow(true)}
                  className={`w-full rounded-xl text-xs font-bold border ${theme.border} ${theme.surfaceElevated} flex items-center justify-between`}
                >
                  <span>
                    {t.payThisOrderUpi}
                    {placedOrderDetails?.total
                      ? ` · ₹${Number(paymentData?.upi?.amount || placedOrderDetails.total).toFixed(2)}`
                      : ""}
                  </span>
                  <span>▼</span>
                </Button>
              </CardContent>
            </Card>
          ) : isRoom && lastPaymentPreference === null && !showUpiNow ? (
            <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm`}>
              <CardContent className="p-5 text-center space-y-2.5">
                <h3 className={`font-black text-sm ${theme.textPrimary}`}>
                  Payment Pending Confirmation
                </h3>
                <p className={`text-xs ${theme.textMuted} max-w-sm mx-auto`}>
                  Settle via your {entityLabel} folio at checkout, or pay now via UPI.
                </p>
                {upiPaymentData?.upiId && (placedOrderDetails?.total || 0) > 0 && (
                  <Button
                    type="button"
                    size="sm"
                    onClick={() => setShowUpiNow(true)}
                    className="rounded-xl text-[11px] font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
                    style={{ color: "#ffffff" }}
                  >
                    Pay now via UPI (₹{(placedOrderDetails?.total || 0).toFixed(2)})
                  </Button>
                )}
              </CardContent>
            </Card>
          ) : paymentData?.upi?.id ? (
            <div className="space-y-2">
              <DynamicUPIQRCode
                amount={paymentData.upi.amount || placedOrderDetails?.total || 0}
                upiId={paymentData.upi.id}
                payeeName={paymentData.upi.name || restaurantInfo.name}
                orderNumber={orderId.slice(-6).toUpperCase()}
                tableName={orderData.entityName}
                entityType={orderData.entityType as "table" | "room"}
              />
              {isRoom && (showUpiNow || lastPaymentPreference === "upi") && (
                <p className={`text-[11px] text-center ${theme.textMuted}`}>
                  Staff will verify your UPI payment and remove this order from your room folio.
                </p>
              )}
            </div>
          ) : upiPaymentData?.upiId && placedOrderDetails && placedOrderDetails.total > 0 ? (
            <div className="space-y-2">
              <DynamicUPIQRCode
                amount={placedOrderDetails.total}
                upiId={upiPaymentData.upiId}
                payeeName={upiPaymentData.payeeName || restaurantInfo.name}
                orderNumber={orderId.slice(-6).toUpperCase()}
                tableName={orderData.entityName}
                entityType={orderData.entityType as "table" | "room"}
              />
              {isRoom && (showUpiNow || lastPaymentPreference === "upi") && (
                <p className={`text-[11px] text-center ${theme.textMuted}`}>
                  Staff will verify your UPI payment and remove this order from your room folio.
                </p>
              )}
            </div>
          ) : (
            <div className={`${theme.surface} rounded-2xl p-4 text-center border ${theme.border} space-y-1`}>
              <p className={`font-bold text-xs ${theme.textPrimary}`}>
                {isRoom ? "Pay at Reception / Checkout" : t.payAtCounterTitle}
              </p>
              <p className={`text-[11px] ${theme.textMuted}`}>
                {isRoom
                  ? "This order will be added to your room folio."
                  : t.payAtCounterDesc}
              </p>
            </div>
          )}

          {!isRoom && showUpiNow && (
            <Button
              type="button"
              variant="ghost"
              size="sm"
              onClick={() => setShowUpiNow(false)}
              className={`w-full rounded-xl text-xs font-bold ${theme.textMuted}`}
            >
              {t.hideUpiQr} ▲
            </Button>
          )}

          {isRoom && (
            <Button
              onClick={() => setCurrentStep("menu")}
              className={`w-full ${theme.ctaGradient} font-extrabold py-5 rounded-2xl text-xs`}
            >
              + {t.addMoreToTable} ({entityLabel})
            </Button>
          )}

          <Button
            variant="outline"
            onClick={() => setIsViewBillOpen(true)}
            className={`w-full rounded-2xl py-5 text-xs font-bold border ${theme.border} ${theme.surface}`}
          >
            <Receipt className={`w-3.5 h-3.5 mr-2 ${theme.accentText}`} />
            {isRoom ? "View Room Folio" : t.viewRunningTab} (₹{runningTotal.toFixed(2)})
          </Button>
        </div>
      )}

      {/* Item Customization Drawer */}
      <ItemCustomizationSheet
        item={customizingItem}
        editingCartItem={editingCartItem}
        isOpen={Boolean(customizingItem)}
        theme={theme}
        lang={lang}
        onClose={() => {
          setCustomizingItem(null);
          setEditingCartItem(null);
        }}
        onAddToCart={(customizedItem, replaceCartItemId) => {
          if (replaceCartItemId) {
            removeItem(replaceCartItemId);
          }
          addItem(customizedItem);
        }}
      />

      {/* Table Service Actions */}
      <TableServiceActions
        restaurantId={orderData.restaurantId}
        tableName={orderData.entityName}
        entityType={orderData.entityType as "table" | "room"}
        entityId={orderData.entityId}
        theme={theme}
        lang={lang}
        isCallWaiterOpen={isCallWaiterOpen}
        onCallWaiterClose={() => setIsCallWaiterOpen(false)}
        isRequestBillOpen={isRequestBillOpen}
        onRequestBillClose={() => setIsRequestBillOpen(false)}
      />

      {/* Running Bill Modal */}
      <RunningBillModal
        isOpen={isViewBillOpen}
        onClose={() => setIsViewBillOpen(false)}
        tableName={orderData.entityName}
        entityType={orderData.entityType as "table" | "room"}
        restaurantName={restaurantInfo.name}
        activeOrders={activeTableOrders}
        runningTotal={runningTotal}
        upiPaymentData={upiPaymentData}
        theme={theme}
        lang={lang}
        onAddMoreItems={() => {
          setIsViewBillOpen(false);
          setCurrentStep("menu");
        }}
        onRequestBill={() => {
          setIsViewBillOpen(false);
          setIsRequestBillOpen(true);
        }}
      />
    </div>
  );
};

const CustomerOrder = () => {
  const { encodedData, restaurantSlug, tableIdentifier } = useParams<{
    encodedData?: string;
    restaurantSlug?: string;
    tableIdentifier?: string;
  }>();

  const [orderData, setOrderData] = useState<OrderData | null>(null);
  const [serviceChargePercent, setServiceChargePercent] = useState(0);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const resolveContext = async () => {
      setLoading(true);
      setError(null);

      try {
        // Case A: /qr/:restaurantSlug/:tableIdentifier
        if (restaurantSlug) {
          const isUuid =
            /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
              restaurantSlug,
            );

          const restaurantQuery = supabase
            .from("restaurants")
            .select("id, name, logo_url, slug, qr_ordering_enabled, qr_service_charge_percent");

          const { data: restaurant, error: restErr } = await (isUuid
            ? restaurantQuery.eq("id", restaurantSlug)
            : restaurantQuery.eq("slug", restaurantSlug)
          ).maybeSingle();

          if (restErr || !restaurant) {
            throw new Error(`Restaurant '${restaurantSlug}' not found.`);
          }

          const rawEntity = tableIdentifier ? tableIdentifier.trim() : "";

          const { data: tables, error: tablesErr } = await supabase
            .from("restaurant_tables")
            .select("id, name")
            .eq("restaurant_id", restaurant.id);

          if (tablesErr) {
            throw new Error("Failed to load restaurant tables.");
          }

          const matchesIdentifier = (name: string, id: string) =>
            Boolean(rawEntity) &&
            (name.toLowerCase() === rawEntity.toLowerCase() ||
              name.toLowerCase().replace(/\s+/g, "") ===
                rawEntity.toLowerCase().replace(/\s+/g, "") ||
              id === rawEntity);

          const matchedTable =
            tables?.find((t) => matchesIdentifier(t.name, t.id)) ||
            (!rawEntity && tables?.length === 1 ? tables[0] : null);

          let resolvedEntityType: "table" | "room" = "table";
          let matchedEntity = matchedTable;

          if (!matchedEntity) {
            const { data: rooms, error: roomsErr } = await supabase
              .from("rooms")
              .select("id, name")
              .eq("restaurant_id", restaurant.id);

            if (!roomsErr && rooms) {
              const matchedRoom =
                rooms.find((r) => matchesIdentifier(r.name, r.id)) ||
                (!rawEntity && !tables?.length && rooms.length === 1
                  ? rooms[0]
                  : null);
              if (matchedRoom) {
                resolvedEntityType = "room";
                matchedEntity = matchedRoom;
              }
            }
          }

          if (!matchedEntity) {
            throw new Error(
              `Table or Room '${rawEntity || "unspecified"}' not configured for ${restaurant.name}.`,
            );
          }

          const sessionKey = `table_session_${matchedEntity.id}`;
          let sessionId = sessionStorage.getItem(sessionKey);
          if (!sessionId) {
            sessionId = crypto.randomUUID();
            sessionStorage.setItem(sessionKey, sessionId);
          }

          setServiceChargePercent(Number(restaurant.qr_service_charge_percent) || 0);
          setOrderData({
            restaurantId: restaurant.id,
            entityType: resolvedEntityType,
            entityId: matchedEntity.id,
            entityName: matchedEntity.name,
            restaurantLogo: restaurant.logo_url || undefined,
            sessionId,
          });
          setLoading(false);
          return;
        }

        // Case B: /order/:encodedData
        if (encodedData) {
          const decodedString = atob(encodedData);
          const data = JSON.parse(decodedString);
          const sessionKey = `table_session_${data.entityId}`;
          const sessionId =
            data.sessionId ||
            sessionStorage.getItem(sessionKey) ||
            crypto.randomUUID();
          sessionStorage.setItem(sessionKey, sessionId);
          setOrderData({
            ...data,
            encodedData,
            sessionId,
          });
          setLoading(false);
          return;
        }

        throw new Error("No table or order information provided.");
      } catch (err: any) {
        console.error("Resolution error:", err);
        setError(err.message || "Invalid QR code link.");
        setLoading(false);
      }
    };

    resolveContext();
  }, [encodedData, restaurantSlug, tableIdentifier]);

  if (loading) {
    return (
      <div className="min-h-screen bg-stone-950 flex items-center justify-center p-6 text-white">
        <div className="text-center space-y-4">
          <Loader2 className="w-10 h-10 animate-spin text-amber-500 mx-auto" />
          <p className="text-sm font-bold tracking-wide text-stone-300">
            Connecting...
          </p>
        </div>
      </div>
    );
  }

  if (error || !orderData) {
    return (
      <div className="min-h-screen bg-stone-950 flex items-center justify-center p-4">
        <Card className="w-full max-w-md border-red-500/30 bg-stone-900 text-white rounded-3xl p-8 text-center space-y-3">
          <div className="w-12 h-12 rounded-2xl bg-red-500/20 text-red-400 flex items-center justify-center mx-auto">
            <UtensilsCrossed className="w-6 h-6" />
          </div>
          <h3 className="font-bold text-lg text-white">Invalid QR Link</h3>
          <p className="text-xs text-stone-400">{error || "Please re-scan the QR code."}</p>
        </Card>
      </div>
    );
  }

  return (
    <CartProvider serviceChargePercent={serviceChargePercent}>
      <CustomerOrderContent
        orderData={orderData}
        onServiceChargeChange={setServiceChargePercent}
      />
    </CartProvider>
  );
};

export default CustomerOrder;
