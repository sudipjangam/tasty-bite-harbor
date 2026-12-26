import { describe, it, expect, vi, beforeEach } from "vitest";
import {
  appendShiftNote,
  buildShiftedSource,
  executeOnlineTableShift,
  formatTableLabel,
  isAutoTableLabel,
} from "@/utils/tableShiftRpc";
import { shiftTable } from "@/utils/tableShift";

const mockRpc = vi.fn();
const mockFromCalls: Array<{
  table: string;
  op: "select" | "update" | "insert";
  payload?: any;
  eqIds?: string[];
}> = [];
let mockTableData: Record<string, any[]> = {};
let mockTableErrors: Record<string, { code?: string; message: string } | null> = {};

vi.mock("@/integrations/supabase/client", () => ({
  supabase: {
    rpc: (...args: any[]) => mockRpc(...args),
    from: vi.fn((table: string) => {
      const state: any = {
        _op: "select",
        _payload: undefined,
        _eqs: [] as Array<[string, any]>,
        _ins: [] as Array<[string, any[]]>,
      };
      const chain: any = {
        select: vi.fn(() => chain),
        eq: vi.fn((col: string, val: any) => {
          state._eqs.push([col, val]);
          return chain;
        }),
        neq: vi.fn(() => chain),
        in: vi.fn((col: string, vals: any[]) => {
          state._ins.push([col, vals]);
          return chain;
        }),
        update: vi.fn((payload: any) => {
          state._op = "update";
          state._payload = payload;
          return chain;
        }),
        insert: vi.fn(async (payload: any) => {
          mockFromCalls.push({ table, op: "insert", payload });
          return { data: null, error: null };
        }),
        then: (resolve: any, reject: any) => {
          if (state._op === "update") {
            const ids = state._eqs
              .filter(([c]: [string, any]) => c === "id")
              .map(([, v]: [string, any]) => String(v));
            mockFromCalls.push({
              table,
              op: "update",
              payload: state._payload,
              eqIds: ids,
            });
            return Promise.resolve({
              data: null,
              error: mockTableErrors[table] || null,
            }).then(resolve, reject);
          }
          const rows = mockTableData[table] || [];
          return Promise.resolve({ data: rows, error: null }).then(resolve, reject);
        },
      };
      return chain;
    }),
  },
}));

const mockEnqueueWrite = vi.fn().mockResolvedValue("q-shift-1");
const mockHasPendingKitchenOrderInsert = vi.fn().mockResolvedValue(false);

vi.mock("@/utils/syncManager", () => ({
  enqueueWrite: (...args: any[]) => mockEnqueueWrite(...args),
  hasPendingKitchenOrderInsert: (...args: any[]) =>
    mockHasPendingKitchenOrderInsert(...args),
}));

const localOrdersMap = new Map<string, any>();
const mockUpdateCachedTableStatus = vi.fn().mockResolvedValue(undefined);

vi.mock("@/utils/offlineDB", () => ({
  getLocalOrdersByRestaurant: vi.fn(async () => Array.from(localOrdersMap.values())),
  saveLocalOrder: vi.fn(async (order: any) => {
    localOrdersMap.set(order.id, order);
  }),
  updateCachedTableStatus: (...args: any[]) => mockUpdateCachedTableStatus(...args),
}));

const mockPrintTableShiftSlip = vi.fn().mockResolvedValue(undefined);
vi.mock("@/services/thermalPrinterService", () => ({
  thermalPrinterService: {
    isConnected: () => false,
    printTableShiftSlip: (...args: any[]) => mockPrintTableShiftSlip(...args),
  },
}));

describe("tableShiftRpc helpers", () => {
  it("formats table labels and detects auto placeholders cleanly", () => {
    expect(formatTableLabel("1")).toBe("Table 1");
    expect(formatTableLabel("Table 4")).toBe("Table 4");
    expect(isAutoTableLabel("Table 1", "1")).toBe(true);
    expect(isAutoTableLabel("1", "Table 1")).toBe(true);
    expect(isAutoTableLabel("Rahul Sharma", "Table 1")).toBe(false);
    expect(buildShiftedSource("4", "qr")).toBe("qr");
    expect(buildShiftedSource("4", "QSR-Table 1")).toBe("QSR-Table 4");
    expect(appendShiftNote("No onion", "Table 1", "shift", "AC")).toBe(
      "No onion\n[Shifted from Table 1 (AC)]",
    );
  });
});

describe("executeOnlineTableShift", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockFromCalls.length = 0;
    mockTableData = {};
    mockTableErrors = {};
  });

  it("uses atomic shift_table RPC when deployed", async () => {
    mockRpc.mockResolvedValueOnce({
      data: {
        success: true,
        mode: "shift",
        from_table_id: "t1",
        from_table_name: "Table 1",
        to_table_id: "t4",
        to_table_name: "Table 4",
        shifted_orders_count: 1,
        shifted_kitchen_orders_count: 1,
      },
      error: null,
    });

    const res = await executeOnlineTableShift({
      restaurantId: "rest-1",
      fromTableId: "t1",
      fromTableName: "Table 1",
      toTableId: "t4",
      toTableName: "Table 4",
      mode: "shift",
      vacatedStatus: "dirty",
      kitchenOrderId: "ko-1",
      reason: "Guest request",
    });

    expect(mockRpc).toHaveBeenCalledWith("shift_table", {
      p_restaurant_id: "rest-1",
      p_from_table_id: "t1",
      p_to_table_id: "t4",
      p_mode: "shift",
      p_vacated_status: "dirty",
      p_kitchen_order_id: "ko-1",
      p_reason: "Guest request",
    });
    expect(res.success).toBe(true);
    expect(res.shiftedOrdersCount).toBe(1);
    expect(mockFromCalls).toHaveLength(0);
  });

  it("throws clear message when destination table is occupied", async () => {
    mockRpc.mockResolvedValueOnce({
      data: null,
      error: { code: "P0001", message: "DESTINATION_TABLE_OCCUPIED" },
    });

    await expect(
      executeOnlineTableShift({
        restaurantId: "rest-1",
        fromTableId: "t1",
        fromTableName: "Table 1",
        toTableId: "t2",
        toTableName: "Table 2",
      }),
    ).rejects.toThrow("Table 2 is already occupied.");
  });

  it("falls back cleanly when RPC is missing (PGRST202) and preserves real guest name & QR source", async () => {
    mockRpc.mockResolvedValueOnce({
      data: null,
      error: { code: "PGRST202", message: "Could not find the function public.shift_table" },
    });

    mockTableData = {
      restaurant_tables: [
        { id: "t1", name: "Table 1", status: "occupied" },
        { id: "t4", name: "Table 4", status: "available" },
      ],
      orders: [
        {
          id: "ord-1",
          table_id: "t1",
          entity_name: "Table 1",
          customer_name: "Asha",
          delivery_notes: "Less spicy",
          items: ["1x Paneer Tikka"],
          kitchen_items: [],
          total: 250,
          status: "preparing",
          reservation_id: null,
          created_at: "2026-12-18T10:00:00Z",
        },
      ],
      kitchen_orders: [
        {
          id: "ko-1",
          order_id: "ord-1",
          table_number: "Table 1",
          source: "qr",
          customer_name: "Asha",
          items: [{ name: "Paneer Tikka", quantity: 1 }],
          item_completion_status: [false],
          status: "preparing",
          created_at: "2026-12-18T10:00:00Z",
        },
      ],
      customer_order_sessions: [{ id: "sess-1" }],
      table_reservations: [{ id: "res-1" }],
    };

    const res = await executeOnlineTableShift({
      restaurantId: "rest-1",
      fromTableId: "t1",
      fromTableName: "Table 1",
      toTableId: "t4",
      toTableName: "Table 4",
      vacatedStatus: "dirty",
      reason: "AC",
    });

    expect(res.shiftedOrdersCount).toBe(1);
    expect(res.shiftedKitchenOrdersCount).toBe(1);

    const orderUpdate = mockFromCalls.find((c) => c.table === "orders" && c.op === "update");
    expect(orderUpdate?.payload).toEqual(
      expect.objectContaining({
        table_id: "t4",
        entity_name: "Table 4",
        customer_name: "Asha",
        delivery_notes: "Less spicy\n[Shifted from Table 1 (AC)]",
      }),
    );

    const koUpdate = mockFromCalls.find((c) => c.table === "kitchen_orders" && c.op === "update");
    expect(koUpdate?.payload).toEqual(
      expect.objectContaining({
        table_number: "Table 4",
        source: "qr",
        customer_name: "Asha",
      }),
    );

    const tableUpdates = mockFromCalls.filter(
      (c) => c.table === "restaurant_tables" && c.op === "update",
    );
    expect(tableUpdates).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ eqIds: ["t1"], payload: expect.objectContaining({ status: "dirty" }) }),
        expect.objectContaining({ eqIds: ["t4"], payload: expect.objectContaining({ status: "occupied" }) }),
      ]),
    );
    expect(mockFromCalls.some((c) => c.table === "table_shift_logs")).toBe(false);
  });

  it("propagates RLS permission errors instead of silently ignoring failed fallback table updates", async () => {
    mockRpc.mockResolvedValueOnce({
      data: null,
      error: { code: "PGRST202", message: "Could not find the function public.shift_table" },
    });

    mockTableData = {
      restaurant_tables: [
        { id: "t1", name: "Table 1", status: "occupied" },
        { id: "t4", name: "Table 4", status: "available" },
      ],
      orders: [],
      kitchen_orders: [],
      customer_order_sessions: [],
      table_reservations: [],
    };
    mockTableErrors = {
      restaurant_tables: {
        code: "42501",
        message: 'new row violates row-level security policy for table "restaurant_tables"',
      },
    };

    await expect(
      executeOnlineTableShift({
        restaurantId: "rest-1",
        fromTableId: "t1",
        fromTableName: "Table 1",
        toTableId: "t4",
        toTableName: "Table 4",
      }),
    ).rejects.toThrow(/Permission denied during updating table status/);
  });

  it("allows shift onto destination with stale 'occupied' flag and historical paid pending rows", async () => {
    mockRpc.mockResolvedValueOnce({
      data: null,
      error: { code: "PGRST202", message: "Could not find the function public.shift_table" },
    });

    mockTableData = {
      restaurant_tables: [
        { id: "t1", name: "Table 1", status: "occupied" },
        { id: "t2", name: "Table 2", status: "occupied" },
      ],
      orders: [
        {
          id: "ord-live",
          table_id: "t1",
          entity_name: "Table 1",
          customer_name: "Table 1",
          delivery_notes: null,
          items: ["1x Tea"],
          kitchen_items: [],
          total: 40,
          status: "pending",
          payment_status: "pending",
          reservation_id: null,
          created_at: "2026-12-21T04:00:00Z",
        },
        {
          id: "ord-old-paid",
          table_id: "t2",
          entity_name: "Table 2",
          customer_name: "Table 2",
          delivery_notes: null,
          items: ["1x Coffee"],
          kitchen_items: [],
          total: 80,
          status: "pending",
          payment_status: "paid",
          reservation_id: null,
          created_at: "2026-09-10T10:00:00Z",
        },
      ],
      kitchen_orders: [
        {
          id: "ko-live",
          order_id: "ord-live",
          table_number: "Table 1",
          source: "QSR-Table 1",
          customer_name: "Table 1",
          items: [{ name: "Tea", quantity: 1 }],
          item_completion_status: [false],
          status: "new",
          created_at: "2026-12-21T04:00:00Z",
        },
        {
          id: "ko-old-paid",
          order_id: "ord-old-paid",
          table_number: "Table 2",
          source: "QSR-Table 2",
          customer_name: "Table 2",
          items: [{ name: "Coffee", quantity: 1 }],
          item_completion_status: [false],
          status: "pending",
          created_at: "2026-09-10T10:00:00Z",
        },
      ],
      customer_order_sessions: [],
      table_reservations: [],
    };

    const res = await executeOnlineTableShift({
      restaurantId: "rest-1",
      fromTableId: "t1",
      fromTableName: "Table 1",
      toTableId: "t2",
      toTableName: "Table 2",
    });

    expect(res.success).toBe(true);
    expect(res.shiftedOrdersCount).toBe(1);
    expect(res.shiftedKitchenOrdersCount).toBe(1);
  });
});

describe("shiftTable offline & snapshot sync", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    localOrdersMap.clear();
    localStorage.clear();
  });

  it("queues table_shift, updates IDB localOrders, table cache, and ticket snapshot offline", async () => {
    localOrdersMap.set("ko-off-1", {
      id: "ko-off-1",
      orderId: "ord-off-1",
      restaurant_id: "rest-1",
      source: "QSR-Table 1",
      tableId: "t1",
      tableName: "Table 1",
      orderType: "dine_in",
      status: "new",
      priority: "normal",
      items: [{ name: "Dosa", quantity: 1, price: 120 }],
      total: 120,
      customerName: "Table 1",
      createdAt: "2026-12-18T10:00:00Z",
      updatedAt: "2026-12-18T10:00:00Z",
      synced: false,
    });

    localStorage.setItem(
      "qsr_active_tickets_snapshot_rest-1",
      JSON.stringify([
        {
          id: "ko-srv-1",
          table_number: "Table 1",
          source: "QSR-Table 1",
          customer_name: "Table 1",
          status: "preparing",
          items: [{ name: "Idli", quantity: 2, price: 60 }],
        },
      ]),
    );

    const res = await shiftTable({
      restaurantId: "rest-1",
      fromTableId: "t1",
      fromTableName: "Table 1",
      toTableId: "t3",
      toTableName: "Table 3",
      isOffline: true,
      vacatedStatus: "available",
      printSlip: true,
      staffName: "Ravi",
    });

    expect(res.offlineQueued).toBe(true);
    expect(mockEnqueueWrite).toHaveBeenCalledWith(
      "table_shift",
      expect.objectContaining({
        restaurant_id: "rest-1",
        from_table_id: "t1",
        to_table_id: "t3",
        mode: "shift",
      }),
      "update",
    );

    const updatedLocal = localOrdersMap.get("ko-off-1");
    expect(updatedLocal.tableId).toBe("t3");
    expect(updatedLocal.tableName).toBe("Table 3");
    expect(updatedLocal.source).toBe("QSR-Table 3");
    expect(updatedLocal.customerName).toBe("Table 3");

    expect(mockUpdateCachedTableStatus).toHaveBeenCalledWith("t1", "available");
    expect(mockUpdateCachedTableStatus).toHaveBeenCalledWith("t3", "occupied");

    const updatedSnap = JSON.parse(
      localStorage.getItem("qsr_active_tickets_snapshot_rest-1") || "[]",
    );
    expect(updatedSnap[0].table_number).toBe("Table 3");
    expect(updatedSnap[0].table_id).toBe("t3");
    expect(updatedSnap[0].source).toBe("QSR-Table 3");
    expect(mockPrintTableShiftSlip).toHaveBeenCalledTimes(1);
  });
});
