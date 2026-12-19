import React, { Suspense, lazy, useEffect } from "react";
import { Routes as RouterRoutes, Route, Navigate, useSearchParams } from "react-router-dom";
import { safeNextPath } from "@/utils/safeNextPath";
import { useAuth } from "@/hooks/useAuth";
import { AppRoutes } from "./AppRoutes";
import { isNativeApp } from "@/utils/platform";
import SubscriptionGate from "./SubscriptionGate";
import NotFound from "@/pages/NotFound";
import { PageLoader } from "@/components/ui/page-loader";
import { isAdminSubdomain } from "@/utils/subdomain";

const Auth = lazy(() => import("@/pages/Auth"));
const AuthCallback = lazy(() => import("@/pages/AuthCallback"));
const LandingWebsite = lazy(() => import("@/pages/LandingWebsite"));
const PublicEnrollmentPage = lazy(() => import("@/pages/PublicEnrollmentPage"));
const PrivacyPolicy = lazy(() => import("@/pages/PrivacyPolicy"));
const TermsAndConditions = lazy(() => import("@/pages/TermsAndConditions"));
const RefundPolicy = lazy(() => import("@/pages/RefundPolicy"));
const ReturnPolicy = lazy(() => import("@/pages/ReturnPolicy"));
const ShippingPolicy = lazy(() => import("@/pages/ShippingPolicy"));
const DeleteAccount = lazy(() => import("@/pages/DeleteAccount"));
const CustomerOrder = lazy(() => import("@/pages/CustomerOrder"));
const PublicBillPage = lazy(() => import("@/pages/PublicBillPage"));
const PublicTruckPage = lazy(() => import("@/pages/PublicTruckPage"));
const BlogZomatoSwiggyIntegration = lazy(() => import("@/pages/BlogZomatoSwiggyIntegration"));
const OAuthConsent = lazy(() => import("@/pages/OAuthConsent"));
const AdminPortalAuth = lazy(() => import("@/pages/Platform/AdminPortalAuth"));
const AdminAccessDenied = lazy(() => import("@/pages/Platform/AdminAccessDenied"));

// Public invoice viewer (accessible without login)
const InvoicePage = lazy(() => import("@/pages/InvoicePage"));
const OrderStatusPage = lazy(() => import("@/pages/OrderStatusPage"));
const KitchenTV = lazy(() => import("@/pages/KitchenTV"));
const LiveExperience = lazy(() => import("@/pages/LiveExperience"));
const KioskMode = lazy(() => import("@/pages/KioskMode"));

// Standalone subscription page (outside dashboard layout — no sidebar)
const SubscriptionPage = lazy(
  () => import("@/components/Subscription/SubscriptionPage"),
);

// Dynamic special offer page
const SpecialOfferPage = lazy(
  () => import("@/pages/SpecialOfferPage"),
);

const SubscriptionSuccess = lazy(
  () => import("@/pages/SubscriptionSuccess"),
);

/** Sends an already-signed-in user to ?next= (same-origin relative paths only) or logs out if switch requested. */
const PostAuthRedirect = () => {
  const [searchParams] = useSearchParams();
  const { signOut } = useAuth();

  useEffect(() => {
    if (searchParams.get("switch") === "true" || searchParams.get("action") === "switch") {
      signOut();
    }
  }, [searchParams, signOut]);

  if (searchParams.get("mode") === "reset") {
    return (
      <Suspense fallback={<PageLoader />}>
        <Auth />
      </Suspense>
    );
  }

  if (searchParams.get("switch") === "true" || searchParams.get("action") === "switch") {
    return <Navigate to="/login" replace />;
  }

  return <Navigate to={safeNextPath(searchParams.get("next")) || "/"} replace />;
};

const Routes = () => {
  const { user, isRole, loading } = useAuth();
  const isAdminPortal = isAdminSubdomain();

  if (loading) {
    return (
      <div className="flex items-center justify-center min-h-screen">
        <div className="animate-spin rounded-full h-32 w-32 border-b-2 border-gray-900"></div>
      </div>
    );
  }

  // ── Dedicated Admin Subdomain (admin.* or ?portal=admin) ───────────────────
  if (isAdminPortal) {
    if (!user) {
      return (
        <Suspense fallback={<PageLoader />}>
          <RouterRoutes>
            <Route path="/auth/callback" element={<AuthCallback />} />
            <Route path="/reset-password" element={<Auth />} />
            <Route path="*" element={<AdminPortalAuth />} />
          </RouterRoutes>
        </Suspense>
      );
    }

    const isPlatformAdmin = isRole("admin") || user?.role?.toLowerCase() === "admin";

    if (!isPlatformAdmin) {
      return (
        <RouterRoutes>
          <Route
            path="*"
            element={
              <Suspense fallback={<PageLoader />}>
                <AdminAccessDenied />
              </Suspense>
            }
          />
        </RouterRoutes>
      );
    }

    return (
      <RouterRoutes>
        <Route path="/" element={<Navigate to="/platform" replace />} />
        <Route path="/login" element={<Navigate to="/platform" replace />} />
        <Route path="/auth" element={<Navigate to="/platform" replace />} />
        <Route path="/platform/access-denied" element={<Navigate to="/platform" replace />} />
        {/* On admin subdomain, Platform routes bypass store subscription gate */}
        <Route path="/*" element={<AppRoutes />} />
      </RouterRoutes>
    );
  }

  if (!user) {
    return (
      <Suspense fallback={<PageLoader />}>
        <RouterRoutes>
          <Route path="/" element={isNativeApp() ? <Auth /> : <LandingWebsite />} />
          <Route path="/auth" element={<Auth />} />
          <Route path="/login" element={<Auth />} />
          <Route path="/auth/callback" element={<AuthCallback />} />
          <Route path="/enroll/:slug" element={<PublicEnrollmentPage />} />
          <Route path="/privacy" element={<PrivacyPolicy />} />
          <Route path="/terms" element={<TermsAndConditions />} />
          <Route path="/refund" element={<RefundPolicy />} />
          <Route path="/return" element={<ReturnPolicy />} />
          <Route path="/shipping" element={<ShippingPolicy />} />
          <Route path="/delete-account" element={<DeleteAccount />} />
          <Route path="/order/:encodedData" element={<CustomerOrder />} />
          <Route path="/qr/:restaurantSlug/:tableIdentifier" element={<CustomerOrder />} />
          <Route path="/qr/:restaurantSlug" element={<CustomerOrder />} />
          <Route path="/bill/:encodedData" element={<PublicBillPage />} />
          <Route path="/truck/:slug" element={<PublicTruckPage />} />
          <Route path="/blog/zomato-swiggy-integration" element={<BlogZomatoSwiggyIntegration />} />
          <Route path="/.lovable/oauth/consent" element={<OAuthConsent />} />
          <Route path="/reset-password" element={<Auth />} />
          <Route path="/invoice/*" element={<InvoicePage />} />
          <Route path="/order-status/*" element={<OrderStatusPage />} />
          <Route path="/kitchen-tv" element={<KitchenTV />} />
          <Route path="/live-experience" element={<LiveExperience />} />
          <Route path="/kiosk" element={<KioskMode />} />
          <Route path="/offer/:discountId" element={<SpecialOfferPage />} />
          <Route path="/subscription-success" element={<SubscriptionSuccess />} />
          <Route path="*" element={isNativeApp() ? <Auth /> : <LandingWebsite />} />
        </RouterRoutes>
      </Suspense>
    );
  }

  return (
    <Suspense fallback={<PageLoader />}>
      <RouterRoutes>
        <Route path="/auth" element={<PostAuthRedirect />} />
        <Route path="/login" element={<PostAuthRedirect />} />
        <Route path="/reset-password" element={<Auth />} />
        <Route path="/website" element={<LandingWebsite />} />
        <Route path="/live-experience" element={<LiveExperience />} />
        <Route path="/kiosk" element={<KioskMode />} />
        <Route path="/enroll/:slug" element={<PublicEnrollmentPage />} />
        <Route path="/privacy" element={<PrivacyPolicy />} />
        <Route path="/terms" element={<TermsAndConditions />} />
        <Route path="/refund" element={<RefundPolicy />} />
        <Route path="/return" element={<ReturnPolicy />} />
        <Route path="/shipping" element={<ShippingPolicy />} />
        <Route path="/delete-account" element={<DeleteAccount />} />
        <Route path="/order/:encodedData" element={<CustomerOrder />} />
        <Route path="/qr/:restaurantSlug/:tableIdentifier" element={<CustomerOrder />} />
        <Route path="/qr/:restaurantSlug" element={<CustomerOrder />} />
        <Route path="/bill/:encodedData" element={<PublicBillPage />} />
        <Route path="/truck/:slug" element={<PublicTruckPage />} />
        <Route path="/blog/zomato-swiggy-integration" element={<BlogZomatoSwiggyIntegration />} />
        <Route path="/.lovable/oauth/consent" element={<OAuthConsent />} />
        <Route path="/invoice/*" element={<InvoicePage />} />
        <Route path="/order-status/*" element={<OrderStatusPage />} />
        <Route path="/kitchen-tv" element={<KitchenTV />} />
        <Route path="/offer/:discountId" element={<SpecialOfferPage />} />
        <Route path="/subscription-success" element={<SubscriptionSuccess />} />

        {/* Standalone subscription page — NO sidebar, NO subscription gate */}
        <Route path="/subscription" element={<SubscriptionPage />} />

        {/* All app routes — wrapped with SubscriptionGate */}
        <Route
          path="/*"
          element={
            <SubscriptionGate>
              <AppRoutes />
            </SubscriptionGate>
          }
        />
        <Route path="*" element={<NotFound />} />
      </RouterRoutes>
    </Suspense>
  );
};

export default Routes;
