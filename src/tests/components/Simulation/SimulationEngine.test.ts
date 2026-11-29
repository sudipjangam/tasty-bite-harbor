import { describe, it, expect, vi, afterEach } from 'vitest';
import {
  buildWalkabilityGrid,
  findGridPath,
  SIM_GRID_H,
  SIM_GRID_W,
} from '@/components/Simulation/gridPathfinding';
import { SimulationEventBus } from '@/components/Simulation/SimulationEventBus';
import { SimulationCharacter } from '@/components/Simulation/SimulationCharacter';
import {
  extractOrderTableLabel,
  encodeServerId,
  type SimLayoutObject,
  type SimStaff,
  type SimTable,
} from '@/components/Simulation/useSimulationData';

describe('Simulation gridPathfinding, QSR label parsing & SimulationEventBus', () => {
  afterEach(() => {
    vi.useRealTimers();
  });

  it('extracts table label from QSR source when table_number is null', () => {
    expect(extractOrderTableLabel(null, 'QSR-Table T3')).toBe('T3');
    expect(extractOrderTableLabel('', 'Table T1')).toBe('T1');
    expect(extractOrderTableLabel('T2', 'QSR-Table T3')).toBe('T2');
    expect(extractOrderTableLabel(null, 'QSR-Takeaway')).toBe('Counter');
  });

  it('routes A* grid path with Manhattan steps and returns null when goal is unreachable', () => {
    const grid = buildWalkabilityGrid([{ x: 4, y: 3, w: 2, h: 3 }]);
    const path = findGridPath(grid, { x: 2, y: 4 }, { x: 7, y: 4 });

    expect(path).not.toBeNull();
    expect(path!.length).toBeGreaterThan(0);

    let prev = { x: 2, y: 4 };
    for (const pt of path!) {
      expect(grid[pt.y][pt.x]).toBe(true);
      expect(Math.abs(pt.x - prev.x) + Math.abs(pt.y - prev.y)).toBe(1);
      prev = pt;
    }
    expect(path![path!.length - 1]).toEqual({ x: 7, y: 4 });

    // Empty path when already at destination
    expect(findGridPath(grid, { x: 2, y: 4 }, { x: 2, y: 4 })).toEqual([]);

    // Enclosing wall spanning full height isolates right side -> null
    const blockedGrid = buildWalkabilityGrid([{ x: 6, y: 0, w: 1, h: SIM_GRID_H }]);
    expect(findGridPath(blockedGrid, { x: 2, y: 4 }, { x: 10, y: 4 })).toBeNull();
  });

  it('scales character step proportionally for small positive deltaTime without lower floor', () => {
    const chA = new SimulationCharacter('a', 'waiter', { x: 0, y: 0 });
    const chB = new SimulationCharacter('b', 'waiter', { x: 0, y: 0 });
    chA.setTarget({ x: 10, y: 0 });
    chB.setTarget({ x: 10, y: 0 });

    chA.update(4);
    chB.update(8);
    expect(chB.position.x).toBeCloseTo(chA.position.x * 2, 5);
  });

  it('walks assigned staff to table -> kitchen -> seats customers after sending order -> serves on ready', () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-11-29T12:00:00Z'));

    const tables: SimTable[] = [
      {
        id: 't3',
        name: 'T3',
        capacity: 4,
        status: 'available',
        x_pos: 10,
        y_pos: 8,
        width: 2,
        height: 2,
        shape: 'square',
      },
    ];
    const layout: SimLayoutObject[] = [
      { id: 'k1', name: 'Kitchen', type: 'kitchen', x_pos: 0, y_pos: 7, width: 3, height: 4 },
      { id: 'h1', name: 'reception', type: 'host_stand', x_pos: 12, y_pos: 13, width: 3, height: 3 },
      { id: 'g1', name: 'grass', type: 'grass', x_pos: 9, y_pos: 7, width: 4, height: 4 },
    ];
    const staff: SimStaff[] = [
      { id: 's1', name: 'Sudip Jangam', role: 'manager', positionLabel: 'Admin' },
      { id: 's2', name: 'staff test', role: 'waiter', positionLabel: 'staff' },
      { id: 'c1', name: 'Chef', role: 'chef' },
    ];

    const bus = new SimulationEventBus();
    bus.initCharacters(staff, layout, tables);

    // 1. Punch new order assigned to Sudip Jangam for T3
    bus.updateState(tables, [
      { id: 'o1', table_number: 'T3', status: 'new', server_name: 'Sudip Jangam' },
    ]);

    const sudip = bus.characters.find((c) => c.id === 's1')!;
    expect(sudip.assignedOrderId).toBe('o1');
    expect(sudip.taskStatus).toBe('Going to T3');
    expect(sudip.hasActiveMovement).toBe(true);

    // Customers must NOT be seated before Sudip reaches kitchen to send the order
    const getSeatedAtT3 = () =>
      bus.characters.filter(
        (c) => c.role === 'customer' && c.assignedTableId === 't3' && c.taskStatus !== 'Away'
      );
    expect(getSeatedAtT3().length).toBe(0);

    // 2. Tick until Sudip reaches T3 -> takes order
    for (let i = 0; i < 400; i++) {
      bus.tick(16);
    }
    expect(sudip.taskStatus).toBe('Taking T3 order');
    expect(getSeatedAtT3().length).toBe(0);

    // 3. Pause expires (> 2000ms) -> Sudip walks to Kitchen
    vi.advanceTimersByTime(2200);
    bus.tick(16);
    expect(sudip.taskStatus).toBe('Sending T3 to Kitchen');
    expect(getSeatedAtT3().length).toBe(0);

    // Mid-walk preparing update must preserve going_to_kitchen route until arrival
    bus.updateState(tables, [
      { id: 'o1', table_number: 'T3', status: 'preparing', server_name: 'Sudip Jangam' },
    ]);
    expect(sudip.taskStatus).toBe('Sending T3 to Kitchen');
    expect(sudip.hasActiveMovement).toBe(true);

    // 4. Tick until Sudip reaches Kitchen -> sends KOT and guests sit at T3
    for (let i = 0; i < 400; i++) {
      bus.tick(16);
    }
    expect(sudip.taskStatus).toBe('Sent T3 KOT');
    expect(getSeatedAtT3().length).toBe(2);
    expect(getSeatedAtT3()[0].state).toBe('sit');

    // 5. Order ready -> Sudip carries tray and serves T3, then releases
    bus.updateState(tables, [
      { id: 'o1', table_number: 'T3', status: 'ready', server_name: 'Sudip Jangam' },
    ]);
    for (let i = 0; i < 600; i++) {
      bus.tick(16);
    }
    expect(sudip.taskStatus).toBe('Served T3');
    expect(sudip.assignedOrderId).toBeNull();
  });

  it('queues conflicting orders without hijacking busy waiter, avoids false served popup, and syncs layout/chefs cleanly', () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-11-29T12:00:00Z'));

    const tables: SimTable[] = [
      { id: 't1', name: 'T1', capacity: 4, status: 'available', x_pos: 10, y_pos: 4, width: 2, height: 2, shape: 'square' },
      { id: 't2', name: 'T2', capacity: 4, status: 'available', x_pos: 15, y_pos: 4, width: 2, height: 2, shape: 'square' },
    ];
    const layout: SimLayoutObject[] = [
      { id: 'k1', name: 'Kitchen', type: 'kitchen', x_pos: 0, y_pos: 7, width: 3, height: 4 },
    ];
    const staff: SimStaff[] = [
      { id: 'w1', name: 'Sudip', role: 'waiter' },
      { id: 'c1', name: 'Chef 1', role: 'chef' },
      { id: 'c2', name: 'Chef 2', role: 'chef' },
    ];

    const bus = new SimulationEventBus();
    bus.initCharacters(staff, layout, tables);

    // Two orders punched for single waiter: o1 active, o2 queued without interrupting o1
    bus.updateState(tables, [
      { id: 'o1', table_number: 'T1', status: 'new', server_name: 'Sudip' },
      { id: 'o2', table_number: 'T2', status: 'preparing', server_name: 'Sudip' },
    ]);

    const sudip = bus.characters.find((c) => c.id === 'w1')!;
    const chef1 = bus.characters.find((c) => c.id === 'c1')!;
    const chef2 = bus.characters.find((c) => c.id === 'c2')!;

    expect(sudip.assignedOrderId).toBe('o1');
    // Chef 1 gets preparing (o2) first, Chef 2 gets distinct new (o1) — no duplicate assignment
    expect(chef1.assignedOrderId).toBe('o2');
    expect(chef2.assignedOrderId).toBe('o1');

    // Removing un-delivered o1 must stop movement cleanly and NOT spawn "Served!" popup
    bus.updateState(tables, [{ id: 'o2', table_number: 'T2', status: 'preparing', server_name: 'Sudip' }]);
    expect(sudip.assignedOrderId).toBeNull();
    expect(sudip.hasActiveMovement).toBe(false);
    expect(bus.popups.some((p) => p.text.includes('Served'))).toBe(false);

    // Moving T2 should update already-seated customer positions
    const seatedBefore = bus.characters.find((c) => c.role === 'customer' && c.assignedTableId === 't2')!;
    const oldX = seatedBefore.position.x;
    const movedTables = tables.map((t) => (t.id === 't2' ? { ...t, x_pos: 18 } : t));
    bus.updateState(movedTables, [{ id: 'o2', table_number: 'T2', status: 'preparing', server_name: 'Sudip' }]);
    expect(seatedBefore.position.x).not.toBe(oldX);

    // Layout resize invalidates cache cleanly without resetting roster, and unreachable obstacle is guarded
    const expandedLayout: SimLayoutObject[] = [
      { id: 'k1', name: 'Kitchen', type: 'kitchen', x_pos: 0, y_pos: 6, width: 4, height: 5 },
    ];
    bus.initCharacters(staff, expandedLayout, movedTables);
    expect(bus.characters.find((c) => c.id === 'w1')).toBe(sudip);
    expect(SIM_GRID_W).toBe(24);
  });

  it('keeps chef movement from clearing waiter routeBlocked, keeps guests seated on queued pickup, replans moved destination in tick, and encodes supplementary Unicode IDs distinctly', () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date('2026-11-29T12:00:00Z'));

    // 1. Supplementary Unicode IDs must not collide
    expect(encodeServerId('server 😀')).not.toBe(encodeServerId('server 😁'));
    expect(encodeServerId('alice')).not.toBe(encodeServerId('alice😀'));
    expect(encodeServerId('server 😀').startsWith('srv-')).toBe(true);

    const tables: SimTable[] = [
      { id: 't1', name: 'T1', capacity: 4, status: 'available', x_pos: 14, y_pos: 4, width: 2, height: 2, shape: 'square' },
      { id: 't2', name: 'T2', capacity: 4, status: 'available', x_pos: 3, y_pos: 2, width: 2, height: 2, shape: 'square' },
    ];
    const walledLayout: SimLayoutObject[] = [
      { id: 'k1', name: 'Kitchen', type: 'kitchen', x_pos: 0, y_pos: 7, width: 3, height: 4 },
      { id: 'wall', name: 'Wall', type: 'wall', x_pos: 10, y_pos: 0, width: 1, height: SIM_GRID_H },
    ];
    const staff: SimStaff[] = [
      { id: 'w1', name: 'Sudip', role: 'waiter' },
      { id: 'c1', name: 'Chef 1', role: 'chef' },
    ];

    const bus = new SimulationEventBus();
    bus.initCharacters(staff, walledLayout, tables);

    // 2. Full-height wall blocks waiter to T1; chef moves inside kitchen -> routeBlocked must NOT clear!
    bus.updateState(tables, [{ id: 'o1', table_number: 'T1', status: 'new', server_name: 'Sudip' }]);
    const sudip = bus.characters.find((c) => c.id === 'w1')!;
    const chef = bus.characters.find((c) => c.id === 'c1')!;
    expect(sudip.taskStatus).toBe('Path blocked to T1');

    chef.setTarget({ x: 2, y: 9 }, 'cook');
    bus.updateState(tables, [{ id: 'o1', table_number: 'T1', status: 'new', server_name: 'Sudip' }]);
    bus.tick(16);
    // Must stay blocked, NOT advance to "Taking T1 order"
    expect(sudip.taskStatus).toBe('Path blocked to T1');

    // 3. Queued food pickup retains guests seated at T2, while queued new order keeps guests unseated
    const openLayout: SimLayoutObject[] = [
      { id: 'k1', name: 'Kitchen', type: 'kitchen', x_pos: 0, y_pos: 7, width: 3, height: 4 },
    ];
    const bus2 = new SimulationEventBus();
    bus2.initCharacters(staff, openLayout, tables);
    bus2.updateState(tables, [
      { id: 'o2', table_number: 'T2', status: 'preparing', server_name: 'Sudip' },
    ]);
    // Guests seated at T2
    expect(
      bus2.characters.filter((c) => c.role === 'customer' && c.assignedTableId === 't2' && c.taskStatus !== 'Away').length
    ).toBe(2);

    // Now o3 keeps Sudip busy on T1 while o2 flips to ready (queued pickup!)
    bus2.updateState(tables, [
      { id: 'o3', table_number: 'T1', status: 'new', server_name: 'Sudip' },
      { id: 'o2', table_number: 'T2', status: 'ready', server_name: 'Sudip' },
    ]);
    // T2 guests remain seated while pickup is queued; T1 guests stay unseated during take phase
    expect(
      bus2.characters.filter((c) => c.role === 'customer' && c.assignedTableId === 't2' && c.taskStatus !== 'Away').length
    ).toBe(2);
    expect(
      bus2.characters.filter((c) => c.role === 'customer' && c.assignedTableId === 't1' && c.taskStatus !== 'Away').length
    ).toBe(0);

    // 4. Moving T1 while Sudip is mid-walk triggers destination mismatch replan in tick() even if path stays walkable
    const sudip2 = bus2.characters.find((c) => c.id === 'w1')!;
    const oldEnd = sudip2.pathQueue[sudip2.pathQueue.length - 1] ?? sudip2.targetPosition!;
    expect(oldEnd.x).toBe(13);
    tables[0] = { ...tables[0], x_pos: 19, y_pos: 4 };
    bus2.tick(16);
    const newEnd = sudip2.pathQueue[sudip2.pathQueue.length - 1] ?? sudip2.targetPosition!;
    expect(newEnd.x).toBe(18);
  });
});
