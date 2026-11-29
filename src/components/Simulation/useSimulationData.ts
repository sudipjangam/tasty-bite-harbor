import { useState, useEffect, useCallback, useRef } from 'react';
import { supabase } from '@/integrations/supabase/client';
import { useToast } from '@/hooks/use-toast';

export interface SimTable {
  id: string;
  name: string;
  capacity: number;
  status: string;
  x_pos: number;
  y_pos: number;
  width: number;
  height: number;
  shape: 'square' | 'circle' | 'rectangle';
}

export interface SimLayoutObject {
  id: string;
  name: string;
  type: string;
  x_pos: number;
  y_pos: number;
  width: number;
  height: number;
}

export interface SimOrderItem {
  name: string;
  quantity: number;
}

export interface SimOrder {
  id: string;
  table_number: string;
  status: string;
  created_at?: string;
  items?: SimOrderItem[];
  source?: string | null;
  server_name?: string | null;
}

export interface SimStaff {
  id: string;
  name: string;
  role: 'waiter' | 'chef' | 'manager';
  positionLabel?: string;
  photoUrl?: string | null;
  isClockedIn?: boolean;
}

const DEFAULT_LAYOUT: SimLayoutObject[] = [
  { id: 'default-kitchen', name: 'Kitchen', type: 'kitchen', x_pos: 18, y_pos: 2, width: 5, height: 6 },
  { id: 'default-bar', name: 'Pickup Bar', type: 'bar', x_pos: 18, y_pos: 9, width: 5, height: 3 },
  { id: 'default-host', name: 'Reception', type: 'host_stand', x_pos: 1, y_pos: 13, width: 3, height: 2 },
];

const DEMO_TABLES: SimTable[] = [
  { id: 't1', name: 'T1', capacity: 4, status: 'occupied', x_pos: 3, y_pos: 2, width: 2, height: 2, shape: 'square' },
  { id: 't2', name: 'T2', capacity: 2, status: 'available', x_pos: 8, y_pos: 2, width: 2, height: 2, shape: 'circle' },
  { id: 't3', name: 'T3', capacity: 4, status: 'occupied', x_pos: 13, y_pos: 2, width: 2, height: 2, shape: 'square' },
  { id: 't4', name: 'T4', capacity: 4, status: 'occupied', x_pos: 3, y_pos: 7, width: 2, height: 2, shape: 'square' },
  { id: 't5', name: 'T5', capacity: 4, status: 'reserved', x_pos: 8, y_pos: 7, width: 2, height: 2, shape: 'square' },
  { id: 't6', name: 'T6', capacity: 6, status: 'available', x_pos: 13, y_pos: 7, width: 3, height: 2, shape: 'rectangle' },
];

const DEMO_STAFF: SimStaff[] = [
  { id: 's1', name: 'Rohan', role: 'waiter', positionLabel: 'Server' },
  { id: 's2', name: 'Meera', role: 'waiter', positionLabel: 'Server' },
  { id: 's3', name: 'Chef Arjun', role: 'chef', positionLabel: 'Head Chef' },
];

function createDemoOrders(): SimOrder[] {
  const now = Date.now();
  return [
    {
      id: 'demo-o1',
      table_number: 'T1',
      status: 'new',
      server_name: 'Rohan',
      created_at: new Date(now - 35 * 1000).toISOString(),
      items: [
        { name: 'Margherita Pizza', quantity: 1 },
        { name: 'Cold Coffee', quantity: 2 },
      ],
    },
    {
      id: 'demo-o2',
      table_number: 'T3',
      status: 'preparing',
      server_name: 'Meera',
      created_at: new Date(now - 4 * 60 * 1000).toISOString(),
      items: [
        { name: 'Alfredo Pasta', quantity: 1 },
        { name: 'Peri Peri Fries', quantity: 1 },
      ],
    },
    {
      id: 'demo-o3',
      table_number: 'T4',
      status: 'ready',
      server_name: 'Rohan',
      created_at: new Date(now - 9 * 60 * 1000).toISOString(),
      items: [{ name: 'Paneer Burger', quantity: 2 }],
    },
  ];
}

/**
 * Extracts table name from `table_number` or QSR `source` (e.g. "QSR-Table T3" -> "T3").
 */
export function extractOrderTableLabel(tableNumber: string | null | undefined, source: string | null | undefined): string {
  const tn = String(tableNumber || '').trim();
  if (tn) return tn;

  const src = String(source || '').trim();
  const qsrMatch = src.match(/^QSR-Table\s+(.+)$/i);
  if (qsrMatch && qsrMatch[1]) {
    return qsrMatch[1].trim();
  }
  const tableMatch = src.match(/^Table\s+(.+)$/i);
  if (tableMatch && tableMatch[1]) {
    return tableMatch[1].trim();
  }
  if (/takeaway|quickserve|qsr-pos|pos/i.test(src) || !src) {
    return 'Counter';
  }
  return src;
}

function normalizeLayoutObjects(rawObjects: any[]): SimLayoutObject[] {
  if (!rawObjects || rawObjects.length === 0) {
    return DEFAULT_LAYOUT;
  }

  const usesPixels = rawObjects.some(
    (o) => Number(o.x_pos ?? 0) > 25 || Number(o.y_pos ?? 0) > 18 || Number(o.width ?? 0) > 10
  );

  const normalized = usesPixels
    ? DEFAULT_LAYOUT
    : rawObjects.map((o) => ({
        id: o.id,
        name: o.name || o.type || 'Station',
        type: String(o.type || o.name || 'room').toLowerCase(),
        x_pos: Math.max(0, Math.min(20, Math.round(Number(o.x_pos ?? 18)))),
        y_pos: Math.max(0, Math.min(13, Math.round(Number(o.y_pos ?? 2)))),
        width: Math.max(2, Math.min(7, Math.round(Number(o.width ?? 3)))),
        height: Math.max(2, Math.min(7, Math.round(Number(o.height ?? 3)))),
      }));

  if (!normalized.some((o) => o.type === 'kitchen')) {
    normalized.push(DEFAULT_LAYOUT[0]);
  }
  return normalized;
}

function rectsOverlap(
  ax: number,
  ay: number,
  aw: number,
  ah: number,
  bx: number,
  by: number,
  bw: number,
  bh: number,
  pad = 0
): boolean {
  return (
    ax < bx + bw + pad &&
    ax + aw + pad > bx &&
    ay < by + bh + pad &&
    ay + ah + pad > by
  );
}

function findClearFootprint(
  startX: number,
  startY: number,
  w: number,
  h: number,
  maxX: number,
  maxY: number,
  solidObstacles: SimLayoutObject[],
  placed: SimTable[],
  pad: number
): { x: number; y: number } | null {
  const isClear = (cx: number, cy: number) => {
    if (cx < 0 || cx > maxX || cy < 0 || cy > maxY) return false;
    for (const obs of solidObstacles) {
      if (rectsOverlap(cx, cy, w, h, obs.x_pos, obs.y_pos, obs.width, obs.height, pad)) {
        return false;
      }
    }
    for (const p of placed) {
      if (rectsOverlap(cx, cy, w, h, p.x_pos, p.y_pos, p.width, p.height, pad)) {
        return false;
      }
    }
    return true;
  };

  if (isClear(startX, startY)) {
    return { x: startX, y: startY };
  }

  for (let r = 1; r <= 12; r++) {
    for (let dy = -r; dy <= r; dy++) {
      for (let dx = -r; dx <= r; dx++) {
        if (isClear(startX + dx, startY + dy)) {
          return { x: startX + dx, y: startY + dy };
        }
      }
    }
  }

  return null;
}

/**
 * Normalizes FloorPlanCanvas pixel coordinates (0..1000+) into the 24x16 grid
 * while keeping tables clear of solid layout stations (kitchen, host_stand, bar, tree).
 * Floor decor like `grass` is not treated as an obstacle.
 */
function normalizeTablesToGrid(rawTables: any[], layoutObjects: SimLayoutObject[]): SimTable[] {
  if (!rawTables || rawTables.length === 0) return [];

  const solidObstacles = layoutObjects.filter(
    (o) => !['grass', 'floor', 'rug', 'carpet'].includes(o.type)
  );

  const usesPixels = rawTables.some(
    (t) => Number(t.x_pos ?? 0) > 25 || Number(t.y_pos ?? 0) > 18 || Number(t.width ?? 0) > 10
  );

  if (!usesPixels) {
    const placed: SimTable[] = [];
    rawTables.forEach((t, idx) => {
      const w = Math.max(2, Math.min(3, Math.round(Number(t.width ?? 2))));
      const h = Math.max(2, Math.min(3, Math.round(Number(t.height ?? 2))));
      const maxX = Math.max(0, 24 - w);
      const maxY = Math.max(0, 16 - h);
      const hadMissingCoords = t.x_pos == null || t.y_pos == null;
      const rawX = Math.round(Number(t.x_pos ?? 3 + (idx % 3) * 4));
      const rawY = Math.round(Number(t.y_pos ?? 2 + Math.floor(idx / 3) * 4));
      const cx = Math.max(0, Math.min(maxX, rawX));
      const cy = Math.max(0, Math.min(maxY, rawY));
      const wasClamped = cx !== rawX || cy !== rawY;
      const overlapsPlaced = placed.some((p) =>
        rectsOverlap(cx, cy, w, h, p.x_pos, p.y_pos, p.width, p.height, 0)
      );

      let finalX = cx;
      let finalY = cy;
      if (hadMissingCoords || wasClamped || overlapsPlaced) {
        const clear = findClearFootprint(cx, cy, w, h, maxX, maxY, solidObstacles, placed, 0);
        if (!clear) return;
        finalX = clear.x;
        finalY = clear.y;
      }

      placed.push({
        id: t.id,
        name: t.name || `T${idx + 1}`,
        capacity: Number(t.capacity || 4),
        status: String(t.status || 'available').toLowerCase(),
        x_pos: finalX,
        y_pos: finalY,
        width: w,
        height: h,
        shape: t.shape || 'square',
      });
    });
    return placed;
  }

  const xs = rawTables.map((t) => Number(t.x_pos ?? 0));
  const ys = rawTables.map((t) => Number(t.y_pos ?? 0));
  const minX = Math.min(...xs);
  const maxX = Math.max(...xs, minX + 1);
  const minY = Math.min(...ys);
  const maxY = Math.max(...ys, minY + 1);
  const spanX = Math.max(maxX - minX, 400);
  const spanY = Math.max(maxY - minY, 260);

  const placed: SimTable[] = [];
  rawTables.forEach((t, idx) => {
    const normX = (Number(t.x_pos ?? 0) - minX) / spanX;
    const normY = (Number(t.y_pos ?? 0) - minY) / spanY;
    // Map across dining grid x: 2..19, y: 2..11
    const gx = Math.max(1, Math.min(20, Math.round(2 + normX * 16)));
    const gy = Math.max(1, Math.min(12, Math.round(2 + normY * 9)));

    const clear = findClearFootprint(gx, gy, 2, 2, 20, 12, solidObstacles, placed, 1);
    if (!clear) {
      return; // Leave unplaceable table unplaced rather than overlapping walls/stations/tables
    }

    placed.push({
      id: t.id,
      name: t.name || `Table ${idx + 1}`,
      capacity: Number(t.capacity || 4),
      status: String(t.status || 'available').toLowerCase(),
      x_pos: clear.x,
      y_pos: clear.y,
      width: 2,
      height: 2,
      shape: t.shape || 'square',
    });
  });

  return placed;
}

export function encodeServerId(key: string): string {
  const hex = Array.from(key)
    .map((ch) => (ch.codePointAt(0) ?? 0).toString(16).padStart(6, '0'))
    .join('');
  return `srv-${hex}`;
}

function classifyStaffRole(position: string | null | undefined): 'chef' | 'waiter' | 'manager' {
  const r = String(position || '').toLowerCase().trim();
  if (r.includes('chef') || r.includes('cook') || r.includes('kitchen')) return 'chef';
  if (r.includes('manager') || r.includes('owner') || r.includes('admin')) return 'manager';
  return 'waiter';
}

function buildRealStaffList(
  staffRows: any[],
  profileRows: any[],
  clockedInIds: Set<string>,
  activeOrders: SimOrder[]
): SimStaff[] {
  const byName = new Map<string, SimStaff>();

  for (const s of staffRows || []) {
    const status = String(s.status || '').toLowerCase();
    if (status === 'inactive' || status === 'terminated') continue;
    const fullName = `${s.first_name || ''} ${s.last_name || ''}`.trim() || s.email?.split('@')[0] || 'Staff';
    const key = fullName.toLowerCase();
    byName.set(key, {
      id: s.id,
      name: fullName,
      role: classifyStaffRole(s.position),
      positionLabel: s.position || 'Staff',
      photoUrl: s.photo_url || null,
      isClockedIn: clockedInIds.has(s.id) || status === 'working',
    });
  }

  for (const p of profileRows || []) {
    const fullName = `${p.first_name || ''} ${p.last_name || ''}`.trim();
    if (!fullName) continue;
    const key = fullName.toLowerCase();
    if (!byName.has(key)) {
      byName.set(key, {
        id: `prof-${p.id}`,
        name: fullName,
        role: classifyStaffRole(p.role_name_text || p.role),
        positionLabel: p.role_name_text || p.role || 'Staff',
        photoUrl: null,
        isClockedIn: false,
      });
    }
  }

  // Ensure any server_name on active orders appears on floor even if missing from staff table
  for (const ord of activeOrders) {
    const sn = String(ord.server_name || '').trim();
    if (!sn) continue;
    const key = sn.toLowerCase();
    if (!byName.has(key)) {
      byName.set(key, {
        id: encodeServerId(key),
        name: sn,
        role: 'waiter',
        positionLabel: 'Server',
        photoUrl: null,
        isClockedIn: true,
      });
    }
  }

  const list = Array.from(byName.values());

  // Guarantee at least one chef in the kitchen (if no staff member has a chef position)
  if (!list.some((s) => s.role === 'chef')) {
    list.push({
      id: 'kitchen-chef-1',
      name: 'Kitchen Chef',
      role: 'chef',
      positionLabel: 'Kitchen',
      photoUrl: null,
      isClockedIn: true,
    });
  }
  // Guarantee at least one floor server if somehow empty
  if (!list.some((s) => s.role === 'waiter' || s.role === 'manager')) {
    list.push({
      id: 'floor-server-1',
      name: 'Floor Server',
      role: 'waiter',
      positionLabel: 'Server',
      photoUrl: null,
      isClockedIn: true,
    });
  }

  return list;
}

function parseOrderItems(rawItems: any): SimOrderItem[] {
  if (!Array.isArray(rawItems)) return [];
  return rawItems
    .map((it: any) => {
      if (typeof it === 'string') return { name: it, quantity: 1 };
      return {
        name: String(it?.name || it?.item_name || 'Dish'),
        quantity: Number(it?.quantity || 1),
      };
    })
    .filter((x) => x.name.length > 0);
}

export const useSimulationData = (
  activeBranchId: string | undefined,
  isDemoMode: boolean,
  authReady: boolean = true
) => {
  const [tables, setTables] = useState<SimTable[]>([]);
  const [layoutObjects, setLayoutObjects] = useState<SimLayoutObject[]>([]);
  const [orders, setOrders] = useState<SimOrder[]>([]);
  const [staff, setStaff] = useState<SimStaff[]>([]);
  const [loading, setLoading] = useState<boolean>(true);
  const { toast } = useToast();

  const isMounted = useRef(true);
  const loadSeqRef = useRef(0);
  const scopeRef = useRef({ activeBranchId, isDemoMode, authReady });
  scopeRef.current = { activeBranchId, isDemoMode, authReady };

  useEffect(() => {
    isMounted.current = true;
    return () => {
      isMounted.current = false;
    };
  }, []);

  useEffect(() => {
    loadSeqRef.current += 1;
  }, [activeBranchId, isDemoMode, authReady]);

  const loadData = useCallback(async () => {
    const reqSeq = ++loadSeqRef.current;
    const reqScope = { activeBranchId, isDemoMode, authReady };
    const isStale = () =>
      !isMounted.current ||
      reqSeq !== loadSeqRef.current ||
      scopeRef.current.activeBranchId !== reqScope.activeBranchId ||
      scopeRef.current.isDemoMode !== reqScope.isDemoMode ||
      scopeRef.current.authReady !== reqScope.authReady;

    if (!authReady) {
      if (!isStale()) setLoading(true);
      return;
    }

    if (isDemoMode) {
      if (isStale()) return;
      setTables(DEMO_TABLES);
      setLayoutObjects(DEFAULT_LAYOUT);
      setStaff(DEMO_STAFF);
      setOrders(createDemoOrders());
      setLoading(false);
      return;
    }

    if (!activeBranchId) return;

    try {
      // Active shift window: last 18 hours so months-old zombie test orders never clutter live floor
      const shiftCutoffIso = new Date(Date.now() - 18 * 60 * 60 * 1000).toISOString();

      const [tablesRes, layoutRes, ordersRes, staffRes, profilesRes, clockRes] = await Promise.all([
        supabase.from('restaurant_tables').select('*').eq('restaurant_id', activeBranchId),
        supabase.from('restaurant_layout_objects').select('*').eq('restaurant_id', activeBranchId),
        supabase
          .from('kitchen_orders')
          .select('id, table_number, status, created_at, items, source, server_name')
          .eq('restaurant_id', activeBranchId)
          .in('status', ['new', 'preparing', 'ready'])
          .gte('created_at', shiftCutoffIso)
          .order('created_at', { ascending: true }),
        supabase
          .from('staff')
          .select('id, first_name, last_name, email, position, status, photo_url')
          .eq('restaurant_id', activeBranchId),
        supabase
          .from('profiles')
          .select('id, first_name, last_name, role, role_name_text')
          .eq('restaurant_id', activeBranchId),
        supabase
          .from('staff_time_clock')
          .select('staff_id')
          .eq('restaurant_id', activeBranchId)
          .is('clock_out', null),
      ]);

      if (isStale()) return;

      if (tablesRes.error) throw tablesRes.error;
      if (layoutRes.error) throw layoutRes.error;
      if (ordersRes.error) throw ordersRes.error;

      const normLayout = normalizeLayoutObjects(layoutRes.data || []);
      const normTables = normalizeTablesToGrid(tablesRes.data || [], normLayout);

      const normOrders: SimOrder[] = (ordersRes.data || []).map((o: any) => ({
        id: o.id,
        table_number: extractOrderTableLabel(o.table_number, o.source),
        status: String(o.status || 'new').toLowerCase(),
        created_at: o.created_at,
        items: parseOrderItems(o.items),
        source: o.source,
        server_name: o.server_name || null,
      }));

      const clockedInIds = new Set<string>(
        (clockRes.data || []).map((r: any) => r.staff_id).filter(Boolean)
      );

      const normStaff = buildRealStaffList(
        staffRes.data || [],
        profilesRes.data || [],
        clockedInIds,
        normOrders
      );

      if (isStale()) return;
      setLayoutObjects(normLayout);
      setTables(normTables);
      setOrders(normOrders);
      setStaff(normStaff);
    } catch (err: any) {
      console.error('Error loading simulation data:', err);
      if (!isStale()) {
        toast({
          title: 'Error Loading Simulation',
          description: err.message,
          variant: 'destructive',
        });
      }
    } finally {
      if (!isStale()) setLoading(false);
    }
  }, [activeBranchId, isDemoMode, authReady, toast]);

  useEffect(() => {
    loadData();
  }, [loadData]);

  useEffect(() => {
    if (!authReady || isDemoMode || !activeBranchId) return;

    const channelName = `simulation-realtime-${activeBranchId}`;
    const channel = supabase
      .channel(channelName)
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'kitchen_orders', filter: `restaurant_id=eq.${activeBranchId}` },
        () => loadData()
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'restaurant_tables', filter: `restaurant_id=eq.${activeBranchId}` },
        () => loadData()
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'orders', filter: `restaurant_id=eq.${activeBranchId}` },
        () => loadData()
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'staff', filter: `restaurant_id=eq.${activeBranchId}` },
        () => loadData()
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'staff_time_clock', filter: `restaurant_id=eq.${activeBranchId}` },
        () => loadData()
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [authReady, isDemoMode, activeBranchId, loadData]);

  return { tables, layoutObjects, orders, staff, loading, refresh: loadData };
};
