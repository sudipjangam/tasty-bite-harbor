import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { renderHook, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import React from 'react';

const {
  mockFrom,
  mockTablesData,
  mockKitchenOrdersData,
  mockOrdersData,
  mockLocalOrdersData,
} = vi.hoisted(() => {
  const mockTablesData: any[] = [];
  const mockKitchenOrdersData: any[] = [];
  const mockOrdersData: any[] = [];
  const mockLocalOrdersData: any[] = [];

  const mockFrom = vi.fn((table: string) => {
    const chain: any = {
      select: vi.fn().mockReturnThis(),
      eq: vi.fn().mockReturnThis(),
      in: vi.fn().mockReturnThis(),
      order: vi.fn(() => {
        if (table === 'restaurant_tables') {
          return Promise.resolve({ data: [...mockTablesData], error: null });
        }
        return Promise.resolve({ data: [], error: null });
      }),
      then: vi.fn((resolve: (val: any) => void) => {
        if (table === 'kitchen_orders') {
          return resolve({ data: [...mockKitchenOrdersData], error: null });
        }
        if (table === 'orders') {
          return resolve({ data: [...mockOrdersData], error: null });
        }
        return resolve({ data: [], error: null });
      }),
    };
    return chain;
  });

  return {
    mockFrom,
    mockTablesData,
    mockKitchenOrdersData,
    mockOrdersData,
    mockLocalOrdersData,
  };
});

vi.mock('@/integrations/supabase/client', () => {
  return {
    supabase: {
      from: mockFrom,
      channel: vi.fn(() => {
        const ch: any = {
          on: vi.fn().mockReturnThis(),
          subscribe: vi.fn((cb?: (status: string) => void) => {
            if (cb) {
              (globalThis as any).__qsrSubCb = cb;
            }
            return ch;
          }),
        };
        return ch;
      }),
      removeChannel: vi.fn(),
    },
  };
});

vi.mock('@/hooks/useRestaurantId', () => ({
  useRestaurantId: () => ({ restaurantId: 'rest-vanam' }),
}));

vi.mock('@/contexts/NetworkStatusContext', () => ({
  useNetworkStatus: () => ({ isOnline: true }),
}));

vi.mock('@/utils/offlineDB', () => ({
  LOCAL_ORDERS_EVENT: 'local-orders-changed',
  getCachedByRestaurant: vi.fn(async () => []),
  getLocalOrdersByRestaurant: vi.fn(async () => [...mockLocalOrdersData]),
  replaceCachedByRestaurant: vi.fn(async () => {}),
  updateCachedTableStatus: vi.fn(async () => {}),
}));

vi.mock('@/utils/syncManager', () => ({
  enqueueWrite: vi.fn(async () => 'queued-1'),
}));

import { useQSRTables } from '@/hooks/useQSRTables';

function createWrapper() {
  const queryClient = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  return ({ children }: { children: React.ReactNode }) => (
    <QueryClientProvider client={queryClient}>{children}</QueryClientProvider>
  );
}

describe('useQSRTables', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockTablesData.length = 0;
    mockKitchenOrdersData.length = 0;
    mockOrdersData.length = 0;
    mockLocalOrdersData.length = 0;
    delete (globalThis as any).__qsrSubCb;
    localStorage.clear();
  });

  afterEach(() => {
    localStorage.clear();
  });

  it('marks tables with trailing/extra whitespace in DB names as occupied when matching trimmed kitchen tickets', async () => {
    mockTablesData.push(
      { id: 't-1', name: 'Table 1', capacity: 4, status: 'available' },
      { id: 't-2', name: 'Table 2 ', capacity: 6, status: 'available' },
      { id: 't-10', name: 'Table 10', capacity: 4, status: 'available' },
      { id: 't-d1', name: 'D1', capacity: 2, status: 'available' },
    );

    mockKitchenOrdersData.push({
      id: 'ko-2',
      source: 'QSR-Table 2',
      items: [{ name: 'Maggie', price: 50, quantity: 1 }],
      status: 'new',
      created_at: '2026-12-21T06:39:01.000Z',
      updated_at: '2026-12-21T06:39:01.000Z',
      customer_name: 'Table 2',
      item_completion_status: [false],
      table_number: 'Table 2',
    });

    const { result } = renderHook(() => useQSRTables(), {
      wrapper: createWrapper(),
    });

    await waitFor(() => expect(result.current.tables).toHaveLength(4));

    const table1 = result.current.tables.find((t) => t.id === 't-1');
    const table2 = result.current.tables.find((t) => t.id === 't-2');
    const table10 = result.current.tables.find((t) => t.id === 't-10');

    expect(table2?.status).toBe('occupied');
    expect(table2?.activeOrderId).toBe('ko-2');
    expect(table2?.activeOrderTotal).toBe(50);
    expect(table1?.status).toBe('available');
    expect(table10?.status).toBe('available');
  });

  it('prevents "Table 1" or "1" from matching "Table 10" and preserves D1 matching', async () => {
    mockTablesData.push(
      { id: 't-1', name: 'Table 1', capacity: 4, status: 'available' },
      { id: 't-10', name: 'Table 10', capacity: 4, status: 'available' },
      { id: 't-d1', name: ' D1 ', capacity: 2, status: 'available' },
    );

    mockKitchenOrdersData.push(
      {
        id: 'ko-1',
        source: 'QSR-Table 1',
        items: [{ name: 'Tea', price: 20, quantity: 2 }],
        status: 'new',
        created_at: '2026-12-21T06:40:00.000Z',
        updated_at: '2026-12-21T06:40:00.000Z',
        customer_name: 'Table 1',
        item_completion_status: [false],
        table_number: '1',
      },
      {
        id: 'ko-d1',
        source: 'QSR-Table D1',
        items: [{ name: 'Frappe', price: 330, quantity: 1 }],
        status: 'new',
        created_at: '2026-12-21T06:40:37.000Z',
        updated_at: '2026-12-21T06:40:37.000Z',
        customer_name: 'Table D1',
        item_completion_status: [false],
        table_number: 'D1',
      },
    );

    const { result } = renderHook(() => useQSRTables(), {
      wrapper: createWrapper(),
    });

    await waitFor(() => expect(result.current.tables).toHaveLength(3));

    expect(result.current.tables.find((t) => t.id === 't-1')?.status).toBe('occupied');
    expect(result.current.tables.find((t) => t.id === 't-10')?.status).toBe('available');
    expect(result.current.tables.find((t) => t.id === 't-d1')?.status).toBe('occupied');
  });

  it('ignores stale open kitchen tickets when parent order is already completed/cancelled or paid', async () => {
    mockTablesData.push(
      { id: 't-10', name: 'T-10', capacity: 5, status: 'occupied' },
      { id: 't-8', name: 'T8', capacity: 2, status: 'occupied' },
      { id: 't-9', name: 'T9', capacity: 5, status: 'occupied' },
    );

    mockKitchenOrdersData.push(
      {
        id: 'ko-10',
        order_id: 'ord-10',
        source: 'QSR-T-10',
        items: [{ name: 'Paneer', price: 1100, quantity: 1 }],
        status: 'new',
        created_at: '2026-12-25T16:00:00.000Z',
        updated_at: '2026-12-25T16:00:00.000Z',
        customer_name: 'T-10',
        item_completion_status: [false],
        table_number: 'T-10',
      },
      {
        id: 'ko-8',
        order_id: 'ord-8',
        source: 'QSR-T8',
        items: [{ name: 'Dal', price: 699, quantity: 1 }],
        status: 'preparing',
        created_at: '2026-12-26T06:40:00.000Z',
        updated_at: '2026-12-26T06:40:00.000Z',
        customer_name: 'T8',
        item_completion_status: [false],
        table_number: 'T8',
      },
      {
        id: 'ko-9',
        order_id: 'ord-9',
        source: 'QSR-T9',
        items: [{ name: 'Biryani', price: 500, quantity: 1 }],
        status: 'new',
        created_at: '2026-12-26T07:30:00.000Z',
        updated_at: '2026-12-26T07:30:00.000Z',
        customer_name: 'T9',
        item_completion_status: [false],
        table_number: 'T9',
      },
    );

    mockOrdersData.push(
      { id: 'ord-10', status: 'completed', payment_status: 'paid', payment_method: 'cash' },
      { id: 'ord-8', status: 'pending', payment_status: 'paid', payment_method: 'upi' },
      { id: 'ord-9', status: 'pending', payment_status: 'pending', payment_method: null },
    );

    const { result } = renderHook(() => useQSRTables(), {
      wrapper: createWrapper(),
    });

    await waitFor(() => expect(result.current.tables).toHaveLength(3));

    expect(result.current.tables.find((t) => t.id === 't-10')?.status).toBe('available');
    expect(result.current.tables.find((t) => t.id === 't-8')?.status).toBe('available');
    expect(result.current.tables.find((t) => t.id === 't-9')?.status).toBe('occupied');
  });

  it('ignores dead-lettered syncFailed local mirrors after a successful live fetch', async () => {
    mockTablesData.push({ id: 't-3', name: 'Table 3', capacity: 4, status: 'available' });
    mockLocalOrdersData.push({
      id: 'lo-dead-1',
      restaurantId: 'rest-vanam',
      tableId: 't-3',
      tableName: 'Table 3',
      status: 'new',
      synced: false,
      syncFailed: true,
      items: [{ name: 'Chai', price: 20, quantity: 1 }],
      createdAt: '2026-12-26T07:00:00.000Z',
      updatedAt: '2026-12-26T07:00:00.000Z',
    });

    const { result } = renderHook(() => useQSRTables(), {
      wrapper: createWrapper(),
    });

    await waitFor(() => expect(result.current.tables).toHaveLength(1));
    expect(result.current.tables[0].status).toBe('available');
  });

  it('refreshes tables after realtime channel reconnects from disconnect/timeout', async () => {
    mockTablesData.push({ id: 't-1', name: 'Table 1', capacity: 4, status: 'available' });

    const { result } = renderHook(() => useQSRTables(), {
      wrapper: createWrapper(),
    });

    await waitFor(() => expect(result.current.tables).toHaveLength(1));
    const initialCalls = mockFrom.mock.calls.filter((c) => c[0] === 'restaurant_tables').length;

    const cb = (globalThis as any).__qsrSubCb as ((status: string) => void) | undefined;
    expect(cb).toBeTypeOf('function');

    // Initial subscribe does not trigger an extra refetch
    cb!('SUBSCRIBED');
    await new Promise((r) => setTimeout(r, 120));
    expect(mockFrom.mock.calls.filter((c) => c[0] === 'restaurant_tables').length).toBe(initialCalls);

    // Disconnect -> reconnect triggers a refresh
    cb!('TIMED_OUT');
    cb!('SUBSCRIBED');
    await waitFor(() =>
      expect(mockFrom.mock.calls.filter((c) => c[0] === 'restaurant_tables').length).toBeGreaterThan(initialCalls),
    );
  });
});
