import { Point, getNextStep } from './isometricUtils';
import {
  CharacterRole,
  SpriteState,
  SpriteConfig,
  defaultSpriteConfigs,
  getCustomerConfig,
  drawCharacterFallback,
} from './spriteDefinitions';

export type BubbleVariant = 'info' | 'order' | 'cooking' | 'ready' | 'alert';

export class SimulationCharacter {
  id: string;
  name: string;
  role: CharacterRole;
  config: SpriteConfig;

  // Grid coordinates
  position: Point;
  targetPosition: Point | null = null;
  pathQueue: Point[] = [];
  arrivalState: SpriteState = 'idle';

  // State
  state: SpriteState = 'idle';
  speed: number = 0.08; // Grid cells per tick (~16ms)
  animationFrame: number = 0;

  // Task & Speech Bubble UI
  assignedTableId: string | null = null;
  assignedTableName: string | null = null;
  assignedOrderId: string | null = null;
  taskStatus: string = 'Standby';
  bubbleText: string | null = null;
  bubbleVariant: BubbleVariant = 'info';
  pauseUntilMs: number = 0;

  constructor(
    id: string,
    role: CharacterRole,
    startPosition: Point,
    config?: SpriteConfig,
    name?: string
  ) {
    this.id = id;
    this.name = name || (role === 'chef' ? 'Chef' : role === 'customer' ? 'Guest' : 'Server');
    this.role = role;
    this.position = { ...startPosition };
    this.config =
      config ||
      (role === 'customer'
        ? getCustomerConfig(id)
        : defaultSpriteConfigs[role] || defaultSpriteConfigs.staff);
  }

  setTarget(target: Point, finalState: SpriteState = 'idle') {
    this.pathQueue = [];
    this.targetPosition = { ...target };
    this.arrivalState = finalState;
    this.updateStateBasedOnTarget();
  }

  setPath(waypoints: Point[], finalState: SpriteState = 'idle') {
    if (!waypoints || waypoints.length === 0) {
      this.pathQueue = [];
      this.targetPosition = null;
      this.state = finalState;
      this.arrivalState = finalState;
      return;
    }
    this.pathQueue = waypoints.slice(1).map((p) => ({ ...p }));
    this.targetPosition = { ...waypoints[0] };
    this.arrivalState = finalState;
    this.updateStateBasedOnTarget();
  }

  get hasActiveMovement(): boolean {
    return this.targetPosition !== null || this.pathQueue.length > 0;
  }

  updateStateBasedOnTarget() {
    if (!this.targetPosition) {
      this.state = this.arrivalState;
      return;
    }

    if (this.state === 'carry_tray') {
      return; // Keep carry_tray pose while delivering food
    }

    const dx = this.targetPosition.x - this.position.x;
    const dy = this.targetPosition.y - this.position.y;

    if (Math.abs(dx) < 0.01 && Math.abs(dy) < 0.01) {
      return;
    }

    if (Math.abs(dx) > Math.abs(dy)) {
      this.state = dx > 0 ? 'walk_e' : 'walk_w';
    } else {
      this.state = dy > 0 ? 'walk_s' : 'walk_n';
    }
  }

  update(deltaTime: number) {
    this.animationFrame = (Date.now() % 1000) / 1000;
    const dtScale = deltaTime > 0 ? Math.min(2.5, deltaTime / 16) : 0;
    const step = this.speed * dtScale;

    if (this.targetPosition) {
      this.position = getNextStep(this.position, this.targetPosition, step);

      const reached =
        Math.abs(this.position.x - this.targetPosition.x) < 0.05 &&
        Math.abs(this.position.y - this.targetPosition.y) < 0.05;

      if (reached) {
        this.position = { ...this.targetPosition };
        if (this.pathQueue.length > 0) {
          this.targetPosition = this.pathQueue.shift() || null;
          this.updateStateBasedOnTarget();
        } else {
          this.targetPosition = null;
          this.state = this.arrivalState;
        }
      }
    }
  }

  render(ctx: CanvasRenderingContext2D, screenX: number, screenY: number) {
    drawCharacterFallback(
      ctx,
      screenX,
      screenY,
      this.config,
      this.state,
      this.animationFrame
    );
  }
}
