import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { renderHook, waitFor } from '@testing-library/react';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import React from 'react';

const { mockFrom, mockTablesData, mockKitchenOrdersData } = vi.hoisted(() => {
  const mockTablesData: any[] = [];
  const mockKitchenOrdersData: any[] = [];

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
        return resolve({ data: [], error: null });
      }),
    };
    return chain;
  });

  return { mockFrom, mockTablesData, mockKitchenOrdersData };
});

vi.mock('@/integrations/supabase/client', () => ({
  supabase: {
    from: mockFrom,
    channel: vi.fn(() => ({
      on: vi.fn().mockReturnThis(),
      subscribe: vi.fn().mockReturnThis(),
    })),
    removeChannel: vi.fn(),
  },
}));

vi.mock('@/hooks/useRestaurantId', () => ({
  useRestaurantId: () => ({ restaurantId: 'rest-vanam' }),
}));

vi.mock('@/contexts/NetworkStatusContext', () => ({
  useNetworkStatus: () => ({ isOnline: true }),
}));

vi.mock('@/utils/offlineDB', () => ({
  LOCAL_ORDERS_EVENT: 'local-orders-changed',
  getCachedByRestaurant: vi.fn(async () => []),
  getLocalOrdersByRestaurant: vi.fn(async () => []),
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
});
