import type { Point } from './isometricUtils';

export const SIM_GRID_W = 24;
export const SIM_GRID_H = 16;

export interface GridRect {
  x: number;
  y: number;
  w: number;
  h: number;
}

/**
 * Builds a 2D walkability grid (true = walkable, false = blocked obstacle).
 * Obstacles are clipped to grid bounds (0..SIM_GRID_W-1, 0..SIM_GRID_H-1) and may block outer-border tiles.
 */
export function buildWalkabilityGrid(obstacles: GridRect[]): boolean[][] {
  const grid: boolean[][] = Array.from({ length: SIM_GRID_H }, () =>
    Array.from({ length: SIM_GRID_W }, () => true)
  );

  for (const obs of obstacles) {
    const x0 = Math.max(0, Math.floor(obs.x));
    const y0 = Math.max(0, Math.floor(obs.y));
    const x1 = Math.min(SIM_GRID_W - 1, Math.ceil(obs.x + obs.w) - 1);
    const y1 = Math.min(SIM_GRID_H - 1, Math.ceil(obs.y + obs.h) - 1);
    for (let y = y0; y <= y1; y++) {
      for (let x = x0; x <= x1; x++) {
        grid[y][x] = false;
      }
    }
  }

  return grid;
}

/**
 * Finds the nearest walkable tile adjacent to (or near) a target rectangle/point.
 */
export function findNearestWalkable(
  grid: boolean[][],
  target: Point,
  preferLeft = true
): Point {
  const tx = Math.max(0, Math.min(SIM_GRID_W - 1, Math.round(target.x)));
  const ty = Math.max(0, Math.min(SIM_GRID_H - 1, Math.round(target.y)));
  if (grid[ty]?.[tx]) return { x: tx, y: ty };

  const offsets = preferLeft
    ? [
        [-1, 0],
        [0, 1],
        [0, -1],
        [1, 0],
      ]
    : [
        [0, 1],
        [-1, 0],
        [1, 0],
        [0, -1],
      ];

  for (let radius = 1; radius <= 5; radius++) {
    for (const [ox, oy] of offsets) {
      const nx = tx + ox * radius;
      const ny = ty + oy * radius;
      if (nx >= 0 && nx < SIM_GRID_W && ny >= 0 && ny < SIM_GRID_H && grid[ny][nx]) {
        return { x: nx, y: ny };
      }
    }
    for (let dy = -radius; dy <= radius; dy++) {
      for (let dx = -radius; dx <= radius; dx++) {
        const nx = tx + dx;
        const ny = ty + dy;
        if (nx >= 0 && nx < SIM_GRID_W && ny >= 0 && ny < SIM_GRID_H && grid[ny][nx]) {
          return { x: nx, y: ny };
        }
      }
    }
  }

  return { x: tx, y: ty };
}

/**
 * Shortest path on the 24x16 grid using A* (4-directional Manhattan movement
 * so characters cleanly walk along dining aisles around tables).
 * Returns [] when start === resolved goal, or null when the goal is unreachable.
 */
export function findGridPath(
  grid: boolean[][],
  startRaw: Point,
  goalRaw: Point
): Point[] | null {
  const sx = Math.max(0, Math.min(SIM_GRID_W - 1, Math.round(startRaw.x)));
  const sy = Math.max(0, Math.min(SIM_GRID_H - 1, Math.round(startRaw.y)));
  const goal = findNearestWalkable(grid, goalRaw);
  const gx = goal.x;
  const gy = goal.y;

  if (!grid[gy]?.[gx]) return null;
  if (sx === gx && sy === gy) return [];

  const key = (x: number, y: number) => y * SIM_GRID_W + x;
  const startK = key(sx, sy);
  const goalK = key(gx, gy);

  const open: number[] = [startK];
  const openSet = new Set<number>([startK]);
  const closedSet = new Set<number>();
  const cameFrom = new Map<number, number>();
  const gScore = new Map<number, number>([[startK, 0]]);
  const fScore = new Map<number, number>([[startK, Math.abs(gx - sx) + Math.abs(gy - sy)]]);

  const dirs = [
    [1, 0],
    [-1, 0],
    [0, 1],
    [0, -1],
  ];

  while (open.length > 0) {
    // Pick lowest fScore node
    let bestIdx = 0;
    let bestF = fScore.get(open[0]) ?? Infinity;
    for (let i = 1; i < open.length; i++) {
      const f = fScore.get(open[i]) ?? Infinity;
      if (f < bestF) {
        bestF = f;
        bestIdx = i;
      }
    }

    const current = open[bestIdx];
    if (current === goalK) {
      const path: Point[] = [];
      let cur: number | undefined = current;
      while (cur !== undefined && cur !== startK) {
        const cx = cur % SIM_GRID_W;
        const cy = Math.floor(cur / SIM_GRID_W);
        path.push({ x: cx, y: cy });
        cur = cameFrom.get(cur);
      }
      path.reverse();
      return path;
    }

    open.splice(bestIdx, 1);
    openSet.delete(current);
    closedSet.add(current);

    const cx = current % SIM_GRID_W;
    const cy = Math.floor(current / SIM_GRID_W);
    const curG = gScore.get(current) ?? Infinity;

    for (const [dx, dy] of dirs) {
      const nx = cx + dx;
      const ny = cy + dy;
      if (nx < 0 || nx >= SIM_GRID_W || ny < 0 || ny >= SIM_GRID_H) continue;
      const nk = key(nx, ny);
      if (closedSet.has(nk)) continue;
      if (!grid[ny][nx]) continue;

      const tentativeG = curG + 1;
      if (tentativeG < (gScore.get(nk) ?? Infinity)) {
        cameFrom.set(nk, current);
        gScore.set(nk, tentativeG);
        fScore.set(nk, tentativeG + Math.abs(gx - nx) + Math.abs(gy - ny));
        if (!openSet.has(nk)) {
          open.push(nk);
          openSet.add(nk);
        }
      }
    }
  }

  // Goal is unreachable; return null rather than teleporting across obstacles
  return null;
}
