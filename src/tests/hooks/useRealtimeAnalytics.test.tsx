import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { renderHook, act } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import React from 'react';

const {
  channelHandlers,
  subscribeCallbacks,
  mockOn,
  mockSubscribe,
  mockChannel,
  mockRemoveChannel,
  mockUseRestaurantId,
} = vi.hoisted(() => {
  const channelHandlers = new Map<string, () => void>();
  const subscribeCallbacks: Array<(status: string) => void> = [];

  const mockOn = vi.fn(
    (
      _type: string,
      filter: { table: string },
      callback: () => void,
    ) => {
      channelHandlers.set(filter.table, callback);
      return channelApi;
    },
  );

  const mockSubscribe = vi.fn((cb?: (status: string) => void) => {
    if (cb) subscribeCallbacks.push(cb);
    return channelApi;
  });

  const channelApi = {
    on: mockOn,
    subscribe: mockSubscribe,
  };

  const mockChannel = vi.fn(() => channelApi);
  const mockRemoveChannel = vi.fn();
  const mockUseRestaurantId = vi.fn(() => ({ restaurantId: 'rest-123' as string | null }));

  return {
    channelHandlers,
    subscribeCallbacks,
    mockOn,
    mockSubscribe,
    mockChannel,
    mockRemoveChannel,
    mockUseRestaurantId,
  };
});

vi.mock('@/integrations/supabase/client', () => ({
  supabase: {
    channel: mockChannel,
    removeChannel: mockRemoveChannel,
  },
}));

vi.mock('@/hooks/useRestaurantId', () => ({
  useRestaurantId: () => mockUseRestaurantId(),
}));

import { useRealtimeAnalytics } from '@/hooks/useRealtimeAnalytics';

const EXPECTED_TABLES = [
  'orders',
  'kitchen_orders',
  'pos_transactions',
  'restaurant_tables',
  'room_food_orders',
  'table_reservations',
  'reservations',
  'waitlist',
  'menu_items',
  'menu_item_variants',
  'categories',
];

const EXCLUDED_ANALYTICS_TABLES = [
  'expenses',
  'expense_categories',
  'inventory_items',
  'inventory_alerts',
  'rooms',
  'room_billings',
  'check_ins',
  'daily_revenue_stats',
  'revenue_metrics',
  'staff',
  'staff_time_clock',
  'staff_leave_requests',
  'promotion_campaigns',
];

function createWrapper(queryClient: QueryClient) {
  return ({ children }: { children: React.ReactNode }) => (
    <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
  );
}

describe('useRealtimeAnalytics', () => {
  let queryClient: QueryClient;

  beforeEach(() => {
    vi.useFakeTimers();
    channelHandlers.clear();
    subscribeCallbacks.length = 0;
    vi.clearAllMocks();
    mockUseRestaurantId.mockReturnValue({ restaurantId: 'rest-123' });

    queryClient = new QueryClient({
      defaultOptions: { queries: { retry: false } },
    });
  });

  afterEach(() => {
    queryClient.clear();
    vi.useRealTimers();
  });

  it('does not subscribe when restaurantId is missing', () => {
    mockUseRestaurantId.mockReturnValue({ restaurantId: null });
    renderHook(() => useRealtimeAnalytics(), {
      wrapper: createWrapper(queryClient),
    });

    expect(mockChannel).not.toHaveBeenCalled();
  });

  it('multiplexes only live operational tables on one channel and excludes heavy analytics/back-office tables', () => {
    renderHook(() => useRealtimeAnalytics(), {
      wrapper: createWrapper(queryClient),
    });

    expect(mockChannel).toHaveBeenCalledTimes(1);
    expect(mockChannel).toHaveBeenCalledWith('realtime-analytics-rest-123');
    expect(mockOn).toHaveBeenCalledTimes(EXPECTED_TABLES.length);

    for (const table of EXPECTED_TABLES) {
      expect(mockOn).toHaveBeenCalledWith(
        'postgres_changes',
        expect.objectContaining({
          event: '*',
          schema: 'public',
          table,
          filter: 'restaurant_id=eq.rest-123',
        }),
        expect.any(Function),
      );
      expect(channelHandlers.has(table)).toBe(true);
    }

    for (const table of EXCLUDED_ANALYTICS_TABLES) {
      expect(channelHandlers.has(table)).toBe(false);
    }
  });

  it('debounces operational POS/Orders keys at 500ms and does not trigger analytics/dashboard/report refetches on orders changes', () => {
    const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
    renderHook(() => useRealtimeAnalytics(), {
      wrapper: createWrapper(queryClient),
    });

    const ordersHandler = channelHandlers.get('orders');
    expect(ordersHandler).toBeDefined();

    act(() => {
      ordersHandler!();
    });
    act(() => {
      vi.advanceTimersByTime(250);
      ordersHandler!();
    });

    expect(invalidateSpy).not.toHaveBeenCalled();

    act(() => {
      vi.advanceTimersByTime(500);
    });

    const callKeys = invalidateSpy.mock.calls.map((c) => c[0]?.queryKey);
    expect(callKeys).toContainEqual(['all-orders']);
    expect(callKeys).toContainEqual(['orders']);
    expect(callKeys).toContainEqual(['qs-active-orders']);
    expect(callKeys).toContainEqual(['quickserve-todays-revenue']);
    expect(callKeys).toContainEqual(['quickserve-order-history']);
    expect(callKeys).toContainEqual(['qsr-todays-revenue']);
    expect(callKeys).toContainEqual(['qsr-tables']);

    // Heavy aggregate/analytics/report keys stay off realtime
    expect(callKeys).not.toContainEqual(['dashboard-orders']);
    expect(callKeys).not.toContainEqual(['dashboard-quick-stats']);
    expect(callKeys).not.toContainEqual(['weekly-sales']);
    expect(callKeys).not.toContainEqual(['financial-data']);
    expect(callKeys).not.toContainEqual(['financial-trends']);
    expect(callKeys).not.toContainEqual(['report-orders']);
    expect(callKeys).not.toContainEqual(['analytics-data']);
    expect(callKeys).not.toContainEqual(['realtime-business-data']);
    expect(callKeys).not.toContainEqual(['business-dashboard-data']);

    const allOrdersCalls = callKeys.filter(
      (k) => Array.isArray(k) && k[0] === 'all-orders',
    );
    expect(allOrdersCalls).toHaveLength(1);
  });

  it('debounces menu and reservation updates at 1500ms and tables at 500ms', () => {
    const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
    renderHook(() => useRealtimeAnalytics(), {
      wrapper: createWrapper(queryClient),
    });

    act(() => {
      channelHandlers.get('restaurant_tables')!();
      channelHandlers.get('menu_items')!();
      channelHandlers.get('table_reservations')!();
    });

    act(() => {
      vi.advanceTimersByTime(500);
    });
    let keys = invalidateSpy.mock.calls.map((c) => c[0]?.queryKey);
    expect(keys).toContainEqual(['qsr-tables']);
    expect(keys).toContainEqual(['floor-tables']);
    expect(keys).not.toContainEqual(['menuItems']);

    act(() => {
      vi.advanceTimersByTime(1000);
    });
    keys = invalidateSpy.mock.calls.map((c) => c[0]?.queryKey);
    expect(keys).toContainEqual(['menuItems']);
    expect(keys).toContainEqual(['qsr-menu-items']);
    expect(keys).toContainEqual(['table-reservations']);
  });

  it('does not invalidate on initial SUBSCRIBED, but recovers missed operational queries on reconnect', () => {
    const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
    renderHook(() => useRealtimeAnalytics(), {
      wrapper: createWrapper(queryClient),
    });

    expect(subscribeCallbacks).toHaveLength(1);
    const statusCb = subscribeCallbacks[0];

    act(() => {
      statusCb('SUBSCRIBED');
      vi.advanceTimersByTime(1000);
    });
    expect(invalidateSpy).not.toHaveBeenCalled();

    act(() => {
      statusCb('CHANNEL_ERROR');
      statusCb('SUBSCRIBED');
      vi.advanceTimersByTime(600);
    });

    const recoveredKeys = invalidateSpy.mock.calls.map((c) => c[0]?.queryKey);
    expect(recoveredKeys).toContainEqual(['all-orders']);
    expect(recoveredKeys).toContainEqual(['qs-active-orders']);
    expect(recoveredKeys).toContainEqual(['quickserve-todays-revenue']);
    expect(recoveredKeys).toContainEqual(['qsr-todays-revenue']);
    expect(recoveredKeys).toContainEqual(['qsr-tables']);
    expect(recoveredKeys).toContainEqual(['active-kitchen-orders']);
    expect(recoveredKeys).not.toContainEqual(['dashboard-orders']);
  });

  it('clears pending timers and removes channel on unmount', () => {
    const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
    const { unmount } = renderHook(() => useRealtimeAnalytics(), {
      wrapper: createWrapper(queryClient),
    });

    act(() => {
      channelHandlers.get('orders')!();
    });

    unmount();

    act(() => {
      vi.advanceTimersByTime(5000);
    });

    expect(mockRemoveChannel).toHaveBeenCalledTimes(1);
    expect(invalidateSpy).not.toHaveBeenCalled();
  });

  it('resubscribes with capped exponential backoff on CHANNEL_ERROR, TIMED_OUT, and CLOSED', () => {
    const invalidateSpy = vi.spyOn(queryClient, 'invalidateQueries');
    renderHook(() => useRealtimeAnalytics(), {
      wrapper: createWrapper(queryClient),
    });

    // Initial subscribe succeeds
    act(() => {
      subscribeCallbacks[0]('SUBSCRIBED');
    });
    expect(mockChannel).toHaveBeenCalledTimes(1);

    // First failure -> 2s backoff
    act(() => {
      subscribeCallbacks[0]('CHANNEL_ERROR');
      vi.advanceTimersByTime(1999);
    });
    expect(mockChannel).toHaveBeenCalledTimes(1);

    act(() => {
      vi.advanceTimersByTime(1);
    });
    expect(mockRemoveChannel).toHaveBeenCalledTimes(1);
    expect(mockChannel).toHaveBeenCalledTimes(2);

    // Second failure -> 4s backoff
    act(() => {
      subscribeCallbacks[1]('TIMED_OUT');
      vi.advanceTimersByTime(3999);
    });
    expect(mockChannel).toHaveBeenCalledTimes(2);

    act(() => {
      vi.advanceTimersByTime(1);
    });
    expect(mockRemoveChannel).toHaveBeenCalledTimes(2);
    expect(mockChannel).toHaveBeenCalledTimes(3);

    // Third failure -> 8s backoff (CLOSED)
    act(() => {
      subscribeCallbacks[2]('CLOSED');
      vi.advanceTimersByTime(8000);
    });
    expect(mockChannel).toHaveBeenCalledTimes(4);

    // Reconnect succeeds -> recovers missed operational queries & resets backoff
    act(() => {
      subscribeCallbacks[3]('SUBSCRIBED');
      vi.advanceTimersByTime(600);
    });
    const keys = invalidateSpy.mock.calls.map((c) => c[0]?.queryKey);
    expect(keys).toContainEqual(['all-orders']);
    expect(keys).toContainEqual(['active-kitchen-orders']);

    // Next error starts back at 2s base delay
    act(() => {
      subscribeCallbacks[3]('CLOSED');
      vi.advanceTimersByTime(2000);
    });
    expect(mockChannel).toHaveBeenCalledTimes(5);
  });

  it('skips resubscribe on app:wake when healthy, resubscribes immediately when degraded', () => {
    renderHook(() => useRealtimeAnalytics(), {
      wrapper: createWrapper(queryClient),
    });

    act(() => {
      subscribeCallbacks[0]('SUBSCRIBED');
      window.dispatchEvent(new CustomEvent('app:wake'));
    });
    expect(mockChannel).toHaveBeenCalledTimes(1);

    act(() => {
      subscribeCallbacks[0]('CLOSED');
      window.dispatchEvent(new CustomEvent('app:wake'));
    });
    expect(mockRemoveChannel).toHaveBeenCalledTimes(1);
    expect(mockChannel).toHaveBeenCalledTimes(2);
  });

  it('ignores reconnect scheduling while hidden and recovers on app:wake', () => {
    const hiddenSpy = vi.spyOn(document, 'hidden', 'get').mockReturnValue(true);
    try {
      renderHook(() => useRealtimeAnalytics(), {
        wrapper: createWrapper(queryClient),
      });

      act(() => {
        subscribeCallbacks[0]('SUBSCRIBED');
        subscribeCallbacks[0]('CHANNEL_ERROR');
        vi.advanceTimersByTime(35000);
      });
      expect(mockChannel).toHaveBeenCalledTimes(1);

      hiddenSpy.mockReturnValue(false);
      act(() => {
        window.dispatchEvent(new CustomEvent('app:wake'));
      });
      expect(mockChannel).toHaveBeenCalledTimes(2);
    } finally {
      hiddenSpy.mockRestore();
    }
  });
});
