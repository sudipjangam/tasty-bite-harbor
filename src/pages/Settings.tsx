import { useState, useEffect } from "react";
import { useNavigate } from "react-router-dom";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardFooter,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { useToast } from "@/components/ui/use-toast";
import {
  LogOut,
  User,
  Building,
  Clock,
  Shield,
  CreditCard,
  Loader2,
  Mail,
  Phone,
  MapPin,
  CalendarClock,
  CheckCircle2,
  Sparkles,
  Star,
  Smartphone,
  QrCode,
  Truck,
  ImagePlus,
  Upload,
  Trash2,
  Palette,
  Printer,
  Download,
  Copy,
  Check,
  AlertCircle,
} from "lucide-react";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
} from "@/components/ui/dialog";
import { downloadKioskShortcut, getKioskPowerShellCommand } from "@/utils/kioskShortcut";
import { Capacitor } from "@capacitor/core";
import { uploadImage } from "@/utils/imageUpload";
import { useAuth } from "@/hooks/useAuth";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Badge } from "@/components/ui/badge";
import { Separator } from "@/components/ui/separator";
import { format } from "date-fns";
import PaymentSettingsTab from "@/components/Settings/PaymentSettingsTab";
import { SystemConfigurationTab } from "@/components/Settings/SystemConfigurationTab";
import { AuditLogTab } from "@/components/Settings/AuditLogTab";
import QRSettingsTab from "@/components/Settings/QRSettingsTab";
import LocationSettingsTab from "@/components/Settings/LocationSettingsTab";
import DailyReportScheduleSettings from "@/components/Settings/DailyReportScheduleSettings";
import { BrandingSettingsTab } from "@/components/Settings/BrandingSettingsTab";
import { SecuritySettingsTab } from "@/components/Settings/SecuritySettingsTab";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { FeatureLock } from "@/components/Auth/FeatureLock";
import { useRestaurantId } from "@/hooks/useRestaurantId";

const Settings = () => {
  const { restaurantId: activeRestaurantId, restaurantName, isLoading: loadingRestaurantId } = useRestaurantId();
  const { toast } = useToast();
  const { user, signOut } = useAuth();
  const queryClient = useQueryClient();
  const navigate = useNavigate();
  const [loading, setLoading] = useState(false);
  const { symbol: currencySymbol } = useCurrencyContext();

  // Logo state — starts empty, synchronized from active restaurant in DB
  const [logoUrl, setLogoUrl] = useState("");

  const [logoUploading, setLogoUploading] = useState(false);
  const [showShortcutDialog, setShowShortcutDialog] = useState(false);
  const [copiedCommand, setCopiedCommand] = useState(false);

  // Fetch user and profile data
  const { data: profile, isLoading: profileLoading } = useQuery({
    queryKey: ["profile", user?.id],
    enabled: !!user?.id,
    queryFn: async () => {
      const { data, error } = await supabase
        .from("profiles")
        .select("*")
        .eq("id", user?.id)
        .single();

      if (error) throw error;
      return data;
    },
  });

  const restaurantId = !loadingRestaurantId
    ? (activeRestaurantId || profile?.restaurant_id || undefined)
    : undefined;
  const isLogoActionDisabled = logoUploading || loadingRestaurantId || !restaurantId;

  const handleLogoUpload = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const targetRestaurantId = restaurantId;
    if (loadingRestaurantId || !targetRestaurantId) return;

    const file = e.target.files?.[0];
    if (!file) return;
    if (!file.type.startsWith("image/")) {
      toast({
        title: "Invalid file",
        description: "Please select an image file",
        variant: "destructive",
      });
      return;
    }
    if (file.size > 2 * 1024 * 1024) {
      toast({
        title: "File too large",
        description: "Logo must be under 2MB",
        variant: "destructive",
      });
      return;
    }

    setLogoUploading(true);
    try {
      // Upload via Supabase Storage directly
      const url = await uploadImage(file, { resize: false });

      // Persist to DB
      const { error: dbError } = await supabase
        .from("restaurants")
        .update({ logo_url: url })
        .eq("id", targetRestaurantId);
      if (dbError) throw dbError;

      setLogoUrl(url);
      try {
        localStorage.setItem("restaurant_logo_url", url);
        localStorage.setItem(`restaurant_logo_url_${targetRestaurantId}`, url);
      } catch {}

      queryClient.invalidateQueries({ queryKey: ["restaurant", targetRestaurantId] });
      queryClient.invalidateQueries({ queryKey: ["restaurant-info-pos", targetRestaurantId] });
      if (profile?.restaurant_id && profile.restaurant_id !== targetRestaurantId) {
        queryClient.invalidateQueries({ queryKey: ["restaurant", profile.restaurant_id] });
        queryClient.invalidateQueries({ queryKey: ["restaurant-info-pos", profile.restaurant_id] });
      }

      toast({
        title: "Logo uploaded! ✅",
        description: "Your restaurant logo has been saved",
      });
    } catch (error: any) {
      console.error("Logo upload error:", error);
      toast({
        title: "Upload failed",
        description: error.message || "Failed to upload logo",
        variant: "destructive",
      });
    } finally {
      setLogoUploading(false);
    }
  };

  const handleLogoRemove = async () => {
    const targetRestaurantId = restaurantId;
    if (loadingRestaurantId || !targetRestaurantId) return;

    setLogoUrl("");
    try {
      localStorage.removeItem("restaurant_logo_url");
      localStorage.removeItem(`restaurant_logo_url_${targetRestaurantId}`);
    } catch {}
    
    // Clear from DB too
    await supabase
      .from("restaurants")
      .update({ logo_url: null })
      .eq("id", targetRestaurantId);

    queryClient.invalidateQueries({ queryKey: ["restaurant", targetRestaurantId] });
    queryClient.invalidateQueries({ queryKey: ["restaurant-info-pos", targetRestaurantId] });
    if (profile?.restaurant_id && profile.restaurant_id !== targetRestaurantId) {
      queryClient.invalidateQueries({ queryKey: ["restaurant", profile.restaurant_id] });
      queryClient.invalidateQueries({ queryKey: ["restaurant-info-pos", profile.restaurant_id] });
    }
    
    toast({
      title: "Logo removed",
      description: "Restaurant logo has been removed",
    });
  };

  // Fetch restaurant data
  const { data: restaurant, isLoading: restaurantLoading } = useQuery({
    queryKey: ["restaurant", restaurantId],
    enabled: !!restaurantId,
    queryFn: async () => {
      const { data, error } = await supabase
        .from("restaurants")
        .select("*")
        .eq("id", restaurantId)
        .single();

      if (error) throw error;
      return data;
    },
  });

  // Fetch subscription data
  const { data: subscription, isLoading: subscriptionLoading } = useQuery({
    queryKey: ["subscription", restaurantId],
    enabled: !!restaurantId,
    queryFn: async () => {
      const { data, error } = await supabase
        .from("restaurant_subscriptions")
        .select("*, subscription_plans(*)")
        .eq("restaurant_id", restaurantId)
        .eq("status", "active")
        .single();

      if (error && error.code !== "PGRST116") throw error; // Ignore 'no rows returned' error
      return data;
    },
  });

  // Sync logo URL from DB when restaurant data loads
  useEffect(() => {
    if (restaurant) {
      const dbLogoUrl = ((restaurant as any).logo_url as string) || "";
      setLogoUrl(dbLogoUrl);
      try {
        if (dbLogoUrl) {
          localStorage.setItem("restaurant_logo_url", dbLogoUrl);
          if (restaurantId) {
            localStorage.setItem(`restaurant_logo_url_${restaurantId}`, dbLogoUrl);
          }
        } else {
          localStorage.removeItem("restaurant_logo_url");
          if (restaurantId) {
            localStorage.removeItem(`restaurant_logo_url_${restaurantId}`);
          }
        }
      } catch {}
    }
  }, [restaurant, restaurantId]);

  // Handle logout
  const handleLogout = async () => {
    try {
      setLoading(true);
      // Clear all queries from the cache on logout
      queryClient.clear();
      try {
        localStorage.removeItem("restaurant_logo_url");
      } catch {}

      await signOut();

      // Redirect to auth page after sign out
      navigate("/auth");

      toast({
        title: "Success",
        description: "Logged out successfully",
      });
    } catch (error) {
      console.error("Error logging out:", error);
      toast({
        title: "Error",
        description: "Failed to log out",
        variant: "destructive",
      });
    } finally {
      setLoading(false);
    }
  };

  if (loadingRestaurantId || profileLoading || restaurantLoading || subscriptionLoading) {
    return (
      <div className="flex items-center justify-center min-h-screen bg-gradient-to-br from-indigo-50 via-purple-50 to-pink-50">
        <div className="flex flex-col items-center gap-4">
          <Loader2 className="w-12 h-12 animate-spin text-indigo-600" />
          <p className="text-gray-600 font-medium">Loading your settings...</p>
        </div>
      </div>
    );
  }

  return (
    <FeatureLock feature="settings.basic" interceptClicks={true}>
    <div className="min-h-screen bg-gradient-to-br from-indigo-50 via-purple-50 to-pink-50 dark:from-gray-900 dark:via-slate-900 dark:to-purple-950 p-3 sm:p-4 md:p-6 pb-24 md:pb-8">
      {/* Header Section */}
      <div className="max-w-7xl mx-auto mb-4 sm:mb-6 md:mb-8">
        <div className="bg-white/85 dark:bg-gray-800/85 backdrop-blur-xl border border-white/20 dark:border-gray-700/30 rounded-2xl sm:rounded-3xl shadow-xl p-4 sm:p-6 md:p-8">
          <div className="flex flex-col lg:flex-row justify-between items-start lg:items-center gap-4 sm:gap-6">
            <div className="flex items-start sm:items-center gap-3 sm:gap-4 min-w-0">
              <div className="p-3 sm:p-4 bg-gradient-to-r from-indigo-600 to-purple-600 rounded-2xl shadow-lg flex-shrink-0">
                <Sparkles className="h-6 w-6 sm:h-8 sm:w-8 text-white" />
              </div>
              <div className="min-w-0">
                {restaurantName && (
                  <p className="text-[10px] font-semibold tracking-widest uppercase text-gray-400 dark:text-gray-400 mb-0.5 break-words">
                    {restaurantName}
                  </p>
                )}
                <div className="flex items-center gap-2 sm:gap-3 flex-wrap">
                  <h1 className="text-2xl sm:text-3xl md:text-4xl font-bold bg-gradient-to-r from-indigo-600 via-purple-600 to-pink-600 bg-clip-text text-transparent">
                    Settings
                  </h1>
                  <span className="text-xs font-mono font-bold bg-gradient-to-r from-indigo-500/10 to-purple-500/10 text-indigo-700 dark:text-indigo-300 border border-indigo-200 dark:border-indigo-800 px-2.5 py-0.5 rounded-full shadow-xs">
                    v{typeof __APP_VERSION__ !== "undefined" ? __APP_VERSION__ : "1.0.0"}
                  </span>
                </div>
                <p className="text-gray-600 dark:text-gray-400 mt-1 text-sm sm:text-base md:text-lg leading-snug">
                  Manage your account, restaurant, and subscription settings
                </p>
              </div>
            </div>
            <div className="flex items-center gap-2.5 sm:gap-3 w-full sm:w-auto flex-wrap">
              {!Capacitor.isNativePlatform() && (
                <Button
                  variant="outline"
                  onClick={() => setShowShortcutDialog(true)}
                  className="flex items-center gap-2 border-indigo-200 dark:border-indigo-800 bg-white dark:bg-gray-800 text-indigo-700 dark:text-indigo-300 hover:bg-indigo-50 dark:hover:bg-indigo-950/50 shadow-md hover:shadow-lg transition-all duration-300 font-semibold"
                  size="lg"
                  title="Direct print shortcut for USB thermal printers"
                >
                  <Printer className="w-5 h-5 text-indigo-600 dark:text-indigo-400" />
                  <span className="hidden sm:inline">Direct Print Shortcut</span>
                  <span className="sm:hidden">Shortcut</span>
                </Button>
              )}
              <Button
                variant="destructive"
                onClick={handleLogout}
                className="flex items-center gap-2 bg-gradient-to-r from-red-500 to-pink-600 hover:from-red-600 hover:to-pink-700 shadow-lg hover:shadow-xl transition-all duration-300"
                disabled={loading}
                size="lg"
              >
                {loading ? (
                  <Loader2 className="w-5 h-5 animate-spin" />
                ) : (
                  <LogOut className="w-5 h-5" />
                )}
                <span className="font-semibold">Logout</span>
              </Button>
            </div>
          </div>
        </div>
      </div>

      {/* Main Content */}
      <div className="max-w-7xl mx-auto">
        <Tabs defaultValue="account" className="w-full">
          <div className="bg-white/70 dark:bg-gray-800/70 backdrop-blur-lg border border-white/30 dark:border-gray-700/30 rounded-2xl p-2 mb-5 sm:mb-8 shadow-lg">
            <TabsList className="w-full h-auto bg-transparent grid grid-cols-2 sm:grid-cols-3 md:grid-cols-5 xl:grid-cols-10 gap-1.5">
              <TabsTrigger
                value="account"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <User className="h-4 w-4 flex-shrink-0" />
                <span className="font-semibold leading-tight">Account</span>
              </TabsTrigger>
              <TabsTrigger
                value="restaurant"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <Building className="h-4 w-4 flex-shrink-0" />
                <span className="font-semibold leading-tight">Restaurant</span>
              </TabsTrigger>
              <TabsTrigger
                value="subscription"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <CreditCard className="h-4 w-4 flex-shrink-0" />
                <span className="font-semibold leading-tight">Subscription</span>
              </TabsTrigger>
              <TabsTrigger
                value="payments"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <Smartphone className="h-4 w-4 flex-shrink-0" />
                <span className="font-semibold leading-tight">Payments</span>
              </TabsTrigger>
              <TabsTrigger
                value="location"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <Truck className="h-4 w-4 flex-shrink-0" />
                <span className="font-semibold leading-tight">Location</span>
              </TabsTrigger>
              <TabsTrigger
                value="system"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <Shield className="h-4 w-4 flex-shrink-0" />
                <span className="font-semibold leading-tight">System</span>
              </TabsTrigger>
              <TabsTrigger
                value="audit"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <Clock className="h-4 w-4 flex-shrink-0" />
                <span className="font-semibold leading-tight">Audit</span>
              </TabsTrigger>
              <TabsTrigger
                value="branding"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <Palette className="h-4 w-4 flex-shrink-0" />
                <span className="font-semibold leading-tight">Branding</span>
              </TabsTrigger>
              <TabsTrigger
                value="qr"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <QrCode className="h-4 w-4 flex-shrink-0" />
                <span className="font-semibold leading-tight">QR &amp; NFC</span>
              </TabsTrigger>
              <TabsTrigger
                value="security"
                className="flex items-center justify-start sm:justify-center gap-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-md data-[state=active]:text-indigo-700 dark:data-[state=active]:text-indigo-300 rounded-xl py-2.5 px-3 transition-all duration-200 text-xs sm:text-sm min-w-0"
              >
                <Shield className="h-4 w-4 flex-shrink-0 text-red-500" />
                <span className="font-semibold leading-tight">Security</span>
              </TabsTrigger>
            </TabsList>
          </div>

          <TabsContent value="account">
            <Card className="bg-white/90 dark:bg-gray-800/90 backdrop-blur-lg border border-white/30 dark:border-gray-700/30 rounded-3xl shadow-2xl hover:shadow-3xl transition-all duration-500">
              <CardHeader className="pb-4 border-b border-gray-100 dark:border-gray-700">
                <div className="flex items-center justify-between">
                  <div>
                    <CardTitle className="text-2xl font-bold text-gray-900 dark:text-white flex items-center gap-3">
                      <div className="p-3 bg-gradient-to-r from-purple-500 to-indigo-600 rounded-xl shadow-lg">
                        <User className="h-6 w-6 text-white" />
                      </div>
                      Account Information
                    </CardTitle>
                    <CardDescription className="text-gray-600 dark:text-gray-400 mt-2 text-lg">
                      Your personal account details and preferences
                    </CardDescription>
                  </div>
                </div>
              </CardHeader>
              <CardContent className="p-4 sm:p-6 md:p-8">
                <div className="grid grid-cols-1 lg:grid-cols-2 gap-4 sm:gap-6">
                  <div className="space-y-4">
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-blue-50 to-indigo-50 dark:from-blue-900/30 dark:to-indigo-900/30 rounded-2xl border border-blue-100 dark:border-blue-800">
                      <p className="text-xs sm:text-sm font-semibold text-blue-600 flex items-center gap-2 mb-1.5">
                        <Mail className="h-4 w-4 flex-shrink-0" />
                        Email Address
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-all">
                        {user?.email}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-purple-50 to-pink-50 dark:from-purple-900/30 dark:to-pink-900/30 rounded-2xl border border-purple-100 dark:border-purple-800">
                      <p className="text-xs sm:text-sm font-semibold text-purple-600 flex items-center gap-2 mb-1.5">
                        <Shield className="h-4 w-4 flex-shrink-0" />
                        Account Role
                      </p>
                      <Badge className="text-sm sm:text-base font-bold px-3 sm:px-4 py-1.5 bg-gradient-to-r from-purple-600 to-indigo-600 text-white shadow-lg capitalize">
                        {profile?.role || "N/A"}
                      </Badge>
                    </div>
                  </div>
                  <div className="space-y-4">
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-green-50 to-emerald-50 dark:from-green-900/30 dark:to-emerald-900/30 rounded-2xl border border-green-100 dark:border-green-800">
                      <p className="text-xs sm:text-sm font-semibold text-green-600 flex items-center gap-2 mb-1.5">
                        <User className="h-4 w-4 flex-shrink-0" />
                        First Name
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {profile?.first_name || "Not Set"}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-orange-50 to-amber-50 dark:from-orange-900/30 dark:to-amber-900/30 rounded-2xl border border-orange-100 dark:border-orange-800">
                      <p className="text-xs sm:text-sm font-semibold text-orange-600 flex items-center gap-2 mb-1.5">
                        <User className="h-4 w-4 flex-shrink-0" />
                        Last Name
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {profile?.last_name || "Not Set"}
                      </p>
                    </div>
                  </div>
                </div>

                <Separator className="my-5 sm:my-8" />

                <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                  <div className="p-4 sm:p-6 bg-gradient-to-br from-gray-50 to-slate-50 dark:from-gray-700/50 dark:to-slate-700/50 rounded-2xl border border-gray-100 dark:border-gray-600">
                    <p className="text-xs sm:text-sm font-semibold text-gray-600 dark:text-gray-400 flex items-center gap-2 mb-1.5">
                      <Clock className="h-4 w-4 flex-shrink-0" />
                      Account Created
                    </p>
                    <p className="font-bold text-base sm:text-lg text-gray-900 dark:text-white break-words">
                      {user?.created_at
                        ? format(new Date(user.created_at), "PPPP")
                        : "N/A"}
                    </p>
                  </div>

                  <div className="p-4 sm:p-6 bg-gradient-to-br from-indigo-50/50 via-purple-50/40 to-pink-50/30 dark:from-indigo-900/20 dark:via-purple-900/20 dark:to-pink-900/10 rounded-2xl border border-indigo-100 dark:border-indigo-800/50">
                    <p className="text-xs sm:text-sm font-semibold text-indigo-700 dark:text-indigo-300 flex items-center gap-2 mb-1.5">
                      <Sparkles className="h-4 w-4 flex-shrink-0" />
                      App &amp; Software Version
                    </p>
                    <div className="flex items-center gap-2 flex-wrap">
                      <span className="font-mono font-bold text-base sm:text-lg text-gray-900 dark:text-white">
                        v{typeof __APP_VERSION__ !== "undefined" ? __APP_VERSION__ : "1.0.0"}
                      </span>
                      <span className="text-[10px] font-semibold text-emerald-700 dark:text-emerald-300 bg-emerald-100 dark:bg-emerald-900/50 px-2 py-0.5 rounded-full border border-emerald-200 dark:border-emerald-700">
                        Production Build
                      </span>
                    </div>
                  </div>
                </div>
              </CardContent>
            </Card>
          </TabsContent>

          <TabsContent value="restaurant">
            <Card className="bg-white/90 dark:bg-gray-800/90 backdrop-blur-lg border border-white/30 dark:border-gray-700/30 rounded-3xl shadow-2xl hover:shadow-3xl transition-all duration-500">
              <CardHeader className="pb-4 border-b border-gray-100 dark:border-gray-700">
                <div className="flex items-center justify-between">
                  <div>
                    <CardTitle className="text-2xl font-bold text-gray-900 dark:text-white flex items-center gap-3">
                      <div className="p-3 bg-gradient-to-r from-blue-500 to-teal-500 rounded-xl shadow-lg">
                        <Building className="h-6 w-6 text-white" />
                      </div>
                      Restaurant Information
                    </CardTitle>
                    <CardDescription className="text-gray-600 dark:text-gray-400 mt-2 text-lg">
                      Your restaurant details and contact information
                    </CardDescription>
                  </div>
                </div>
              </CardHeader>
              <CardContent className="p-4 sm:p-6 md:p-8">
                {!restaurantId ? (
                  <div className="p-4 sm:p-6 bg-amber-50 dark:bg-amber-900/20 border border-amber-200 dark:border-amber-800 rounded-2xl flex items-start sm:items-center gap-3 sm:gap-4 text-amber-800 dark:text-amber-300">
                    <AlertCircle className="h-5 w-5 sm:h-6 sm:w-6 flex-shrink-0 text-amber-600 dark:text-amber-400" />
                    <div className="min-w-0">
                      <p className="font-semibold">No Restaurant Associated</p>
                      <p className="text-sm opacity-90">
                        No active restaurant or profile restaurant was found for this account. Please select a branch or associate your profile with a restaurant.
                      </p>
                    </div>
                  </div>
                ) : (
                  <>
                    {/* Restaurant Logo */}
                    <div className="mb-8">
                  <h3 className="text-lg sm:text-xl font-bold text-gray-900 dark:text-white mb-4 flex items-center gap-2">
                    <ImagePlus className="h-5 w-5 text-rose-600" />
                    Restaurant Logo
                  </h3>
                  <div className="p-4 sm:p-6 bg-gradient-to-br from-rose-50 to-pink-50 dark:from-rose-900/20 dark:to-pink-900/20 rounded-2xl border border-rose-100 dark:border-rose-800">
                    <div className="flex flex-col sm:flex-row items-start sm:items-center gap-4 sm:gap-6">
                      {/* Logo Preview */}
                      <div className="w-20 h-20 sm:w-24 sm:h-24 flex-shrink-0 rounded-2xl border-2 border-dashed border-rose-200 dark:border-rose-700 flex items-center justify-center overflow-hidden bg-white dark:bg-gray-800">
                        {logoUrl ? (
                          <img
                            src={logoUrl}
                            alt="Restaurant Logo"
                            className="w-full h-full object-contain p-1"
                          />
                        ) : (
                          <ImagePlus className="h-8 w-8 text-rose-300" />
                        )}
                      </div>
                      <div className="flex-1 min-w-0">
                        <p className="text-sm font-semibold text-rose-700 dark:text-rose-300 mb-1">
                          {logoUrl ? "Logo uploaded" : "No logo uploaded"}
                        </p>
                        <p className="text-xs text-rose-500 dark:text-rose-400 mb-3">
                          PNG, JPG or SVG. Max 2MB. Used on bills and receipts.
                        </p>
                        <div className="flex flex-wrap gap-2">
                          <label
                            className={`inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-semibold rounded-lg transition-all shadow-md ${
                              isLogoActionDisabled
                                ? "bg-gray-400 text-gray-200 cursor-not-allowed opacity-60"
                                : "cursor-pointer bg-gradient-to-r from-rose-500 to-pink-500 text-white hover:from-rose-600 hover:to-pink-600"
                            }`}
                          >
                            {logoUploading || loadingRestaurantId ? (
                              <Loader2 className="h-3.5 w-3.5 animate-spin" />
                            ) : (
                              <Upload className="h-3.5 w-3.5" />
                            )}
                            {logoUrl ? "Change" : "Upload"}
                            <input
                              type="file"
                              accept="image/*"
                              className="hidden"
                              onChange={handleLogoUpload}
                              disabled={isLogoActionDisabled}
                            />
                          </label>
                          {logoUrl && (
                            <button
                              onClick={handleLogoRemove}
                              disabled={isLogoActionDisabled}
                              className={`inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-semibold rounded-lg transition-all ${
                                isLogoActionDisabled
                                  ? "text-gray-400 bg-gray-100 dark:bg-gray-800 cursor-not-allowed opacity-60"
                                  : "text-red-600 bg-red-50 dark:bg-red-900/30 hover:bg-red-100 dark:hover:bg-red-900/50"
                              }`}
                            >
                              <Trash2 className="h-3.5 w-3.5" />
                              Remove
                            </button>
                          )}
                        </div>
                      </div>
                    </div>
                  </div>
                </div>

                {/* Basic Information */}
                <div className="mb-10">
                  <h3 className="text-xl font-bold text-gray-900 dark:text-white mb-6 flex items-center gap-2">
                    <Building className="h-5 w-5 text-blue-600" />
                    Basic Information
                  </h3>
                  <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-blue-50 to-cyan-50 dark:from-blue-900/30 dark:to-cyan-900/30 rounded-2xl border border-blue-100 dark:border-blue-800">
                      <p className="text-sm font-semibold text-blue-600 flex items-center gap-2 mb-2">
                        <Building className="h-4 w-4" />
                        Restaurant Name
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.name || "Not Set"}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-purple-50 to-pink-50 dark:from-purple-900/30 dark:to-pink-900/30 rounded-2xl border border-purple-100 dark:border-purple-800">
                      <p className="text-sm font-semibold text-purple-600 flex items-center gap-2 mb-2">
                        <MapPin className="h-4 w-4" />
                        Address
                      </p>
                      <p className="font-medium text-lg text-gray-900 dark:text-white">
                        {restaurant?.address || "Not Set"}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-green-50 to-emerald-50 dark:from-green-900/30 dark:to-emerald-900/30 rounded-2xl border border-green-100 dark:border-green-800">
                      <p className="text-sm font-semibold text-green-600 flex items-center gap-2 mb-2">
                        <Phone className="h-4 w-4" />
                        Phone Number
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.phone ? (
                          <a
                            href={`tel:${restaurant.phone}`}
                            className="text-blue-600 hover:text-blue-800 transition-colors duration-200"
                          >
                            {restaurant.phone}
                          </a>
                        ) : (
                          "Not Set"
                        )}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-orange-50 to-amber-50 dark:from-orange-900/30 dark:to-amber-900/30 rounded-2xl border border-orange-100 dark:border-orange-800">
                      <p className="text-sm font-semibold text-orange-600 flex items-center gap-2 mb-2">
                        <Mail className="h-4 w-4" />
                        Email
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.email ? (
                          <a
                            href={`mailto:${restaurant.email}`}
                            className="text-blue-600 hover:text-blue-800 transition-colors duration-200"
                          >
                            {restaurant.email}
                          </a>
                        ) : (
                          "Not Set"
                        )}
                      </p>
                    </div>
                  </div>
                </div>

                {/* Business Details */}
                <div className="mb-10">
                  <h3 className="text-xl font-bold text-gray-900 dark:text-white mb-6 flex items-center gap-2">
                    <Shield className="h-5 w-5 text-purple-600" />
                    Business Details
                  </h3>
                  <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-indigo-50 to-blue-50 dark:from-indigo-900/30 dark:to-blue-900/30 rounded-2xl border border-indigo-100 dark:border-indigo-800">
                      <p className="text-sm font-semibold text-indigo-600 flex items-center gap-2 mb-2">
                        <Shield className="h-4 w-4" />
                        GST Number
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.gstin || "Not Set"}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-teal-50 to-cyan-50 dark:from-teal-900/30 dark:to-cyan-900/30 rounded-2xl border border-teal-100 dark:border-teal-800">
                      <p className="text-sm font-semibold text-teal-600 flex items-center gap-2 mb-2">
                        <CreditCard className="h-4 w-4" />
                        Website
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.website ? (
                          <a
                            href={restaurant.website}
                            target="_blank"
                            rel="noopener noreferrer"
                            className="text-blue-600 hover:text-blue-800 transition-colors duration-200"
                          >
                            {restaurant.website}
                          </a>
                        ) : (
                          "Not Set"
                        )}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-pink-50 to-rose-50 dark:from-pink-900/30 dark:to-rose-900/30 rounded-2xl border border-pink-100 dark:border-pink-800">
                      <p className="text-sm font-semibold text-pink-600 flex items-center gap-2 mb-2">
                        <CreditCard className="h-4 w-4" />
                        Registration Number
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.registration_number || "Not Set"}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-yellow-50 to-amber-50 dark:from-yellow-900/30 dark:to-amber-900/30 rounded-2xl border border-yellow-100 dark:border-yellow-800">
                      <p className="text-sm font-semibold text-yellow-600 flex items-center gap-2 mb-2">
                        <Shield className="h-4 w-4" />
                        License Number
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.license_number || "Not Set"}
                      </p>
                    </div>
                  </div>
                </div>

                {/* Additional Information */}
                <div className="mb-10">
                  <h3 className="text-xl font-bold text-gray-900 dark:text-white mb-6 flex items-center gap-2">
                    <User className="h-5 w-5 text-green-600" />
                    Additional Information
                  </h3>
                  <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-emerald-50 to-green-50 dark:from-emerald-900/30 dark:to-green-900/30 rounded-2xl border border-emerald-100 dark:border-emerald-800">
                      <p className="text-sm font-semibold text-emerald-600 flex items-center gap-2 mb-2">
                        <User className="h-4 w-4" />
                        Owner Name
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.owner_name || "Not Set"}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-violet-50 to-purple-50 dark:from-violet-900/30 dark:to-purple-900/30 rounded-2xl border border-violet-100 dark:border-violet-800">
                      <p className="text-sm font-semibold text-violet-600 flex items-center gap-2 mb-2">
                        <CalendarClock className="h-4 w-4" />
                        Established Date
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.established_date
                          ? format(
                              new Date(restaurant.established_date),
                              "PPPP",
                            )
                          : "Not Set"}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-cyan-50 to-sky-50 dark:from-cyan-900/30 dark:to-sky-900/30 rounded-2xl border border-cyan-100 dark:border-cyan-800">
                      <p className="text-sm font-semibold text-cyan-600 flex items-center gap-2 mb-2">
                        <User className="h-4 w-4" />
                        Seating Capacity
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.seating_capacity || "Not Set"}
                      </p>
                    </div>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-slate-50 to-gray-50 dark:from-slate-700/50 dark:to-gray-700/50 rounded-2xl border border-slate-100 dark:border-slate-600">
                      <p className="text-sm font-semibold text-slate-600 flex items-center gap-2 mb-2">
                        <Star className="h-4 w-4" />
                        Rating
                      </p>
                      <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                        {restaurant?.rating
                          ? `${restaurant.rating}/5.0`
                          : "Not Rated"}
                        {restaurant?.total_reviews > 0 && (
                          <span className="text-sm text-gray-500 dark:text-gray-400 ml-2">
                            ({restaurant.total_reviews} reviews)
                          </span>
                        )}
                      </p>
                    </div>
                  </div>
                </div>

                {/* Description */}
                {restaurant?.description && (
                  <div className="mb-10">
                    <h3 className="text-xl font-bold text-gray-900 dark:text-white mb-6">
                      Description
                    </h3>
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-gray-50 to-slate-50 dark:from-gray-700/50 dark:to-slate-700/50 rounded-2xl border border-gray-100 dark:border-gray-600">
                      <p className="text-lg text-gray-700 dark:text-gray-300 leading-relaxed">
                        {restaurant.description}
                      </p>
                    </div>
                  </div>
                )}

                {/* Auto Daily Report Settings */}
                <div className="mb-10">
                  <DailyReportScheduleSettings />
                </div>

                <Separator className="my-8" />

                <div className="p-4 sm:p-6 bg-gradient-to-br from-gray-50 to-slate-50 dark:from-gray-700/50 dark:to-slate-700/50 rounded-2xl border border-gray-100 dark:border-gray-600">
                  <p className="text-sm font-semibold text-gray-600 dark:text-gray-400 flex items-center gap-2 mb-2">
                    <CalendarClock className="h-4 w-4" />
                    Restaurant Created
                  </p>
                  <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                    {restaurant?.created_at
                      ? format(new Date(restaurant.created_at), "PPPP")
                      : "N/A"}
                  </p>
                </div>
              </>
            )}
          </CardContent>
            </Card>
          </TabsContent>

          <TabsContent value="subscription">
            <Card className="bg-white/90 dark:bg-gray-800/90 backdrop-blur-lg border border-white/30 dark:border-gray-700/30 rounded-3xl shadow-2xl hover:shadow-3xl transition-all duration-500">
              <CardHeader className="pb-4 border-b border-gray-100 dark:border-gray-700">
                <div className="flex items-center justify-between">
                  <div>
                    <CardTitle className="text-2xl font-bold text-gray-900 dark:text-white flex items-center gap-3">
                      <div className="p-3 bg-gradient-to-r from-green-500 to-emerald-600 rounded-xl shadow-lg">
                        <CreditCard className="h-6 w-6 text-white" />
                      </div>
                      Subscription Details
                    </CardTitle>
                    <CardDescription className="text-gray-600 dark:text-gray-400 mt-2 text-lg">
                      Your current plan and billing information
                    </CardDescription>
                  </div>
                </div>
              </CardHeader>
              <CardContent className="p-4 sm:p-6 md:p-8">
                {!restaurantId ? (
                  <div className="p-4 sm:p-6 bg-amber-50 dark:bg-amber-900/20 border border-amber-200 dark:border-amber-800 rounded-2xl flex items-start sm:items-center gap-3 sm:gap-4 text-amber-800 dark:text-amber-300">
                    <AlertCircle className="h-5 w-5 sm:h-6 sm:w-6 flex-shrink-0 text-amber-600 dark:text-amber-400" />
                    <div className="min-w-0">
                      <p className="font-semibold">No Restaurant Associated</p>
                      <p className="text-sm opacity-90">
                        No active restaurant or profile restaurant was found for this account. Please select a branch to view subscription details.
                      </p>
                    </div>
                  </div>
                ) : subscription ? (
                  <>
                    <div className="bg-gradient-to-br from-indigo-500 via-purple-600 to-pink-600 p-5 sm:p-8 rounded-2xl sm:rounded-3xl text-white mb-6 sm:mb-8 shadow-xl">
                      <div className="flex flex-col sm:flex-row justify-between items-start gap-4">
                        <div className="min-w-0">
                          <div className="flex items-center gap-2 mb-2 sm:mb-3">
                            <Star className="h-6 w-6 sm:h-8 sm:w-8 text-yellow-300 flex-shrink-0" />
                            <p className="text-white/80 text-sm sm:text-base font-medium">
                              Current Plan
                            </p>
                          </div>
                          <h3 className="text-2xl sm:text-3xl font-bold mb-3 break-words">
                            {subscription.subscription_plans?.name ||
                              "Standard Plan"}
                          </h3>
                          <Badge className="bg-green-500 hover:bg-green-500 text-white border-0 text-sm sm:text-base font-bold px-3 sm:px-4 py-1.5 shadow-lg">
                            <CheckCircle2 className="mr-1.5 h-4 w-4 sm:h-5 sm:w-5" /> Active
                          </Badge>
                        </div>
                        <div className="sm:text-right">
                          <p className="text-white/80 text-sm sm:text-base font-medium mb-1">
                            Monthly Price
                          </p>
                          <p className="text-3xl sm:text-4xl font-bold">
                            {currencySymbol}
                            {subscription.subscription_plans?.price || "N/A"}
                          </p>
                        </div>
                      </div>
                    </div>

                    <div className="grid grid-cols-1 lg:grid-cols-2 gap-8 mb-8">
                      <div className="p-4 sm:p-6 bg-gradient-to-br from-blue-50 to-cyan-50 dark:from-blue-900/30 dark:to-cyan-900/30 rounded-2xl border border-blue-100 dark:border-blue-800">
                        <p className="text-sm font-semibold text-blue-600 flex items-center gap-2 mb-2">
                          <CalendarClock className="h-4 w-4" />
                          Current Period Start
                        </p>
                        <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                          {subscription?.current_period_start
                            ? format(
                                new Date(subscription.current_period_start),
                                "PPP",
                              )
                            : "N/A"}
                        </p>
                      </div>
                      <div className="p-4 sm:p-6 bg-gradient-to-br from-purple-50 to-pink-50 dark:from-purple-900/30 dark:to-pink-900/30 rounded-2xl border border-purple-100 dark:border-purple-800">
                        <p className="text-sm font-semibold text-purple-600 flex items-center gap-2 mb-2">
                          <CalendarClock className="h-4 w-4" />
                          Current Period End
                        </p>
                        <p className="font-bold text-base sm:text-lg md:text-xl text-gray-900 dark:text-white break-words">
                          {subscription?.current_period_end
                            ? format(
                                new Date(subscription.current_period_end),
                                "PPP",
                              )
                            : "N/A"}
                        </p>
                      </div>
                    </div>

                    {subscription.subscription_plans?.features && (
                      <div className="p-4 sm:p-6 bg-gradient-to-br from-green-50 to-emerald-50 dark:from-green-900/30 dark:to-emerald-900/30 rounded-2xl border border-green-100 dark:border-green-800">
                        <p className="text-lg font-bold text-green-700 mb-4 flex items-center gap-2">
                          <Sparkles className="h-5 w-5" />
                          Plan Features
                        </p>
                        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
                          {Array.isArray(
                            subscription.subscription_plans.features,
                          ) &&
                            subscription.subscription_plans.features.map(
                              (feature: string, index: number) => (
                                <div
                                  key={index}
                                  className="flex items-center gap-3 p-3 bg-white dark:bg-gray-700 rounded-xl shadow-sm"
                                >
                                  <CheckCircle2 className="h-5 w-5 text-green-500 flex-shrink-0" />
                                  <span className="font-medium text-gray-900 dark:text-white">
                                    {feature}
                                  </span>
                                </div>
                              ),
                            )}
                        </div>
                      </div>
                    )}
                  </>
                ) : (
                  <div className="text-center py-12">
                    <div className="p-4 sm:p-6 bg-gradient-to-br from-gray-50 to-slate-50 dark:from-gray-700/50 dark:to-slate-700/50 rounded-3xl border border-gray-200 dark:border-gray-600 max-w-md mx-auto">
                      <CreditCard className="h-16 w-16 text-gray-400 mx-auto mb-4" />
                      <h3 className="text-xl font-bold text-gray-900 dark:text-white mb-2">
                        No Active Subscription
                      </h3>
                      <p className="text-gray-600 dark:text-gray-400 mb-6">
                        Choose a plan to unlock all features
                      </p>
                      <Button
                        className="bg-gradient-to-r from-indigo-600 to-purple-600 hover:from-indigo-700 hover:to-purple-700 text-white font-bold px-8 py-3 rounded-xl shadow-lg hover:shadow-xl transition-all duration-300"
                        size="lg"
                      >
                        View Plans
                      </Button>
                    </div>
                  </div>
                )}
              </CardContent>
              <CardFooter className="bg-gradient-to-r from-gray-50 to-slate-50 dark:from-gray-700/50 dark:to-slate-700/50 border-t border-gray-100 dark:border-gray-700 rounded-b-3xl p-6">
                <div className="flex justify-between items-center w-full">
                  <p className="text-gray-600 dark:text-gray-400 font-medium">
                    Need help with your subscription?
                  </p>
                  <Button
                    variant="outline"
                    className="bg-white dark:bg-gray-700 hover:bg-indigo-50 dark:hover:bg-indigo-900/50 hover:text-indigo-700 dark:hover:text-indigo-300 border-indigo-200 dark:border-indigo-700 dark:text-white font-semibold px-6 py-2 rounded-xl shadow-md hover:shadow-lg transition-all duration-300"
                    onClick={() =>
                      window.open("mailto:support@swadeshi.solutions", "_blank")
                    }
                  >
                    Contact Support
                  </Button>
                </div>
              </CardFooter>
            </Card>
          </TabsContent>

          <TabsContent value="payments">
            <PaymentSettingsTab />
          </TabsContent>

          <TabsContent value="location">
            <LocationSettingsTab />
          </TabsContent>

          <TabsContent value="security">
            <SecuritySettingsTab />
          </TabsContent>

          <TabsContent value="system">
            <SystemConfigurationTab />
          </TabsContent>

          <TabsContent value="audit">
            <AuditLogTab />
          </TabsContent>

          <TabsContent value="branding">
            <BrandingSettingsTab />
          </TabsContent>

          <TabsContent value="qr">
            <QRSettingsTab />
          </TabsContent>
        </Tabs>
      </div>
    </div>

    {/* POS Direct Print Desktop Shortcut Dialog */}
    <Dialog open={showShortcutDialog} onOpenChange={setShowShortcutDialog}>
      <DialogContent className="sm:max-w-lg p-6 rounded-3xl bg-white dark:bg-gray-900 border border-gray-200 dark:border-gray-800 shadow-2xl">
        <DialogHeader className="space-y-1.5">
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2.5">
              <div className="p-2.5 rounded-2xl bg-amber-500/10 text-amber-600 dark:text-amber-400">
                <Printer className="w-6 h-6" />
              </div>
              <div>
                <DialogTitle className="text-xl font-bold text-gray-900 dark:text-white">
                  POS Direct Print Shortcut
                </DialogTitle>
                <DialogDescription className="text-xs text-gray-500 dark:text-gray-400">
                  Windows silent printing for USB thermal printers (zero popup window)
                </DialogDescription>
              </div>
            </div>
            <Badge variant="outline" className="bg-amber-500/10 text-amber-600 dark:text-amber-400 border-amber-500/30 text-xs px-2.5 py-1">
              Kiosk Mode
            </Badge>
          </div>
        </DialogHeader>

        <div className="space-y-4 pt-2">
          <div className="p-4 rounded-2xl bg-amber-500/10 border border-amber-500/20 text-xs text-amber-900 dark:text-amber-200 space-y-1.5">
            <p className="font-bold text-sm text-amber-800 dark:text-amber-300">
              Why use this desktop shortcut?
            </p>
            <p className="leading-relaxed opacity-90">
              Standard web browsers show a print preview popup before printing. This 1-click shortcut launches Chrome/Edge in silent POS kiosk mode so every <strong>Send to Kitchen (KOT)</strong> and <strong>Bill</strong> prints instantly to your thermal printer with zero dialog window.
            </p>
          </div>

          <div className="space-y-2.5 text-xs text-gray-600 dark:text-gray-400">
            <p className="font-semibold text-gray-900 dark:text-white uppercase tracking-wider text-[11px]">
              Quick 3-Step Setup
            </p>
            <div className="space-y-2">
              <div className="flex items-start gap-2.5 p-2.5 rounded-xl bg-gray-50 dark:bg-gray-800/50 border border-gray-200/60 dark:border-gray-700/60">
                <span className="w-5 h-5 rounded-full bg-indigo-600 text-white font-bold text-xs flex items-center justify-center shrink-0 mt-0.5">1</span>
                <span>Set your USB thermal printer as the <strong>Default Printer</strong> in Windows Settings.</span>
              </div>
              <div className="flex items-start gap-2.5 p-2.5 rounded-xl bg-gray-50 dark:bg-gray-800/50 border border-gray-200/60 dark:border-gray-700/60">
                <span className="w-5 h-5 rounded-full bg-indigo-600 text-white font-bold text-xs flex items-center justify-center shrink-0 mt-0.5">2</span>
                <span>Click below to download the 1-click installer (<code className="bg-gray-200 dark:bg-gray-700 px-1 py-0.5 rounded font-mono text-[10px]">.bat</code>) and double-click it.</span>
              </div>
              <div className="flex items-start gap-2.5 p-2.5 rounded-xl bg-gray-50 dark:bg-gray-800/50 border border-gray-200/60 dark:border-gray-700/60">
                <span className="w-5 h-5 rounded-full bg-indigo-600 text-white font-bold text-xs flex items-center justify-center shrink-0 mt-0.5">3</span>
                <span>Launch POS using the new <strong>TastyBite POS (Direct Print)</strong> shortcut on your Desktop!</span>
              </div>
            </div>
          </div>

          <Button
            onClick={() => {
              downloadKioskShortcut();
              toast({
                title: "Shortcut Installer Downloaded ✓",
                description: "Double-click the downloaded .bat file to place the shortcut on your Windows Desktop.",
              });
            }}
            className="w-full gap-2 h-11 rounded-2xl bg-gradient-to-r from-amber-500 to-orange-600 hover:from-amber-600 hover:to-orange-700 text-white font-bold shadow-lg shadow-amber-500/20 text-sm"
          >
            <Download className="w-4 h-4" />
            Download Desktop Shortcut (.bat)
          </Button>

          <div className="flex items-center justify-between pt-1 border-t border-gray-200 dark:border-gray-800">
            <span className="text-[11px] text-gray-500 dark:text-gray-400">
              Or copy PowerShell command:
            </span>
            <Button
              variant="ghost"
              size="sm"
              onClick={() => {
                navigator.clipboard.writeText(getKioskPowerShellCommand());
                setCopiedCommand(true);
                setTimeout(() => setCopiedCommand(false), 2500);
                toast({
                  title: "Command Copied to Clipboard ✓",
                  description: "Paste into PowerShell and press Enter to create the shortcut.",
                });
              }}
              className="text-xs h-8 gap-1.5 text-gray-600 dark:text-gray-300"
            >
              {copiedCommand ? (
                <>
                  <Check className="w-3.5 h-3.5 text-emerald-500" />
                  Copied
                </>
              ) : (
                <>
                  <Copy className="w-3.5 h-3.5" />
                  Copy Command
                </>
              )}
            </Button>
          </div>
        </div>
      </DialogContent>
    </Dialog>
    </FeatureLock>
  );
};

export default Settings;
