import { useEffect, useRef } from 'react';
import { supabase } from '@/integrations/supabase/client';
import { useQueryClient } from '@tanstack/react-query';
import { useRestaurantId } from './useRestaurantId';

interface TableSyncRule {
  table: string;
  /** Coalesced invalidation delay (ms) for live operational views (POS, KDS, tables). */
  delayMs: number;
  keys: string[][];
}

const FAST_DELAY_MS = 500;
const MENU_DELAY_MS = 1500;

/**
 * Only live operational tables stay on the global Realtime channel.
 * Analytics, dashboards, reports, finance, expenses, inventory, rooms,
 * staff, and promotions refresh on navigation, manual refresh, or 5-10 min polling
 * to avoid refetch storms and per-row RLS spikes on Postgres during peak hours.
 */
const REALTIME_SYNC_RULES: TableSyncRule[] = [
  {
    table: 'orders',
    delayMs: FAST_DELAY_MS,
    keys: [
      ['all-orders'],
      ['orders'],
      ['active-orders'],
      ['active-table-orders'],
      ['qs-active-orders'],
      ['quickserve-order-history'],
      ['quickserve-todays-count'],
      ['quickserve-todays-revenue'],
      ['qsr-todays-revenue'],
      ['qsr-orders'],
      ['qsr-tables'],
      ['floor-tables'],
      ['past-orders'],
      ['daily-summary-data'],
    ],
  },
  {
    table: 'kitchen_orders',
    delayMs: FAST_DELAY_MS,
    keys: [
      ['active-kitchen-orders'],
      ['kitchen-orders'],
      ['past-orders'],
      ['qsr-tables'],
      ['floor-tables'],
      ['active-table-orders'],
      ['qs-active-orders'],
      ['all-orders'],
    ],
  },
  {
    table: 'pos_transactions',
    delayMs: FAST_DELAY_MS,
    keys: [
      ['quickserve-todays-revenue'],
      ['quickserve-order-history'],
      ['quickserve-todays-count'],
      ['qsr-todays-revenue'],
      ['daily-summary-data'],
      ['all-orders'],
      ['orders'],
    ],
  },
  {
    table: 'restaurant_tables',
    delayMs: FAST_DELAY_MS,
    keys: [['qsr-tables'], ['floor-tables'], ['tables']],
  },
  {
    table: 'room_food_orders',
    delayMs: 800,
    keys: [['room-food-orders'], ['active-kitchen-orders'], ['kitchen-orders']],
  },
  {
    table: 'table_reservations',
    delayMs: MENU_DELAY_MS,
    keys: [['table-reservations'], ['reservations'], ['floor-tables'], ['qsr-tables']],
  },
  {
    table: 'reservations',
    delayMs: MENU_DELAY_MS,
    keys: [['reservations'], ['floor-tables']],
  },
  {
    table: 'waitlist',
    delayMs: MENU_DELAY_MS,
    keys: [['waitlist']],
  },
  {
    table: 'menu_items',
    delayMs: MENU_DELAY_MS,
    keys: [['menuItems'], ['qsr-menu-items']],
  },
  {
    table: 'menu_item_variants',
    delayMs: MENU_DELAY_MS,
    keys: [['menuItems'], ['qsr-menu-items']],
  },
  {
    table: 'categories',
    delayMs: MENU_DELAY_MS,
    keys: [['menuItems'], ['qsr-menu-items'], ['categories']],
  },
];

/**
 * Global restaurant-scoped real-time sync coordinator for operational views only.
 * Keeps QuickServe POS, QSR POS, KDS, Active Orders, Tables, and Menu synced
 * across tabs & terminals over a single multiplexed Supabase Realtime channel.
 */
export const useRealtimeAnalytics = () => {
  const queryClient = useQueryClient();
  const { restaurantId } = useRestaurantId();
  const debounceTimers = useRef<
    Record<string, { timer: ReturnType<typeof setTimeout>; fireAt: number }>
  >({});
  const hasConnectedOnceRef = useRef(false);

  const debounceInvalidate = (keys: string[][], delay: number) => {
    const targetFireAt = Date.now() + delay;
    keys.forEach((queryKey) => {
      const keyStr = JSON.stringify(queryKey);
      const existing = debounceTimers.current[keyStr];
      // Never let a slower rule or continuous burst starve an already-scheduled faster refresh
      if (existing && existing.fireAt <= targetFireAt) {
        return;
      }
      if (existing) {
        clearTimeout(existing.timer);
      }
      const timer = setTimeout(() => {
        queryClient.invalidateQueries({ queryKey });
        delete debounceTimers.current[keyStr];
      }, delay);
      debounceTimers.current[keyStr] = { timer, fireAt: targetFireAt };
    });
  };

  useEffect(() => {
    if (!restaurantId || typeof supabase.channel !== 'function') return;

    hasConnectedOnceRef.current = false;
    let channel = supabase.channel(`realtime-analytics-${restaurantId}`);

    for (const rule of REALTIME_SYNC_RULES) {
      channel = channel.on(
        'postgres_changes',
        {
          event: '*',
          schema: 'public',
          table: rule.table,
          filter: `restaurant_id=eq.${restaurantId}`,
        },
        () => {
          debounceInvalidate(rule.keys, rule.delayMs);
        },
      );
    }

    channel.subscribe((status) => {
      if (status === 'SUBSCRIBED') {
        if (hasConnectedOnceRef.current) {
          // Recover any operational updates missed during temporary socket disconnect
          debounceInvalidate(
            [
              ['all-orders'],
              ['qs-active-orders'],
              ['quickserve-todays-revenue'],
              ['quickserve-todays-count'],
              ['quickserve-order-history'],
              ['qsr-todays-revenue'],
              ['qsr-tables'],
              ['active-kitchen-orders'],
            ],
            FAST_DELAY_MS,
          );
        }
        hasConnectedOnceRef.current = true;
      }
    });

    return () => {
      Object.values(debounceTimers.current).forEach(({ timer }) => clearTimeout(timer));
      debounceTimers.current = {};
      supabase.removeChannel?.(channel);
    };
  }, [queryClient, restaurantId]);

  return null;
};
