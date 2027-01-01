import { useState } from "react";
import SwadeshiLoader from "@/styles/Loader/SwadeshiLoader";
import { useAnalyticsData } from "@/hooks/useAnalyticsData";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import AnalyticsHeader from "@/components/Analytics/AnalyticsHeader";
import StatCards from "@/components/Analytics/StatCards";
import ExpandedChartDialog from "@/components/Analytics/ExpandedChartDialog";
import BusinessDashboard from "@/components/Analytics/BusinessDashboard";
import { HotelMetricsCards } from "@/components/Analytics/HotelMetricsCards";
import { ConsolidatedRevenueChart } from "@/components/Analytics/ConsolidatedRevenueChart";
import AIChartBuilder from "@/components/Analytics/AIChartBuilder";
import RevenueHighchart from "@/components/Analytics/RevenueHighchart";
import RevenueByCategoryChart from "@/components/Analytics/RevenueByCategoryChart";
import TimeSeriesAnalysis from "@/components/Analytics/TimeSeriesAnalysis";
import TopProducts from "@/components/Analytics/TopProducts";
import SalesPrediction from "@/components/Analytics/SalesPrediction";
import { format, subDays, startOfDay, endOfDay } from "date-fns";
import { loadPDFEngine, loadPDFTableEngine, loadXLSXEngine } from "@/utils/lazyExportLoaders";
import { useToast } from "@/components/ui/use-toast";
import { fetchAllowedComponents } from "@/utils/subscriptionUtils";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import {
  LayoutDashboard,
  BarChart3,
  Sparkles,
  Building2,
  QrCode,
  Nfc,
  Eye,
  MousePointerClick,
  UtensilsCrossed,
  Maximize,
  ArrowRight,
  CreditCard,
} from "lucide-react";
import { useFinancialTabAccess } from "@/hooks/useFinancialTabAccess";
import { FeatureLock } from "@/components/Auth/FeatureLock";
import { DateRange } from "react-day-picker";
import { Button } from "@/components/ui/button";
import { useCurrencyContext } from "@/contexts/CurrencyContext";

type AnalyticsTab = "overview" | "sales" | "stands" | "forecast" | "business";

const SLICE_COLORS = ["#1e3a8a", "#ea580c", "#059669", "#1d4ed8", "#d97706", "#64748b"];

const ExpandableCard = ({
  id,
  onExpand,
  children,
}: {
  id: string;
  onExpand: (id: string) => void;
  children: React.ReactNode;
}) => (
  <div className="relative group h-full">
    <Button
      variant="ghost"
      size="icon"
      onClick={() => onExpand(id)}
      className="absolute top-3 right-3 z-10 h-8 w-8 opacity-0 group-hover:opacity-100 bg-white/90 dark:bg-slate-900/90 shadow-sm transition-opacity"
      title="Expand chart"
    >
      <Maximize className="h-4 w-4" />
    </Button>
    <div className="h-full [&>*]:h-full">{children}</div>
  </div>
);

const Analytics = () => {
  const { toast } = useToast();
  const { hasHotelAccess } = useFinancialTabAccess();
  const { restaurantId } = useRestaurantId();
  const { symbol: currencySymbol } = useCurrencyContext();

  const [activeTab, setActiveTab] = useState<AnalyticsTab>("overview");
  const [expandedChart, setExpandedChart] = useState<string | null>(null);
  const [showDataTable, setShowDataTable] = useState(false);

  const [dateRange, setDateRange] = useState<DateRange>({
    from: subDays(new Date(), 29),
    to: new Date(),
  });

  const { data, isLoading, error: analyticsError, refetch } = useAnalyticsData(dateRange);

  const { data: allowedComponents = [] } = useQuery({
    queryKey: ["allowedComponents", restaurantId],
    queryFn: () =>
      restaurantId ? fetchAllowedComponents(restaurantId) : Promise.resolve([]),
    enabled: !!restaurantId,
  });

  const { data: venueEngagement } = useQuery({
    queryKey: [
      "venue-engagement-analytics",
      restaurantId,
      dateRange.from ? format(dateRange.from, "yyyy-MM-dd") : "",
      dateRange.to ? format(dateRange.to, "yyyy-MM-dd") : "",
    ],
    enabled: !!restaurantId,
    queryFn: async () => {
      if (!restaurantId) return null;

      const startISO = startOfDay(dateRange.from || subDays(new Date(), 30)).toISOString();
      const endISO = endOfDay(dateRange.to || new Date()).toISOString();

      const { data: qrRows } = await supabase
        .from("qr_codes")
        .select("*")
        .eq("restaurant_id", restaurantId);

      let events: Array<{
        source?: string | null;
        event_type?: string | null;
        target?: string | null;
      }> = [];

      try {
        const { data: eventRows, error: eventErr } = await (supabase as any)
          .from("venue_analytics_events")
          .select("source, event_type, target, created_at")
          .eq("restaurant_id", restaurantId)
          .gte("created_at", startISO)
          .lte("created_at", endISO)
          .limit(5000);
        if (!eventErr && Array.isArray(eventRows)) {
          events = eventRows;
        }
      } catch {
        events = [];
      }

      const stands = (qrRows || []) as Array<{
        id?: string;
        name?: string;
        entity_type?: string;
        is_active?: boolean;
        qr_scan_count?: number | null;
        nfc_tap_count?: number | null;
      }>;

      const totalQrScans = stands.reduce((s, r) => s + (Number(r.qr_scan_count) || 0), 0);
      const totalNfcTaps = stands.reduce((s, r) => s + (Number(r.nfc_tap_count) || 0), 0);

      let pageViews = 0;
      let menuViews = 0;
      let buttonClicks = 0;
      let qrEvents = 0;
      let nfcEvents = 0;
      const targetCounts: Record<string, number> = {};

      for (const ev of events) {
        if (ev.source === "qr") qrEvents += 1;
        if (ev.source === "nfc") nfcEvents += 1;
        if (ev.event_type === "page_view") pageViews += 1;
        if (ev.event_type === "menu_view") menuViews += 1;
        if (ev.event_type === "button_click") {
          buttonClicks += 1;
          const key = (ev.target || "other").trim();
          targetCounts[key] = (targetCounts[key] || 0) + 1;
        }
      }

      const topTargets = Object.entries(targetCounts)
        .sort((a, b) => b[1] - a[1])
        .slice(0, 8);

      const standRows = stands
        .map((st, idx) => ({
          id: st.id || String(idx),
          name: st.name || `Stand ${idx + 1}`,
          type: st.entity_type || "table",
          active: st.is_active !== false,
          qr: Number(st.qr_scan_count) || 0,
          nfc: Number(st.nfc_tap_count) || 0,
        }))
        .sort((a, b) => b.qr + b.nfc - (a.qr + a.nfc));

      return {
        standCount: stands.filter((s) => s.is_active !== false).length,
        totalQrScans,
        totalNfcTaps,
        pageViews,
        menuViews,
        buttonClicks,
        qrEvents,
        nfcEvents,
        topTargets,
        standRows,
      };
    },
  });

  const hasBusinessDashboardAccess = allowedComponents.includes("business_dashboard");

  if (isLoading) {
    return (
      <div className="min-h-screen bg-slate-50 dark:bg-slate-950 flex items-center justify-center">
        <SwadeshiLoader
          loadingText="loading"
          words={["charts", "insights", "reports", "analytics", "charts"]}
          size={200}
        />
      </div>
    );
  }

  if (!data) {
    return (
      <FeatureLock feature="reports.analytics" interceptClicks={true}>
        <div className="min-h-screen bg-slate-50 dark:bg-slate-950 p-2.5 sm:p-4 lg:p-6 space-y-4">
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] rounded-2xl shadow-sm p-3.5 sm:p-4">
            <AnalyticsHeader
              exportToExcel={() => {}}
              exportToPDF={() => {}}
              dateRange={dateRange}
              onDateRangeChange={(range) => {
                if (range) setDateRange(range);
              }}
            />
          </div>
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-6 flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-3">
              <div className="p-2.5 bg-gradient-to-br from-[#0f2547] to-[#1e3a8a] rounded-xl">
                <Sparkles className="h-6 w-6 text-white" />
              </div>
              <div>
                <h2 className="text-base font-extrabold text-[#0f2547] dark:text-white">
                  {analyticsError ? "Could not load analytics" : "No analytics data yet"}
                </h2>
                <p className="text-xs text-slate-500 mt-0.5">
                  {analyticsError
                    ? analyticsError instanceof Error
                      ? analyticsError.message
                      : "Please narrow the date range or retry."
                    : "No completed orders or bills found for the selected range."}
                </p>
              </div>
            </div>
            <Button
              size="sm"
              onClick={() => void refetch()}
              className="bg-[#ea580c] hover:bg-[#c2410c] text-white text-xs font-bold"
            >
              Retry
            </Button>
          </div>
        </div>
      </FeatureLock>
    );
  }

  const categoryData = data.categoryData || [];
  const customerTimeData = data.customerTimeData || [];
  const totalRevenue = data.consolidatedRevenue?.grandTotal || 0;
  const restaurantRevenue = data.consolidatedRevenue?.totalRestaurantRevenue || 0;
  const hotelRevenue = data.consolidatedRevenue?.totalHotelRevenue || 0;
  const totalOrders = data.revenueStats.reduce(
    (sum, stat) => sum + Number(stat.order_count || 0),
    0,
  );
  const averageOrderValue = totalOrders > 0 ? restaurantRevenue / totalOrders : 0;
  const today = format(new Date(), "yyyy-MM-dd");
  const ordersToday =
    Number(
      data.revenueStats.find((stat) => String(stat.date).slice(0, 10) === today)
        ?.order_count || 0,
    );

  const exportToExcel = async () => {
    try {
      const XLSX = await loadXLSXEngine();
      const wb = XLSX.utils.book_new();

      const revenueRows = data.revenueStats.map((item) => ({
        Date: format(new Date(item.date), "MMM dd, yyyy"),
        Revenue: Number(item.total_revenue).toFixed(2),
        Orders: Number(item.order_count || 0),
        "Average Order Value": Number(item.average_order_value || 0).toFixed(2),
      }));
      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(revenueRows), "Revenue");

      const channelRows = data.channelBreakdown.map((c) => ({
        Channel: c.label,
        Orders: c.count,
        Revenue: c.amount.toFixed(2),
        Share: `${c.percentage}%`,
      }));
      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(channelRows), "Channels");

      const customerRows = data.customerInsights.map((c) => ({
        Name: c.customer_name,
        Visits: c.visit_count,
        "Total Spent": Number(c.total_spent).toFixed(2),
        "Average Order": Number(c.average_order_value).toFixed(2),
      }));
      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(customerRows), "Customers");

      const productRows = data.topProducts.map((p) => ({
        Name: p.name,
        Category: p.category || "Other",
        Sold: p.orders,
        Revenue: p.revenue.toFixed(2),
        "Profit Margin": p.profit_margin != null ? `${p.profit_margin}%` : "N/A",
        "In Stock": p.in_stock ? "Yes" : "No",
        Trend: p.trend,
      }));
      XLSX.utils.book_append_sheet(wb, XLSX.utils.json_to_sheet(productRows), "Top Items");

      const fileName = `Analytics_Report_${format(new Date(), "yyyy-MM-dd")}.xlsx`;
      XLSX.writeFile(wb, fileName);
      toast({ title: "Excel Export Successful", description: `Saved ${fileName}` });
    } catch (error) {
      console.error("Excel export error:", error);
      toast({
        title: "Export Failed",
        description: "Could not export to Excel. Please try again.",
        variant: "destructive",
      });
    }
  };

  const exportToPDF = async () => {
    try {
      const { jsPDF, html2canvas } = await loadPDFEngine();
      const { autoTable } = await loadPDFTableEngine();
      const doc = new jsPDF({ orientation: "portrait", unit: "mm", format: "a4" });

      doc.setProperties({
        title: "Business Analytics Report",
        author: "Swadeshi Solutions",
        creator: "Swadeshi Solutions",
        subject: "Analytics Report",
      });

      // Swadeshi Royal Navy Header
      doc.setFillColor(15, 37, 71);
      doc.rect(0, 0, 210, 22, "F");
      doc.setFillColor(234, 88, 12);
      doc.rect(0, 22, 210, 2, "F");
      doc.setTextColor(255, 255, 255);
      doc.setFontSize(15);
      doc.setFont("helvetica", "bold");
      doc.text("BUSINESS ANALYTICS REPORT", 14, 14);

      doc.setTextColor(15, 37, 71);
      doc.setFontSize(11);
      doc.setFont("helvetica", "normal");
      doc.text(`Generated on: ${format(new Date(), "MMMM dd, yyyy")}`, 14, 32);

      doc.setFillColor(244, 246, 251);
      doc.rect(14, 38, 182, 28, "F");
      doc.setFont("helvetica", "bold");
      doc.text("Performance Summary", 18, 46);
      doc.setFont("helvetica", "normal");
      doc.setFontSize(10);
      doc.text(`Total Revenue: ₹${totalRevenue.toFixed(2)}`, 18, 54);
      doc.text(`Total Orders: ${totalOrders}`, 105, 54);
      doc.text(`Avg Order Value: ₹${averageOrderValue.toFixed(2)}`, 18, 61);
      doc.text(`Active Customers: ${data.uniqueCustomersInRange}`, 105, 61);

      let tableStartY = 74;
      try {
        const el = document.getElementById("revenue-chart");
        if (el) {
          const canvas = await html2canvas(el);
          doc.addImage(canvas.toDataURL("image/png"), "PNG", 14, 72, 182, 82);
          tableStartY = 162;
        }
      } catch (chartErr) {
        console.warn("Could not capture revenue chart for PDF:", chartErr);
      }

      autoTable(doc, {
        head: [["Date", "Revenue", "Orders", "Avg Order Value"]],
        body: data.revenueStats.slice(0, 15).map((item) => [
          format(new Date(item.date), "MMM dd, yyyy"),
          `₹${Number(item.total_revenue).toFixed(2)}`,
          String(item.order_count || 0),
          `₹${Number(item.average_order_value || 0).toFixed(2)}`,
        ]),
        startY: tableStartY,
        theme: "grid",
        styles: { fontSize: 8, cellPadding: 2 },
        headStyles: { fillColor: [15, 37, 71], textColor: 255 },
        alternateRowStyles: { fillColor: [248, 250, 252] },
      });

      const pageCount = doc.getNumberOfPages();
      for (let i = 1; i <= pageCount; i++) {
        doc.setPage(i);
        doc.setFontSize(8);
        doc.setTextColor(120, 130, 145);
        doc.text("Powered by Swadeshi Solutions", 196, 287, { align: "right" });
        doc.text(`Page ${i} of ${pageCount}`, 14, 287);
      }

      const fileName = `Analytics_Report_${format(new Date(), "yyyy-MM-dd")}.pdf`;
      doc.save(fileName);
      toast({ title: "PDF Export Successful", description: `Saved ${fileName}` });
    } catch (error) {
      console.error("PDF export error:", error);
      toast({
        title: "Export Failed",
        description: "Could not export to PDF. Please try again.",
        variant: "destructive",
      });
    }
  };

  const tabs: Array<{ id: AnalyticsTab; label: string; icon: any; badge?: string }> = [
    { id: "overview", label: "Overview", icon: LayoutDashboard },
    { id: "sales", label: "Sales & Menu", icon: BarChart3 },
    { id: "stands", label: "NFC / QR Stands", icon: QrCode },
    { id: "forecast", label: "Forecast & AI", icon: Sparkles },
    ...(hasBusinessDashboardAccess
      ? [{ id: "business" as const, label: "Business P&L", icon: Building2, badge: "PRO" }]
      : []),
  ];

  return (
    <FeatureLock feature="reports.analytics" interceptClicks={true}>
      <div className="min-h-screen bg-slate-50 dark:bg-slate-950 p-2.5 sm:p-4 lg:p-6">
        {/* Swadeshi Top Header + 5-Tab Bar */}
        <div className="mb-4 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] rounded-2xl shadow-sm p-3.5 sm:p-4 space-y-3">
          <AnalyticsHeader
            exportToExcel={exportToExcel}
            exportToPDF={exportToPDF}
            dateRange={dateRange}
            onDateRangeChange={(range) => {
              if (range) setDateRange(range);
            }}
          />

          <div className="flex overflow-x-auto gap-1.5 pt-2 border-t border-slate-200 dark:border-slate-800">
            {tabs.map((tab) => {
              const Icon = tab.icon;
              const isActive = activeTab === tab.id;
              return (
                <button
                  key={tab.id}
                  type="button"
                  onClick={() => setActiveTab(tab.id)}
                  className={`shrink-0 inline-flex items-center gap-1.5 px-3 py-2 rounded-xl text-xs font-bold transition-all whitespace-nowrap border ${
                    isActive
                      ? "bg-[#0f2547] text-white border-[#0f2547] shadow-sm"
                      : "bg-slate-100 dark:bg-slate-800 text-slate-700 dark:text-slate-300 border-slate-200 dark:border-slate-700 hover:border-[#1e3a8a]"
                  }`}
                >
                  <Icon className="h-3.5 w-3.5" />
                  <span>{tab.label}</span>
                  {tab.badge && (
                    <span
                      className={`px-1.5 py-0.5 rounded text-[9px] font-extrabold ${
                        isActive
                          ? "bg-[#ea580c] text-white"
                          : "bg-[#ea580c]/15 text-[#ea580c]"
                      }`}
                    >
                      {tab.badge}
                    </span>
                  )}
                </button>
              );
            })}
          </div>
        </div>

        {/* Tab Body */}
        <div className="space-y-4">
          {activeTab === "overview" && (
            <>
              <StatCards
                totalRevenue={totalRevenue}
                totalOrders={totalOrders}
                ordersToday={ordersToday}
                averageOrderValue={averageOrderValue}
                uniqueCustomers={data.uniqueCustomersInRange}
                totalCustomersInDb={data.totalCustomersInDb}
                prevPeriod={data.prevPeriod}
                sparklines={data.sparklines}
                restaurantRevenue={restaurantRevenue}
                hotelRevenue={hasHotelAccess ? hotelRevenue : undefined}
              />

              <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
                <div className="lg:col-span-8 min-h-[380px]">
                  <ExpandableCard id="revenue" onExpand={setExpandedChart}>
                    <div id="revenue-chart">
                      <RevenueHighchart data={data.revenueStats} />
                    </div>
                  </ExpandableCard>
                </div>

                <div className="lg:col-span-4 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-4 shadow-sm flex flex-col justify-between gap-4">
                  <div>
                    <div className="flex items-center justify-between mb-3">
                      <div>
                        <h3 className="text-sm font-extrabold text-[#0f2547] dark:text-white">
                          Payment Mode Mix
                        </h3>
                        <p className="text-xs text-slate-500">Settled bills in period</p>
                      </div>
                      <CreditCard className="h-4 w-4 text-[#1e3a8a] dark:text-blue-400" />
                    </div>
                    {data.paymentBreakdown.length === 0 ? (
                      <div className="py-10 text-center text-xs text-slate-500 border border-dashed border-slate-200 dark:border-slate-700 rounded-xl">
                        No settled payments yet
                      </div>
                    ) : (
                      <div className="space-y-3">
                        {data.paymentBreakdown.map((p, i) => (
                          <div key={p.label}>
                            <div className="flex items-center justify-between text-xs mb-1">
                              <span className="font-bold text-slate-800 dark:text-slate-100">
                                {p.label}
                              </span>
                              <span className="tabular-nums font-semibold text-slate-600 dark:text-slate-300">
                                {currencySymbol}
                                {Math.round(p.amount).toLocaleString("en-IN")} ({p.percentage}%)
                              </span>
                            </div>
                            <div className="h-2.5 rounded-full bg-slate-100 dark:bg-slate-800 overflow-hidden">
                              <div
                                className="h-full rounded-full"
                                style={{
                                  width: `${p.percentage}%`,
                                  backgroundColor: SLICE_COLORS[i % SLICE_COLORS.length],
                                }}
                              />
                            </div>
                          </div>
                        ))}
                      </div>
                    )}
                  </div>

                  {venueEngagement && (
                    <button
                      type="button"
                      onClick={() => setActiveTab("stands")}
                      className="w-full p-3 rounded-xl bg-slate-50 dark:bg-slate-800/70 border border-slate-200 dark:border-slate-700 flex items-center justify-between text-xs hover:border-[#ea580c] transition-colors"
                    >
                      <span className="font-semibold text-slate-600 dark:text-slate-300">
                        QR + NFC Touches ({venueEngagement.standCount} stands)
                      </span>
                      <span className="font-extrabold text-[#ea580c] inline-flex items-center gap-1 tabular-nums">
                        {venueEngagement.totalQrScans + venueEngagement.totalNfcTaps}
                        <ArrowRight className="h-3 w-3" />
                      </span>
                    </button>
                  )}
                </div>
              </div>

              <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
                <div className="lg:col-span-7">
                  <TopProducts data={data.topProducts.slice(0, 5)} />
                </div>

                <div className="lg:col-span-5 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-4 shadow-sm space-y-3">
                  <h3 className="text-sm font-extrabold text-[#0f2547] dark:text-white">
                    Jump to Analytics Tool
                  </h3>
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
                    {[
                      {
                        tab: "sales" as const,
                        title: "Channel & Menu Split",
                        sub: "Dine-in, QSR, Categories",
                        border: "border-l-[#1e3a8a]",
                      },
                      {
                        tab: "stands" as const,
                        title: "NFC / QR Funnel",
                        sub: `${venueEngagement?.standCount ?? 0} active stands`,
                        border: "border-l-[#ea580c]",
                      },
                      {
                        tab: "forecast" as const,
                        title: "Sales Forecast",
                        sub: "7D / 14D / 30D outlook",
                        border: "border-l-[#059669]",
                      },
                      {
                        tab: "forecast" as const,
                        title: "AI Chart Builder",
                        sub: "Manual + prompt mode",
                        border: "border-l-[#1d4ed8]",
                      },
                    ].map((card) => (
                      <button
                        key={card.title}
                        type="button"
                        onClick={() => setActiveTab(card.tab)}
                        className={`text-left p-3 rounded-xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700 border-l-[3px] ${card.border} hover:bg-slate-100 dark:hover:bg-slate-800 transition-colors`}
                      >
                        <div className="text-xs font-extrabold text-slate-900 dark:text-white">
                          {card.title}
                        </div>
                        <div className="text-[11px] text-slate-500 mt-0.5">{card.sub}</div>
                      </button>
                    ))}
                  </div>
                </div>
              </div>
            </>
          )}

          {activeTab === "sales" && (
            <>
              {hasHotelAccess && data.hotelMetrics && data.hotelMetrics.totalRooms > 0 && (
                <HotelMetricsCards metrics={data.hotelMetrics} />
              )}

              <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
                <div className="lg:col-span-5 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-4 shadow-sm">
                  <div className="flex items-center justify-between mb-3">
                    <div>
                      <h3 className="text-sm font-extrabold text-[#0f2547] dark:text-white">
                        Revenue by Channel
                      </h3>
                      <p className="text-xs text-slate-500">Completed orders by service mode</p>
                    </div>
                    <span className="text-sm font-extrabold text-[#0f2547] dark:text-white tabular-nums">
                      {currencySymbol}
                      {Math.round(totalRevenue).toLocaleString("en-IN")}
                    </span>
                  </div>
                  {data.channelBreakdown.length === 0 ? (
                    <div className="py-10 text-center text-xs text-slate-500 border border-dashed border-slate-200 dark:border-slate-700 rounded-xl">
                      No channel data in selected period
                    </div>
                  ) : (
                    <div className="space-y-3">
                      {data.channelBreakdown.map((ch, idx) => (
                        <div key={ch.label}>
                          <div className="flex items-center justify-between text-xs mb-1">
                            <span className="font-bold text-slate-800 dark:text-slate-100">
                              {ch.label} ({ch.count})
                            </span>
                            <span className="tabular-nums font-semibold">
                              {currencySymbol}
                              {Math.round(ch.amount).toLocaleString("en-IN")} ({ch.percentage}%)
                            </span>
                          </div>
                          <div className="h-2.5 rounded-full bg-slate-100 dark:bg-slate-800 overflow-hidden">
                            <div
                              className="h-full rounded-full"
                              style={{
                                width: `${ch.percentage}%`,
                                backgroundColor: SLICE_COLORS[idx % SLICE_COLORS.length],
                              }}
                            />
                          </div>
                        </div>
                      ))}
                    </div>
                  )}
                </div>

                <div className="lg:col-span-7 min-h-[380px]">
                  <ExpandableCard id="category" onExpand={setExpandedChart}>
                    <div id="category-chart">
                      <RevenueByCategoryChart
                        data={categoryData}
                        orders={data.recentOrders}
                        menuItems={data.menuItems}
                      />
                    </div>
                  </ExpandableCard>
                </div>
              </div>

              {data.consolidatedRevenue && (
                <ConsolidatedRevenueChart
                  data={data.consolidatedRevenue}
                  showHotelData={hasHotelAccess}
                />
              )}

              <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
                <ExpandableCard id="customer" onExpand={setExpandedChart}>
                  <div className="min-h-[380px]">
                    <TimeSeriesAnalysis
                      data={customerTimeData}
                      title="Customer Growth"
                      description="Daily unique customers over selected period"
                      valuePrefix=""
                      valueSuffix=" customers"
                      color="#059669"
                    />
                  </div>
                </ExpandableCard>
                <ExpandableCard id="products" onExpand={setExpandedChart}>
                  <div className="min-h-[380px]">
                    <TopProducts data={data.topProducts} />
                  </div>
                </ExpandableCard>
              </div>
            </>
          )}

          {activeTab === "stands" && (
            <div className="space-y-4">
              <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
                <div className="rounded-2xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] text-white p-4 shadow-sm">
                  <div className="flex items-center justify-between text-xs font-semibold text-white/85">
                    <span>QR Code Scans</span>
                    <QrCode className="h-4 w-4" />
                  </div>
                  <div className="text-2xl font-extrabold tabular-nums mt-1">
                    {venueEngagement?.totalQrScans ?? 0}
                  </div>
                  <p className="text-[11px] text-white/75 mt-0.5">
                    {venueEngagement?.qrEvents ?? 0} events in range (?src=qr)
                  </p>
                </div>

                <div className="rounded-2xl bg-gradient-to-br from-[#1e3a8a] via-[#2563eb] to-[#0284c7] text-white p-4 shadow-sm">
                  <div className="flex items-center justify-between text-xs font-semibold text-white/85">
                    <span>NFC Stand Taps</span>
                    <Nfc className="h-4 w-4" />
                  </div>
                  <div className="text-2xl font-extrabold tabular-nums mt-1">
                    {venueEngagement?.totalNfcTaps ?? 0}
                  </div>
                  <p className="text-[11px] text-white/75 mt-0.5">
                    {venueEngagement?.nfcEvents ?? 0} events in range (?src=nfc)
                  </p>
                </div>

                <div className="rounded-2xl bg-gradient-to-br from-[#065f46] via-[#059669] to-[#10b981] text-white p-4 shadow-sm">
                  <div className="flex items-center justify-between text-xs font-semibold text-white/85">
                    <span>Menu Opens</span>
                    <UtensilsCrossed className="h-4 w-4" />
                  </div>
                  <div className="text-2xl font-extrabold tabular-nums mt-1">
                    {venueEngagement?.menuViews ?? 0}
                  </div>
                  <p className="text-[11px] text-white/75 mt-0.5">
                    {venueEngagement?.pageViews ?? 0} venue page views
                  </p>
                </div>

                <div className="rounded-2xl bg-gradient-to-br from-[#c2410c] via-[#ea580c] to-[#f97316] text-white p-4 shadow-sm">
                  <div className="flex items-center justify-between text-xs font-semibold text-white/85">
                    <span>Button Clicks</span>
                    <MousePointerClick className="h-4 w-4" />
                  </div>
                  <div className="text-2xl font-extrabold tabular-nums mt-1">
                    {venueEngagement?.buttonClicks ?? 0}
                  </div>
                  <p className="text-[11px] text-white/75 mt-0.5">
                    Call, WhatsApp, Review, Maps
                  </p>
                </div>
              </div>

              <div className="grid grid-cols-1 lg:grid-cols-12 gap-4">
                <div className="lg:col-span-5 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-4 shadow-sm space-y-4">
                  <div>
                    <div className="flex items-center justify-between text-xs font-bold mb-2">
                      <span className="flex items-center gap-1.5 text-[#0f2547] dark:text-white">
                        <Eye className="h-3.5 w-3.5 text-[#1e3a8a]" />
                        Source Breakdown (QR vs NFC)
                      </span>
                      <span className="text-slate-500 tabular-nums">
                        {(venueEngagement?.totalQrScans ?? 0) +
                          (venueEngagement?.totalNfcTaps ?? 0)}{" "}
                        touches
                      </span>
                    </div>
                    {(() => {
                      const qr = venueEngagement?.totalQrScans ?? 0;
                      const nfc = venueEngagement?.totalNfcTaps ?? 0;
                      const tot = qr + nfc;
                      const qrPct = tot > 0 ? Math.round((qr / tot) * 100) : 0;
                      const nfcPct = tot > 0 ? 100 - qrPct : 0;
                      return (
                        <>
                          <div className="h-3.5 rounded-full bg-slate-100 dark:bg-slate-800 overflow-hidden flex">
                            <div className="bg-[#1e3a8a] h-full" style={{ width: `${qrPct}%` }} />
                            <div className="bg-[#ea580c] h-full" style={{ width: `${nfcPct}%` }} />
                          </div>
                          <div className="flex items-center justify-between text-xs font-bold mt-2">
                            <span className="text-[#1e3a8a] dark:text-blue-400">
                              QR Scans: {qr} ({qrPct}%)
                            </span>
                            <span className="text-[#ea580c]">
                              NFC Taps: {nfc} ({nfcPct}%)
                            </span>
                          </div>
                        </>
                      );
                    })()}
                  </div>

                  <div className="pt-3 border-t border-slate-200 dark:border-slate-800">
                    <p className="text-xs font-bold text-[#0f2547] dark:text-white mb-2">
                      Top Microsite Actions (Selected Range)
                    </p>
                    {venueEngagement && venueEngagement.topTargets.length > 0 ? (
                      <div className="flex flex-wrap gap-2">
                        {venueEngagement.topTargets.map(([target, count]) => (
                          <span
                            key={target}
                            className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-semibold bg-slate-100 dark:bg-slate-800 border border-slate-200 dark:border-slate-700"
                          >
                            <span className="capitalize">{target.replace(/_/g, " ")}</span>
                            <span className="font-extrabold text-[#ea580c]">{count}</span>
                          </span>
                        ))}
                      </div>
                    ) : (
                      <p className="text-xs text-slate-500">
                        No microsite button clicks recorded in this date range yet.
                      </p>
                    )}
                  </div>
                </div>

                <div className="lg:col-span-7 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl p-4 shadow-sm overflow-x-auto">
                  <h3 className="text-sm font-extrabold text-[#0f2547] dark:text-white mb-3">
                    Stand-by-Stand Activity ({venueEngagement?.standCount ?? 0} active)
                  </h3>
                  {venueEngagement && venueEngagement.standRows.length > 0 ? (
                    <table className="w-full text-xs text-left">
                      <thead>
                        <tr className="text-slate-500 border-b border-slate-200 dark:border-slate-800">
                          <th className="py-2 pr-2">Stand</th>
                          <th className="py-2 pr-2">Type</th>
                          <th className="py-2 text-right">QR</th>
                          <th className="py-2 text-right">NFC</th>
                          <th className="py-2 text-right">Total</th>
                        </tr>
                      </thead>
                      <tbody>
                        {venueEngagement.standRows.map((row) => (
                          <tr
                            key={row.id}
                            className="border-b border-slate-100 dark:border-slate-800/60 last:border-0"
                          >
                            <td className="py-2 pr-2 font-bold text-slate-900 dark:text-white">
                              {row.name}
                            </td>
                            <td className="py-2 pr-2 capitalize text-slate-500">{row.type}</td>
                            <td className="py-2 text-right tabular-nums font-semibold">
                              {row.qr}
                            </td>
                            <td className="py-2 text-right tabular-nums font-semibold">
                              {row.nfc}
                            </td>
                            <td className="py-2 text-right tabular-nums font-extrabold text-[#ea580c]">
                              {row.qr + row.nfc}
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                  ) : (
                    <p className="text-xs text-slate-500 py-6 text-center">
                      No QR or NFC stands configured yet.
                    </p>
                  )}
                </div>
              </div>
            </div>
          )}

          {activeTab === "forecast" && (
            <div className="space-y-4">
              <ExpandableCard id="forecast" onExpand={setExpandedChart}>
                <div id="forecast-chart">
                  <SalesPrediction data={data.salesPrediction} />
                </div>
              </ExpandableCard>

              <AIChartBuilder
                orders={data.recentOrders}
                menuItems={data.menuItems}
                revenueStats={data.revenueStats}
                customerInsights={data.customerInsights}
                topProducts={data.topProducts}
                dateRange={dateRange}
              />
            </div>
          )}

          {activeTab === "business" && hasBusinessDashboardAccess && (
            <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-4 sm:p-6">
              <BusinessDashboard />
            </div>
          )}
        </div>

        <ExpandedChartDialog
          expandedChart={expandedChart}
          setExpandedChart={setExpandedChart}
          showDataTable={showDataTable}
          setShowDataTable={setShowDataTable}
          filteredData={data.revenueStats}
          categoryData={categoryData}
          customerTimeData={customerTimeData}
          topProducts={data.topProducts}
          salesPrediction={data.salesPrediction}
          orders={data.recentOrders}
          menuItems={data.menuItems}
        />
      </div>
    </FeatureLock>
  );
};

export default Analytics;
