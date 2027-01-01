const STORAGE_PREFIX = "inventory_barcode_map_";

export function normalizeBarcode(raw: string | null | undefined): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  return trimmed.length > 0 ? trimmed : null;
}

export function isMissingBarcodeColumnError(err: unknown): boolean {
  if (!err || typeof err !== "object") return false;
  const e = err as { code?: string; message?: string; details?: string; hint?: string };
  const code = String(e.code || "").toUpperCase();
  const text = `${e.message || ""} ${e.details || ""} ${e.hint || ""}`.toLowerCase();
  if (code === "42703" || code === "PGRST204") {
    return text.includes("barcode") || text.includes("schema cache");
  }
  return (
    text.includes("barcode") &&
    (text.includes("does not exist") ||
      text.includes("could not find") ||
      text.includes("schema cache") ||
      text.includes("unknown column"))
  );
}

export function isDuplicateBarcodeError(err: unknown): boolean {
  if (!err || typeof err !== "object") return false;
  const e = err as { code?: string; message?: string; details?: string };
  const code = String(e.code || "").toUpperCase();
  const text = `${e.message || ""} ${e.details || ""}`.toLowerCase();
  return (
    code === "23505" &&
    (text.includes("barcode") || text.includes("idx_inventory_items_restaurant_barcode"))
  );
}

export function loadLocalBarcodeMap(restaurantId: string): Record<string, string> {
  if (typeof window === "undefined" || !restaurantId) return {};
  try {
    const raw = window.localStorage.getItem(`${STORAGE_PREFIX}${restaurantId}`);
    if (!raw) return {};
    const parsed = JSON.parse(raw);
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      const out: Record<string, string> = {};
      for (const [k, v] of Object.entries(parsed)) {
        if (k && typeof v === "string" && v) out[k] = v;
      }
      return out;
    }
  } catch {
    // ignore storage errors
  }
  return {};
}

export function saveLocalBarcodeLink(
  restaurantId: string,
  itemId: string,
  barcode: string | null,
): boolean {
  if (typeof window === "undefined" || !restaurantId || !itemId) return false;
  try {
    const map = loadLocalBarcodeMap(restaurantId);
    for (const [code, id] of Object.entries(map)) {
      if (id === itemId) delete map[code];
    }
    const clean = normalizeBarcode(barcode);
    if (clean) {
      map[clean] = itemId;
    }
    window.localStorage.setItem(`${STORAGE_PREFIX}${restaurantId}`, JSON.stringify(map));
    return true;
  } catch {
    return false;
  }
}

export function removeLocalBarcodeLink(restaurantId: string, itemId: string): boolean {
  return saveLocalBarcodeLink(restaurantId, itemId, null);
}

export function mergeLocalBarcodes<T extends { id: string; barcode?: string | null }>(
  items: T[],
  restaurantId: string,
): T[] {
  const localMap = loadLocalBarcodeMap(restaurantId);
  const reverse = new Map<string, string>();
  for (const [code, id] of Object.entries(localMap)) {
    const cleanCode = normalizeBarcode(code);
    if (cleanCode && id) reverse.set(id, cleanCode);
  }
  if (reverse.size === 0) return items;

  // Reserve all non-empty DB barcode values first so stale local links never
  // collide with or shadow a barcode assigned in DB to a different item.
  const dbAssigned = new Map<string, string>();
  for (const item of items) {
    const dbCode = normalizeBarcode(item.barcode);
    if (dbCode) dbAssigned.set(dbCode, item.id);
  }

  return items.map((item) => {
    const dbCode = normalizeBarcode(item.barcode);
    if (dbCode) return { ...item, barcode: dbCode };
    const localCode = reverse.get(item.id);
    if (!localCode) return item;
    const ownerId = dbAssigned.get(localCode);
    if (ownerId && ownerId !== item.id) return item;
    return { ...item, barcode: localCode };
  });
}
