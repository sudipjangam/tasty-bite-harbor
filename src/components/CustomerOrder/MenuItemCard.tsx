import React, { useState } from "react";
import { Plus, Minus, Trash2, Flame, Sparkles } from "lucide-react";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { useCart } from "@/contexts/CartContext";
import { VenueThemeTokens, resolveVenueTheme } from "./venueTheme";
import {
  GuestLang,
  getGuestTranslations,
  getLocalizedItemText,
} from "./venueI18n";

export interface MenuItemVariant {
  id: string;
  menu_item_id?: string;
  name: string;
  price: number;
  is_available?: boolean;
  sort_order?: number | null;
}

export interface CustomerMenuItem {
  id: string;
  name: string;
  description?: string;
  price: number;
  category: string;
  image?: string;
  is_available: boolean;
  dietary?: "veg" | "non_veg" | "egg";
  is_bestseller?: boolean;
  is_special?: boolean;
  dietary_tags?: string[];
  translations?: Record<string, { name?: string; description?: string }> | null;
  variants?: MenuItemVariant[];
}

export const isEggItem = (item: {
  dietary?: "veg" | "non_veg" | "egg";
  name: string;
}): boolean => {
  if (item.dietary === "egg") return true;
  if (item.dietary === "veg" || item.dietary === "non_veg") return false;
  const lower = item.name.toLowerCase();
  return lower.includes("egg") || lower.includes("omelette");
};

export const isVegItem = (item: {
  dietary?: "veg" | "non_veg" | "egg";
  name: string;
}): boolean => {
  if (item.dietary === "veg") return true;
  if (item.dietary === "non_veg" || item.dietary === "egg") return false;
  if (isEggItem(item)) return false;
  const lower = item.name.toLowerCase();
  return (
    !lower.includes("chicken") &&
    !lower.includes("mutton") &&
    !lower.includes("fish") &&
    !lower.includes("prawn") &&
    !lower.includes("pork") &&
    !lower.includes("beef")
  );
};

export function normalizeDietaryTag(tag: string): string {
  return tag.trim().toLowerCase().replace(/[\s-]+/g, "_");
}

function formatPrice(val: number): string {
  return Number(val).toFixed(2).replace(/\.00$/, "");
}

interface MenuItemCardProps {
  item: CustomerMenuItem;
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  layout?: "grid" | "list";
  embedded?: boolean;
  onCustomize?: (item: CustomerMenuItem) => void;
}

export const MenuItemCard: React.FC<MenuItemCardProps> = ({
  item,
  theme: providedTheme,
  lang = "en",
  layout = "list",
  embedded = false,
  onCustomize,
}) => {
  const theme = providedTheme || resolveVenueTheme("classic_amber");
  const t = getGuestTranslations(lang);
  const { items, addItem, updateQuantity, removeItem } = useCart();
  const [imageError, setImageError] = useState(false);

  const activeVariants = (item.variants || []).filter((v) => v.is_available !== false);
  const hasVariants = activeVariants.length > 0;
  const minPrice = hasVariants
    ? Math.min(...activeVariants.map((v) => Number(v.price) || 0))
    : Number(item.price) || 0;

  const matchingCartItems = items.filter((i) => i.menuItemId === item.id);
  const quantity = matchingCartItems.reduce((sum, i) => sum + i.quantity, 0);
  const primaryCartItem = matchingCartItems[matchingCartItems.length - 1];

  const isVeg = isVegItem(item);
  const isEgg = isEggItem(item);
  const localized = getLocalizedItemText(item, lang);

  const normalizedTags = new Set(
    (item.dietary_tags || []).map((tag) => normalizeDietaryTag(tag)),
  );
  const isBestseller = !!item.is_bestseller || normalizedTags.has("bestseller");
  const isChefSpecial = !!item.is_special || normalizedTags.has("chef_special");

  const handleAdd = () => {
    // Only open sheet when item has real sizes/variants saved in DB.
    // Otherwise add straight to cart in 1 tap (zero fake popups!).
    if (hasVariants && onCustomize) {
      onCustomize(item);
      return;
    }
    addItem({
      menuItemId: item.id,
      name: localized.name,
      price: item.price,
      quantity: 1,
      image: item.image,
      modifiers: [],
    });
  };

  const handleIncrement = () => {
    if (hasVariants && onCustomize) {
      onCustomize(item);
      return;
    }
    if (primaryCartItem) {
      updateQuantity(primaryCartItem.id, primaryCartItem.quantity + 1);
    }
  };

  const handleDecrement = () => {
    if (hasVariants && onCustomize) {
      onCustomize(item);
      return;
    }
    if (primaryCartItem) {
      if (primaryCartItem.quantity <= 1) {
        removeItem(primaryCartItem.id);
      } else {
        updateQuantity(primaryCartItem.id, primaryCartItem.quantity - 1);
      }
    }
  };

  const hasImage = Boolean(item.image && !imageError);
  const markerBorder = isVeg ? "border-emerald-600" : isEgg ? "border-amber-500" : "border-rose-600";
  const markerDot = isVeg ? "bg-emerald-600" : isEgg ? "bg-amber-500" : "bg-rose-600";

  const DietaryMarker = (
    <div
      className={`w-3.5 h-3.5 rounded-[4px] ${
        theme.isDark ? "bg-black/75" : "bg-white"
      } flex items-center justify-center border-[1.5px] shrink-0 ${markerBorder}`}
      title={isVeg ? t.veg : isEgg ? t.egg : t.nonVeg}
    >
      <div className={`w-1.5 h-1.5 rounded-full ${markerDot}`} />
    </div>
  );

  const TagBadge = isBestseller ? (
    <span className="inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-full bg-orange-500/15 text-[#ea580c] text-[10px] font-bold shrink-0 max-w-[90px] truncate">
      <Flame className="w-2.5 h-2.5 shrink-0" />
      <span className="truncate">{t.bestseller}</span>
    </span>
  ) : isChefSpecial ? (
    <span className="inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-full bg-amber-500/15 text-amber-600 text-[10px] font-bold shrink-0 max-w-[90px] truncate">
      <Sparkles className="w-2.5 h-2.5 shrink-0" />
      <span className="truncate">{t.chefSpecial}</span>
    </span>
  ) : null;

  const ActionControl = (fullWidth = false) =>
    quantity === 0 ? (
      <Button
        type="button"
        onClick={handleAdd}
        size="sm"
        className={`h-8 ${fullWidth ? "w-full" : hasImage ? "w-16 px-0" : "px-3.5"} rounded-xl bg-[#ea580c] hover:bg-[#c2410c] text-white font-extrabold text-xs shadow-sm`}
        style={{ color: "#ffffff" }}
      >
        <Plus className="w-3 h-3 mr-0.5" />
        {t.add}
      </Button>
    ) : hasVariants ? (
      <Button
        type="button"
        onClick={() => onCustomize && onCustomize(item)}
        size="sm"
        variant="outline"
        className={`h-8 ${fullWidth ? "w-full" : hasImage ? "w-16 px-1" : "px-2.5"} rounded-xl border-[#ea580c] bg-orange-500/10 text-[#ea580c] font-extrabold text-xs`}
      >
        {quantity} · {t.sizeLabel}
      </Button>
    ) : (
      <div
        className={`inline-flex items-center justify-between ${fullWidth ? "w-full" : hasImage ? "w-16" : ""} h-8 rounded-xl border border-[#ea580c] ${
          theme.isDark ? "bg-orange-500/15" : "bg-orange-50"
        }`}
      >
        <button
          type="button"
          onClick={handleDecrement}
          aria-label={`Remove one ${localized.name}`}
          className="h-7 w-6 flex items-center justify-center text-[#ea580c] hover:opacity-75"
        >
          {quantity === 1 ? <Trash2 className="w-3 h-3 text-rose-500" /> : <Minus className="w-3 h-3" />}
        </button>
        <span className={`font-black text-xs text-center tabular-nums ${theme.textPrimary}`}>
          {quantity}
        </span>
        <button
          type="button"
          onClick={handleIncrement}
          aria-label={`Add one more ${localized.name}`}
          className="h-7 w-6 flex items-center justify-center text-[#ea580c] hover:opacity-75"
        >
          <Plus className="w-3 h-3" />
        </button>
      </div>
    );

  // Dynamic compact row (Swiggy/Zomato style):
  // Dish name stays left-aligned; thumbnail appears on the RIGHT ONLY if image exists & loads!
  if (layout === "list") {
    const rowInner = (
      <div className="px-3.5 py-3 flex items-center justify-between gap-3">
        {onCustomize ? (
          <button
            type="button"
            onClick={() => onCustomize(item)}
            aria-label={hasVariants ? `Choose size for ${localized.name}` : `Add note for ${localized.name}`}
            className="flex-1 min-w-0 text-left space-y-0.5 rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#ea580c]"
          >
            <div className="flex items-center gap-1.5 min-w-0">
              {DietaryMarker}
              <h3 className={`font-extrabold text-xs sm:text-sm ${theme.textPrimary} truncate`}>
                {localized.name}
              </h3>
              {TagBadge}
            </div>
            {localized.description && (
              <p className={`text-[11px] ${theme.textMuted} line-clamp-1`}>
                {localized.description}
              </p>
            )}
            <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5 pt-0.5">
              <span className={`font-black text-xs sm:text-sm ${theme.textPrimary} tabular-nums`}>
                {hasVariants ? `${t.fromPrice} ₹${formatPrice(minPrice)}` : `₹${formatPrice(item.price)}`}
              </span>
              {hasVariants && (
                <span className="text-[10px] font-bold text-[#1d4ed8] dark:text-blue-400">
                  {activeVariants.map((v) => `${v.name} ₹${formatPrice(v.price)}`).join(" · ")}
                </span>
              )}
            </div>
          </button>
        ) : (
          <div className="flex-1 min-w-0 space-y-0.5">
            <div className="flex items-center gap-1.5 min-w-0">
              {DietaryMarker}
              <h3 className={`font-extrabold text-xs sm:text-sm ${theme.textPrimary} truncate`}>
                {localized.name}
              </h3>
              {TagBadge}
            </div>
            {localized.description && (
              <p className={`text-[11px] ${theme.textMuted} line-clamp-1`}>
                {localized.description}
              </p>
            )}
            <div className="flex flex-wrap items-center gap-x-2 gap-y-0.5 pt-0.5">
              <span className={`font-black text-xs sm:text-sm ${theme.textPrimary} tabular-nums`}>
                {hasVariants ? `${t.fromPrice} ₹${formatPrice(minPrice)}` : `₹${formatPrice(item.price)}`}
              </span>
              {hasVariants && (
                <span className="text-[10px] font-bold text-[#1d4ed8] dark:text-blue-400">
                  {activeVariants.map((v) => `${v.name} ₹${formatPrice(v.price)}`).join(" · ")}
                </span>
              )}
            </div>
          </div>
        )}

        <div className="shrink-0 flex flex-col items-center gap-1.5">
          {hasImage && (
            onCustomize ? (
              <button
                type="button"
                onClick={() => onCustomize(item)}
                aria-label={`View ${localized.name}`}
                className="rounded-xl overflow-hidden shrink-0 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#ea580c]"
              >
                <img
                  src={item.image}
                  alt={localized.name}
                  className={`w-16 h-16 rounded-xl object-cover border ${theme.border} shadow-sm`}
                  onError={() => setImageError(true)}
                  loading="lazy"
                />
              </button>
            ) : (
              <img
                src={item.image}
                alt={localized.name}
                className={`w-16 h-16 rounded-xl object-cover border ${theme.border} shadow-sm`}
                onError={() => setImageError(true)}
                loading="lazy"
              />
            )
          )}
          {ActionControl(false)}
        </div>
      </div>
    );

    if (embedded) return rowInner;
    return (
      <Card className={`rounded-2xl border ${theme.border} ${theme.surface} shadow-sm overflow-hidden`}>
        {rowInner}
      </Card>
    );
  }

  // Dynamic photo grid tile (used automatically when >=50% items have photos or user toggles Grid):
  // Never renders an ugly blank fork-and-spoon square when image is missing or broken!
  return (
    <Card
      className={`p-2.5 rounded-2xl border ${theme.border} ${theme.surface} shadow-sm hover:shadow-md transition-all flex flex-col gap-1.5`}
    >
      {onCustomize ? (
        <button
          type="button"
          onClick={() => onCustomize(item)}
          aria-label={hasVariants ? `Choose size for ${localized.name}` : `Add note for ${localized.name}`}
          className="w-full text-left flex-1 flex flex-col gap-1.5 rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#ea580c]"
        >
          {hasImage && (
            <div className="relative w-full h-28 rounded-xl overflow-hidden border border-black/5">
              <img
                src={item.image}
                alt={localized.name}
                className="w-full h-full object-cover"
                onError={() => setImageError(true)}
                loading="lazy"
              />
              {TagBadge && <div className="absolute top-1.5 left-1.5">{TagBadge}</div>}
              {hasVariants && (
                <span className="absolute bottom-1.5 right-1.5 px-1.5 py-0.5 rounded-md text-[10px] font-bold text-white bg-[#0f2547]/90">
                  {activeVariants.length} {t.sizesCount}
                </span>
              )}
            </div>
          )}

          <div className="flex items-center justify-between gap-1 pt-0.5">
            <div className="flex items-center gap-1.5 min-w-0">
              {DietaryMarker}
              <h3 className={`font-extrabold text-xs sm:text-[13px] ${theme.textPrimary} leading-snug line-clamp-2`}>
                {localized.name}
              </h3>
            </div>
            {!hasImage && TagBadge}
          </div>

          {localized.description && (
            <p className={`text-[10px] ${theme.textMuted} line-clamp-1`}>
              {localized.description}
            </p>
          )}
        </button>
      ) : (
        <div className="w-full flex-1 flex flex-col gap-1.5">
          {hasImage && (
            <div className="relative w-full h-28 rounded-xl overflow-hidden border border-black/5">
              <img
                src={item.image}
                alt={localized.name}
                className="w-full h-full object-cover"
                onError={() => setImageError(true)}
                loading="lazy"
              />
              {TagBadge && <div className="absolute top-1.5 left-1.5">{TagBadge}</div>}
              {hasVariants && (
                <span className="absolute bottom-1.5 right-1.5 px-1.5 py-0.5 rounded-md text-[10px] font-bold text-white bg-[#0f2547]/90">
                  {activeVariants.length} {t.sizesCount}
                </span>
              )}
            </div>
          )}

          <div className="flex items-center justify-between gap-1 pt-0.5">
            <div className="flex items-center gap-1.5 min-w-0">
              {DietaryMarker}
              <h3 className={`font-extrabold text-xs sm:text-[13px] ${theme.textPrimary} leading-snug line-clamp-2`}>
                {localized.name}
              </h3>
            </div>
            {!hasImage && TagBadge}
          </div>

          {localized.description && (
            <p className={`text-[10px] ${theme.textMuted} line-clamp-1`}>
              {localized.description}
            </p>
          )}
        </div>
      )}

      <div className="flex items-center justify-between gap-2 pt-1 mt-auto">
        <span className={`font-black text-xs sm:text-sm ${theme.textPrimary} tabular-nums shrink-0`}>
          {hasVariants ? `${t.fromPrice} ₹${formatPrice(minPrice)}` : `₹${formatPrice(item.price)}`}
        </span>
        <div className="shrink-0">{ActionControl(false)}</div>
      </div>
    </Card>
  );
};
