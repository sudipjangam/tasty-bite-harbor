export interface BarcodeProductInfo {
  barcode: string;
  name: string;
  brand: string | null;
  packSize: string | null;
  category: string;
  suggestedUnit: string;
}

const VALID_BARCODE = /^[A-Za-z0-9-]{4,32}$/;

const BROAD_NON_BEVERAGE_TAGS = new Set([
  "en:plant-based-foods-and-beverages",
  "en:foods-and-beverages",
  "en:plant-based-foods",
  "plant-based-foods-and-beverages",
  "foods-and-beverages",
]);

const SPECIFIC_BEVERAGE_TAG =
  /^(beverages?|drinks?|soft-drinks?|juices?|fruit-juices?|waters?|mineral-waters?|flavored-waters?|teas?|iced-teas?|coffees?|energy-drinks?|sodas?|carbonated-drinks?|dairy-drinks?|non-alcoholic-beverages?|alcoholic-beverages?|sports-drinks?)$/;

function isSpecificBeverageTag(raw: string): boolean {
  const tag = raw.toLowerCase().trim();
  if (BROAD_NON_BEVERAGE_TAGS.has(tag)) return false;
  const clean = tag.includes(":") ? tag.split(":").pop() || "" : tag;
  if (clean === "plant-based-foods-and-beverages" || clean === "foods-and-beverages") {
    return false;
  }
  return SPECIFIC_BEVERAGE_TAG.test(clean);
}

const SPECIFIC_DAIRY_TAG =
  /^(dairies|dairy|milks?|dairy-drinks?|cheeses?|butters?|salted-butters?|unsalted-butters?|yogurts?|yoghurt|curds?|paneers?|ghees?|creams?|dairy-desserts?|condensed-milks?|evaporated-milks?|buttermilks?)$/;

function isSpecificDairyTag(raw: string): boolean {
  const tag = raw.toLowerCase().trim();
  const clean = tag.includes(":") ? tag.split(":").pop() || "" : tag;
  if (
    /peanut|almond|cashew|nut-butters?|cocoa-butter|shea-butter|plant-based|soy-milk|oat-milk|almond-milk|coconut-milk/.test(
      clean,
    )
  ) {
    return false;
  }
  return SPECIFIC_DAIRY_TAG.test(clean);
}

function mapCategory(tags: unknown): string {
  if (!Array.isArray(tags) || tags.length === 0) return "Other";
  const normalizedTags = tags.map((t) => String(t).toLowerCase().trim());
  const filtered = normalizedTags.filter((t) => !BROAD_NON_BEVERAGE_TAGS.has(t));
  const joined = filtered.join(" ");
  if (normalizedTags.some(isSpecificDairyTag)) {
    return "Dairy";
  }
  if (normalizedTags.some(isSpecificBeverageTag)) {
    return "Beverages";
  }
  if (/bread|bakery|biscuit|cookie|cake|pastry/.test(joined)) {
    return "Bakery";
  }
  if (/spice|seasoning|condiment|sauce|masala|pickle/.test(joined)) {
    return "Spices";
  }
  if (/meat|seafood|fish|poultry|chicken/.test(joined)) {
    return "Meat & Seafood";
  }
  if (/vegetable/.test(joined)) return "Vegetables";
  if (/fruit/.test(joined)) return "Fruits";
  if (
    /cereal|flour|rice|pasta|noodle|oil|pulse|grain|snack|sugar|salt|grocer/.test(
      joined,
    )
  ) {
    return "Groceries";
  }
  return "Other";
}

export function parseOpenFoodFactsResponse(
  barcode: string,
  payload: unknown,
): BarcodeProductInfo | null {
  if (!payload || typeof payload !== "object") return null;
  const data = payload as { status?: number | string; product?: Record<string, unknown> };
  if (data.status !== 1 && data.status !== "1") return null;
  const product = data.product;
  if (!product || typeof product !== "object") return null;

  const rawName =
    typeof product.product_name === "string" && product.product_name.trim()
      ? product.product_name.trim()
      : typeof product.product_name_en === "string"
        ? product.product_name_en.trim()
        : "";
  const rawBrand = typeof product.brands === "string" ? product.brands.trim() : "";
  const primaryBrand = rawBrand ? rawBrand.split(",")[0].trim() : "";
  const packSize = typeof product.quantity === "string" ? product.quantity.trim() : "";

  if (!rawName && !primaryBrand) return null;

  let combinedName = rawName || primaryBrand;
  if (primaryBrand && !combinedName.toLowerCase().includes(primaryBrand.toLowerCase())) {
    combinedName = `${primaryBrand} ${combinedName}`;
  }
  if (packSize && !combinedName.toLowerCase().includes(packSize.toLowerCase())) {
    combinedName = `${combinedName} ${packSize}`;
  }

  const suggestedUnit = /pc|piece/i.test(packSize) ? "piece" : "pack";

  return {
    barcode: barcode.trim(),
    name: combinedName.trim(),
    brand: primaryBrand || null,
    packSize: packSize || null,
    category: mapCategory(product.categories_tags),
    suggestedUnit,
  };
}

export async function lookupProductByBarcode(
  rawCode: string,
): Promise<BarcodeProductInfo | null> {
  const code = rawCode.trim();
  if (!VALID_BARCODE.test(code)) return null;

  const controller = new AbortController();
  const timeout = window.setTimeout(() => controller.abort(), 5000);
  try {
    const url = `https://world.openfoodfacts.org/api/v2/product/${encodeURIComponent(code)}.json?fields=product_name,product_name_en,brands,quantity,categories_tags`;
    const res = await fetch(url, {
      method: "GET",
      signal: controller.signal,
      headers: { Accept: "application/json" },
    });
    if (!res.ok) return null;
    const json = await res.json();
    return parseOpenFoodFactsResponse(code, json);
  } catch {
    return null;
  } finally {
    window.clearTimeout(timeout);
  }
}
