import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "./useRestaurantId";

export type DateRange = "7d" | "30d" | "90d" | "all";

// Single source of truth matching supabase/functions/send-whatsapp-unified/index.ts
export const WA_RATE_MARKETING = 0.93;
export const WA_RATE_UTILITY = 0.2;

export function isGhostCustomer(c: { name?: string | null; phone?: string | null }): boolean {
  const name = String(c.name || "").trim();
  if (!name) return true;
  if (/^table\s+/i.test(name)) return true;
  if (/^t\d+$/i.test(name)) return true;
  if (/^(pos|takeaway\s*customer|walk[\s-]*in(\s*customer)?|guest|jane\s*doe|test\s*customer)$/i.test(name)) {
    return true;
  }
  return false;
}

export function hasValidPhone(phone: string | null | undefined): boolean {
  const digits = String(phone || "").replace(/\D/g, "");
  return digits.length >= 10;
}

export interface CampaignRecord {
  id: string;
  restaurant_id?: string | null;
  name: string;
  description: string | null;
  status: string;
  discount_percentage: number;
  discount_amount: number;
  promotion_code: string | null;
  start_date: string;
  end_date: string;
  is_active: boolean | null;
  created_at: string;
}

export interface MarketingAnalyticsData {
  messagesSent: number;
  messagesAccepted: number;
  messagesDelivered: number;
  messagesFailed: number;
  revenueImpact: number;
  specialOccasions: number;
  campaignPerformance: Array<{
    id: string;
    name: string;
    sent: number;
    accepted: number;
    delivered: number;
    failed: number;
    revenue: number;
    cost: number;
    redemptions: number;
    promoCode: string | null;
  }>;
  messageGrowth: number;
  revenueGrowth: number;
  avgOrderValue: number;
  repeatCustomerRate: number;
  customerLifetimeValue: number;
  churnRate: number;
  channelStats: {
    whatsapp: { sent: number; accepted: number; delivered: number; failed: number };
    sms: { sent: number; delivered: number; failed: number };
    email: { sent: number; delivered: number; failed: number };
  };
  totalRedemptions: number;
  upcomingBirthdays: number;
  ghostExcludedCount: number;
}

const EMPTY_ANALYTICS: MarketingAnalyticsData = {
  messagesSent: 0,
  messagesAccepted: 0,
  messagesDelivered: 0,
  messagesFailed: 0,
  revenueImpact: 0,
  specialOccasions: 0,
  campaignPerformance: [],
  messageGrowth: 0,
  revenueGrowth: 0,
  avgOrderValue: 0,
  repeatCustomerRate: 0,
  customerLifetimeValue: 0,
  churnRate: 0,
  channelStats: {
    whatsapp: { sent: 0, accepted: 0, delivered: 0, failed: 0 },
    sms: { sent: 0, delivered: 0, failed: 0 },
    email: { sent: 0, delivered: 0, failed: 0 },
  },
  totalRedemptions: 0,
  upcomingBirthdays: 0,
  ghostExcludedCount: 0,
};

const getDateRangeMs = (range: DateRange): number => {
  switch (range) {
    case "7d":
      return 7 * 24 * 3600 * 1000;
    case "30d":
      return 30 * 24 * 3600 * 1000;
    case "90d":
      return 90 * 24 * 3600 * 1000;
    case "all":
      return 365 * 10 * 24 * 3600 * 1000;
  }
};

export const useMarketingData = (dateRange: DateRange = "30d") => {
  const { restaurantId } = useRestaurantId();

  const { data: campaigns = [], isLoading: campaignsLoading } = useQuery({
    queryKey: ["promotion-campaigns", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("promotion_campaigns")
        .select(
          "id, restaurant_id, name, description, status, discount_percentage, discount_amount, promotion_code, start_date, end_date, is_active, created_at",
        )
        .eq("restaurant_id", restaurantId)
        .order("created_at", { ascending: false });
      if (error) throw error;
      return (data || []) as CampaignRecord[];
    },
    enabled: !!restaurantId,
  });

  const {
    data: customersRaw = [],
    isLoading: customersLoading,
    error: customersError,
    refetch: refetchCustomers,
  } = useQuery({
    queryKey: ["customers-marketing", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const rows: any[] = [];
      const pageSize = 1000;
      for (let page = 0; page < 50; page++) {
        const from = page * pageSize;
        const { data, error } = await supabase
          .from("customers")
          .select(
            "id, name, phone, email, loyalty_points, loyalty_tier_id, visit_count, total_spent, last_visit_date, loyalty_enrolled, birthday",
          )
          .eq("restaurant_id", restaurantId)
          .order("created_at", { ascending: false })
          .range(from, from + pageSize - 1);
        if (error) throw error;
        const batch = data || [];
        rows.push(...batch);
        if (batch.length < pageSize) break;
      }
      return rows;
    },
    enabled: !!restaurantId,
  });

  const customers = customersRaw.filter((c) => !isGhostCustomer(c));
  const ghostExcludedCount = customersRaw.length - customers.length;

  const {
    data: analytics = EMPTY_ANALYTICS,
    isLoading: analyticsLoading,
    error: analyticsError,
    refetch: refetchAnalytics,
  } = useQuery({
    queryKey: ["marketing-analytics", restaurantId, dateRange],
    queryFn: async (): Promise<MarketingAnalyticsData> => {
      if (!restaurantId) return EMPTY_ANALYTICS;

      const rangeMs = getDateRangeMs(dateRange);
      const nowMs = Date.now();
      const rangeStart = new Date(nowMs - rangeMs);
      const previousStart = new Date(nowMs - rangeMs * 2);

      const fetchAll = async <T,>(
        build: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: any }>,
      ): Promise<T[]> => {
        const out: T[] = [];
        const pageSize = 1000;
        for (let page = 0; page < 50; page++) {
          const from = page * pageSize;
          const { data, error } = await build(from, from + pageSize - 1);
          if (error) throw error;
          const batch = data || [];
          out.push(...batch);
          if (batch.length < pageSize) break;
        }
        return out;
      };

      const matchesPromoCode = (notesRaw: unknown, code: string): boolean => {
        if (!notesRaw || !code) return false;
        const escaped = code.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        const re = new RegExp(`(?<![a-z0-9_])${escaped}(?![a-z0-9_])`, "i");
        return re.test(String(notesRaw));
      };

      const [
        waSends,
        templatesRes,
        allCampaignsRes,
        recentOrders,
        previousOrders,
        allCustomers,
        reservationsRes,
      ] = await Promise.all([
        fetchAll<{
          id: string;
          campaign_id: string | null;
          template_name: string | null;
          status: string | null;
          sent_at: string | null;
          created_at: string | null;
        }>((from, to) =>
          supabase
            .from("whatsapp_campaign_sends" as any)
            .select("id, campaign_id, template_name, status, sent_at, created_at")
            .eq("restaurant_id", restaurantId)
            .gte("created_at", previousStart.toISOString())
            .order("created_at", { ascending: false })
            .range(from, to),
        ),
        supabase
          .from("whatsapp_templates" as any)
          .select("name, category")
          .eq("restaurant_id", restaurantId),
        supabase
          .from("promotion_campaigns")
          .select("id, name, promotion_code, discount_percentage, discount_amount")
          .eq("restaurant_id", restaurantId),
        fetchAll<any>((from, to) =>
          supabase
            .from("orders")
            .select("id, total, status, discount_amount, discount_notes, created_at")
            .eq("restaurant_id", restaurantId)
            .neq("status", "cancelled")
            .gte("created_at", rangeStart.toISOString())
            .order("created_at", { ascending: false })
            .range(from, to),
        ),
        fetchAll<any>((from, to) =>
          supabase
            .from("orders")
            .select("id, total, status, discount_amount, discount_notes, created_at")
            .eq("restaurant_id", restaurantId)
            .neq("status", "cancelled")
            .gte("created_at", previousStart.toISOString())
            .lt("created_at", rangeStart.toISOString())
            .order("created_at", { ascending: false })
            .range(from, to),
        ),
        fetchAll<any>((from, to) =>
          supabase
            .from("customers")
            .select("id, visit_count, total_spent, last_visit_date, name, phone, birthday")
            .eq("restaurant_id", restaurantId)
            .order("created_at", { ascending: false })
            .range(from, to),
        ),
        supabase
          .from("reservations")
          .select("special_occasion")
          .eq("restaurant_id", restaurantId)
          .not("special_occasion", "is", null),
      ]);

      if (templatesRes.error) throw templatesRes.error;
      if (allCampaignsRes.error) throw allCampaignsRes.error;
      if (reservationsRes.error) throw reservationsRes.error;
      const tplCategoryMap = new Map<string, string>();
      for (const t of (templatesRes.data || []) as any[]) {
        if (t?.name) tplCategoryMap.set(String(t.name), String(t.category || "UTILITY").toUpperCase());
      }
      const rateFor = (tplName: string | null | undefined) =>
        tplCategoryMap.get(String(tplName || "")) === "MARKETING"
          ? WA_RATE_MARKETING
          : WA_RATE_UTILITY;

      const sendTime = (row: { sent_at: string | null; created_at: string | null }) =>
        new Date(row.sent_at || row.created_at || 0).getTime();

      const recentSends = waSends.filter((s) => sendTime(s) >= rangeStart.getTime());
      const prevSends = waSends.filter(
        (s) => sendTime(s) >= previousStart.getTime() && sendTime(s) < rangeStart.getTime(),
      );

      let messagesAccepted = 0;
      let messagesDelivered = 0;
      let messagesFailed = 0;
      for (const s of recentSends) {
        const st = String(s.status || "").toLowerCase();
        if (st === "delivered" || st === "read") messagesDelivered++;
        else if (st === "failed") messagesFailed++;
        else messagesAccepted++;
      }

      const allCampaigns = (allCampaignsRes.data || []) as Array<{
        id: string;
        name: string;
        promotion_code: string | null;
      }>;
      const promoCodes = allCampaigns
        .map((c) => (c.promotion_code || "").trim().toLowerCase())
        .filter((c) => c.length > 0);

      const isPromoLinked = (order: any): boolean => {
        if (!order.discount_notes) return false;
        return promoCodes.some((code) => matchesPromoCode(order.discount_notes, code));
      };

      const promoLinkedOrders = recentOrders.filter(isPromoLinked);
      const previousPromoLinked = previousOrders.filter(isPromoLinked);

      const avgOrderValue =
        recentOrders.length > 0
          ? recentOrders.reduce((s, o) => s + (Number(o.total) || 0), 0) / recentOrders.length
          : 0;

      const realCustomers = allCustomers.filter((c) => !isGhostCustomer(c));
      const totalCust = realCustomers.length;
      const repeatCustomers = realCustomers.filter((c) => (c.visit_count || 0) > 1).length;
      const repeatRate = totalCust > 0 ? (repeatCustomers / totalCust) * 100 : 0;
      const avgLifetimeValue =
        totalCust > 0
          ? realCustomers.reduce((s, c) => s + (Number(c.total_spent) || 0), 0) / totalCust
          : 0;
      const activeCustomers = realCustomers.filter((c) => {
        if (!c.last_visit_date) return false;
        const daysSince = (nowMs - new Date(c.last_visit_date).getTime()) / (1000 * 3600 * 24);
        return daysSince <= 30;
      }).length;
      const churnRate = totalCust > 0 ? ((totalCust - activeCustomers) / totalCust) * 100 : 0;

      const now = new Date();
      const todayStart = new Date(now.getFullYear(), now.getMonth(), now.getDate());
      const upcomingBirthdays = realCustomers.filter((c) => {
        if (!c.birthday) return false;
        const bday = new Date(c.birthday);
        if (Number.isNaN(bday.getTime())) return false;
        const next = new Date(todayStart.getFullYear(), bday.getMonth(), bday.getDate());
        if (next < todayStart) {
          next.setFullYear(next.getFullYear() + 1);
        }
        const daysUntil = (next.getTime() - todayStart.getTime()) / (1000 * 3600 * 24);
        return daysUntil >= 0 && daysUntil <= 30;
      }).length;

      const messagesSent = recentSends.length;
      const messageGrowth =
        prevSends.length > 0 ? ((messagesSent - prevSends.length) / prevSends.length) * 100 : 0;

      const recentRevenue = promoLinkedOrders.reduce((s, o) => s + (Number(o.total) || 0), 0);
      const previousRevenue = previousPromoLinked.reduce((s, o) => s + (Number(o.total) || 0), 0);
      const revenueGrowth =
        previousRevenue > 0 ? ((recentRevenue - previousRevenue) / previousRevenue) * 100 : 0;

      const campaignPerformance = allCampaigns.map((campaign) => {
        const sends = recentSends.filter((sp) => sp.campaign_id === campaign.id);
        let accepted = 0;
        let delivered = 0;
        let failed = 0;
        let cost = 0;
        for (const s of sends) {
          const st = String(s.status || "").toLowerCase();
          if (st === "delivered" || st === "read") {
            delivered++;
            cost += rateFor(s.template_name);
          } else if (st === "failed") {
            failed++;
            // Messages accepted by Meta (sent_at set) were already deducted from wallet
            // even if a later webhook marks delivery as failed (no auto-refund).
            if (s.sent_at) {
              cost += rateFor(s.template_name);
            }
          } else {
            accepted++;
            cost += rateFor(s.template_name);
          }
        }

        let redemptions = 0;
        let revenue = 0;
        const code = (campaign.promotion_code || "").trim().toLowerCase();
        if (code) {
          const redeemedOrders = recentOrders.filter(
            (o) => o.discount_notes && matchesPromoCode(o.discount_notes, code),
          );
          redemptions = redeemedOrders.length;
          revenue = redeemedOrders.reduce((sum, o) => sum + (Number(o.total) || 0), 0);
        }

        return {
          id: campaign.id,
          name: campaign.name,
          sent: sends.length,
          accepted,
          delivered,
          failed,
          revenue: Math.round(revenue),
          cost: Math.round(cost * 100) / 100,
          redemptions,
          promoCode: campaign.promotion_code || null,
        };
      });

      const totalRedemptions = campaignPerformance.reduce((sum, c) => sum + c.redemptions, 0);

      return {
        messagesSent,
        messagesAccepted,
        messagesDelivered,
        messagesFailed,
        revenueImpact: Math.round(recentRevenue),
        specialOccasions: reservationsRes.data?.length || 0,
        campaignPerformance,
        messageGrowth: Math.round(messageGrowth * 10) / 10,
        revenueGrowth: Math.round(revenueGrowth * 10) / 10,
        avgOrderValue: Math.round(avgOrderValue),
        repeatCustomerRate: Math.round(repeatRate * 10) / 10,
        customerLifetimeValue: Math.round(avgLifetimeValue),
        churnRate: Math.round(churnRate * 10) / 10,
        channelStats: {
          whatsapp: {
            sent: messagesSent,
            accepted: messagesAccepted,
            delivered: messagesDelivered,
            failed: messagesFailed,
          },
          sms: { sent: 0, delivered: 0, failed: 0 },
          email: { sent: 0, delivered: 0, failed: 0 },
        },
        totalRedemptions,
        upcomingBirthdays,
        ghostExcludedCount: allCustomers.length - realCustomers.length,
      };
    },
    enabled: !!restaurantId,
  });

  const isLoading = campaignsLoading || customersLoading || analyticsLoading;
  return {
    campaigns,
    customers,
    ghostExcludedCount,
    analytics,
    isLoading,
    restaurantId,
    analyticsError,
    customersError,
    refetch: () => {
      refetchCustomers();
      refetchAnalytics();
    },
  };
};
