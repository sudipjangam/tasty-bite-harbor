import { SimTable, SimLayoutObject, SimOrder, SimStaff } from './useSimulationData';
import { SimulationCharacter, BubbleVariant } from './SimulationCharacter';
import { Point } from './isometricUtils';
import { CharacterRole } from './spriteDefinitions';
import {
  buildWalkabilityGrid,
  findGridPath,
  findNearestWalkable,
  GridRect,
  SIM_GRID_H,
  SIM_GRID_W,
} from './gridPathfinding';

export interface SimFloatingPopup {
  id: string;
  x: number;
  y: number;
  text: string;
  color: number;
  createdAt: number;
}

export interface SimActivityEvent {
  id: string;
  text: string;
  variant: BubbleVariant;
  timestamp: number;
}

type WorkflowPhase =
  | 'queued'
  | 'going_to_table'
  | 'taking_order'
  | 'going_to_kitchen'
  | 'in_kitchen'
  | 'fetching_food'
  | 'delivering_food'
  | 'delivered';

interface OrderWorkflow {
  orderId: string;
  tableId: string | null;
  tableName: string;
  lastStatus: string;
  serverName?: string | null;
  phase: WorkflowPhase;
  queuedTargetPhase?: WorkflowPhase;
  phaseStartedAt: number;
  waiterId: string | null;
  routeBlocked?: boolean;
  lastRouteAttemptAt?: number;
}

function normalizeTableKey(val: string | null | undefined): string {
  return String(val || '')
    .toLowerCase()
    .replace(/^table\s*/i, '')
    .replace(/^t(?=\d)/i, '')
    .replace(/[^a-z0-9]/g, '');
}

const NON_BLOCKING_LAYOUT_TYPES = new Set(['grass', 'floor', 'rug', 'carpet']);

export class SimulationEventBus {
  characters: SimulationCharacter[] = [];
  kitchenPassLocation: Point = { x: 4, y: 8 };
  kitchenCookPoints: Point[] = [
    { x: 1, y: 8 },
    { x: 2, y: 9 },
  ];
  entranceLocation: Point = { x: 12, y: 12 };
  barStandLocation: Point = { x: 14, y: 12 };

  walkGrid: boolean[][] = buildWalkabilityGrid([]);
  popups: SimFloatingPopup[] = [];
  activities: SimActivityEvent[] = [];

  private workflows = new Map<string, OrderWorkflow>();
  private lastTables: SimTable[] = [];
  private lastOrders: SimOrder[] = [];
  private lastLayout: SimLayoutObject[] = [];
  private lastStaffSignature: string = '';
  private lastLayoutSignature: string = '';
  private onHudChange?: () => void;

  setHudListener(cb?: () => void) {
    this.onHudChange = cb;
  }

  private emitActivity(text: string, variant: BubbleVariant) {
    const entry: SimActivityEvent = {
      id: `${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      text,
      variant,
      timestamp: Date.now(),
    };
    this.activities = [entry, ...this.activities].slice(0, 8);
    this.onHudChange?.();
  }

  private spawnPopup(x: number, y: number, text: string, color: number) {
    this.popups.push({
      id: `${Date.now()}-${Math.random().toString(36).slice(2, 6)}`,
      x,
      y,
      text,
      color,
      createdAt: Date.now(),
    });
    if (this.popups.length > 20) {
      this.popups = this.popups.slice(-20);
    }
  }

  private rebuildWalkGrid(tables: SimTable[], layout: SimLayoutObject[]) {
    const obstacles: GridRect[] = [];
    for (const t of tables) {
      obstacles.push({
        x: t.x_pos,
        y: t.y_pos,
        w: Math.max(1, t.width),
        h: Math.max(1, t.height),
      });
    }
    for (const obj of layout) {
      if (NON_BLOCKING_LAYOUT_TYPES.has(obj.type)) continue;
      obstacles.push({
        x: obj.x_pos,
        y: obj.y_pos,
        w: Math.max(1, obj.width),
        h: Math.max(1, obj.height),
      });
    }
    this.walkGrid = buildWalkabilityGrid(obstacles);
  }

  private computeAnchorLocations(layout: SimLayoutObject[]) {
    const kitchen = layout.find((l) => l.type === 'kitchen');
    if (kitchen) {
      // Place Kitchen Pass on the side of the kitchen facing the dining floor
      const kitchenOnLeft = kitchen.x_pos + kitchen.width / 2 < SIM_GRID_W / 2;
      const passX = kitchenOnLeft
        ? Math.min(SIM_GRID_W - 2, kitchen.x_pos + kitchen.width)
        : Math.max(1, kitchen.x_pos - 1);
      const passY = Math.min(SIM_GRID_H - 2, kitchen.y_pos + Math.floor(kitchen.height / 2));

      this.kitchenPassLocation = findNearestWalkable(
        this.walkGrid,
        { x: passX, y: passY },
        !kitchenOnLeft
      );

      // Keep chefs standing INSIDE the kitchen counter bounds
      const innerMinX = kitchen.x_pos + 0.6;
      const innerMaxX = kitchen.x_pos + Math.max(1.2, kitchen.width - 0.8);
      const midX = (innerMinX + innerMaxX) / 2;
      const cookY = Math.min(SIM_GRID_H - 1.5, kitchen.y_pos + Math.max(1.6, kitchen.height * 0.65));

      this.kitchenCookPoints = [
        { x: Math.max(0.6, innerMinX), y: cookY },
        { x: Math.min(SIM_GRID_W - 1, midX), y: cookY },
        { x: Math.min(SIM_GRID_W - 1, innerMaxX), y: cookY },
      ];
    }

    const host = layout.find((l) => l.type === 'host_stand');
    if (host) {
      this.entranceLocation = findNearestWalkable(
        this.walkGrid,
        { x: host.x_pos + Math.floor(host.width / 2), y: Math.max(1, host.y_pos - 1) },
        false
      );
      this.barStandLocation = { ...this.entranceLocation };
    }

    const bar = layout.find((l) => l.type === 'bar');
    if (bar) {
      this.barStandLocation = findNearestWalkable(
        this.walkGrid,
        { x: Math.max(1, bar.x_pos - 1), y: bar.y_pos + 1 },
        true
      );
    }
  }

  private getExpectedGoalForWorkflow(wf: OrderWorkflow, table?: SimTable): Point | null {
    if (wf.phase === 'going_to_table' || wf.phase === 'delivering_food') {
      return table ? this.getServiceTileForTable(table) : this.barStandLocation;
    }
    if (wf.phase === 'going_to_kitchen' || wf.phase === 'fetching_food') {
      return this.kitchenPassLocation;
    }
    return null;
  }

  private replanActiveRoutes() {
    for (const char of this.characters) {
      if (!char.hasActiveMovement) continue;
      const waypoints: Point[] = [];
      if (char.targetPosition) waypoints.push(char.targetPosition);
      waypoints.push(...char.pathQueue);
      if (waypoints.length === 0) continue;

      const blocked = waypoints.some((pt) => {
        const gx = Math.max(0, Math.min(SIM_GRID_W - 1, Math.round(pt.x)));
        const gy = Math.max(0, Math.min(SIM_GRID_H - 1, Math.round(pt.y)));
        return !this.walkGrid[gy]?.[gx];
      });

      const candidateWf = char.assignedOrderId ? this.workflows.get(char.assignedOrderId) : undefined;
      const owningWf = char.role === 'waiter' && candidateWf?.waiterId === char.id ? candidateWf : undefined;
      const table = owningWf ? this.lastTables.find((t) => t.id === owningWf.tableId) : undefined;
      const expectedGoal = owningWf ? this.getExpectedGoalForWorkflow(owningWf, table) : null;

      const routeEnd = waypoints[waypoints.length - 1];
      const destMismatch = Boolean(
        expectedGoal &&
          (Math.round(routeEnd.x) !== Math.round(expectedGoal.x) ||
            Math.round(routeEnd.y) !== Math.round(expectedGoal.y))
      );

      if (!blocked && !destMismatch) continue;

      const dest = expectedGoal || routeEnd;
      const replanned = findGridPath(this.walkGrid, char.position, dest);
      if (replanned === null) {
        char.targetPosition = null;
        char.pathQueue = [];
        char.arrivalState = 'idle';
        char.state = 'idle';
        if (owningWf) {
          char.bubbleText = '⚠️ Path blocked';
          char.bubbleVariant = 'alert';
          owningWf.routeBlocked = true;
          owningWf.lastRouteAttemptAt = Date.now();
        }
      } else {
        char.setPath(replanned, char.arrivalState);
        if (owningWf) owningWf.routeBlocked = false;
      }
    }
  }

  initCharacters(staff: SimStaff[], layout: SimLayoutObject[], tables: SimTable[] = []) {
    const staffSignature = staff.map((s) => `${s.id}:${s.name}:${s.role}`).join('|');
    const layoutSignature = layout
      .map((l) => `${l.id}:${l.type}:${l.x_pos},${l.y_pos},${l.width}x${l.height}`)
      .join('|');

    if (
      staffSignature === this.lastStaffSignature &&
      layoutSignature === this.lastLayoutSignature &&
      this.characters.length > 0
    ) {
      return;
    }

    // On layout-only changes, refresh walkability, anchors, and replan affected routes without resetting roster
    if (staffSignature === this.lastStaffSignature && this.characters.length > 0) {
      this.lastLayoutSignature = layoutSignature;
      this.lastLayout = layout;
      this.rebuildWalkGrid(tables.length > 0 ? tables : this.lastTables, layout);
      this.computeAnchorLocations(layout);
      this.replanActiveRoutes();
      return;
    }

    this.lastStaffSignature = staffSignature;
    this.lastLayoutSignature = layoutSignature;
    this.lastLayout = layout;
    this.rebuildWalkGrid(tables, layout);
    this.computeAnchorLocations(layout);

    this.characters = [];
    this.workflows.clear();

    let waiterIdx = 0;
    let chefIdx = 0;
    staff.forEach((s) => {
      const role = (s.role || 'waiter').toLowerCase() as CharacterRole;
      if (role === 'chef') {
        const pt = this.kitchenCookPoints[chefIdx % this.kitchenCookPoints.length];
        chefIdx++;
        const ch = new SimulationCharacter(s.id, 'chef', pt, undefined, s.name);
        ch.taskStatus = 'Kitchen Ready';
        this.characters.push(ch);
      } else {
        const mappedRole: CharacterRole = role === 'manager' ? 'waiter' : role;
        const startPt = findNearestWalkable(
          this.walkGrid,
          {
            x: Math.max(1, Math.min(SIM_GRID_W - 2, this.kitchenPassLocation.x + (waiterIdx % 2 === 0 ? 1 : -1))),
            y: Math.max(1, Math.min(SIM_GRID_H - 2, this.kitchenPassLocation.y + (waiterIdx % 3) - 1)),
          },
          false
        );
        waiterIdx++;
        const ch = new SimulationCharacter(s.id, mappedRole, startPt, undefined, s.name);
        ch.taskStatus = s.positionLabel || (role === 'manager' ? 'Floor Lead' : 'Floor Standby');
        this.characters.push(ch);
      }
    });

    // Customer actors — kept hidden until a table has an active sent order or occupied status
    const custCount = Math.max(4, Math.min(12, tables.length * 2 || 6));
    for (let i = 0; i < custCount; i++) {
      const c = new SimulationCharacter(
        `cust_${i}`,
        'customer',
        { x: this.entranceLocation.x, y: this.entranceLocation.y },
        undefined,
        `Guest ${i + 1}`
      );
      c.taskStatus = 'Away';
      this.characters.push(c);
    }
  }

  private findTableForOrder(order: SimOrder, tables: SimTable[]): SimTable | undefined {
    const raw = String(order.table_number || '').trim().toLowerCase();
    if (!raw || raw === 'counter') return undefined;
    const exact = tables.find((t) => (t.name || '').toLowerCase().trim() === raw);
    if (exact) return exact;
    const norm = normalizeTableKey(raw);
    if (!norm) return undefined;
    return tables.find((t) => normalizeTableKey(t.name) === norm);
  }

  private getServiceTileForTable(table: SimTable): Point {
    const candidate = {
      x: Math.max(0, table.x_pos - 1),
      y: table.y_pos + Math.floor(table.height / 2),
    };
    return findNearestWalkable(this.walkGrid, candidate, true);
  }

  private isWaiterAvailable(waiter: SimulationCharacter, orderId: string): boolean {
    return !waiter.assignedOrderId || waiter.assignedOrderId === orderId;
  }

  private pickWaiter(
    preferredId: string | null,
    serverName: string | null | undefined,
    orderId: string
  ): SimulationCharacter | undefined {
    const waiters = this.characters.filter((c) => c.role === 'waiter');
    if (waiters.length === 0) return undefined;

    // 1. Keep already assigned waiter if free or already owning this order
    if (preferredId) {
      const existing = waiters.find((w) => w.id === preferredId);
      if (existing && this.isWaiterAvailable(existing, orderId)) return existing;
    }

    // 2. Match exact server_name who punched the order (only if available)
    if (serverName) {
      const sn = serverName.trim().toLowerCase();
      const byName = waiters.find(
        (w) =>
          this.isWaiterAvailable(w, orderId) &&
          (w.name.toLowerCase() === sn ||
            w.name.toLowerCase().includes(sn) ||
            sn.includes(w.name.toLowerCase()))
      );
      if (byName) return byName;
    }

    // 3. Reassign to any idle waiter instead of interrupting a busy waiter
    return waiters.find((w) => this.isWaiterAvailable(w, orderId));
  }

  private releaseWaiter(waiter: SimulationCharacter, clearBubble = false) {
    waiter.assignedOrderId = null;
    waiter.assignedTableId = null;
    waiter.assignedTableName = null;
    if (clearBubble) waiter.bubbleText = null;
  }

  updateState(tables: SimTable[], orders: SimOrder[]) {
    this.lastTables = tables;
    this.lastOrders = orders;
    this.rebuildWalkGrid(tables, this.lastLayout);
    this.computeAnchorLocations(this.lastLayout);
    this.replanActiveRoutes();

    const activeOrderIds = new Set(orders.map((o) => o.id));
    const waiters = this.characters.filter((c) => c.role === 'waiter');

    // Removed orders: release workflow and waiter; only show "Served!" when delivery completed
    for (const [orderId, wf] of this.workflows.entries()) {
      if (!activeOrderIds.has(orderId)) {
        const wasDelivered = wf.phase === 'delivered';
        const tbl = tables.find((t) => t.id === wf.tableId);
        if (wasDelivered && tbl) {
          this.spawnPopup(tbl.x_pos + tbl.width / 2, tbl.y_pos - 0.5, '✨ Served!', 0x10b981);
        }
        const waiter = waiters.find((w) => w.id === wf.waiterId);
        if (waiter && waiter.assignedOrderId === orderId) {
          this.releaseWaiter(waiter, !wasDelivered);
          waiter.targetPosition = null;
          waiter.pathQueue = [];
          waiter.arrivalState = 'idle';
          waiter.state = 'idle';
          waiter.taskStatus = 'Floor Standby';
          if (wasDelivered) {
            waiter.bubbleText = '✅ Served';
            waiter.bubbleVariant = 'ready';
            waiter.pauseUntilMs = Date.now() + 2000;
          }
        }
        this.workflows.delete(orderId);
      }
    }

    // Dispatch order workflows
    orders.forEach((order) => {
      const table = this.findTableForOrder(order, tables);
      const tableLabel = table?.name || order.table_number || 'Counter';
      const existing = this.workflows.get(order.id);

      if (!existing) {
        const initialPhase: WorkflowPhase =
          order.status === 'ready'
            ? 'fetching_food'
            : order.status === 'preparing'
            ? 'in_kitchen'
            : 'going_to_table';

        const wf: OrderWorkflow = {
          orderId: order.id,
          tableId: table?.id ?? null,
          tableName: tableLabel,
          lastStatus: order.status,
          serverName: order.server_name,
          phase: initialPhase,
          phaseStartedAt: Date.now(),
          waiterId: null,
        };
        this.workflows.set(order.id, wf);
        if (initialPhase !== 'in_kitchen') {
          this.dispatchWorkflowPhase(wf, table, order.server_name);
        } else {
          wf.waiterId = this.pickWaiter(null, order.server_name, order.id)?.id ?? null;
        }
      } else {
        existing.serverName = order.server_name;
        existing.tableId = table?.id ?? existing.tableId;
        existing.tableName = tableLabel;

        if (existing.lastStatus !== order.status) {
          existing.lastStatus = order.status;
          existing.phaseStartedAt = Date.now();
          if (order.status === 'new') {
            existing.phase = 'going_to_table';
            existing.routeBlocked = false;
            this.dispatchWorkflowPhase(existing, table, order.server_name);
          } else if (order.status === 'preparing') {
            if (existing.phase === 'going_to_table' || existing.phase === 'taking_order') {
              existing.phase = 'going_to_kitchen';
              existing.routeBlocked = false;
              this.dispatchWorkflowPhase(existing, table, order.server_name);
            } else if (existing.phase === 'going_to_kitchen') {
              // Preserve existing going_to_kitchen phase and route until waiter reaches kitchen
            } else {
              existing.phase = 'in_kitchen';
              existing.queuedTargetPhase = undefined;
              existing.routeBlocked = false;
            }
          } else if (order.status === 'ready') {
            existing.phase = 'fetching_food';
            existing.routeBlocked = false;
            this.dispatchWorkflowPhase(existing, table, order.server_name);
          }
        }
      }
    });

    this.dispatchQueuedWorkflows();
    this.syncCustomersToTables(tables, orders);
    this.updateChefsState(orders);
    this.onHudChange?.();
  }

  /**
   * Seats customers at tables ONLY after an order has been sent to kitchen
   * (or if table is already marked occupied with no pending order-taking walk).
   */
  private syncCustomersToTables(tables: SimTable[], orders: SimOrder[]) {
    const tableWithOrderInTakePhase = new Set<string>();
    const tableWithSentOrder = new Set<string>();

    for (const wf of this.workflows.values()) {
      if (!wf.tableId) continue;
      const effectivePhase =
        wf.phase === 'queued' ? wf.queuedTargetPhase || 'going_to_table' : wf.phase;
      if (
        effectivePhase === 'going_to_table' ||
        effectivePhase === 'taking_order' ||
        effectivePhase === 'going_to_kitchen'
      ) {
        tableWithOrderInTakePhase.add(wf.tableId);
      } else {
        tableWithSentOrder.add(wf.tableId);
      }
    }

    // Also seat customers for occupied tables once waiter sent order (or no pending take phase)
    const tablesToSeat = tables.filter((t) => {
      if (tableWithOrderInTakePhase.has(t.id)) return false;
      if (tableWithSentOrder.has(t.id)) return true;
      const hasOrder = orders.some((o) => this.findTableForOrder(o, tables)?.id === t.id);
      return t.status === 'occupied' && !hasOrder;
    });

    const customers = this.characters.filter((c) => c.role === 'customer');
    customers.forEach((cust, idx) => {
      const tableIdx = Math.floor(idx / 2);
      const seatSlot = idx % 2;
      if (tableIdx < tablesToSeat.length) {
        const table = tablesToSeat[tableIdx];
        // Seat directly centered on table's left/right chair positions
        const seatPt =
          seatSlot === 0
            ? { x: table.x_pos - 0.72, y: table.y_pos + table.height * 0.42 }
            : { x: table.x_pos + table.width - 0.28, y: table.y_pos + table.height * 0.42 };

        cust.position = { ...seatPt };
        if (cust.assignedTableId !== table.id) {
          cust.assignedTableId = table.id;
          cust.assignedTableName = table.name;
          cust.taskStatus = `Seated at ${table.name}`;
          cust.targetPosition = null;
          cust.pathQueue = [];
          cust.state = 'sit';
        }
      } else {
        cust.assignedTableId = null;
        cust.assignedTableName = null;
        cust.taskStatus = 'Away';
        cust.state = 'idle';
        cust.targetPosition = null;
        cust.pathQueue = [];
      }
    });
  }

  private dispatchQueuedWorkflows() {
    for (const wf of this.workflows.values()) {
      if (wf.phase !== 'queued') continue;
      const targetPhase = wf.queuedTargetPhase || 'going_to_table';
      const table = this.lastTables.find((t) => t.id === wf.tableId);
      wf.phase = targetPhase;
      this.dispatchWorkflowPhase(wf, table, wf.serverName);
    }
  }

  private assignPathOrBlock(
    wf: OrderWorkflow,
    waiter: SimulationCharacter,
    goal: Point,
    finalState: 'idle' | 'carry_tray'
  ): boolean {
    const path = findGridPath(this.walkGrid, waiter.position, goal);
    if (path === null) {
      wf.routeBlocked = true;
      wf.lastRouteAttemptAt = Date.now();
      waiter.targetPosition = null;
      waiter.pathQueue = [];
      waiter.arrivalState = 'idle';
      waiter.state = 'idle';
      waiter.bubbleText = `⚠️ Path blocked`;
      waiter.bubbleVariant = 'alert';
      waiter.taskStatus = `Path blocked to ${wf.tableName}`;
      return false;
    }
    wf.routeBlocked = false;
    waiter.setPath(path, finalState);
    return true;
  }

  private dispatchWorkflowPhase(
    wf: OrderWorkflow,
    table?: SimTable,
    serverName?: string | null
  ) {
    const waiter = this.pickWaiter(wf.waiterId, serverName ?? wf.serverName, wf.orderId);
    if (!waiter) {
      if (wf.phase !== 'queued') {
        wf.queuedTargetPhase = wf.phase;
        wf.phase = 'queued';
      }
      wf.waiterId = null;
      return;
    }
    wf.waiterId = waiter.id;
    wf.queuedTargetPhase = undefined;
    waiter.assignedOrderId = wf.orderId;
    waiter.assignedTableId = wf.tableId;
    waiter.assignedTableName = wf.tableName;

    const targetTablePt = table
      ? this.getServiceTileForTable(table)
      : this.barStandLocation;

    if (wf.phase === 'going_to_table') {
      waiter.bubbleText = `📝 To ${wf.tableName}`;
      waiter.bubbleVariant = 'order';
      waiter.taskStatus = `Going to ${wf.tableName}`;
      if (this.assignPathOrBlock(wf, waiter, targetTablePt, 'idle')) {
        this.emitActivity(`${waiter.name} going to ${wf.tableName}`, 'order');
      }
    } else if (wf.phase === 'going_to_kitchen') {
      waiter.bubbleText = `📤 To Kitchen`;
      waiter.bubbleVariant = 'info';
      waiter.taskStatus = `Sending ${wf.tableName} to Kitchen`;
      if (this.assignPathOrBlock(wf, waiter, this.kitchenPassLocation, 'idle')) {
        this.emitActivity(`${waiter.name} taking ${wf.tableName} order to Kitchen`, 'info');
      }
    } else if (wf.phase === 'in_kitchen') {
      waiter.bubbleText = `⏳ ${wf.tableName} Prep`;
      waiter.bubbleVariant = 'cooking';
      waiter.taskStatus = `Kitchen cooking ${wf.tableName}`;
      this.assignPathOrBlock(wf, waiter, this.kitchenPassLocation, 'idle');
    } else if (wf.phase === 'fetching_food') {
      waiter.bubbleText = `🔔 Pickup ${wf.tableName}`;
      waiter.bubbleVariant = 'ready';
      waiter.taskStatus = `Picking up ${wf.tableName}`;
      if (this.assignPathOrBlock(wf, waiter, this.kitchenPassLocation, 'carry_tray')) {
        this.emitActivity(`${wf.tableName} ready — ${waiter.name} picking up`, 'ready');
      }
    } else if (wf.phase === 'delivering_food') {
      waiter.state = 'carry_tray';
      waiter.bubbleText = `🍽️ Serve ${wf.tableName}`;
      waiter.bubbleVariant = 'ready';
      waiter.taskStatus = `Serving ${wf.tableName}`;
      this.assignPathOrBlock(wf, waiter, targetTablePt, 'carry_tray');
    }
  }

  private updateChefsState(orders: SimOrder[]) {
    const chefs = this.characters.filter((c) => c.role === 'chef');
    const orderedOrders = [
      ...orders.filter((o) => o.status === 'preparing'),
      ...orders.filter((o) => o.status === 'new'),
    ];

    chefs.forEach((chef, idx) => {
      const assigned = orderedOrders[idx];
      if (assigned) {
        const tbl = this.findTableForOrder(assigned, this.lastTables);
        const label = tbl?.name || assigned.table_number || 'Order';
        chef.assignedOrderId = assigned.id;
        chef.assignedTableName = label;
        chef.state = 'cook';
        chef.bubbleText = `🔥 ${label}`;
        chef.bubbleVariant = 'cooking';
        chef.taskStatus = `Cooking ${label}`;
      } else {
        chef.assignedOrderId = null;
        chef.assignedTableName = null;
        chef.arrivalState = 'idle';
        if (!chef.hasActiveMovement) chef.state = 'idle';
        chef.bubbleText = null;
        chef.taskStatus = 'Kitchen Ready';
      }
    });
  }

  tick(deltaTime: number) {
    const now = Date.now();
    let needsCustomerResync = false;
    let shouldDispatchQueued = false;

    if (this.popups.length > 0) {
      this.popups = this.popups.filter((p) => now - p.createdAt < 1800);
    }

    for (const wf of this.workflows.values()) {
      if (wf.phase === 'queued' || wf.phase === 'in_kitchen' || wf.phase === 'delivered') {
        continue;
      }

      const waiter = this.characters.find((c) => c.id === wf.waiterId);
      if (!waiter || waiter.assignedOrderId !== wf.orderId) continue;

      const table = this.lastTables.find((t) => t.id === wf.tableId);

      // Retry blocked route cleanly without advancing workflow phase
      if (wf.routeBlocked) {
        if (now - (wf.lastRouteAttemptAt || 0) >= 1200) {
          this.dispatchWorkflowPhase(wf, table, wf.serverName);
        }
        continue;
      }

      // Validate active transit destination and walkability against current layout/table position
      const expectedGoal = this.getExpectedGoalForWorkflow(wf, table);
      if (expectedGoal) {
        const expX = Math.round(expectedGoal.x);
        const expY = Math.round(expectedGoal.y);
        const finalState =
          wf.phase === 'fetching_food' || wf.phase === 'delivering_food' ? 'carry_tray' : 'idle';

        if (waiter.hasActiveMovement) {
          const waypoints: Point[] = [];
          if (waiter.targetPosition) waypoints.push(waiter.targetPosition);
          waypoints.push(...waiter.pathQueue);
          const routeEnd = waypoints[waypoints.length - 1];
          const destChanged =
            !routeEnd || Math.round(routeEnd.x) !== expX || Math.round(routeEnd.y) !== expY;
          const anyBlocked = waypoints.some((pt) => {
            const gx = Math.max(0, Math.min(SIM_GRID_W - 1, Math.round(pt.x)));
            const gy = Math.max(0, Math.min(SIM_GRID_H - 1, Math.round(pt.y)));
            return !this.walkGrid[gy]?.[gx];
          });

          if (destChanged || anyBlocked) {
            this.assignPathOrBlock(wf, waiter, expectedGoal, finalState);
          }
          continue;
        }

        const atExpectedGoal =
          Math.round(waiter.position.x) === expX && Math.round(waiter.position.y) === expY;
        if (!atExpectedGoal) {
          this.assignPathOrBlock(wf, waiter, expectedGoal, finalState);
          if (waiter.hasActiveMovement || wf.routeBlocked) {
            continue;
          }
        }
      } else if (waiter.hasActiveMovement) {
        continue;
      }

      const elapsed = now - wf.phaseStartedAt;

      if (wf.phase === 'going_to_table') {
        wf.phase = 'taking_order';
        wf.phaseStartedAt = now;
        waiter.bubbleText = `📝 Taking ${wf.tableName}`;
        waiter.bubbleVariant = 'order';
        waiter.taskStatus = `Taking ${wf.tableName} order`;
        if (table) {
          this.spawnPopup(table.x_pos + 1, table.y_pos - 0.5, '📝 Order Taken', 0x2563eb);
        }
        this.emitActivity(`${waiter.name} took order at ${wf.tableName}`, 'order');
      } else if (wf.phase === 'taking_order' && elapsed > 2000) {
        wf.phase = 'going_to_kitchen';
        wf.phaseStartedAt = now;
        this.dispatchWorkflowPhase(wf, table, wf.serverName);
      } else if (wf.phase === 'going_to_kitchen') {
        wf.phase = 'in_kitchen';
        wf.phaseStartedAt = now;
        waiter.bubbleText = `👨‍🍳 Sent to Kitchen`;
        waiter.bubbleVariant = 'cooking';
        waiter.taskStatus = `Sent ${wf.tableName} KOT`;
        this.releaseWaiter(waiter, false);
        shouldDispatchQueued = true;
        this.spawnPopup(
          this.kitchenPassLocation.x,
          this.kitchenPassLocation.y - 0.6,
          `🔥 ${wf.tableName} Sent!`,
          0xd97706
        );
        this.emitActivity(`${wf.tableName} sent to Kitchen — guests seated`, 'cooking');
        needsCustomerResync = true;
      } else if (wf.phase === 'fetching_food') {
        wf.phase = 'delivering_food';
        wf.phaseStartedAt = now;
        this.dispatchWorkflowPhase(wf, table, wf.serverName);
      } else if (wf.phase === 'delivering_food') {
        wf.phase = 'delivered';
        wf.phaseStartedAt = now;
        waiter.state = 'idle';
        waiter.bubbleText = `✨ Served ${wf.tableName}`;
        waiter.bubbleVariant = 'ready';
        waiter.taskStatus = `Served ${wf.tableName}`;
        waiter.pauseUntilMs = now + 2000;
        this.releaseWaiter(waiter, false);
        shouldDispatchQueued = true;
        if (table) {
          this.spawnPopup(table.x_pos + 1, table.y_pos - 0.5, '🍽️ Served!', 0x059669);
        }
        this.emitActivity(`${waiter.name} served ${wf.tableName}`, 'ready');
        this.onHudChange?.();
      }
    }

    if (shouldDispatchQueued) {
      this.dispatchQueuedWorkflows();
    }

    if (needsCustomerResync) {
      this.syncCustomersToTables(this.lastTables, this.lastOrders);
      this.onHudChange?.();
    }

    this.characters.forEach((c, idx) => {
      if (c.role === 'waiter' && c.pauseUntilMs > 0 && now > c.pauseUntilMs && !c.assignedOrderId) {
        c.pauseUntilMs = 0;
        c.bubbleText = null;
        this.onHudChange?.();
      }
      if (c.role === 'chef' && c.state === 'cook' && !c.hasActiveMovement && Math.random() < 0.005) {
        const nextSpot =
          this.kitchenCookPoints[(idx + Math.floor(Math.random() * 3)) % this.kitchenCookPoints.length];
        c.setTarget(nextSpot, 'cook');
      }
      c.update(deltaTime);
    });
  }

  resetForReplay() {
    this.workflows.clear();
    this.popups = [];
    this.activities = [];
    this.characters.forEach((c, idx) => {
      c.pathQueue = [];
      c.targetPosition = null;
      c.arrivalState = 'idle';
      c.pauseUntilMs = 0;
      c.assignedOrderId = null;
      c.assignedTableId = null;
      c.assignedTableName = null;
      c.bubbleText = null;
      if (c.role === 'chef') {
        c.position = { ...this.kitchenCookPoints[idx % this.kitchenCookPoints.length] };
        c.taskStatus = 'Kitchen Ready';
      } else if (c.role === 'customer') {
        c.position = { ...this.entranceLocation };
        c.taskStatus = 'Away';
      } else {
        c.position = { ...this.entranceLocation };
        c.taskStatus = 'Floor Standby';
      }
      c.state = 'idle';
    });
    this.onHudChange?.();
  }

  applySnapshot(snapshot: any, tables: SimTable[]) {
    const orders: SimOrder[] = (snapshot.activeOrders || []).map((o: any) => ({
      id: o.id,
      table_number: o.table_number,
      status: String(o.status || 'new').toLowerCase(),
      created_at: o.created_at,
    }));

    const snapTables = tables.map((t) => ({
      ...t,
      status: snapshot.tableStatuses?.[t.name] || 'available',
    }));

    this.updateState(snapTables, orders);
  }
}
