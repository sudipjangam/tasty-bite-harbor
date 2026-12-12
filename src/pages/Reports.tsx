
import React, { Suspense } from "react";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Skeleton } from "@/components/ui/skeleton";
import { TrendingUp, FileBarChart, FileText, Database, Ban, ShieldAlert } from "lucide-react";
import { FeatureLock } from "@/components/Auth/FeatureLock";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useAuth } from "@/hooks/useAuth";

// Lazy load heavy components
const AdvancedAnalytics = React.lazy(() => import("@/components/Reporting/AdvancedAnalytics"));
const DefaultReports = React.lazy(() => import("@/components/Reporting/DefaultReports"));
const CustomReportBuilder = React.lazy(() => import("@/components/Reporting/CustomReportBuilder"));
const ExportCenter = React.lazy(() => import("@/components/Reporting/ExportCenter"));
const NCOrdersReport = React.lazy(() => import("@/components/Reporting/NCOrdersReport"));
const BillCancellationReport = React.lazy(() =>
  import("@/components/Reporting/BillCancellationReport").then((m) => ({
    default: m.BillCancellationReport,
  })),
);
const CashDrawerReconciliation = React.lazy(() =>
  import("@/components/Reporting/CashDrawerReconciliation").then((m) => ({
    default: m.CashDrawerReconciliation,
  })),
);

const LoadingFallback = () => (
  <div className="space-y-4">
    <Skeleton className="h-8 w-64" />
    <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
      {[1, 2, 3].map(i => (
        <Skeleton key={i} className="h-32 w-full" />
      ))}
    </div>
    <Skeleton className="h-64 w-full" />
  </div>
);

const Reports = () => {
  const { restaurantName } = useRestaurantId();
  const { user, isRole } = useAuth();
  const roleStr = (user?.role_name_text || user?.role || "").toLowerCase();
  const canViewCancelAudit =
    Boolean(user?.role_has_full_access) ||
    (typeof isRole === "function"
      ? isRole("owner") || isRole("admin") || isRole("manager")
      : roleStr === "owner" || roleStr === "admin" || roleStr === "manager");
  return (
    <div className="container mx-auto py-4 md:py-8 px-4 md:px-6">
      {/* Premium Page Header */}
      <div className="mb-5 md:mb-8">
        {restaurantName && (
          <p className="text-[10px] font-semibold tracking-widest uppercase text-gray-400 dark:text-gray-400 mb-0.5">
            {restaurantName}
          </p>
        )}
        <h1 className="text-xl sm:text-2xl md:text-4xl font-extrabold tracking-tight bg-gradient-to-r from-orange-500 via-pink-500 to-blue-500 bg-clip-text text-transparent leading-tight pb-1">
          Reporting &amp; Business Intelligence
        </h1>
        <p className="text-muted-foreground mt-1 text-xs sm:text-sm md:text-base">
          Generate reports, analyze trends, and export data
        </p>
      </div>

      <Tabs defaultValue="default" className="w-full">
        {/* Premium Tab Bar */}
        <TabsList className="inline-flex h-auto p-1 sm:p-1.5 mb-5 md:mb-8 bg-white/10 dark:bg-white/5 backdrop-blur-xl border border-white/20 dark:border-white/10 rounded-xl sm:rounded-2xl shadow-lg gap-0.5 sm:gap-1 w-full sm:w-auto flex-wrap">
          <FeatureLock feature="reports.tabs.analytics" interceptClicks={true}>
            <TabsTrigger
              value="analytics"
              className="flex items-center gap-1.5 px-2.5 sm:px-4 py-2 sm:py-2.5 rounded-lg sm:rounded-xl text-xs sm:text-sm font-medium transition-all data-[state=active]:bg-gradient-to-r data-[state=active]:from-orange-500/15 data-[state=active]:to-blue-500/10 data-[state=active]:border data-[state=active]:border-orange-400/30 data-[state=active]:shadow-md data-[state=active]:text-foreground data-[state=inactive]:text-muted-foreground data-[state=inactive]:hover:bg-white/10 whitespace-nowrap"
            >
              <TrendingUp className="h-4 w-4" />
              <span className="hidden sm:inline">Advanced</span> Analytics
            </TabsTrigger>
          </FeatureLock>
          <FeatureLock feature="reports.tabs.default" interceptClicks={true}>
            <TabsTrigger
              value="default"
              className="flex items-center gap-1.5 px-2.5 sm:px-4 py-2 sm:py-2.5 rounded-lg sm:rounded-xl text-xs sm:text-sm font-medium transition-all data-[state=active]:bg-gradient-to-r data-[state=active]:from-orange-500/15 data-[state=active]:to-blue-500/10 data-[state=active]:border data-[state=active]:border-orange-400/30 data-[state=active]:shadow-md data-[state=active]:text-foreground data-[state=inactive]:text-muted-foreground data-[state=inactive]:hover:bg-white/10 whitespace-nowrap"
            >
              <FileBarChart className="h-4 w-4" />
              <span className="hidden sm:inline">Default</span> Reports
            </TabsTrigger>
          </FeatureLock>
          <FeatureLock feature="reports.tabs.custom_builder" interceptClicks={true}>
            <TabsTrigger
              value="custom"
              className="flex items-center gap-1.5 px-2.5 sm:px-4 py-2 sm:py-2.5 rounded-lg sm:rounded-xl text-xs sm:text-sm font-medium transition-all data-[state=active]:bg-gradient-to-r data-[state=active]:from-orange-500/15 data-[state=active]:to-blue-500/10 data-[state=active]:border data-[state=active]:border-orange-400/30 data-[state=active]:shadow-md data-[state=active]:text-foreground data-[state=inactive]:text-muted-foreground data-[state=inactive]:hover:bg-white/10 whitespace-nowrap"
            >
              <FileText className="h-4 w-4" />
              <span className="hidden sm:inline">Custom</span> Builder
            </TabsTrigger>
          </FeatureLock>
          <FeatureLock feature="reports.tabs.export_center" interceptClicks={true}>
            <TabsTrigger
              value="export"
              className="flex items-center gap-1.5 px-2.5 sm:px-4 py-2 sm:py-2.5 rounded-lg sm:rounded-xl text-xs sm:text-sm font-medium transition-all data-[state=active]:bg-gradient-to-r data-[state=active]:from-orange-500/15 data-[state=active]:to-blue-500/10 data-[state=active]:border data-[state=active]:border-orange-400/30 data-[state=active]:shadow-md data-[state=active]:text-foreground data-[state=inactive]:text-muted-foreground data-[state=inactive]:hover:bg-white/10 whitespace-nowrap"
            >
              <Database className="h-4 w-4" />
              <span className="hidden sm:inline">Export</span> Center
            </TabsTrigger>
          </FeatureLock>
          <FeatureLock feature="orders.nc_orders" interceptClicks={true}>
            <TabsTrigger
              value="nc_orders"
              className="flex items-center gap-1.5 px-2.5 sm:px-4 py-2 sm:py-2.5 rounded-lg sm:rounded-xl text-xs sm:text-sm font-medium transition-all data-[state=active]:bg-gradient-to-r data-[state=active]:from-violet-500/15 data-[state=active]:to-pink-500/10 data-[state=active]:border data-[state=active]:border-violet-400/30 data-[state=active]:shadow-md data-[state=active]:text-foreground data-[state=inactive]:text-muted-foreground data-[state=inactive]:hover:bg-white/10 whitespace-nowrap"
            >
              <Ban className="h-4 w-4" />
              <span className="hidden sm:inline">NC</span> Orders
            </TabsTrigger>
          </FeatureLock>
          {canViewCancelAudit && (
            <FeatureLock feature="reports.tabs.default" interceptClicks={true}>
              <TabsTrigger
                value="cancel_audit"
                className="flex items-center gap-1.5 px-2.5 sm:px-4 py-2 sm:py-2.5 rounded-lg sm:rounded-xl text-xs sm:text-sm font-medium transition-all data-[state=active]:bg-gradient-to-r data-[state=active]:from-red-500/15 data-[state=active]:to-amber-500/10 data-[state=active]:border data-[state=active]:border-red-400/30 data-[state=active]:shadow-md data-[state=active]:text-foreground data-[state=inactive]:text-muted-foreground data-[state=inactive]:hover:bg-white/10 whitespace-nowrap"
              >
                <ShieldAlert className="h-4 w-4 text-red-500" />
                <span>Cancel &amp; Cash Match</span>
              </TabsTrigger>
            </FeatureLock>
          )}
        </TabsList>

        <TabsContent value="analytics" className="mt-0">
          <Suspense fallback={<LoadingFallback />}>
            <AdvancedAnalytics />
          </Suspense>
        </TabsContent>

        <TabsContent value="default" className="mt-0">
          <Suspense fallback={<LoadingFallback />}>
            <DefaultReports />
          </Suspense>
        </TabsContent>

        <TabsContent value="custom" className="mt-0">
          <Suspense fallback={<LoadingFallback />}>
            <CustomReportBuilder />
          </Suspense>
        </TabsContent>

        <TabsContent value="export" className="mt-0">
          <Suspense fallback={<LoadingFallback />}>
            <ExportCenter />
          </Suspense>
        </TabsContent>

        <TabsContent value="nc_orders" className="mt-0">
          <Suspense fallback={<LoadingFallback />}>
            <NCOrdersReport />
          </Suspense>
        </TabsContent>

        {canViewCancelAudit && (
          <TabsContent value="cancel_audit" className="mt-0 space-y-6">
            <Suspense fallback={<LoadingFallback />}>
              <CashDrawerReconciliation />
              <BillCancellationReport />
            </Suspense>
          </TabsContent>
        )}
      </Tabs>
    </div>
  );
};

export default Reports;
