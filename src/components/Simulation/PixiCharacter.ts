/**
 * PixiCharacter.ts
 * Crisp high-DPI anime-chibi character renderer for PixiJS v8 with smooth movement,
 * bright cafe outfits, expressive anime eyes, state props (notepad / tray / frying pan),
 * staff name pills, visibility control for unseated guests, and clear speech bubbles.
 */
import { Container, Graphics, Sprite, Texture, Text, TextStyle } from 'pixi.js';
import { Point } from './rpgUtils';
import type { BubbleVariant } from './SimulationCharacter';

const CHAR_SPEED = 2.7; // pixels per frame at 60fps

const CUSTOMER_PALETTES = [
  { shirt: 0xf43f5e, vest: 0xffe4e6, pants: 0x334155, hair: 0x4a2c1d, skin: 0xfde2c8, eye: 0x2563eb },
  { shirt: 0x3b82f6, vest: 0xdbeafe, pants: 0x1e293b, hair: 0xd99b52, skin: 0xffead5, eye: 0x059669 },
  { shirt: 0x10b981, vest: 0xd1fae5, pants: 0x334155, hair: 0x2b1b17, skin: 0xf3c69f, eye: 0x7c3aed },
  { shirt: 0xf59e0b, vest: 0xfef3c7, pants: 0x475569, hair: 0x7c2d12, skin: 0xfbe0c2, eye: 0x0f172a },
  { shirt: 0xa855f7, vest: 0xf3e8ff, pants: 0x312e81, hair: 0xe879f9, skin: 0xfff0e0, eye: 0x9333ea },
  { shirt: 0xec4899, vest: 0xfce7f3, pants: 0x334155, hair: 0x92400e, skin: 0xf7cfa9, eye: 0x0284c7 },
];

const WAITER_VEST_PALETTES = [
  { vest: 0x4f46e5, hair: 0x2a1810, eye: 0x1e3a8a },
  { vest: 0x0284c7, hair: 0x5c3317, eye: 0x065f46 },
  { vest: 0xd97706, hair: 0x1f2937, eye: 0x7c2d12 },
  { vest: 0x059669, hair: 0x3b2314, eye: 0x1e40af },
];

const BUBBLE_COLORS: Record<BubbleVariant, { bg: number; border: number; text: number }> = {
  info: { bg: 0xffffff, border: 0x6366f1, text: 0x1e1b4b },
  order: { bg: 0xeff6ff, border: 0x2563eb, text: 0x1e3a8a },
  cooking: { bg: 0xfffbeb, border: 0xd97706, text: 0x78350f },
  ready: { bg: 0xecfdf5, border: 0x059669, text: 0x064e3b },
  alert: { bg: 0xfef2f2, border: 0xdc2626, text: 0x7f1d1d },
};

export class PixiCharacter {
  container: Container;
  role: string;
  name: string;
  state: string = 'idle';
  bubbleText: string | null = null;
  bubbleVariant: BubbleVariant = 'info';

  gridPos: Point;
  screenX: number = 0;
  screenY: number = 0;
  targetScreenX: number = 0;
  targetScreenY: number = 0;

  private gfx: Graphics;
  private customSprite: Sprite | null = null;
  private customImage: HTMLImageElement | null = null;
  private lastCustomImage: HTMLImageElement | null = null;
  private bubbleGfx: Graphics;
  private bubbleLabel: Text;
  private nameBg: Graphics;
  private nameLabel: Text;
  private tileSize: number;
  private paletteIndex: number;
  private animFrame: number = 0;
  private animTimer: number = 0;
  private lastBubbleText: string | null = null;
  private lastBubbleVariant: BubbleVariant = 'info';

  constructor(id: string, role: string, startPos: Point, tileSize: number, name?: string) {
    this.role = role;
    this.name = name || (role === 'chef' ? 'Chef' : role === 'customer' ? 'Guest' : 'Server');
    this.gridPos = { ...startPos };
    this.tileSize = tileSize;
    this.paletteIndex = Math.abs(hashCode(id));

    this.container = new Container();
    this.container.sortableChildren = true;

    this.gfx = new Graphics();
    this.gfx.zIndex = 1;
    this.gfx.scale.set(1.22); // Crisp anime chibi presence on dining floor
    this.container.addChild(this.gfx);

    // Name pill (staff only)
    this.nameBg = new Graphics();
    this.nameBg.zIndex = 2;
    this.container.addChild(this.nameBg);

    this.nameLabel = new Text({
      text: this.role === 'customer' ? '' : this.name.slice(0, 12),
      style: new TextStyle({
        fontSize: 9.5,
        fontWeight: '800',
        fontFamily: 'Inter, sans-serif',
        fill: 0xffffff,
      }),
    });
    this.nameLabel.anchor.set(0.5, 0);
    this.nameLabel.y = 4;
    this.nameLabel.zIndex = 3;
    this.container.addChild(this.nameLabel);
    this.drawNamePill();

    // Speech bubble above head
    this.bubbleGfx = new Graphics();
    this.bubbleGfx.zIndex = 10;
    this.bubbleGfx.visible = false;
    this.container.addChild(this.bubbleGfx);

    this.bubbleLabel = new Text({
      text: '',
      style: new TextStyle({
        fontSize: 9.5,
        fontWeight: '800',
        fontFamily: 'Inter, sans-serif',
        fill: 0x1e293b,
      }),
    });
    this.bubbleLabel.anchor.set(0.5, 0.5);
    this.bubbleLabel.zIndex = 11;
    this.bubbleLabel.visible = false;
    this.container.addChild(this.bubbleLabel);

    this.screenX = startPos.x * tileSize + tileSize / 2;
    this.screenY = startPos.y * tileSize + tileSize / 2;
    this.targetScreenX = this.screenX;
    this.targetScreenY = this.screenY;
  }

  private drawNamePill() {
    this.nameBg.clear();
    if (this.role === 'customer') {
      this.nameBg.visible = false;
      this.nameLabel.visible = false;
      return;
    }
    const w = Math.max(30, this.nameLabel.width + 10);
    const waiterPal = WAITER_VEST_PALETTES[this.paletteIndex % WAITER_VEST_PALETTES.length];
    const badgeColor = this.role === 'chef' ? 0xea580c : waiterPal.vest;

    this.nameBg.roundRect(-w / 2, 3, w, 13, 6);
    this.nameBg.fill({ color: badgeColor, alpha: 0.94 });
    this.nameBg.roundRect(-w / 2, 3, w, 13, 6);
    this.nameBg.stroke({ color: 0xffffff, width: 1.1, alpha: 0.85 });
  }

  private updateSpeechBubble() {
    if (
      this.bubbleText === this.lastBubbleText &&
      this.bubbleVariant === this.lastBubbleVariant
    ) {
      return;
    }
    this.lastBubbleText = this.bubbleText;
    this.lastBubbleVariant = this.bubbleVariant;

    this.bubbleGfx.clear();
    if (!this.bubbleText) {
      this.bubbleGfx.visible = false;
      this.bubbleLabel.visible = false;
      return;
    }

    const theme = BUBBLE_COLORS[this.bubbleVariant] || BUBBLE_COLORS.info;
    this.bubbleLabel.text = this.bubbleText;
    this.bubbleLabel.style.fill = theme.text;

    const padX = 8;
    const bw = Math.max(48, this.bubbleLabel.width + padX * 2);
    const bh = 18;
    const baseY = this.role === 'chef' ? -54 : -48;

    // Soft drop shadow
    this.bubbleGfx.roundRect(-bw / 2 + 1, baseY - bh + 2, bw, bh, 8);
    this.bubbleGfx.fill({ color: 0x000000, alpha: 0.14 });

    this.bubbleGfx.roundRect(-bw / 2, baseY - bh, bw, bh, 8);
    this.bubbleGfx.fill({ color: theme.bg });
    this.bubbleGfx.roundRect(-bw / 2, baseY - bh, bw, bh, 8);
    this.bubbleGfx.stroke({ color: theme.border, width: 1.8 });

    // Speech pointer triangle
    this.bubbleGfx.moveTo(-4, baseY);
    this.bubbleGfx.lineTo(0, baseY + 5);
    this.bubbleGfx.lineTo(4, baseY);
    this.bubbleGfx.fill({ color: theme.bg });

    this.bubbleLabel.x = 0;
    this.bubbleLabel.y = baseY - bh / 2;

    this.bubbleGfx.visible = true;
    this.bubbleLabel.visible = true;
  }

  syncFromSim(
    gridX: number,
    gridY: number,
    state: string,
    bubbleText?: string | null,
    bubbleVariant?: BubbleVariant,
    visible: boolean = true,
    customImage?: HTMLImageElement | null
  ) {
    const wasVisible = this.container.visible;
    this.container.visible = visible;

    this.gridPos = { x: gridX, y: gridY };
    this.state = state;
    this.bubbleText = bubbleText ?? null;
    this.bubbleVariant = bubbleVariant || 'info';
    this.customImage = customImage ?? null;
    this.targetScreenX = gridX * this.tileSize + this.tileSize / 2;
    this.targetScreenY = gridY * this.tileSize + this.tileSize / 2;

    // Snap immediately when becoming visible (e.g., guests appearing seated after KOT sent)
    if (!wasVisible && visible) {
      this.screenX = this.targetScreenX;
      this.screenY = this.targetScreenY;
    }
  }

  update(dt: number) {
    if (!this.container.visible) {
      return;
    }

    const dx = this.targetScreenX - this.screenX;
    const dy = this.targetScreenY - this.screenY;
    const dist = Math.sqrt(dx * dx + dy * dy);

    if (dist > 0.8) {
      const speed = CHAR_SPEED * dt;
      if (dist <= speed) {
        this.screenX = this.targetScreenX;
        this.screenY = this.targetScreenY;
      } else {
        this.screenX += (dx / dist) * speed;
        this.screenY += (dy / dist) * speed;
      }
    }

    this.animTimer += dt;
    if (this.animTimer > 8) {
      this.animTimer = 0;
      this.animFrame = (this.animFrame + 1) % 4;
    }

    this.container.x = this.screenX;
    this.container.y = this.screenY;
    this.container.zIndex = Math.floor(this.screenY) + 12;

    this.drawChibi(dist > 0.8);
    this.updateSpeechBubble();
  }

  private syncCustomSprite() {
    const readyCustom =
      this.customImage && this.customImage.complete && this.customImage.naturalWidth > 0
        ? this.customImage
        : null;

    if (readyCustom === this.lastCustomImage) {
      return;
    }
    this.lastCustomImage = readyCustom;

    if (this.customSprite) {
      this.container.removeChild(this.customSprite);
      this.customSprite.destroy();
      this.customSprite = null;
    }

    if (readyCustom) {
      try {
        const sprite = new Sprite(Texture.from(readyCustom));
        sprite.anchor.set(0.5, 1);
        const targetH = 40;
        const scale = readyCustom.naturalHeight > 0 ? targetH / readyCustom.naturalHeight : 1;
        sprite.scale.set(scale);
        sprite.zIndex = 1;
        this.container.addChild(sprite);
        this.customSprite = sprite;
        this.gfx.visible = false;
        this.gfx.clear();
      } catch {
        this.gfx.visible = true;
      }
    } else {
      this.gfx.visible = true;
    }
  }

  private drawChibi(isMovingDist: boolean) {
    this.syncCustomSprite();
    if (this.customSprite) {
      const isMoving = this.state.startsWith('walk') || isMovingDist;
      const bob = isMoving ? Math.sin((this.animFrame * Math.PI) / 2) * 2 : 0;
      this.customSprite.y = bob;
      return;
    }

    const g = this.gfx;
    g.visible = true;
    g.clear();

    const custPal = CUSTOMER_PALETTES[this.paletteIndex % CUSTOMER_PALETTES.length];
    const waiterPal = WAITER_VEST_PALETTES[this.paletteIndex % WAITER_VEST_PALETTES.length];

    let hairColor = custPal.hair;
    let shirtColor = custPal.shirt;
    let vestColor = custPal.vest;
    let pantsColor = custPal.pants;
    let skinColor = custPal.skin;
    let eyeColor = custPal.eye;
    let drawHat = false;
    let drawApron = false;

    if (this.role === 'chef') {
      shirtColor = 0xffffff;
      vestColor = 0xf8fafc;
      pantsColor = 0x334155;
      hairColor = 0x1e293b;
      skinColor = 0xfde2c8;
      eyeColor = 0x0f172a;
      drawHat = true;
    } else if (this.role === 'waiter' || this.role === 'manager') {
      shirtColor = 0xffffff;
      vestColor = waiterPal.vest;
      pantsColor = 0x334155;
      hairColor = waiterPal.hair;
      skinColor = 0xffe4c8;
      eyeColor = waiterPal.eye;
      drawApron = true;
    }

    const isMoving = this.state.startsWith('walk') || isMovingDist;
    const isSitting = this.state === 'sit' && !isMovingDist;
    const bob = isMoving ? Math.sin((this.animFrame * Math.PI) / 2) * 2 : 0;
    const sitOffset = isSitting ? 3.5 : 0;

    // Ground drop shadow
    g.ellipse(0, 0.5, 9.5, 4);
    g.fill({ color: 0x000000, alpha: 0.24 });

    // Legs (tucked if seated)
    if (!isSitting) {
      g.roundRect(-4.6, -8 + bob, 3.8, 7, 1.5);
      g.roundRect(0.8, -8 - bob, 3.8, 7, 1.5);
      g.fill({ color: pantsColor });
      // Crisp shoes
      g.roundRect(-5.2, -2.5 + bob * 0.4, 4.4, 2.6, 1.2);
      g.roundRect(0.8, -2.5 - bob * 0.4, 4.4, 2.6, 1.2);
      g.fill({ color: 0x1f2937 });
    }

    // Torso (bright anime shirt + cafe vest)
    g.roundRect(-7, -18.5 + sitOffset, 14, 11.5, 4);
    g.fill({ color: shirtColor });

    if (drawApron) {
      // Colored tailored vest panels
      g.roundRect(-7, -18.5 + sitOffset, 14, 7.5, 3);
      g.fill({ color: vestColor });
      // White center shirt V
      g.poly([-2.5, -18.5 + sitOffset, 2.5, -18.5 + sitOffset, 0, -13.5 + sitOffset]);
      g.fill({ color: 0xffffff });
      // Crisp cream cafe apron
      g.roundRect(-5.5, -13.5 + sitOffset, 11, 6.8, 1.8);
      g.fill({ color: 0xfffbeb });
      g.roundRect(-5.5, -13.5 + sitOffset, 11, 6.8, 1.8);
      g.stroke({ color: 0xd97706, width: 0.8, alpha: 0.55 });
      // Bow tie
      g.poly([-2.6, -17.5 + sitOffset, 0, -16.5 + sitOffset, -2.6, -15.5 + sitOffset]);
      g.poly([2.6, -17.5 + sitOffset, 0, -16.5 + sitOffset, 2.6, -15.5 + sitOffset]);
      g.fill({ color: 0xf43f5e });
    } else if (!drawHat) {
      // Casual collar accent for guests
      g.roundRect(-5, -18 + sitOffset, 10, 4, 2);
      g.fill({ color: vestColor, alpha: 0.6 });
    }

    g.roundRect(-7, -18.5 + sitOffset, 14, 11.5, 4);
    g.stroke({ color: 0x3b2412, width: 1.1, alpha: 0.55 });

    // Chef red neckerchief + buttons
    if (drawHat) {
      g.poly([-4.5, -18 + sitOffset, 4.5, -18 + sitOffset, 0, -13.5 + sitOffset]);
      g.fill({ color: 0xef4444 });
      g.circle(-2, -11 + sitOffset, 0.8);
      g.circle(2, -11 + sitOffset, 0.8);
      g.fill({ color: 0x475569 });
    }

    // Arms (white sleeves for waiters/chefs so arms stand out cleanly)
    const sleeveColor = drawApron || drawHat ? 0xffffff : shirtColor;
    const armSwing = isMoving ? bob * 0.8 : 0;
    g.roundRect(-10, -17.5 + sitOffset + armSwing, 3.2, 7.8, 1.6);
    g.roundRect(6.8, -17.5 + sitOffset - armSwing, 3.2, 7.8, 1.6);
    g.fill({ color: sleeveColor });
    g.roundRect(-10, -17.5 + sitOffset + armSwing, 3.2, 7.8, 1.6);
    g.roundRect(6.8, -17.5 + sitOffset - armSwing, 3.2, 7.8, 1.6);
    g.stroke({ color: 0x3b2412, width: 0.8, alpha: 0.4 });

    // Hands
    g.circle(-8.4, -9.6 + sitOffset + armSwing, 2);
    g.circle(8.4, -9.6 + sitOffset - armSwing, 2);
    g.fill({ color: skinColor });

    // Notepad prop when waiter is taking/sending an order
    if (
      drawApron &&
      this.state !== 'carry_tray' &&
      (this.bubbleVariant === 'order' || this.bubbleText?.includes('Order') || this.bubbleText?.includes('Kitchen'))
    ) {
      g.roundRect(6.5, -15.5 + sitOffset, 5.5, 7, 1);
      g.fill({ color: 0xfef08a });
      g.roundRect(6.5, -15.5 + sitOffset, 5.5, 7, 1);
      g.stroke({ color: 0x92400e, width: 0.9 });
      g.rect(7.5, -13.8 + sitOffset, 3.5, 0.9);
      g.rect(7.5, -11.8 + sitOffset, 3.5, 0.9);
      g.fill({ color: 0x64748b });
    }

    // Anime Chibi Head (larger & brighter with expressive eyes)
    const headY = -26.5 + sitOffset + (isMoving ? Math.abs(bob) * 0.35 : 0);
    // Back hair framing
    g.circle(0, headY - 1, 9.8);
    g.fill({ color: hairColor });

    // Face
    g.circle(0, headY + 0.5, 8.8);
    g.fill({ color: skinColor });
    g.circle(0, headY + 0.5, 8.8);
    g.stroke({ color: 0x451a03, width: 1, alpha: 0.45 });

    // Spiky anime front bangs & side locks
    g.arc(0, headY - 1.5, 9, Math.PI, 0);
    g.fill({ color: hairColor });
    g.poly([-7.5, headY - 2.5, -3.5, headY - 2, -5.5, headY - 6]);
    g.poly([-2, headY - 2, 2, headY - 1.5, 0, headY - 6.5]);
    g.poly([3.5, headY - 2, 7.5, headY - 2.5, 5.5, headY - 6]);
    g.fill({ color: hairColor });
    g.roundRect(-8.8, headY - 2.5, 2.5, 5.5, 1.2);
    g.roundRect(6.3, headY - 2.5, 2.5, 5.5, 1.2);
    g.fill({ color: hairColor });

    // Expressive big anime eyes + iris + highlight
    for (const ex of [-3.3, 3.3]) {
      g.ellipse(ex, headY + 1.5, 1.6, 2.1);
      g.fill({ color: 0xffffff });
      g.ellipse(ex, headY + 1.7, 1.25, 1.65);
      g.fill({ color: eyeColor });
      g.circle(ex, headY + 1.9, 0.8);
      g.fill({ color: 0x0f172a });
      // Sparkle highlight
      g.circle(ex - 0.5, headY + 0.8, 0.55);
      g.fill({ color: 0xffffff });
    }

    // Rosy anime cheeks + gentle smile
    g.ellipse(-5.2, headY + 3.4, 1.6, 0.9);
    g.ellipse(5.2, headY + 3.4, 1.6, 0.9);
    g.fill({ color: 0xfb7185, alpha: 0.45 });
    g.arc(0, headY + 3.8, 1.6, 0.2, Math.PI - 0.2);
    g.stroke({ color: 0x9a3412, width: 0.9 });

    // Chef tall toque hat
    if (drawHat) {
      g.roundRect(-7, headY - 14.5, 14, 6.5, 3);
      g.fill({ color: 0xffffff });
      g.roundRect(-7, headY - 14.5, 14, 6.5, 3);
      g.stroke({ color: 0x94a3b8, width: 0.9 });
      g.roundRect(-5.5, headY - 18, 11, 5.5, 4);
      g.fill({ color: 0xf8fafc });
      g.rect(-7, headY - 9.2, 14, 2);
      g.fill({ color: 0xfef3c7 });
    }

    // Waiter carrying silver serving tray + cloche dish
    if (this.state === 'carry_tray') {
      g.roundRect(5.5, -17 + sitOffset, 15.5, 2.8, 1.2);
      g.fill({ color: 0xe2e8f0 });
      g.arc(13.2, -17 + sitOffset, 5.8, Math.PI, 0);
      g.fill({ color: 0xffffff });
      g.arc(13.2, -17 + sitOffset, 5.8, Math.PI, 0);
      g.stroke({ color: 0x64748b, width: 1.1 });
      g.circle(13.2, -23.2 + sitOffset, 1.5);
      g.fill({ color: 0xf59e0b });
    }

    // Chef cooking animation (pan + animated flame)
    if (this.state === 'cook') {
      const panBob = this.animFrame % 2 === 0 ? -1.2 : 1.2;
      g.rect(7.5, -15 + panBob, 8.5, 2.2);
      g.fill({ color: 0x475569 });
      g.ellipse(16, -15 + panBob, 4.8, 2.2);
      g.fill({ color: 0x334155 });
      const flameR = 2.8 + (this.animFrame % 2);
      g.circle(16, -18.5 + panBob, flameR);
      g.fill({ color: 0xf97316, alpha: 0.9 });
      g.circle(16, -18.5 + panBob, flameR * 0.5);
      g.fill({ color: 0xfacc15 });
    }
  }

  destroy() {
    this.container.destroy({ children: true });
  }
}

function hashCode(str: string): number {
  let hash = 0;
  for (let i = 0; i < str.length; i++) {
    hash = (hash << 5) - hash + str.charCodeAt(i);
    hash |= 0;
  }
  return hash;
}
