import React, { useState, useEffect } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { useToast } from "@/hooks/use-toast";
import { useAuth } from "@/hooks/useAuth";
import CustomerList from "@/components/CRM/CustomerList";
import CustomerFullProfile from "@/components/CRM/CustomerFullProfile";
import CustomerDialog from "@/components/CRM/CustomerDialog";
import RealtimeCustomers from "@/components/CRM/RealtimeCustomers";
import QRCodeGenerator from "@/components/CRM/QRCodeGenerator";
import CustomerSegments from "@/components/Marketing/CustomerSegments";
import { Customer } from "@/types/customer";
import { LoyaltyProgramDB, LoyaltyTierDB } from "@/types/loyalty";
import {
  User,
  Users,
  TrendingUp,
  Heart,
  QrCode,
  Merge,
  Settings,
  Crown,
  Plus,
  Edit2,
  Trash2,
  Star,
  Gift,
  Layers,
  AlertTriangle,
  X,
} from "lucide-react";

const TIER_SWATCHES = [
  { name: "Bronze", value: "bg-amber-700", hex: "#b45309", grad: "from-amber-700 to-amber-900" },
  { name: "Silver", value: "bg-slate-500", hex: "#475569", grad: "from-slate-600 to-slate-800" },
  { name: "Gold", value: "bg-amber-500", hex: "#d97706", grad: "from-amber-500 to-orange-600" },
  { name: "Platinum", value: "bg-blue-900", hex: "#1e3a8a", grad: "from-[#0f2547] to-[#1d4ed8]" },
  { name: "Diamond", value: "bg-violet-600", hex: "#7c3aed", grad: "from-violet-600 to-purple-800" },
  { name: "Emerald", value: "bg-emerald-600", hex: "#059669", grad: "from-emerald-600 to-emerald-800" },
  { name: "Ruby", value: "bg-rose-600", hex: "#dc2626", grad: "from-rose-600 to-red-800" },
  { name: "Orange", value: "bg-orange-600", hex: "#ea580c", grad: "from-[#f97316] to-[#c2410c]" },
];

const resolveTierSwatch = (color?: string | null) => {
  if (!color) return TIER_SWATCHES[0];
  return (
    TIER_SWATCHES.find((s) => s.value === color || s.hex.toLowerCase() === color.toLowerCase()) ||
    (color.includes("purple") ? TIER_SWATCHES[4] :
      color.includes("slate") || color.includes("gray") ? TIER_SWATCHES[1] :
      color.includes("emerald") || color.includes("green") ? TIER_SWATCHES[5] :
      color.includes("blue") ? TIER_SWATCHES[3] :
      color.includes("red") || color.includes("rose") ? TIER_SWATCHES[6] :
      color.includes("orange") ? TIER_SWATCHES[7] :
      color.includes("amber-5") || color.includes("yellow") ? TIER_SWATCHES[2] :
      TIER_SWATCHES[0])
  );
};
import { useCustomerData } from "@/hooks/useCustomerData";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { supabase } from "@/integrations/supabase/client";
import { CurrencyDisplay } from "@/components/ui/currency-display";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Badge } from "@/components/ui/badge";
import { ScrollArea } from "@/components/ui/scroll-area";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
  DialogDescription,
  DialogFooter,
} from "@/components/ui/dialog";
import { FeatureLock } from "@/components/Auth/FeatureLock";

import { useIsMobile } from "@/hooks/use-mobile";

const Customers = () => {
  const { toast } = useToast();
  const { user } = useAuth();
  const isMobile = useIsMobile();
  const [selectedCustomer, setSelectedCustomer] = useState<Customer | null>(
    null,
  );
  const [dialogOpen, setDialogOpen] = useState(false);
  const [customerToEdit, setCustomerToEdit] = useState<Customer | null>(null);
  const [showQRGenerator, setShowQRGenerator] = useState(false);
  const [showSegments, setShowSegments] = useState(false);
  const [showPointsSettings, setShowPointsSettings] = useState(false);
  const [showTierManager, setShowTierManager] = useState(false);
  const [editingTier, setEditingTier] = useState<LoyaltyTierDB | null>(null);
  const [expandStats, setExpandStats] = useState(false);
  const { restaurantId, restaurantName } = useRestaurantId();
  const queryClient = useQueryClient();
  // Mobile navigation: 'list' shows customer list, 'detail' shows customer profile
  const [mobileView, setMobileView] = useState<'list' | 'detail'>('list');

  const {
    customers,
    isLoadingCustomers,
    saveCustomer,
    deleteCustomer,
    getCustomerNotes,
    getCustomerActivities,
    getCustomerOrders,
    addNote,
    updateTags,
    getAllRoomBillings,
    mergeDuplicateCustomers,
  } = useCustomerData();

  // Fetch loyalty program settings
  const { data: loyaltyProgram } = useQuery({
    queryKey: ["loyalty-program", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return null;
      const { data, error } = await supabase
        .from("loyalty_programs")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .single();
      if (error && error.code !== "PGRST116") return null;
      return data as LoyaltyProgramDB | null;
    },
    enabled: !!restaurantId,
  });

  // Fetch loyalty tiers
  const { data: loyaltyTiers = [] } = useQuery({
    queryKey: ["loyalty-tiers", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("loyalty_tiers")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .order("display_order");
      if (error) return [];
      return (data || []).map((t) => ({
        ...t,
        min_spent: t.min_spent ?? 0,
        min_visits: t.min_visits ?? 0,
        points_multiplier: t.points_multiplier ?? 1,
        color: t.color ?? "bg-gray-500",
        benefits: Array.isArray(t.benefits) ? t.benefits : [],
      })) as LoyaltyTierDB[];
    },
    enabled: !!restaurantId,
  });

  const [pointsPerAmount, setPointsPerAmount] = useState("1");
  const [spendThreshold, setSpendThreshold] = useState("100");
  const [amountPerPoint, setAmountPerPoint] = useState("1");
  const [pointsExpiryDays, setPointsExpiryDays] = useState<string>("");
  const [loyaltyEnabled, setLoyaltyEnabled] = useState(true);
  const [maxRedemptionPercentage, setMaxRedemptionPercentage] = useState("100");

  useEffect(() => {
    if (loyaltyProgram) {
      setPointsPerAmount(String(loyaltyProgram.points_per_amount ?? 1));
      setSpendThreshold(String(loyaltyProgram.spend_threshold ?? 10));
      setAmountPerPoint(String(loyaltyProgram.amount_per_point ?? 1));
      setPointsExpiryDays(
        loyaltyProgram.points_expiry_days != null ? String(loyaltyProgram.points_expiry_days) : "",
      );
      setLoyaltyEnabled(loyaltyProgram.is_enabled ?? true);
      setMaxRedemptionPercentage(
        String(loyaltyProgram.max_redemption_percentage ?? 100),
      );
    }
  }, [loyaltyProgram]);

  const parsedSpendThreshold = Number(spendThreshold);
  const parsedPointsPerAmount = Number(pointsPerAmount);
  const parsedAmountPerPoint = Number(amountPerPoint);
  const parsedMaxRedemption = Number(maxRedemptionPercentage);
  const parsedExpiryDays = pointsExpiryDays.trim() === "" ? null : Number(pointsExpiryDays);
  const areLoyaltyNumbersValid =
    spendThreshold.trim() !== "" &&
    Number.isFinite(parsedSpendThreshold) &&
    parsedSpendThreshold > 0 &&
    pointsPerAmount.trim() !== "" &&
    Number.isFinite(parsedPointsPerAmount) &&
    parsedPointsPerAmount >= 0 &&
    amountPerPoint.trim() !== "" &&
    Number.isFinite(parsedAmountPerPoint) &&
    parsedAmountPerPoint >= 0 &&
    maxRedemptionPercentage.trim() !== "" &&
    Number.isFinite(parsedMaxRedemption) &&
    parsedMaxRedemption >= 0 &&
    parsedMaxRedemption <= 100 &&
    (parsedExpiryDays === null || (Number.isInteger(parsedExpiryDays) && parsedExpiryDays > 0));

  // Save program settings
  const saveProgramSettings = async () => {
    if (!restaurantId) return;
    if (loyaltyEnabled && !areLoyaltyNumbersValid) {
      toast({
        title: "Invalid loyalty values",
        description: "Enter valid positive numbers before saving (Max % must be 0–100).",
        variant: "destructive",
      });
      return;
    }
    const settings = {
      is_enabled: loyaltyEnabled,
      points_per_amount: areLoyaltyNumbersValid ? parsedPointsPerAmount : (loyaltyProgram?.points_per_amount ?? 1),
      spend_threshold: areLoyaltyNumbersValid ? parsedSpendThreshold : (loyaltyProgram?.spend_threshold ?? 100),
      amount_per_point: areLoyaltyNumbersValid ? parsedAmountPerPoint : (loyaltyProgram?.amount_per_point ?? 1),
      points_expiry_days: areLoyaltyNumbersValid ? parsedExpiryDays : (loyaltyProgram?.points_expiry_days ?? null),
      max_redemption_percentage: areLoyaltyNumbersValid ? parsedMaxRedemption : (loyaltyProgram?.max_redemption_percentage ?? 100),
    };
    try {
      if (loyaltyProgram) {
        await supabase
          .from("loyalty_programs")
          .update(settings)
          .eq("id", loyaltyProgram.id);
      } else {
        await supabase
          .from("loyalty_programs")
          .insert([{ ...settings, restaurant_id: restaurantId }]);
      }
      queryClient.invalidateQueries({ queryKey: ["loyalty-program"] });
      setShowPointsSettings(false);
      toast({ title: "Loyalty settings saved!" });
    } catch (err: any) {
      toast({
        title: "Error",
        description: err.message,
        variant: "destructive",
      });
    }
  };

  // Save tier mutation
  const saveTierMutation = useMutation({
    mutationFn: async (tier: Partial<LoyaltyTierDB> & { id?: string }) => {
      if (!restaurantId) throw new Error("No restaurant ID");
      const tierData = {
        name: tier.name,
        points_required: tier.points_required || 0,
        min_spent: tier.min_spent || 0,
        min_visits: tier.min_visits || 0,
        points_multiplier: tier.points_multiplier || 1,
        benefits: tier.benefits || [],
        color: tier.color || "bg-gray-500",
        display_order: tier.display_order ?? loyaltyTiers.length,
        restaurant_id: restaurantId,
      };
      if (tier.id && !tier.id.startsWith("default-")) {
        const { error } = await supabase
          .from("loyalty_tiers")
          .update(tierData)
          .eq("id", tier.id);
        if (error) throw error;
      } else {
        const { error } = await supabase
          .from("loyalty_tiers")
          .insert([tierData]);
        if (error) throw error;
      }
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["loyalty-tiers"] });
      setEditingTier(null);
      toast({ title: "Tier saved successfully" });
    },
    onError: (err: any) => {
      toast({
        title: "Error",
        description: err.message,
        variant: "destructive",
      });
    },
  });

  // Delete tier mutation
  const deleteTierMutation = useMutation({
    mutationFn: async (tierId: string) => {
      const { error } = await supabase
        .from("loyalty_tiers")
        .delete()
        .eq("id", tierId);
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["loyalty-tiers"] });
      toast({ title: "Tier deleted" });
    },
  });

  // State for enriched customers with comprehensive data
  const [enrichedCustomers, setEnrichedCustomers] = useState<Customer[]>([]);
  const [roomBillingsMap, setRoomBillingsMap] = useState<
    Record<string, number>
  >({});

  // Fetch all room billings on mount to calculate global stats
  useEffect(() => {
    const fetchRoomBillings = async () => {
      const billings = await getAllRoomBillings();

      // Aggregate room spend by customer name (normalized)
      const spendMap: Record<string, number> = {};
      billings.forEach((bill) => {
        if (bill.customerName) {
          const normalizedName = bill.customerName.toLowerCase().trim();
          spendMap[normalizedName] =
            (spendMap[normalizedName] || 0) + bill.totalAmount;
        }
      });
      setRoomBillingsMap(spendMap);
    };

    fetchRoomBillings();
  }, []);

  // Update enriched customers when customers or room billings change
  useEffect(() => {
    if (customers.length > 0) {
      const enriched = customers.map((customer) => {
        const normalizedName = customer.name.toLowerCase().trim();
        const roomSpend = roomBillingsMap[normalizedName] || 0;

        return {
          ...customer,
          // Add a temporary field for comprehensive total spent (POS + Room)
          // We can use this in the UI
          total_spent: customer.total_spent + roomSpend,
        };
      });
      setEnrichedCustomers(enriched);
    }
  }, [customers, roomBillingsMap]);

  // Customer orders query - includes all order types
  const {
    data: customerOrders = [],
    isLoading: isLoadingOrders,
    refetch: refetchOrders,
  } = useQuery({
    queryKey: ["customer-orders", selectedCustomer?.name], // Using name to fetch orders
    queryFn: () =>
      selectedCustomer
        ? getCustomerOrders(selectedCustomer.name)
        : Promise.resolve([]),
    enabled: !!selectedCustomer,
  });

  // Customer notes query
  const { data: customerNotes = [], refetch: refetchNotes } = useQuery({
    queryKey: ["customer-notes", selectedCustomer?.id],
    queryFn: () =>
      selectedCustomer
        ? getCustomerNotes(selectedCustomer.id)
        : Promise.resolve([]),
    enabled: !!selectedCustomer,
  });

  // Customer activities query
  const { data: customerActivities = [], refetch: refetchActivities } =
    useQuery({
      queryKey: ["customer-activities", selectedCustomer?.id],
      queryFn: () =>
        selectedCustomer
          ? getCustomerActivities(selectedCustomer.id)
          : Promise.resolve([]),
      enabled: !!selectedCustomer,
    });

  // Use enriched customers for stats if available, otherwise fallback to basic customers
  const displayCustomers =
    enrichedCustomers.length > 0 ? enrichedCustomers : customers;

  // Update selected customer when the displayCustomers array changes
  useEffect(() => {
    if (selectedCustomer && displayCustomers.length > 0) {
      const updatedCustomer = displayCustomers.find(
        (c) => c.id === selectedCustomer.id,
      );
      if (updatedCustomer) {
        // Only update if data actually changed to avoid infinite loops
        // Only check if total_spent changed, which is what we modified
        if (updatedCustomer.total_spent !== selectedCustomer.total_spent) {
          setSelectedCustomer(updatedCustomer);
        }
      }
    }
  }, [displayCustomers, selectedCustomer]);

  // Handle customer selection
  const handleSelectCustomer = (customer: Customer) => {
    // Ensure we select the enriched version if available
    const enriched =
      displayCustomers.find((c) => c.id === customer.id) || customer;
    setSelectedCustomer(enriched);
    // On mobile, slide to detail view
    if (window.innerWidth < 1024) {
      setMobileView('detail');
    }
  };

  // Handle add customer button
  const handleAddCustomer = () => {
    setCustomerToEdit(null);
    setDialogOpen(true);
  };

  // Handle edit customer button
  const handleEditCustomer = (customer: Customer) => {
    setCustomerToEdit(customer);
    setDialogOpen(true);
  };

  // Handle filter button click
  const handleFilterCustomers = (filters: any) => {
    // Implement filtering logic
  };

  // Handle add note - uses actual logged in user's name
  const handleAddNote = (customerId: string, content: string) => {
    if (content.trim()) {
      // Get the user's display name from auth context
      const userName =
        user?.first_name && user?.last_name
          ? `${user.first_name} ${user.last_name}`.trim()
          : user?.first_name || user?.email?.split("@")[0] || "Staff Member";

      addNote.mutate(
        {
          customerId,
          content,
          createdBy: userName,
        },
        {
          onSuccess: () => {
            refetchNotes();
            refetchActivities();
          },
        },
      );
    }
  };

  // Handle add tag
  const handleAddTag = (customerId: string, tag: string) => {
    if (!tag.trim()) return;

    const customer = customers.find((c) => c.id === customerId);
    if (customer) {
      const updatedTags = [...(customer.tags || [])];
      if (!updatedTags.includes(tag)) {
        updatedTags.push(tag);
        updateTags.mutate({ customerId, tags: updatedTags });
      }
    }
  };

  // Handle remove tag
  const handleRemoveTag = (customerId: string, tag: string) => {
    const customer = customers.find((c) => c.id === customerId);
    if (customer && customer.tags) {
      const updatedTags = customer.tags.filter((t) => t !== tag);
      updateTags.mutate({ customerId, tags: updatedTags });
    }
  };

  // Handle customer updates
  const handleUpdateCustomer = (
    customer: Customer,
    updates: Partial<Customer>,
  ) => {
    const updatedCustomer = { ...customer, ...updates };
    setSelectedCustomer(updatedCustomer);
    // The actual database update is handled by the LoyaltyManagement component
  };

  // Total spent from all sources (POS + Room) - using enriched data
  const totalSpent = displayCustomers.reduce(
    (sum, customer) => sum + customer.total_spent,
    0,
  );

  // Average order value calculation
  const totalVisits = displayCustomers.reduce(
    (sum, customer) => sum + customer.visit_count,
    0,
  );
  const averageOrderValue = totalVisits > 0 ? totalSpent / totalVisits : 0;

  // Loyal customers: Gold tier and above (Diamond, Platinum, Gold)
  const loyalCustomers = displayCustomers.filter(
    (customer) =>
      customer.loyalty_tier === "Diamond" ||
      customer.loyalty_tier === "Platinum" ||
      customer.loyalty_tier === "Gold",
  ).length;

  const registeredCustomers = displayCustomers.filter(
    (c) => c.id !== "walk-in-customer",
  );
  const walkInCustomer = displayCustomers.find(
    (c) => c.id === "walk-in-customer",
  );
  const walkInRevenue = walkInCustomer?.total_spent || 0;
  const registeredRevenue = totalSpent - walkInRevenue;
  const sortedTiers = [...loyaltyTiers].sort(
    (a, b) => (a.display_order ?? 0) - (b.display_order ?? 0),
  );
  const hasTierSpendConflict = sortedTiers.some(
    (t, idx) => idx > 0 && (t.min_spent ?? 0) < (sortedTiers[idx - 1].min_spent ?? 0),
  );

  return (
    <FeatureLock feature="customers.basic" interceptClicks={true}>
    <div className="h-screen flex flex-col overflow-hidden bg-slate-100 dark:bg-slate-950">
      {/* Enable real-time updates for all customer-related data */}
      <RealtimeCustomers />

      {/* Compact Header + Rich Swadeshi Colored KPIs */}
      <div className="p-2.5 sm:p-5 pb-2 sm:pb-3 flex-shrink-0">
        {isMobile ? (
          <div className="space-y-2">
            {/* Row 1: Title + Stats toggle + Single + Add CTA */}
            <div className="flex items-center justify-between gap-2 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl px-3 py-2 shadow-sm">
              <div className="flex items-center gap-2 min-w-0">
                <div className="w-8 h-8 bg-gradient-to-br from-[#f97316] to-[#ea580c] rounded-lg text-white flex items-center justify-center shrink-0">
                  <Heart className="h-4 w-4" />
                </div>
                <div className="min-w-0">
                  <div className="flex items-center gap-1.5">
                    <h1 className="text-sm font-bold text-slate-900 dark:text-white truncate">
                      Customers
                    </h1>
                    <span className="px-1.5 py-0.5 rounded-full text-[9px] font-bold text-white bg-emerald-600 shrink-0">
                      LIVE
                    </span>
                  </div>
                  <p className="text-[10px] text-slate-500 dark:text-slate-400 truncate">
                    {registeredCustomers.length} registered{walkInCustomer ? " · +1 walk-in" : ""}
                  </p>
                </div>
              </div>
              <div className="flex items-center gap-1.5 shrink-0">
                <button
                  type="button"
                  onClick={() => setExpandStats((v) => !v)}
                  className="px-2 py-1.5 rounded-lg text-[10px] font-bold border border-indigo-200 bg-indigo-50 text-[#1e3a8a] dark:bg-indigo-950/60 dark:text-indigo-200 dark:border-indigo-800"
                >
                  {expandStats ? "Hide" : "Stats"}
                </button>
                <Button
                  size="sm"
                  onClick={handleAddCustomer}
                  className="h-7 px-2.5 text-[11px] font-bold bg-gradient-to-r from-[#f97316] to-[#ea580c] text-white rounded-lg"
                >
                  <Plus className="h-3 w-3 mr-0.5" />
                  Add
                </Button>
              </div>
            </div>

            {/* Row 2: Ultra-compact saturated 4-tile KPI ribbon (~46px tall) */}
            <div className="grid grid-cols-4 gap-1.5">
              <div className="rounded-xl px-2 py-1.5 text-white text-center bg-gradient-to-br from-[#0f2547] to-[#1d4ed8]">
                <div className="text-[9px] font-semibold text-white/80 uppercase leading-none">Reg</div>
                <div className="text-xs font-bold tabular-nums mt-1 leading-none">{registeredCustomers.length}</div>
              </div>
              <div className="rounded-xl px-2 py-1.5 text-white text-center bg-gradient-to-br from-emerald-600 to-emerald-700">
                <div className="text-[9px] font-semibold text-white/80 uppercase leading-none">Rev</div>
                <div className="text-xs font-bold tabular-nums mt-1 leading-none truncate">
                  <CurrencyDisplay amount={registeredRevenue} className="text-xs font-bold text-white" />
                </div>
              </div>
              <div className="rounded-xl px-2 py-1.5 text-white text-center bg-gradient-to-br from-[#f97316] to-[#ea580c]">
                <div className="text-[9px] font-semibold text-white/85 uppercase leading-none">Avg</div>
                <div className="text-xs font-bold tabular-nums mt-1 leading-none truncate">
                  <CurrencyDisplay amount={Math.round(averageOrderValue)} className="text-xs font-bold text-white" />
                </div>
              </div>
              <div className="rounded-xl px-2 py-1.5 text-white text-center bg-gradient-to-br from-amber-600 to-amber-700">
                <div className="text-[9px] font-semibold text-white/85 uppercase leading-none">Loyal</div>
                <div className="text-xs font-bold tabular-nums mt-1 leading-none">{loyalCustomers}</div>
              </div>
            </div>

            {expandStats && (
              <div className="grid grid-cols-2 gap-1.5">
                <div className="rounded-xl p-2.5 text-white bg-gradient-to-br from-[#0f2547] to-[#1e3a8a]">
                  <p className="text-[10px] text-white/75">Walk-in Sales</p>
                  <CurrencyDisplay amount={walkInRevenue} className="text-sm font-bold text-white tabular-nums" />
                </div>
                <div className="rounded-xl p-2.5 text-white bg-gradient-to-br from-emerald-600 to-teal-700">
                  <p className="text-[10px] text-white/80">Total Revenue</p>
                  <CurrencyDisplay amount={totalSpent} className="text-sm font-bold text-white tabular-nums" />
                </div>
              </div>
            )}

            {/* Row 3: Compact 5-button tool bar — zero clipping */}
            <div className="grid grid-cols-5 gap-1">
              <button
                type="button"
                onClick={() => setShowQRGenerator(true)}
                className="rounded-xl py-1.5 px-1 text-[10px] font-bold text-white bg-[#1e3a8a] truncate"
              >
                QR
              </button>
              <button
                type="button"
                onClick={() => setShowSegments(true)}
                className="rounded-xl py-1.5 px-1 text-[10px] font-bold text-white bg-[#ea580c] truncate"
              >
                Segments
              </button>
              <button
                type="button"
                onClick={() => setShowPointsSettings(true)}
                className="rounded-xl py-1.5 px-1 text-[10px] font-bold text-white bg-emerald-600 truncate"
              >
                Loyalty
              </button>
              <button
                type="button"
                onClick={() => setShowTierManager(true)}
                className="rounded-xl py-1.5 px-1 text-[10px] font-bold text-white bg-violet-600 truncate"
              >
                Tiers ({loyaltyTiers.length})
              </button>
              <button
                type="button"
                onClick={() => mergeDuplicateCustomers.mutate()}
                disabled={mergeDuplicateCustomers.isPending}
                className="rounded-xl py-1.5 px-1 text-[10px] font-bold text-white bg-amber-600 truncate disabled:opacity-60"
              >
                Merge
              </button>
            </div>
          </div>
        ) : (
          /* Desktop Header */
          <div className="space-y-3">
            <div className="flex flex-wrap items-center justify-between gap-3">
              <div className="flex items-center gap-3 min-w-0">
                <div className="p-2.5 bg-gradient-to-br from-[#f97316] to-[#ea580c] rounded-xl shadow-sm flex-shrink-0">
                  <Heart className="h-5 w-5 text-white" />
                </div>
                <div className="min-w-0">
                  <div className="flex items-center gap-2">
                    <h1 className="text-xl sm:text-2xl font-bold text-slate-900 dark:text-white truncate">
                      Customers &amp; Loyalty
                    </h1>
                    <span className="px-2 py-0.5 rounded-full text-[10px] font-bold text-white bg-emerald-600">
                      LIVE
                    </span>
                  </div>
                  <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                    {restaurantName ? `${restaurantName} · ` : ""}
                    {registeredCustomers.length} registered{walkInCustomer ? " · +1 walk-in" : ""}
                  </p>
                </div>
              </div>

              <div className="flex flex-wrap gap-2">
                <Button
                  size="sm"
                  className="gap-1.5 text-xs bg-[#1e3a8a] hover:bg-[#0f2547] text-white"
                  onClick={() => setShowQRGenerator(true)}
                >
                  <QrCode className="h-3.5 w-3.5" />
                  QR Enroll
                </Button>
                <Button
                  size="sm"
                  className="gap-1.5 text-xs bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white"
                  onClick={() => setShowSegments(true)}
                >
                  <Layers className="h-3.5 w-3.5" />
                  Segments
                </Button>
                <Button
                  size="sm"
                  className="gap-1.5 text-xs bg-emerald-600 hover:bg-emerald-700 text-white"
                  onClick={() => setShowPointsSettings(true)}
                >
                  <Settings className="h-3.5 w-3.5" />
                  Loyalty Settings
                </Button>
                <Button
                  size="sm"
                  className="gap-1.5 text-xs bg-violet-600 hover:bg-violet-700 text-white"
                  onClick={() => setShowTierManager(true)}
                >
                  <Crown className="h-3.5 w-3.5" />
                  Manage Tiers ({loyaltyTiers.length})
                </Button>
                <Button
                  size="sm"
                  variant="outline"
                  className="gap-1.5 text-xs border-amber-400 text-amber-800 dark:text-amber-300 hover:bg-amber-50 dark:hover:bg-amber-950/30"
                  onClick={() => mergeDuplicateCustomers.mutate()}
                  disabled={mergeDuplicateCustomers.isPending}
                >
                  <Merge className="h-3.5 w-3.5" />
                  {mergeDuplicateCustomers.isPending ? "Merging..." : "Merge Duplicates"}
                </Button>
              </div>
            </div>

            {/* Desktop Rich Swadeshi Saturated KPI Cards */}
            <div className="grid grid-cols-4 gap-3">
              <div className="bg-gradient-to-br from-[#0f2547] to-[#1d4ed8] rounded-2xl p-3.5 shadow-md text-white">
                <div className="flex items-center justify-between">
                  <p className="text-xs font-semibold text-white/85">Registered Customers</p>
                  <Users className="h-4 w-4 text-white/75" />
                </div>
                <p className="text-2xl font-bold text-white tabular-nums mt-1">{registeredCustomers.length}</p>
                <p className="text-[11px] text-white/75 mt-0.5">{walkInCustomer ? "+1 walk-in account" : "All verified"}</p>
              </div>

              <div className="bg-gradient-to-br from-emerald-600 to-emerald-700 rounded-2xl p-3.5 shadow-md text-white">
                <div className="flex items-center justify-between">
                  <p className="text-xs font-semibold text-white/85">Total Revenue</p>
                  <TrendingUp className="h-4 w-4 text-white/75" />
                </div>
                <div className="mt-1">
                  <CurrencyDisplay amount={totalSpent} className="text-2xl font-bold text-white tabular-nums" />
                </div>
                <p className="text-[11px] text-white/80 mt-0.5">
                  Walk-in: <CurrencyDisplay amount={walkInRevenue} className="text-[11px] text-white/90 font-semibold" />
                </p>
              </div>

              <div className="bg-gradient-to-br from-[#f97316] to-[#ea580c] rounded-2xl p-3.5 shadow-md text-white">
                <div className="flex items-center justify-between">
                  <p className="text-xs font-semibold text-white/90">Average Order Value</p>
                  <TrendingUp className="h-4 w-4 text-white/80" />
                </div>
                <div className="mt-1">
                  <CurrencyDisplay amount={Math.round(averageOrderValue)} className="text-2xl font-bold text-white tabular-nums" />
                </div>
                <p className="text-[11px] text-white/85 mt-0.5">{totalVisits.toLocaleString()} total orders</p>
              </div>

              <div className="bg-gradient-to-br from-amber-600 to-amber-700 rounded-2xl p-3.5 shadow-md text-white">
                <div className="flex items-center justify-between">
                  <p className="text-xs font-semibold text-white/90">Loyal Users</p>
                  <Heart className="h-4 w-4 text-white/80" />
                </div>
                <p className="text-2xl font-bold text-white tabular-nums mt-1">{loyalCustomers}</p>
                <p className="text-[11px] text-white/85 mt-0.5">Gold / Platinum / Diamond</p>
              </div>
            </div>
          </div>
        )}
      </div>

      {/* ── Dialogs ── */}

      {/* 0. Smart Segments Dialog */}
      <Dialog open={showSegments} onOpenChange={setShowSegments}>
        <DialogContent className="max-w-4xl max-h-[88vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>Smart Customer Segments</DialogTitle>
            <DialogDescription>
              Auto-grouped audiences across {registeredCustomers.length} registered customers
            </DialogDescription>
          </DialogHeader>
          <CustomerSegments
            customers={registeredCustomers.map((c) => ({
              id: c.id,
              name: c.name,
              email: c.email || "",
              phone: c.phone || "",
              loyalty_points: c.loyalty_points || 0,
              total_spent: c.total_spent || 0,
              visit_count: c.visit_count || 0,
              last_visit_date: c.last_visit_date || null,
              birthday: (c as any).birthday || null,
            }))}
          />
        </DialogContent>
      </Dialog>

      {/* 1. QR Code Dialog */}
      <Dialog open={showQRGenerator} onOpenChange={setShowQRGenerator}>
        <DialogContent className="max-w-3xl p-4 sm:p-6">
          <DialogHeader>
            <DialogTitle>Customer Self-Enrollment</DialogTitle>
          </DialogHeader>
          <QRCodeGenerator />
        </DialogContent>
      </Dialog>

      {/* 2. Loyalty Points Settings Dialog — Swadeshi Navy/Orange/Emerald with live examples */}
      <Dialog open={showPointsSettings} onOpenChange={setShowPointsSettings}>
        <DialogContent className="sm:max-w-[540px] max-h-[90vh] flex flex-col p-0 gap-0 overflow-hidden [&>button]:text-white [&>button]:top-3.5 [&>button]:right-3.5">
          <div className="bg-gradient-to-r from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] px-5 py-4 text-white flex-shrink-0">
            <div className="flex items-center gap-3 pr-6">
              <div className="p-2 bg-gradient-to-br from-[#f97316] to-[#ea580c] rounded-xl shrink-0">
                <Gift className="h-5 w-5 text-white" />
              </div>
              <div className="min-w-0">
                <DialogTitle className="text-white text-base font-bold">
                  Loyalty Program Settings
                </DialogTitle>
                <DialogDescription className="text-white/75 text-xs mt-0.5">
                  Configure how customers earn &amp; redeem points
                </DialogDescription>
              </div>
            </div>
          </div>

          <div className="p-4 sm:p-5 space-y-4 overflow-y-auto flex-1">
            {/* Master Toggle */}
            <div className="flex items-center justify-between p-3 rounded-xl bg-slate-50 dark:bg-slate-800/70 border border-slate-200 dark:border-slate-700">
              <div className="flex items-center gap-2.5 min-w-0">
                <div className={`p-1.5 rounded-lg ${loyaltyEnabled ? "bg-emerald-100 dark:bg-emerald-950/60" : "bg-slate-200 dark:bg-slate-700"}`}>
                  <Star className={`h-4 w-4 ${loyaltyEnabled ? "text-emerald-600 dark:text-emerald-400" : "text-slate-400"}`} />
                </div>
                <div className="min-w-0">
                  <Label className="text-sm font-bold">Loyalty Program</Label>
                  <p className="text-[11px] text-slate-500 dark:text-slate-400 truncate">
                    {loyaltyEnabled ? "Customers earn & redeem points on every order" : "Paused — no new points issued"}
                  </p>
                </div>
              </div>
              <Button
                type="button"
                size="sm"
                className={`rounded-full px-3.5 text-xs font-bold shrink-0 ${
                  loyaltyEnabled
                    ? "bg-emerald-600 hover:bg-emerald-700 text-white"
                    : "bg-slate-400 hover:bg-slate-500 text-white"
                }`}
                onClick={() => setLoyaltyEnabled(!loyaltyEnabled)}
              >
                {loyaltyEnabled ? "✓ Active" : "Paused"}
              </Button>
            </div>

            <fieldset
              disabled={!loyaltyEnabled}
              className={`space-y-4 border-0 p-0 m-0 transition-opacity ${!loyaltyEnabled ? "opacity-50" : ""}`}
            >
              {/* Step 1: Earn Rule */}
              <div className="rounded-xl border border-blue-200 dark:border-blue-900 overflow-hidden">
                <div className="bg-gradient-to-r from-[#0f2547] to-[#1e3a8a] px-3.5 py-2 text-white flex items-center justify-between">
                  <span className="text-xs font-bold flex items-center gap-1.5">
                    <TrendingUp className="h-3.5 w-3.5" /> How Points Are Earned
                  </span>
                  <span className="text-[10px] font-semibold bg-white/20 px-2 py-0.5 rounded-full">Step 1</span>
                </div>
                <div className="p-3.5 bg-indigo-50/70 dark:bg-indigo-950/30 space-y-3">
                  <div className="rounded-lg bg-white dark:bg-slate-900 border border-indigo-200/70 dark:border-indigo-800/50 px-3 py-2 text-xs font-medium">
                    On every <strong className="tabular-nums text-[#1e3a8a] dark:text-indigo-300">₹{spendThreshold || "___"}</strong> spent, customer earns{" "}
                    <strong className="tabular-nums text-[#1e3a8a] dark:text-indigo-300">
                      {pointsPerAmount || "___"} {parsedPointsPerAmount === 1 ? "point" : "points"}
                    </strong>
                  </div>
                  <div className="grid grid-cols-2 gap-3">
                    <div className="space-y-1">
                      <Label className="text-[11px] font-semibold text-slate-600 dark:text-slate-300">For every ₹ (spend)</Label>
                      <Input
                        type="number"
                        min={1}
                        value={spendThreshold}
                        onChange={(e) => setSpendThreshold(e.target.value)}
                        placeholder="e.g. 100"
                        className="bg-white dark:bg-slate-900 font-semibold tabular-nums"
                      />
                    </div>
                    <div className="space-y-1">
                      <Label className="text-[11px] font-semibold text-slate-600 dark:text-slate-300">Points earned</Label>
                      <Input
                        type="number"
                        min={0}
                        value={pointsPerAmount}
                        onChange={(e) => setPointsPerAmount(e.target.value)}
                        placeholder="e.g. 1"
                        className="bg-white dark:bg-slate-900 font-semibold tabular-nums"
                      />
                    </div>
                  </div>
                  {parsedSpendThreshold > 0 && Number.isFinite(parsedPointsPerAmount) && (
                    <p className="text-[11px] font-semibold text-[#1e3a8a] dark:text-indigo-300 tabular-nums">
                      Example: ₹850 bill → earns {Math.floor(850 / parsedSpendThreshold) * parsedPointsPerAmount} pts
                    </p>
                  )}
                </div>
              </div>

              {/* Step 2: Redeem Rule */}
              <div className="rounded-xl border border-orange-200 dark:border-orange-900 overflow-hidden">
                <div className="bg-gradient-to-r from-[#f97316] to-[#ea580c] px-3.5 py-2 text-white flex items-center justify-between">
                  <span className="text-xs font-bold flex items-center gap-1.5">
                    <Gift className="h-3.5 w-3.5" /> How Points Are Used
                  </span>
                  <span className="text-[10px] font-semibold bg-white/20 px-2 py-0.5 rounded-full">Step 2</span>
                </div>
                <div className="p-3.5 bg-orange-50/70 dark:bg-orange-950/30 space-y-3">
                  <div className="rounded-lg bg-white dark:bg-slate-900 border border-orange-200/70 dark:border-orange-800/50 px-3 py-2 text-xs font-medium">
                    <strong className="tabular-nums text-[#ea580c] dark:text-orange-300">1 point = ₹{amountPerPoint || "___"}</strong> discount · Up to{" "}
                    <strong className="tabular-nums text-[#ea580c] dark:text-orange-300">{maxRedemptionPercentage || "___"}%</strong> of bill
                  </div>
                  <div className="grid grid-cols-2 gap-3">
                    <div className="space-y-1">
                      <Label className="text-[11px] font-semibold text-slate-600 dark:text-slate-300">1 point = ₹ ?</Label>
                      <Input
                        type="number"
                        min={0}
                        step="0.5"
                        value={amountPerPoint}
                        onChange={(e) => setAmountPerPoint(e.target.value)}
                        placeholder="e.g. 1"
                        className="bg-white dark:bg-slate-900 font-semibold tabular-nums"
                      />
                    </div>
                    <div className="space-y-1">
                      <Label className="text-[11px] font-semibold text-slate-600 dark:text-slate-300">Max bill % payable</Label>
                      <Input
                        type="number"
                        min={0}
                        max={100}
                        value={maxRedemptionPercentage}
                        onChange={(e) => setMaxRedemptionPercentage(e.target.value)}
                        placeholder="e.g. 50"
                        className="bg-white dark:bg-slate-900 font-semibold tabular-nums"
                      />
                    </div>
                  </div>
                  {parsedAmountPerPoint > 0 && Number.isFinite(parsedMaxRedemption) && (
                    <p className="text-[11px] font-semibold text-[#c2410c] dark:text-orange-300 tabular-nums">
                      Example: On ₹500 bill, max ₹{Math.round((500 * Math.min(100, Math.max(0, parsedMaxRedemption))) / 100)} off (
                      {Math.ceil(Math.round((500 * Math.min(100, Math.max(0, parsedMaxRedemption))) / 100) / parsedAmountPerPoint)} pts)
                    </p>
                  )}
                </div>
              </div>

              {/* Step 3: Expiry */}
              <div className="rounded-xl border border-emerald-200 dark:border-emerald-900 overflow-hidden">
                <div className="bg-gradient-to-r from-emerald-600 to-emerald-700 px-3.5 py-2 text-white flex items-center justify-between">
                  <span className="text-xs font-bold">Points Expiry</span>
                  <span className="text-[10px] font-semibold bg-white/20 px-2 py-0.5 rounded-full">Step 3</span>
                </div>
                <div className="p-3.5 bg-emerald-50/70 dark:bg-emerald-950/30 space-y-1.5">
                  <Label className="text-[11px] font-semibold text-slate-600 dark:text-slate-300">
                    Expire after how many days?
                  </Label>
                  <Input
                    type="number"
                    min={1}
                    value={pointsExpiryDays}
                    onChange={(e) => setPointsExpiryDays(e.target.value)}
                    placeholder="Leave empty = never expire"
                    className="bg-white dark:bg-slate-900 font-semibold tabular-nums"
                  />
                  <p className="text-[11px] font-semibold text-emerald-700 dark:text-emerald-300">
                    {parsedExpiryDays && parsedExpiryDays > 0
                      ? `Points expire ${parsedExpiryDays} days after earning`
                      : "Points will never expire ✓"}
                  </p>
                </div>
              </div>

              {/* Live Summary Badges (always visible) */}
              <div className="flex flex-wrap gap-1.5 pt-1">
                <Badge className="bg-[#1e3a8a] text-white text-[11px] tabular-nums">
                  ₹{spendThreshold || 0} → {pointsPerAmount || 0} {parsedPointsPerAmount === 1 ? "pt" : "pts"}
                </Badge>
                <Badge className="bg-[#ea580c] text-white text-[11px] tabular-nums">
                  1 pt = ₹{amountPerPoint || 0}
                </Badge>
                <Badge className="bg-amber-600 text-white text-[11px] tabular-nums">
                  Max {maxRedemptionPercentage || 0}% bill
                </Badge>
                <Badge className="bg-emerald-600 text-white text-[11px]">
                  {parsedExpiryDays && parsedExpiryDays > 0 ? `${parsedExpiryDays}d expiry` : "No expiry ✓"}
                </Badge>
              </div>
            </fieldset>
          </div>

          {/* Contained Footer — zero white bleed */}
          <div className="px-4 py-3 border-t border-slate-200 dark:border-slate-800 bg-slate-50 dark:bg-slate-900 flex items-center justify-end gap-2 flex-shrink-0">
            <Button variant="outline" size="sm" onClick={() => setShowPointsSettings(false)}>
              Cancel
            </Button>
            <Button
              size="sm"
              className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold px-5"
              onClick={saveProgramSettings}
            >
              Save Settings
            </Button>
          </div>
        </DialogContent>
      </Dialog>

      {/* 3. Manage Loyalty Tiers Dialog — Rich Color Cards + Visual Swatches + Conflict Check */}
      <Dialog
        open={showTierManager}
        onOpenChange={(open) => {
          setShowTierManager(open);
          if (!open) setEditingTier(null);
        }}
      >
        <DialogContent className="sm:max-w-[640px] max-h-[88vh] flex flex-col p-0 gap-0 overflow-hidden [&>button]:text-white [&>button]:top-3.5 [&>button]:right-3.5">
          <div
            className={`bg-gradient-to-r ${
              editingTier ? resolveTierSwatch(editingTier.color).grad : "from-[#0f2547] to-[#1d4ed8]"
            } px-5 py-4 text-white flex-shrink-0`}
          >
            <DialogTitle className="text-white text-base font-bold pr-6">
              {editingTier
                ? `${editingTier.id ? "Edit" : "Create"} Loyalty Tier`
                : `Manage Loyalty Tiers (${sortedTiers.length})`}
            </DialogTitle>
            <DialogDescription className="text-white/80 text-xs mt-0.5">
              {editingTier
                ? "Set spending thresholds, visit count, multiplier, color & perks"
                : "Auto-upgrade guests based on spend, points & visits"}
            </DialogDescription>
          </div>

          {editingTier ? (
            <>
              <div className="p-4 sm:p-5 space-y-4 overflow-y-auto flex-1">
                <div className="grid grid-cols-2 gap-3">
                  <div className="space-y-1">
                    <Label className="text-xs font-semibold">Tier Name *</Label>
                    <Input
                      value={editingTier.name}
                      onChange={(e) => setEditingTier({ ...editingTier, name: e.target.value })}
                      placeholder="e.g. Gold, Diamond"
                    />
                  </div>
                  <div className="space-y-1">
                    <Label className="text-xs font-semibold">Points Required</Label>
                    <Input
                      type="number"
                      min="0"
                      value={editingTier.points_required}
                      onChange={(e) => setEditingTier({ ...editingTier, points_required: Number(e.target.value) })}
                    />
                  </div>
                  <div className="space-y-1">
                    <Label className="text-xs font-semibold">Min Total Spend (₹)</Label>
                    <Input
                      type="number"
                      min="0"
                      value={editingTier.min_spent}
                      onChange={(e) => setEditingTier({ ...editingTier, min_spent: Number(e.target.value) })}
                    />
                  </div>
                  <div className="space-y-1">
                    <Label className="text-xs font-semibold">Min Visits</Label>
                    <Input
                      type="number"
                      min="0"
                      value={editingTier.min_visits}
                      onChange={(e) => setEditingTier({ ...editingTier, min_visits: Number(e.target.value) })}
                    />
                  </div>
                  <div className="space-y-1">
                    <Label className="text-xs font-semibold">Points Multiplier (×)</Label>
                    <Input
                      type="number"
                      min="1"
                      step="0.1"
                      value={editingTier.points_multiplier}
                      onChange={(e) => setEditingTier({ ...editingTier, points_multiplier: Number(e.target.value) })}
                    />
                  </div>
                  <div className="space-y-1">
                    <Label className="text-xs font-semibold">Display Order</Label>
                    <Input
                      type="number"
                      min="1"
                      value={editingTier.display_order}
                      onChange={(e) => setEditingTier({ ...editingTier, display_order: Number(e.target.value) })}
                    />
                  </div>
                </div>

                {/* Visual Color Swatches — replaces broken blank Color Class dropdown */}
                <div className="space-y-1.5">
                  <Label className="text-xs font-semibold">
                    Tier Color ({resolveTierSwatch(editingTier.color).name})
                  </Label>
                  <div className="flex flex-wrap gap-2">
                    {TIER_SWATCHES.map((swatch) => {
                      const active = resolveTierSwatch(editingTier.color).value === swatch.value;
                      return (
                        <button
                          key={swatch.value}
                          type="button"
                          onClick={() => setEditingTier({ ...editingTier, color: swatch.value })}
                          className={`px-2.5 py-1.5 rounded-lg text-[11px] font-bold text-white bg-gradient-to-br ${swatch.grad} ${
                            active ? "ring-2 ring-offset-2 ring-[#f97316]" : "opacity-85 hover:opacity-100"
                          }`}
                        >
                          {active ? "✓ " : ""}
                          {swatch.name}
                        </button>
                      );
                    })}
                  </div>
                </div>

                <div className="space-y-1">
                  <Label className="text-xs font-semibold">Benefits (comma-separated)</Label>
                  <Input
                    value={(editingTier.benefits || []).join(", ")}
                    onChange={(e) =>
                      setEditingTier({
                        ...editingTier,
                        benefits: e.target.value
                          .split(",")
                          .map((b) => b.trim())
                          .filter(Boolean),
                      })
                    }
                    placeholder="e.g. 10% discount, Free dessert on birthday, Priority seating"
                  />
                </div>
              </div>

              <div className="px-4 py-3 border-t border-slate-200 dark:border-slate-800 bg-slate-50 dark:bg-slate-900 flex items-center justify-end gap-2 flex-shrink-0">
                <Button variant="outline" size="sm" onClick={() => setEditingTier(null)}>
                  Cancel
                </Button>
                <Button
                  size="sm"
                  onClick={() => saveTierMutation.mutate(editingTier)}
                  disabled={!editingTier.name || saveTierMutation.isPending}
                  className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold"
                >
                  {saveTierMutation.isPending
                    ? "Saving..."
                    : editingTier.id
                      ? "Update Tier"
                      : "Create Tier"}
                </Button>
              </div>
            </>
          ) : (
            <div className="p-4 sm:p-5 space-y-3 overflow-y-auto flex-1">
              {hasTierSpendConflict && (
                <div className="flex items-start gap-2 rounded-xl border border-amber-400 bg-amber-50 dark:bg-amber-950/40 px-3 py-2 text-xs font-medium text-amber-900 dark:text-amber-200">
                  <AlertTriangle className="h-4 w-4 text-amber-600 shrink-0 mt-0.5" />
                  <span>Check tier order: a higher-order tier has a lower min spend than the tier before it.</span>
                </div>
              )}

              {sortedTiers.length === 0 && (
                <p className="text-center text-slate-500 py-6 text-sm">
                  No tiers configured yet. Add your first tier below.
                </p>
              )}

              <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                {sortedTiers.map((tier) => {
                  const swatch = resolveTierSwatch(tier.color);
                  return (
                    <div
                      key={tier.id}
                      className={`rounded-2xl p-3.5 text-white bg-gradient-to-br ${swatch.grad} shadow-md space-y-2.5`}
                    >
                      <div className="flex items-center justify-between gap-2">
                        <div className="flex items-center gap-1.5 min-w-0">
                          <span className="px-1.5 py-0.5 rounded bg-black/25 text-[10px] font-bold tabular-nums">
                            #{tier.display_order}
                          </span>
                          <span className="font-bold text-sm truncate">{tier.name}</span>
                          <span className="px-2 py-0.5 rounded-full bg-white/25 text-[10px] font-bold shrink-0">
                            {tier.points_multiplier}×
                          </span>
                        </div>
                        <div className="flex gap-1 shrink-0">
                          <button
                            type="button"
                            onClick={() => setEditingTier(tier)}
                            className="p-1.5 rounded-lg bg-white/20 hover:bg-white/30"
                            aria-label={`Edit ${tier.name}`}
                          >
                            <Edit2 className="h-3.5 w-3.5" />
                          </button>
                          <button
                            type="button"
                            onClick={() => deleteTierMutation.mutate(tier.id)}
                            className="p-1.5 rounded-lg bg-black/25 hover:bg-rose-600"
                            aria-label={`Delete ${tier.name}`}
                          >
                            <Trash2 className="h-3.5 w-3.5" />
                          </button>
                        </div>
                      </div>

                      <div className="grid grid-cols-3 gap-2 text-[11px]">
                        <div>
                          <div className="text-white/75">Min Pts</div>
                          <div className="font-bold tabular-nums">{tier.points_required}</div>
                        </div>
                        <div>
                          <div className="text-white/75">Min Spend</div>
                          <div className="font-bold tabular-nums">₹{tier.min_spent}</div>
                        </div>
                        <div>
                          <div className="text-white/75">Visits</div>
                          <div className="font-bold tabular-nums">
                            {tier.min_visits} {tier.min_visits === 1 ? "visit" : "visits"}
                          </div>
                        </div>
                      </div>

                      {tier.benefits && tier.benefits.length > 0 && (
                        <div className="flex flex-wrap gap-1 pt-2 border-t border-white/20">
                          {tier.benefits.map((b, i) => (
                            <span key={i} className="px-2 py-0.5 rounded-full bg-white/20 text-[10px] font-semibold">
                              {b}
                            </span>
                          ))}
                        </div>
                      )}
                    </div>
                  );
                })}
              </div>

              <Button
                className="w-full gap-2 bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold mt-2"
                onClick={() =>
                  setEditingTier({
                    id: "",
                    restaurant_id: restaurantId || "",
                    name: "",
                    points_required: 0,
                    min_spent: 0,
                    min_visits: 1,
                    points_multiplier: 1,
                    benefits: [],
                    color: "bg-amber-700",
                    display_order: sortedTiers.length + 1,
                    created_at: "",
                    updated_at: "",
                  })
                }
              >
                <Plus className="h-4 w-4" />
                Add New Tier
              </Button>
            </div>
          )}
        </DialogContent>
      </Dialog>

      {isLoadingCustomers && customers.length === 0 ? (
        <div className="flex-1 flex items-center justify-center p-8">
          <div className="animate-pulse space-y-4 w-full max-w-md">
            <div className="h-8 w-48 bg-white/50 rounded mb-4"></div>
            <div className="h-64 bg-white/50 rounded"></div>
            <div className="h-32 bg-white/50 rounded"></div>
          </div>
        </div>
      ) : (
        <div className="px-2.5 sm:px-5 pb-3 sm:pb-5 flex-1 min-h-0">

          {/* ── MOBILE: single panel at a time (hidden on lg+) ── */}
          <div className="lg:hidden h-full flex flex-col min-h-0">
            {mobileView === "list" ? (
              <div className="flex-1 min-h-0">
                {customers.length === 0 ? (
                  <div className="h-full bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm flex flex-col items-center justify-center text-center p-8">
                    <div className="rounded-full bg-orange-50 dark:bg-orange-950/50 p-5 mb-4">
                      <User className="h-10 w-10 text-[#ea580c]" />
                    </div>
                    <h3 className="text-lg font-bold text-slate-900 dark:text-white">No Customers Found</h3>
                    <p className="text-xs text-slate-500 mt-1 max-w-md">
                      Add your first customer to start tracking orders and loyalty points.
                    </p>
                    <Button
                      className="mt-4 bg-gradient-to-r from-[#f97316] to-[#ea580c] text-white"
                      onClick={handleAddCustomer}
                    >
                      Add Your First Customer
                    </Button>
                  </div>
                ) : (
                  <CustomerList
                    customers={displayCustomers}
                    loading={isLoadingCustomers}
                    selectedCustomerId={selectedCustomer?.id || null}
                    onSelectCustomer={handleSelectCustomer}
                    onAddCustomer={handleAddCustomer}
                    onFilterCustomers={handleFilterCustomers}
                    hideHeaderAdd={true}
                  />
                )}
              </div>
            ) : (
              <div className="flex-1 min-h-0">
                <CustomerFullProfile
                  customer={selectedCustomer}
                  notes={customerNotes}
                  activities={customerActivities}
                  loading={isLoadingOrders}
                  onBack={() => setMobileView("list")}
                  onEditCustomer={handleEditCustomer}
                  onDeleteCustomer={(customerId) => {
                    deleteCustomer.mutate(customerId, {
                      onSuccess: () => {
                        setSelectedCustomer(null);
                        setMobileView("list");
                      },
                    });
                  }}
                  onAddNote={handleAddNote}
                  onAddTag={handleAddTag}
                  onRemoveTag={handleRemoveTag}
                  onUpdateCustomer={handleUpdateCustomer}
                />
              </div>
            )}
          </div>

          {/* ── DESKTOP lg+: side-by-side (UNCHANGED) ── */}
          <div className="hidden lg:grid lg:grid-cols-12 gap-6 h-full">
            <div className="lg:col-span-5 xl:col-span-4 h-full min-h-0">
              <CustomerList
                customers={displayCustomers}
                loading={isLoadingCustomers}
                selectedCustomerId={selectedCustomer?.id || null}
                onSelectCustomer={handleSelectCustomer}
                onAddCustomer={handleAddCustomer}
                onFilterCustomers={handleFilterCustomers}
              />
            </div>
            <div className="lg:col-span-7 xl:col-span-8 h-full min-h-0">
              {customers.length === 0 ? (
                <div className="h-full bg-white/80 backdrop-blur-xl border border-white/20 rounded-2xl shadow-xl flex flex-col items-center justify-center text-center p-8">
                  <div className="rounded-full bg-gradient-to-r from-purple-100 to-indigo-100 dark:from-purple-900 dark:to-indigo-900 p-6 mb-4">
                    <User className="h-12 w-12 text-purple-600 dark:text-purple-400" />
                  </div>
                  <h3 className="text-xl font-medium text-gray-900 dark:text-white">No Customers Found</h3>
                  <p className="text-gray-500 dark:text-gray-400 mt-2 max-w-md">
                    Your customer database is empty. Add your first customer to get started with the CRM module.
                  </p>
                  <button
                    className="mt-4 bg-gradient-to-r from-purple-600 to-indigo-600 hover:from-purple-700 hover:to-indigo-700 text-white px-6 py-3 rounded-xl shadow-lg transition-all duration-200 hover:shadow-xl transform hover:scale-105"
                    onClick={handleAddCustomer}
                  >
                    Add Your First Customer
                  </button>
                </div>
              ) : (
                <CustomerFullProfile
                  customer={selectedCustomer}
                  notes={customerNotes}
                  activities={customerActivities}
                  loading={isLoadingOrders}
                  onEditCustomer={handleEditCustomer}
                  onDeleteCustomer={(customerId) => {
                    deleteCustomer.mutate(customerId, {
                      onSuccess: () => {
                        setSelectedCustomer(null);
                      },
                    });
                  }}
                  onAddNote={handleAddNote}
                  onAddTag={handleAddTag}
                  onRemoveTag={handleRemoveTag}
                  onUpdateCustomer={handleUpdateCustomer}
                />
              )}
            </div>
          </div>
        </div>
      )}

      <CustomerDialog
        open={dialogOpen}
        onOpenChange={setDialogOpen}
        customer={customerToEdit}
        onSave={saveCustomer.mutate}
        onDelete={(customerId) => {
          deleteCustomer.mutate(customerId, {
            onSuccess: () => {
              if (selectedCustomer?.id === customerId) {
                setSelectedCustomer(null);
                setMobileView("list");
              }
              setDialogOpen(false);
            },
          });
        }}
        isLoading={saveCustomer.isPending}
        isDeleting={deleteCustomer.isPending}
      />
    </div>
    </FeatureLock>
  );
};

export default Customers;
