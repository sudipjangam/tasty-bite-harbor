import { Navigate, useLocation } from 'react-router-dom';
import { useQuery } from '@tanstack/react-query';
import { useAuth } from '@/hooks/useAuth';
import { supabase } from '@/integrations/supabase/client';
import { PageLoader } from '@/components/ui/page-loader';

/**
 * SubscriptionGate wraps the dashboard routes.
 * If the user's restaurant has no active subscription (expired/inactive/missing),
 * they are redirected to the standalone /subscription page.
 *
 * Bypassed for:
 * - Users without a restaurant_id (new signups or platform-only admins)
 * - Admin system routes (/platform, /security, /settings) — these are
 *   admin-only tools, not restaurant operations, and should remain accessible
 *   so admins can always manage the platform and fix subscription issues.
 *
 * NOT bypassed for:
 * - Admins operating restaurant features (dashboard, POS, orders, etc.)
 *   The restaurant must have a valid subscription for these to work.
 */

// Admin-only system paths that bypass the subscription gate
const ADMIN_BYPASS_PATHS = ['/platform', '/security', '/settings'];

const SubscriptionGate = ({ children }: { children: React.ReactNode }) => {
  const { user } = useAuth();
  const location = useLocation();

  // Check if current path is an admin system route
  const isAdminSystemRoute = ADMIN_BYPASS_PATHS.some(
    (path) => location.pathname === path || location.pathname.startsWith(path + '/')
  );

  const shouldBypass =
    !user ||
    !user.restaurant_id ||
    (isAdminSystemRoute && Boolean(user.role_has_full_access));

  const { data: subscriptionStatus, isLoading } = useQuery<'active' | 'expired'>({
    queryKey: ['subscription-gate', user?.restaurant_id],
    enabled: !shouldBypass,
    staleTime: 5 * 60 * 1000,
    gcTime: 10 * 60 * 1000,
    retry: 1,
    queryFn: async () => {
      try {
        const { data, error } = await supabase
          .from('restaurant_subscriptions')
          .select('status, current_period_end')
          .eq('restaurant_id', user!.restaurant_id!)
          .order('created_at', { ascending: false })
          .limit(1)
          .maybeSingle();

        if (error) {
          console.error('[SubscriptionGate] Error:', error);
          return 'active';
        }

        if (!data) {
          return 'expired';
        }

        const isActive =
          data.status === 'active' &&
          new Date(data.current_period_end) > new Date();

        return isActive ? 'active' : 'expired';
      } catch (err) {
        console.error('[SubscriptionGate] Exception:', err);
        return 'active';
      }
    },
  });

  if (shouldBypass) {
    return <>{children}</>;
  }

  if (isLoading) {
    return <PageLoader />;
  }

  if (subscriptionStatus === 'expired') {
    return <Navigate to="/subscription" replace />;
  }

  return <>{children}</>;
};

export default SubscriptionGate;

