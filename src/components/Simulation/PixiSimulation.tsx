/**
 * PixiSimulation.tsx
 * Game-style PixiJS v8 restaurant simulation renderer with:
 * - Warm oak plank floor, 3D-shaded tables & chairs, glowing stove flames
 * - Live table order bubbles with dish counts & SLA countdown bars
 * - Rising floating event popups ("Order Taken", "Cooking!", "Served!")
 * - Responsive auto-scale centering across desktop/tablet/TV screens
 */
import React, { useRef, useEffect, useCallback, useState } from 'react';
import 'pixi.js/unsafe-eval';
import { Application, Container, Graphics, Text, TextStyle } from 'pixi.js';
import { SimTable, SimLayoutObject, SimOrder } from './useSimulationData';
import { SimulationEventBus } from './SimulationEventBus';
import { PixiCharacter } from './PixiCharacter';

const TILE = 32;
const GRID_W = 24;
const GRID_H = 16;
const WALL_THICK = 22;

interface Palette {
  bg: number;
  floorA: number;
  floorB: number;
  floorLine: number;
  wallOuter: number;
  wallInner: number;
  wallTrim: number;
  tableWood: number;
  tableOccupied: number;
  tableLeg: number;
  chairSeat: number;
  chairBack: number;
  kitchenFloor: number;
  counterTop: number;
  counterSide: number;
  text: number;
  plantGreen: number;
  plantPot: number;
  doorMat: number;
}

const WARM: Palette = {
  bg: 0xb89668,
  floorA: 0xe9cf9f,
  floorB: 0xe0c38e,
  floorLine: 0xc9a870,
  wallOuter: 0x5d3a24,
  wallInner: 0x7c5035,
  wallTrim: 0xa67449,
  tableWood: 0xc88a4b,
  tableOccupied: 0xd97736,
  tableLeg: 0x6f4322,
  chairSeat: 0xa86b38,
  chairBack: 0x6f4322,
  kitchenFloor: 0xd7ccb8,
  counterTop: 0xf1ede4,
  counterSide: 0x9b8d79,
  text: 0x3b2412,
  plantGreen: 0x4ca64c,
  plantPot: 0x8b4d2b,
  doorMat: 0x7c4a2d,
};

const DARK: Palette = {
  bg: 0x101622,
  floorA: 0x222c3c,
  floorB: 0x1c2533,
  floorLine: 0x151d29,
  wallOuter: 0x0b1019,
  wallInner: 0x162030,
  wallTrim: 0x2b3c56,
  tableWood: 0x3d4f69,
  tableOccupied: 0x7c3aed,
  tableLeg: 0x1c2738,
  chairSeat: 0x304056,
  chairBack: 0x1a2536,
  kitchenFloor: 0x1b2633,
  counterTop: 0x38465a,
  counterSide: 0x253040,
  text: 0xe2e8f0,
  plantGreen: 0x3a7a42,
  plantPot: 0x3b2d23,
  doorMat: 0x3d3024,
};

interface PixiSimulationProps {
  tables: SimTable[];
  layoutObjects: SimLayoutObject[];
  orders?: SimOrder[];
  eventBus: SimulationEventBus;
  volume: number;
  isDark: boolean;
  isReplayMode?: boolean;
  onSelectTable?: (table: SimTable) => void;
}

function normalizeTableKey(val: string | null | undefined): string {
  return String(val || '')
    .toLowerCase()
    .replace(/^table\s*/i, '')
    .replace(/^t(?=\d)/i, '')
    .replace(/[^a-z0-9]/g, '');
}

export const PixiSimulation: React.FC<PixiSimulationProps> = ({
  tables,
  layoutObjects,
  orders = [],
  eventBus,
  volume,
  isDark,
  isReplayMode = false,
  onSelectTable,
}) => {
  const containerRef = useRef<HTMLDivElement>(null);
  const appRef = useRef<Application | null>(null);
  const worldRef = useRef<Container | null>(null);
  const pixiCharsRef = useRef<Map<string, PixiCharacter>>(new Map());
  const tableGfxRef = useRef<Map<string, Container>>(new Map());
  const layoutGfxRef = useRef<Map<string, Container>>(new Map());
  const popupLayerRef = useRef<Container | null>(null);
  const floorGfxRef = useRef<Graphics | null>(null);
  const wallGfxRef = useRef<Graphics | null>(null);
  const replayLabelRef = useRef<Text | null>(null);
  const audioCtxRef = useRef<AudioContext | null>(null);
  const lastSoundRef = useRef<Record<string, number>>({});
  const ordersRef = useRef<SimOrder[]>(orders);
  const onSelectTableRef = useRef(onSelectTable);
  const volumeRef = useRef<number>(volume);
  const [appInstanceId, setAppInstanceId] = useState(0);
  const [ageTick, setAgeTick] = useState(0);

  ordersRef.current = orders;
  onSelectTableRef.current = onSelectTable;
  volumeRef.current = volume;
  const palette = isDark ? DARK : WARM;

  useEffect(() => {
    if (orders.length === 0) return;
    const timer = setInterval(() => setAgeTick((t) => t + 1), 15000);
    return () => clearInterval(timer);
  }, [orders.length]);

  const playSound = useCallback((type: 'bell' | 'sizzle') => {
    const curVol = volumeRef.current;
    if (curVol === 0) return;
    const now = Date.now();
    if (lastSoundRef.current[type] && now - lastSoundRef.current[type] < 3500) return;
    lastSoundRef.current[type] = now;

    try {
      if (!audioCtxRef.current) {
        audioCtxRef.current = new (window.AudioContext || (window as any).webkitAudioContext)();
      }
      const ctx = audioCtxRef.current;
      if (ctx.state === 'suspended') ctx.resume().catch(() => {});

      if (type === 'bell') {
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();
        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.type = 'sine';
        osc.frequency.setValueAtTime(920, ctx.currentTime);
        osc.frequency.exponentialRampToValueAtTime(520, ctx.currentTime + 0.4);
        gain.gain.setValueAtTime(curVol * 0.35, ctx.currentTime);
        gain.gain.exponentialRampToValueAtTime(0.01, ctx.currentTime + 0.4);
        osc.start(ctx.currentTime);
        osc.stop(ctx.currentTime + 0.4);
      } else {
        const bufferSize = Math.floor(ctx.sampleRate * 0.25);
        const buffer = ctx.createBuffer(1, bufferSize, ctx.sampleRate);
        const data = buffer.getChannelData(0);
        for (let i = 0; i < bufferSize; i++) data[i] = Math.random() * 2 - 1;
        const noise = ctx.createBufferSource();
        noise.buffer = buffer;
        const filter = ctx.createBiquadFilter();
        filter.type = 'highpass';
        filter.frequency.value = 1400;
        const gain = ctx.createGain();
        noise.connect(filter);
        filter.connect(gain);
        gain.connect(ctx.destination);
        gain.gain.setValueAtTime(curVol * 0.06, ctx.currentTime);
        gain.gain.linearRampToValueAtTime(0.005, ctx.currentTime + 0.25);
        noise.start(ctx.currentTime);
      }
    } catch {
      // Ignore blocked WebAudio
    }
  }, []);

  const playSoundRef = useRef(playSound);
  playSoundRef.current = playSound;

  useEffect(() => {
    if (volume === 0 && audioCtxRef.current && audioCtxRef.current.state === 'running') {
      audioCtxRef.current.suspend().catch(() => {});
    } else if (volume > 0 && audioCtxRef.current && audioCtxRef.current.state === 'suspended') {
      audioCtxRef.current.resume().catch(() => {});
    }
  }, [volume]);

  const fitWorldToScreen = useCallback((app: Application, world: Container) => {
    const padX = WALL_THICK * 2 + 16;
    const padY = WALL_THICK * 2 + 16;
    const contentW = GRID_W * TILE + padX;
    const contentH = GRID_H * TILE + padY;
    const scale = Math.min(
      app.screen.width / contentW,
      app.screen.height / contentH,
      1.35
    );
    world.scale.set(Math.max(0.2, scale));
    world.x = (app.screen.width - GRID_W * TILE * world.scale.x) / 2;
    world.y = (app.screen.height - GRID_H * TILE * world.scale.y) / 2 + WALL_THICK * 0.35;
  }, []);

  useEffect(() => {
    if (!containerRef.current) return;

    const app = new Application();
    let destroyed = false;

    const init = async () => {
      await app.init({
        resizeTo: containerRef.current!,
        background: palette.bg,
        antialias: true,
        resolution: Math.min(window.devicePixelRatio || 1, 2),
        autoDensity: true,
      });

      if (destroyed) {
        app.destroy(true);
        return;
      }

      containerRef.current!.appendChild(app.canvas as HTMLCanvasElement);
      appRef.current = app;

      const world = new Container();
      world.sortableChildren = true;
      app.stage.addChild(world);
      worldRef.current = world;

      const popupLayer = new Container();
      popupLayer.zIndex = 5000;
      world.addChild(popupLayer);
      popupLayerRef.current = popupLayer;

      const replayLabel = new Text({
        text: 'REPLAY',
        style: new TextStyle({
          fontSize: 80,
          fontWeight: 'bold',
          fill: isDark ? 0xffffff : 0x000000,
          fontFamily: 'sans-serif',
        }),
      });
      replayLabel.alpha = 0.08;
      replayLabel.anchor.set(0.5);
      replayLabel.rotation = -Math.PI / 12;
      replayLabel.x = app.screen.width / 2;
      replayLabel.y = app.screen.height / 2;
      replayLabel.visible = isReplayMode;
      app.stage.addChild(replayLabel);
      replayLabelRef.current = replayLabel;

      setAppInstanceId((prev) => prev + 1);

      app.ticker.add((ticker) => {
        const dt = ticker.deltaTime;
        if (worldRef.current) {
          fitWorldToScreen(app, worldRef.current);
        }

        eventBus.tick(dt * 16);
        syncCharacters(dt);
        renderFloatingPopups();

        eventBus.characters.forEach((c) => {
          if (c.state === 'cook') playSoundRef.current('sizzle');
          if (c.role === 'waiter' && c.state === 'carry_tray' && !c.hasActiveMovement) {
            playSoundRef.current('bell');
          }
        });
      });
    };

    init();

    return () => {
      destroyed = true;
      if (appRef.current) {
        pixiCharsRef.current.forEach((c) => c.destroy());
        pixiCharsRef.current.clear();
        tableGfxRef.current.forEach((c) => c.destroy({ children: true }));
        tableGfxRef.current.clear();
        layoutGfxRef.current.forEach((c) => c.destroy({ children: true }));
        layoutGfxRef.current.clear();

        const canvas = appRef.current.canvas as HTMLCanvasElement;
        if (canvas && canvas.parentNode) {
          canvas.parentNode.removeChild(canvas);
        }
        appRef.current.destroy(true, { children: true });
        appRef.current = null;
        worldRef.current = null;
        popupLayerRef.current = null;
      }
    };
  }, []);

  const syncCharacters = useCallback(
    (dt: number) => {
      const world = worldRef.current;
      if (!world) return;

      const simChars = eventBus.characters;
      const pixiChars = pixiCharsRef.current;

      simChars.forEach((sc) => {
        if (!pixiChars.has(sc.id)) {
          const pc = new PixiCharacter(sc.id, sc.role, sc.position, TILE, sc.name);
          pixiChars.set(sc.id, pc);
          world.addChild(pc.container);
        }
      });

      const simIds = new Set(simChars.map((c) => c.id));
      pixiChars.forEach((pc, id) => {
        if (!simIds.has(id)) {
          pc.destroy();
          pixiChars.delete(id);
        }
      });

      simChars.forEach((sc) => {
        const pc = pixiChars.get(sc.id);
        if (pc) {
          pc.syncFromSim(
            sc.position.x,
            sc.position.y,
            sc.state,
            sc.bubbleText,
            sc.bubbleVariant,
            sc.taskStatus !== 'Away',
            sc.config.customImage
          );
          pc.update(dt);
        }
      });
    },
    [eventBus]
  );

  const renderFloatingPopups = useCallback(() => {
    const layer = popupLayerRef.current;
    if (!layer) return;
    layer.removeChildren().forEach((ch) => ch.destroy());

    const now = Date.now();
    for (const p of eventBus.popups) {
      const age = now - p.createdAt;
      const progress = Math.min(1, age / 1800);
      const container = new Container();
      container.x = p.x * TILE;
      container.y = p.y * TILE - progress * 24;
      container.alpha = 1 - progress * 0.9;

      const txt = new Text({
        text: p.text,
        style: new TextStyle({
          fontSize: 10,
          fontWeight: '800',
          fontFamily: 'Inter, sans-serif',
          fill: p.color,
          stroke: { color: 0xffffff, width: 2.5 },
        }),
      });
      txt.anchor.set(0.5);
      container.addChild(txt);
      layer.addChild(container);
    }
  }, [eventBus]);

  // Redraw floor & walls
  useEffect(() => {
    const world = worldRef.current;
    if (!world || appInstanceId === 0) return;

    if (floorGfxRef.current) {
      floorGfxRef.current.destroy();
      floorGfxRef.current = null;
    }
    if (wallGfxRef.current) {
      wallGfxRef.current.destroy();
      wallGfxRef.current = null;
    }

    const floor = new Graphics();
    floor.zIndex = -100;
    const totalW = GRID_W * TILE;
    const totalH = GRID_H * TILE;

    // Warm oak wood plank strips instead of harsh checkerboard
    const plankH = TILE / 2;
    const rows = Math.ceil(totalH / plankH);
    for (let r = 0; r < rows; r++) {
      const y = r * plankH;
      const shade = r % 3 === 0 ? palette.floorA : palette.floorB;
      floor.rect(0, y, totalW, plankH);
      floor.fill({ color: shade });

      // Horizontal plank seam
      floor.moveTo(0, y + plankH);
      floor.lineTo(totalW, y + plankH);
      floor.stroke({ color: palette.floorLine, width: 0.9, alpha: 0.5 });

      // Staggered vertical wood plank joints
      const offset = (r % 3) * TILE * 1.4;
      for (let x = offset; x < totalW; x += TILE * 3.5) {
        floor.moveTo(x, y);
        floor.lineTo(x, y + plankH);
        floor.stroke({ color: palette.floorLine, width: 0.8, alpha: 0.42 });
      }
    }

    world.addChild(floor);
    floorGfxRef.current = floor;

    const walls = new Graphics();
    walls.zIndex = -90;

    walls.rect(-WALL_THICK, -WALL_THICK, totalW + WALL_THICK * 2, WALL_THICK);
    walls.fill({ color: palette.wallOuter });
    walls.rect(0, -WALL_THICK * 0.45, totalW, WALL_THICK * 0.45);
    walls.fill({ color: palette.wallInner });
    walls.rect(-WALL_THICK, -WALL_THICK, totalW + WALL_THICK * 2, 4);
    walls.fill({ color: palette.wallTrim });

    // Decorative cafe shoji/paneling windows along upper wall
    for (let wx = TILE * 3; wx < totalW - TILE * 5; wx += TILE * 5) {
      walls.roundRect(wx, -WALL_THICK + 4, TILE * 2.6, WALL_THICK - 6, 2);
      walls.fill({ color: isDark ? 0x283548 : 0xfef3c7, alpha: 0.72 });
      walls.roundRect(wx, -WALL_THICK + 4, TILE * 2.6, WALL_THICK - 6, 2);
      walls.stroke({ color: palette.wallOuter, width: 1.5 });
      walls.moveTo(wx + TILE * 1.3, -WALL_THICK + 4);
      walls.lineTo(wx + TILE * 1.3, -2);
      walls.stroke({ color: palette.wallOuter, width: 1 });
    }

    walls.rect(-WALL_THICK, -WALL_THICK, WALL_THICK, totalH + WALL_THICK * 2);
    walls.fill({ color: palette.wallOuter });
    walls.rect(totalW, -WALL_THICK, WALL_THICK, totalH + WALL_THICK * 2);
    walls.fill({ color: palette.wallOuter });
    walls.rect(-WALL_THICK, totalH, totalW + WALL_THICK * 2, WALL_THICK);
    walls.fill({ color: palette.wallOuter });

    // Entrance door mat
    const doorW = TILE * 3;
    const doorX = 32;
    walls.rect(doorX, totalH, doorW, WALL_THICK);
    walls.fill({ color: palette.floorA });
    walls.roundRect(doorX + 4, totalH + 3, doorW - 8, WALL_THICK - 6, 4);
    walls.fill({ color: palette.doorMat });

    drawPlantGfx(walls, 8, 8, palette);
    drawPlantGfx(walls, totalW - 24, 8, palette);
    drawPlantGfx(walls, totalW - 24, totalH - 24, palette);

    world.addChild(walls);
    wallGfxRef.current = walls;

    if (appRef.current) {
      appRef.current.renderer.background.color = palette.bg;
    }
    if (replayLabelRef.current) {
      replayLabelRef.current.style.fill = isDark ? 0xffffff : 0x000000;
    }
  }, [isDark, palette, appInstanceId]);

  // Redraw tables + Game Order Speech Bubbles
  useEffect(() => {
    const world = worldRef.current;
    if (!world || appInstanceId === 0) return;

    tableGfxRef.current.forEach((c) => c.destroy({ children: true }));
    tableGfxRef.current.clear();

    tables.forEach((table) => {
      const c = new Container();
      c.sortableChildren = true;
      c.eventMode = 'static';
      c.cursor = 'pointer';
      c.on('pointertap', () => onSelectTableRef.current?.(table));

      const g = new Graphics();
      c.addChild(g);

      const tw = table.width * TILE;
      const th = table.height * TILE;
      const tableNorm = normalizeTableKey(table.name);
      const activeOrder = orders.find(
        (o) =>
          (o.table_number || '').toLowerCase() === (table.name || '').toLowerCase() ||
          (tableNorm && normalizeTableKey(o.table_number) === tableNorm)
      );

      const isOccupied = table.status === 'occupied' || Boolean(activeOrder);
      const isReserved = table.status === 'reserved';

      c.x = table.x_pos * TILE;
      c.y = table.y_pos * TILE;
      c.zIndex = table.y_pos * TILE;

      // Chairs around table
      const capacity = table.capacity || 4;
      const chairSize = Math.min(TILE * 0.35, 12);
      const cp = 3;

      const topN = Math.ceil(capacity / 4);
      for (let i = 0; i < topN; i++) {
        const cx = tw / 2 - (topN * (chairSize + 3)) / 2 + i * (chairSize + 3);
        g.roundRect(cx, -chairSize - cp, chairSize, chairSize, 2);
        g.fill({ color: palette.chairBack });
        g.roundRect(cx + 1.5, -chairSize - cp + 1.5, chairSize - 3, chairSize - 3, 1.5);
        g.fill({ color: palette.chairSeat });
      }
      for (let i = 0; i < topN; i++) {
        const cx = tw / 2 - (topN * (chairSize + 3)) / 2 + i * (chairSize + 3);
        g.roundRect(cx, th + cp, chairSize, chairSize, 2);
        g.fill({ color: palette.chairBack });
        g.roundRect(cx + 1.5, th + cp + 1.5, chairSize - 3, chairSize - 3, 1.5);
        g.fill({ color: palette.chairSeat });
      }
      const sideN = Math.max(1, Math.floor(capacity / 4));
      for (let i = 0; i < sideN; i++) {
        const cy = th / 2 - (sideN * (chairSize + 3)) / 2 + i * (chairSize + 3);
        g.roundRect(-chairSize - cp, cy, chairSize, chairSize, 2);
        g.fill({ color: palette.chairBack });
        g.roundRect(-chairSize - cp + 1.5, cy + 1.5, chairSize - 3, chairSize - 3, 1.5);
        g.fill({ color: palette.chairSeat });
        g.roundRect(tw + cp, cy, chairSize, chairSize, 2);
        g.fill({ color: palette.chairBack });
        g.roundRect(tw + cp + 1.5, cy + 1.5, chairSize - 3, chairSize - 3, 1.5);
        g.fill({ color: palette.chairSeat });
      }

      // 3D Table shadow + wood surface
      g.roundRect(5, 7, tw - 6, th - 6, 5);
      g.fill({ color: 0x000000, alpha: 0.22 });
      g.roundRect(3, 3, tw - 6, th - 6, 5);
      g.fill({ color: isOccupied ? palette.tableOccupied : palette.tableWood });
      g.roundRect(3, 3, tw - 6, th - 6, 5);
      g.stroke({ color: palette.tableLeg, width: 1.8 });

      // Table runner / cloth strip
      g.rect(tw * 0.36, 4, tw * 0.28, th - 8);
      g.fill({ color: 0xfff8eb, alpha: 0.35 });

      if (isOccupied) {
        const plateR = Math.min(tw, th) * 0.11;
        g.circle(tw * 0.32, th * 0.38, plateR);
        g.fill({ color: 0xffffff });
        g.circle(tw * 0.32, th * 0.38, plateR * 0.6);
        g.fill({ color: 0xe65c3a });

        g.circle(tw * 0.68, th * 0.6, plateR);
        g.fill({ color: 0xffffff });
        g.circle(tw * 0.68, th * 0.6, plateR * 0.55);
        g.fill({ color: 0xeab308 });
      } else if (isReserved) {
        const resLabel = new Text({
          text: 'RSVD',
          style: new TextStyle({ fontSize: 8, fontWeight: 'bold', fill: 0x1d4ed8 }),
        });
        resLabel.anchor.set(0.5);
        resLabel.x = tw / 2;
        resLabel.y = th / 2;
        c.addChild(resLabel);
      }

      // Table number badge on table corner
      const numBadge = new Graphics();
      numBadge.roundRect(5, 5, 16, 12, 3);
      numBadge.fill({ color: 0xfef3c7 });
      numBadge.roundRect(5, 5, 16, 12, 3);
      numBadge.stroke({ color: 0x92400e, width: 1 });
      c.addChild(numBadge);

      const numTxt = new Text({
        text: table.name.replace(/^table\s*/i, 'T'),
        style: new TextStyle({
          fontSize: 7.5,
          fontWeight: '800',
          fill: 0x78350f,
          fontFamily: 'Inter, sans-serif',
        }),
      });
      numTxt.anchor.set(0.5);
      numTxt.x = 13;
      numTxt.y = 11;
      c.addChild(numTxt);

      // Game-style Order Bubble above active table
      if (activeOrder) {
        const elapsedMin = activeOrder.created_at
          ? Math.max(0, (Date.now() - new Date(activeOrder.created_at).getTime()) / 60000)
          : 2;
        const isDelayed = elapsedMin >= 15;
        const borderColor =
          activeOrder.status === 'ready'
            ? 0x10b981
            : isDelayed
            ? 0xef4444
            : activeOrder.status === 'preparing'
            ? 0xf59e0b
            : 0x3b82f6;
        const statusEmoji =
          activeOrder.status === 'ready'
            ? '🍽️ Ready!'
            : isDelayed
            ? '😠 Delay'
            : activeOrder.status === 'preparing'
            ? '🔥 Cook'
            : '📝 Order';
        const firstDish = activeOrder.items?.[0]?.name || '';
        const itemCount = activeOrder.items?.reduce((acc, i) => acc + (i.quantity || 1), 0) || 1;
        const dishBadge = firstDish
          ? `${pickDishEmoji(firstDish)} ${firstDish.slice(0, 10)}${itemCount > 1 ? ` +${itemCount - 1}` : ''}`
          : `${itemCount} dish`;
        const bubbleTxtStr = `${statusEmoji} · ${dishBadge}`;

        const bubbleTxt = new Text({
          text: bubbleTxtStr,
          style: new TextStyle({
            fontSize: 9,
            fontWeight: '800',
            fill: 0x0f172a,
            fontFamily: 'Inter, sans-serif',
          }),
        });
        bubbleTxt.anchor.set(0.5);

        const bw = Math.max(66, Math.min(138, bubbleTxt.width + 14));
        const bh = 23;
        const bx = tw / 2 - bw / 2;
        const by = -chairSize - cp - bh - 7;

        const bGfx = new Graphics();
        bGfx.zIndex = 200;
        bGfx.roundRect(bx + 1, by + 2, bw, bh, 8);
        bGfx.fill({ color: 0x000000, alpha: 0.14 });
        bGfx.roundRect(bx, by, bw, bh, 8);
        bGfx.fill({ color: 0xffffff, alpha: 0.97 });
        bGfx.roundRect(bx, by, bw, bh, 8);
        bGfx.stroke({ color: borderColor, width: 2.2 });

        // Progress bar inside bottom of order bubble
        const pct = Math.min(1, elapsedMin / 20);
        bGfx.roundRect(bx + 5, by + bh - 5.5, bw - 10, 3, 1.5);
        bGfx.fill({ color: 0xe2e8f0 });
        bGfx.roundRect(bx + 5, by + bh - 5.5, Math.max(5, (bw - 10) * (1 - pct * 0.8)), 3, 1.5);
        bGfx.fill({ color: borderColor });

        bubbleTxt.x = tw / 2;
        bubbleTxt.y = by + 9;
        bubbleTxt.zIndex = 201;

        c.addChild(bGfx);
        c.addChild(bubbleTxt);
      }

      world.addChild(c);
      tableGfxRef.current.set(table.id, c);
    });
  }, [tables, orders, palette, isDark, appInstanceId, ageTick]);

  // Redraw layout objects (Kitchen, Bar, Host Stand, Garden Grass, Trees)
  useEffect(() => {
    const world = worldRef.current;
    if (!world || appInstanceId === 0) return;

    layoutGfxRef.current.forEach((c) => c.destroy({ children: true }));
    layoutGfxRef.current.clear();

    const hasPreparing = orders.some((o) => o.status === 'preparing');

    layoutObjects.forEach((obj) => {
      const c = new Container();
      const g = new Graphics();
      c.addChild(g);

      const ow = obj.width * TILE;
      const oh = obj.height * TILE;
      const t = (obj.type || '').toLowerCase();
      const isGroundDecor = t === 'grass' || t === 'lawn' || t === 'garden' || t === 'rug' || t === 'carpet';
      const isTree = t === 'tree' || t === 'plant';

      c.x = obj.x_pos * TILE;
      c.y = obj.y_pos * TILE;
      c.zIndex = isGroundDecor ? -95 : obj.y_pos * TILE - 10;

      if (t === 'kitchen') {
        const passOnRight = obj.x_pos + obj.width / 2 < GRID_W / 2;
        drawKitchenGfx(g, ow, oh, palette, hasPreparing, passOnRight);
      } else if (t === 'bar') {
        drawBarGfx(g, ow, oh, palette);
      } else if (t === 'host_stand') {
        drawHostStandGfx(g, ow, oh, palette);
      } else if (isGroundDecor) {
        drawGrassGfx(g, ow, oh, isDark);
      } else if (isTree) {
        drawTreeGfx(g, ow, oh, palette);
      } else {
        drawGenericRoomGfx(g, ow, oh, palette);
      }

      if (!isGroundDecor && !isTree) {
        const label = new Text({
          text: obj.name,
          style: new TextStyle({
            fontSize: 9,
            fontWeight: '800',
            fill: palette.text,
            fontFamily: 'Inter, sans-serif',
          }),
        });
        label.anchor.set(0.5);
        label.x = ow / 2;
        label.y = oh - 9;
        c.addChild(label);
      }

      world.addChild(c);
      layoutGfxRef.current.set(obj.id, c);
    });
  }, [layoutObjects, orders, palette, isDark, appInstanceId]);

  useEffect(() => {
    if (replayLabelRef.current) {
      replayLabelRef.current.visible = isReplayMode;
    }
  }, [isReplayMode]);

  useEffect(() => {
    const handleResize = () => {
      if (appRef.current && worldRef.current) {
        fitWorldToScreen(appRef.current, worldRef.current);
        if (replayLabelRef.current) {
          replayLabelRef.current.x = appRef.current.screen.width / 2;
          replayLabelRef.current.y = appRef.current.screen.height / 2;
        }
      }
    };
    window.addEventListener('resize', handleResize);
    return () => window.removeEventListener('resize', handleResize);
  }, [fitWorldToScreen]);

  return (
    <div
      ref={containerRef}
      className="w-full h-full min-h-[560px] rounded-2xl overflow-hidden relative"
      style={{ background: isDark ? '#101622' : '#b89668' }}
    />
  );
};

function drawPlantGfx(g: Graphics, x: number, y: number, p: Palette) {
  g.roundRect(x + 2, y + 10, 12, 8, 2);
  g.fill({ color: p.plantPot });
  g.roundRect(x, y + 8, 16, 3, 1);
  g.fill({ color: p.plantPot });
  g.circle(x + 8, y + 6, 8);
  g.fill({ color: p.plantGreen });
  g.circle(x + 6, y + 4, 3);
  g.fill({ color: 0x7ac060 });
}

function pickDishEmoji(name: string): string {
  const n = name.toLowerCase();
  if (/pizza|margherita|crust/.test(n)) return '🍕';
  if (/coffee|latte|chai|tea|shake|juice|drink/.test(n)) return '☕';
  if (/burger|sandwich|cutlet/.test(n)) return '🍔';
  if (/pasta|noodle|noodles|maggi/.test(n)) return '🍝';
  if (/samosa|momo|dumpling|roll|tikka|paneer|curry|biryani|rice/.test(n)) return '🥘';
  if (/cake|brownie|ice|dessert|sweet/.test(n)) return '🍰';
  return '🍽️';
}

function drawGrassGfx(g: Graphics, w: number, h: number, isDark: boolean) {
  g.roundRect(2, 2, w - 4, h - 4, 12);
  g.fill({ color: isDark ? 0x164e34 : 0x86efac, alpha: 0.72 });
  g.roundRect(2, 2, w - 4, h - 4, 12);
  g.stroke({ color: isDark ? 0x22c55e : 0x22c55e, width: 1.5, alpha: 0.55 });

  // Soft grass tufts & tiny daisies
  const cols = Math.max(2, Math.floor(w / 28));
  const rows = Math.max(2, Math.floor(h / 28));
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const gx = 16 + c * ((w - 32) / Math.max(1, cols - 1));
      const gy = 16 + r * ((h - 32) / Math.max(1, rows - 1));
      g.moveTo(gx - 3, gy + 2);
      g.lineTo(gx, gy - 4);
      g.lineTo(gx + 3, gy + 2);
      g.stroke({ color: isDark ? 0x4ade80 : 0x16a34a, width: 1.4 });
      if ((r + c) % 2 === 0) {
        g.circle(gx + 6, gy - 2, 2.2);
        g.fill({ color: 0xfef08a });
      }
    }
  }
}

function drawTreeGfx(g: Graphics, w: number, h: number, p: Palette) {
  const cx = w / 2;
  const cy = h / 2;
  const r = Math.min(w, h) * 0.42;

  // Soft ground shadow + pot/planter base
  g.ellipse(cx, h - 6, r * 0.9, r * 0.35);
  g.fill({ color: 0x000000, alpha: 0.16 });

  g.roundRect(cx - 5, cy, 10, h * 0.38, 3);
  g.fill({ color: p.wallInner });

  // Lush layered anime tree foliage
  g.circle(cx - r * 0.35, cy - 2, r * 0.62);
  g.circle(cx + r * 0.35, cy - 2, r * 0.62);
  g.circle(cx, cy - r * 0.38, r * 0.72);
  g.fill({ color: 0x15803d });

  g.circle(cx - r * 0.25, cy - 5, r * 0.5);
  g.circle(cx + r * 0.25, cy - 5, r * 0.5);
  g.circle(cx, cy - r * 0.45, r * 0.58);
  g.fill({ color: 0x22c55e });

  g.circle(cx - r * 0.12, cy - r * 0.55, r * 0.28);
  g.fill({ color: 0x86efac, alpha: 0.8 });

  // Tiny cheerful cherry/lemon blossoms
  g.circle(cx - r * 0.35, cy - 6, 2.5);
  g.circle(cx + r * 0.3, cy - 10, 2.5);
  g.circle(cx + 2, cy - r * 0.35, 2.5);
  g.fill({ color: 0xfde047 });
}

function drawKitchenGfx(
  g: Graphics,
  w: number,
  h: number,
  p: Palette,
  activeFire: boolean,
  passOnRight: boolean
) {
  g.roundRect(0, 0, w, h, 8);
  g.fill({ color: p.kitchenFloor });
  g.roundRect(0, 0, w, h, 8);
  g.stroke({ color: p.counterSide, width: 2 });

  // Warm wood Serving Pass Counter facing the dining floor
  const passW = 14;
  const passX = passOnRight ? w - passW + 3 : -4;
  g.roundRect(passX, 8, passW, h - 16, 4);
  g.fill({ color: p.tableWood });
  g.roundRect(passX, 8, passW, h - 16, 4);
  g.stroke({ color: p.tableLeg, width: 1.6 });

  const insetL = passOnRight ? 8 : 20;
  const stoveW = Math.max(36, w - 28);

  // Stove top
  g.roundRect(insetL, 8, stoveW, TILE * 0.9, 4);
  g.fill({ color: p.counterTop });
  g.roundRect(insetL, 8 + TILE * 0.9, stoveW, 4, 2);
  g.fill({ color: p.counterSide });

  const burnerCount = Math.min(Math.max(2, Math.floor((stoveW - 8) / 28)), 4);
  const spacing = stoveW / burnerCount;
  for (let i = 0; i < burnerCount; i++) {
    const bx = insetL + i * spacing + spacing / 2;
    const by = 8 + TILE * 0.45;
    g.circle(bx, by, 8);
    g.fill({ color: 0x334155 });
    if (activeFire) {
      g.circle(bx, by, 5.5);
      g.fill({ color: 0xf97316 });
      g.circle(bx, by, 2.8);
      g.fill({ color: 0xfacc15 });
    } else {
      g.circle(bx, by, 3.5);
      g.stroke({ color: 0x64748b, width: 1.5 });
    }
  }

  // Stainless prep island
  const prepW = Math.max(28, stoveW * 0.62);
  const prepH = Math.max(16, h * 0.22);
  g.roundRect(insetL + (stoveW - prepW) / 2, h * 0.48, prepW, prepH, 3);
  g.fill({ color: p.counterTop });
  g.roundRect(insetL + (stoveW - prepW) / 2, h * 0.48, prepW, prepH, 3);
  g.stroke({ color: p.counterSide, width: 1.1 });

  // Sink
  const sinkX = passOnRight ? 8 : Math.max(20, w - 32);
  g.roundRect(sinkX, h - 28, 22, 16, 2);
  g.fill({ color: 0xb8c8d8 });
  g.roundRect(sinkX + 3, h - 25, 16, 10, 1);
  g.fill({ color: 0x90a8c0 });
}

function drawBarGfx(g: Graphics, w: number, h: number, p: Palette) {
  g.roundRect(0, 0, w, h, 5);
  g.fill({ color: p.tableWood });
  g.roundRect(0, 0, w, h, 5);
  g.stroke({ color: p.tableLeg, width: 1.5 });

  const stoolCount = Math.max(2, Math.floor(h / (TILE * 0.6)));
  for (let i = 0; i < stoolCount; i++) {
    const sy = 10 + i * ((h - 20) / Math.max(stoolCount - 1, 1));
    g.circle(-8, sy, 5.5);
    g.fill({ color: p.chairBack });
    g.circle(-8, sy, 4);
    g.fill({ color: p.chairSeat });
  }

  const bottleColors = [0xc0392b, 0x27ae60, 0xf39c12, 0x2980b9];
  for (let i = 0; i < Math.min(4, Math.floor(w / 14)); i++) {
    g.roundRect(8 + i * 12, 8, 5, 10, 1);
    g.fill({ color: bottleColors[i % bottleColors.length] });
  }
}

function drawHostStandGfx(g: Graphics, w: number, h: number, p: Palette) {
  g.roundRect(4, 4, w - 8, h - 8, 4);
  g.fill({ color: p.tableWood });
  g.roundRect(4, 4, w - 8, h - 8, 4);
  g.stroke({ color: p.tableLeg, width: 1.5 });
  g.rect(w / 2 - 8, h / 2 - 5, 16, 10);
  g.fill({ color: 0x1e293b });
  g.rect(w / 2 - 6, h / 2 - 3, 5, 6);
  g.fill({ color: 0xf8fafc });
  g.rect(w / 2 + 1, h / 2 - 3, 5, 6);
  g.fill({ color: 0xf8fafc });
}

function drawGenericRoomGfx(g: Graphics, w: number, h: number, p: Palette) {
  g.roundRect(0, 0, w, h, 4);
  g.fill({ color: p.kitchenFloor });
  g.roundRect(0, 0, w, h, 4);
  g.stroke({ color: p.counterSide, width: 2 });
}
