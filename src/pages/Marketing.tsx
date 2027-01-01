import React, { useState } from "react";
import { useMarketingData, DateRange, CampaignRecord, hasValidPhone } from "@/hooks/useMarketingData";
import CampaignsList from "@/components/Marketing/CampaignsList";
import CreateCampaignDialog from "@/components/Marketing/CreateCampaignDialog";
import CustomerSegments from "@/components/Marketing/CustomerSegments";
import MarketingAnalytics from "@/components/Marketing/MarketingAnalytics";
import WhatsAppCampaigns from "@/components/Marketing/WhatsAppCampaigns";
import TemplateManager from "@/components/Marketing/TemplateManager";
import { FeatureLock } from "@/components/Auth/FeatureLock";
import { useFeatureGate } from "@/hooks/useFeatureGate";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import {
  Plus,
  Megaphone,
  Users,
  MessageSquare,
  IndianRupee,
  FileCode2,
  BarChart3,
  Tag,
  Lock,
} from "lucide-react";

const tabs = [
  { id: "campaigns", label: "Campaigns", icon: Tag, feature: "marketing.campaigns" },
  { id: "whatsapp", label: "WhatsApp", icon: MessageSquare, feature: "marketing.whatsapp" },
  { id: "templates", label: "Templates", icon: FileCode2, feature: "marketing.whatsapp" },
  { id: "segments", label: "Segments", icon: Users, feature: "marketing.segments" },
  { id: "analytics", label: "ROI & Analytics", icon: BarChart3, feature: "marketing.analytics" },
];

const Marketing = () => {
  const { restaurantName } = useRestaurantId();
  const { isLocked: waLocked, showUpgradeToast: showWaUpgradeToast } =
    useFeatureGate("marketing.whatsapp");
  const [openCreateDialog, setOpenCreateDialog] = useState(false);
  const [activeTab, setActiveTab] = useState("campaigns");
  const [dateRange, setDateRange] = useState<DateRange>("30d");
  const [prefillCampaignId, setPrefillCampaignId] = useState<string | null>(null);
  const [prefillPromoCode, setPrefillPromoCode] = useState<string>("");
  const [prefillOfferText, setPrefillOfferText] = useState<string>("");
  const [prefillCustomerIds, setPrefillCustomerIds] = useState<string[]>([]);
  const [prefillAudienceLabel, setPrefillAudienceLabel] = useState<string>("");
  const [prefillNonce, setPrefillNonce] = useState<number>(0);
  const {
    campaigns,
    customers,
    ghostExcludedCount,
    analytics,
    isLoading,
    analyticsError,
    customersError,
    refetch,
  } = useMarketingData(dateRange);
  const { symbol: currencySymbol } = useCurrencyContext();
  const reachableCustomers = customers.filter((c) => hasValidPhone(c.phone)).length;

  const activeCampaigns = campaigns.filter((c) => {
    const now = new Date();
    const start = new Date(c.start_date);
    const end = new Date(c.end_date);
    if (c.status !== "active" && c.status !== "scheduled") return false;
    return start <= now && end >= now;
  }).length;

  const handleSendCampaignOnWA = (campaign: CampaignRecord) => {
    if (waLocked) {
      showWaUpgradeToast();
      return;
    }
    const benefit =
      campaign.discount_percentage > 0
        ? `${campaign.discount_percentage}% off`
        : campaign.discount_amount > 0
          ? `${currencySymbol}${campaign.discount_amount} flat off`
          : campaign.name;
    setPrefillCampaignId(campaign.id);
    setPrefillPromoCode(campaign.promotion_code || "");
    setPrefillOfferText(benefit);
    setPrefillCustomerIds([]);
    setPrefillAudienceLabel("");
    setPrefillNonce((n) => n + 1);
    setActiveTab("whatsapp");
  };

  const handleBlastSegment = (customerIds: string[], segmentTitle: string) => {
    if (waLocked) {
      showWaUpgradeToast();
      return;
    }
    setPrefillCustomerIds(customerIds);
    setPrefillAudienceLabel(segmentTitle);
    setPrefillCampaignId(null);
    setPrefillPromoCode("");
    setPrefillOfferText("");
    setPrefillNonce((n) => n + 1);
    setActiveTab("whatsapp");
  };

  if (isLoading) {
    return (
      <div className="flex items-center justify-center h-64">
        <div className="w-10 h-10 rounded-full border-2 border-transparent border-t-[#ea580c] animate-spin" />
      </div>
    );
  }

  const kpis = [
    {
      label: "Active Campaigns",
      value: String(activeCampaigns),
      sub: `${campaigns.length} total campaigns`,
      icon: Megaphone,
      gradient: "from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8]",
    },
    {
      label: "Reachable Customers",
      value: reachableCustomers.toLocaleString("en-IN"),
      sub: `${customers.length.toLocaleString("en-IN")} CRM${ghostExcludedCount > 0 ? ` • ${ghostExcludedCount} ghost hidden` : ""}`,
      icon: Users,
      gradient: "from-[#065f46] via-[#059669] to-[#10b981]",
    },
    {
      label: "WhatsApp Sent",
      value: analytics.messagesSent.toLocaleString("en-IN"),
      sub: `${analytics.messagesAccepted + analytics.messagesDelivered} accepted/deliv • ${analytics.messagesFailed} failed`,
      icon: MessageSquare,
      gradient: "from-[#1e3a8a] via-[#2563eb] to-[#0284c7]",
    },
    {
      label: "Promo Revenue",
      value: `${currencySymbol}${analytics.revenueImpact.toLocaleString("en-IN")}`,
      sub: `${analytics.totalRedemptions} code redemptions`,
      icon: IndianRupee,
      gradient: "from-[#c2410c] via-[#ea580c] to-[#f97316]",
    },
  ];

  return (
    <div className="min-h-screen p-3 sm:p-4 md:p-6 space-y-4 bg-slate-50 dark:bg-slate-950">
      {/* ── Swadeshi Top Header + 5-Tab Bar ── */}
      <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] rounded-2xl shadow-sm p-3.5 sm:p-4 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <div className="w-10 h-10 rounded-xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] flex items-center justify-center shadow-sm shrink-0">
              <Megaphone className="h-5 w-5 text-white" />
            </div>
            <div className="min-w-0">
              <div className="flex flex-wrap items-center gap-2">
                <h1 className="text-lg sm:text-xl font-extrabold text-[#0f2547] dark:text-white tracking-tight truncate">
                  Marketing Center
                </h1>
                {restaurantName && (
                  <span className="hidden sm:inline-flex px-2 py-0.5 rounded-md bg-[#1e3a8a] text-white text-[10px] font-bold uppercase tracking-wider truncate max-w-[160px]">
                    {restaurantName}
                  </span>
                )}
                <span className="px-1.5 py-0.5 rounded-md bg-emerald-500/15 text-emerald-700 dark:text-emerald-400 text-[10px] font-extrabold shrink-0">
                  LIVE
                </span>
              </div>
              <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                Campaigns, WhatsApp broadcasts, verified segments &amp; promo ROI
              </p>
            </div>
          </div>

          <button
            type="button"
            onClick={() => setOpenCreateDialog(true)}
            className="inline-flex items-center gap-2 px-4 py-2 rounded-xl text-xs sm:text-sm font-bold text-white bg-[#0f2547] hover:bg-[#1e3a8a] shadow-sm transition-colors w-full sm:w-auto justify-center"
          >
            <Plus className="h-4 w-4" />
            Create Campaign
          </button>
        </div>

        {/* Swadeshi Gradient KPI Strip */}
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
          {kpis.map((k) => {
            const Icon = k.icon;
            return (
              <div
                key={k.label}
                className={`rounded-2xl p-4 text-white bg-gradient-to-br ${k.gradient} shadow-sm`}
              >
                <div className="flex items-center justify-between mb-1.5">
                  <span className="text-[11px] font-semibold text-white/85 uppercase tracking-wider">
                    {k.label}
                  </span>
                  <Icon className="h-4 w-4 text-white/80" />
                </div>
                <p className="text-2xl font-extrabold tabular-nums leading-tight">
                  {k.value}
                </p>
                <p className="text-[11px] text-white/75 mt-1 truncate">{k.sub}</p>
              </div>
            );
          })}
        </div>

        {/* 5 Clean Swadeshi Tabs */}
        <div className="flex overflow-x-auto gap-1.5 pt-2 border-t border-slate-200 dark:border-slate-800">
          {tabs.map((tab) => {
            const Icon = tab.icon;
            const active = activeTab === tab.id;
            return (
              <FeatureLock key={tab.id} feature={tab.feature} interceptClicks={true}>
                <button
                  type="button"
                  onClick={() => setActiveTab(tab.id)}
                  className={`shrink-0 inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl text-xs font-bold transition-all whitespace-nowrap border ${
                    active
                      ? "bg-[#0f2547] text-white border-[#0f2547] shadow-sm"
                      : "bg-slate-100 dark:bg-slate-800 text-slate-700 dark:text-slate-300 border-slate-200 dark:border-slate-700 hover:border-[#1e3a8a]"
                  }`}
                >
                  <Icon className="h-3.5 w-3.5" />
                  <span>{tab.label}</span>
                </button>
              </FeatureLock>
            );
          })}
        </div>
      </div>

      {/* ── Data Fetch Error Banner ── */}
      {(analyticsError || customersError) && (
        <div className="rounded-xl border border-red-200 dark:border-red-900/50 bg-red-50 dark:bg-red-950/30 px-4 py-3 flex items-center justify-between gap-3">
          <p className="text-xs font-semibold text-red-700 dark:text-red-300">
            Could not load latest marketing metrics. Displayed totals may be incomplete.
          </p>
          <button
            type="button"
            onClick={refetch}
            className="shrink-0 px-3 py-1 rounded-lg bg-red-600 hover:bg-red-700 text-white text-xs font-bold"
          >
            Retry
          </button>
        </div>
      )}

      {/* ── Tab Content ── */}
      <div>
        {activeTab === "campaigns" && (
          <CampaignsList campaigns={campaigns} onSendWA={handleSendCampaignOnWA} />
        )}

        {activeTab === "whatsapp" && (
          <FeatureLock
            feature="marketing.whatsapp"
            lockedFallback={
              <div className="rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 p-8 text-center space-y-3">
                <Lock className="h-8 w-8 mx-auto text-[#ea580c]" />
                <p className="text-sm font-bold text-[#0f2547] dark:text-white">
                  WhatsApp Campaigns require a plan upgrade
                </p>
                <button
                  type="button"
                  onClick={showWaUpgradeToast}
                  className="px-4 py-2 rounded-xl bg-[#0f2547] text-white text-xs font-bold"
                >
                  View Upgrade Options
                </button>
              </div>
            }
          >
            <WhatsAppCampaigns
              prefillCampaignId={prefillCampaignId}
              prefillPromoCode={prefillPromoCode}
              prefillOfferText={prefillOfferText}
              prefillCustomerIds={prefillCustomerIds}
              prefillAudienceLabel={prefillAudienceLabel}
              prefillNonce={prefillNonce}
              onClearPrefill={() => {
                setPrefillNonce(0);
              }}
            />
          </FeatureLock>
        )}

        {activeTab === "templates" && (
          <FeatureLock
            feature="marketing.whatsapp"
            lockedFallback={
              <div className="rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 p-8 text-center space-y-3">
                <Lock className="h-8 w-8 mx-auto text-[#ea580c]" />
                <p className="text-sm font-bold text-[#0f2547] dark:text-white">
                  WhatsApp Templates require a plan upgrade
                </p>
              </div>
            }
          >
            <TemplateManager />
          </FeatureLock>
        )}

        {activeTab === "segments" && (
          <CustomerSegments
            customers={customers as any}
            onBlastSegment={handleBlastSegment}
          />
        )}

        {activeTab === "analytics" && (
          <MarketingAnalytics
            analytics={analytics}
            dateRange={dateRange}
            onDateRangeChange={setDateRange}
          />
        )}
      </div>

      <CreateCampaignDialog
        open={openCreateDialog}
        onOpenChange={setOpenCreateDialog}
        existingCampaigns={campaigns}
      />
    </div>
  );
};

export default Marketing;
