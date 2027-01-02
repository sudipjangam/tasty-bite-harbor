import React, { useState } from "react";
import { Plus, Minus, Trash2, Flame, SlidersHorizontal, Sparkles, UtensilsCrossed } from "lucide-react";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { useCart } from "@/contexts/CartContext";
import { VenueThemeTokens, resolveVenueTheme } from "./venueTheme";
import {
  GuestLang,
  getGuestTranslations,
  getLocalizedItemText,
} from "./venueI18n";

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

interface MenuItemCardProps {
  item: CustomerMenuItem;
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  layout?: "grid" | "list";
  onCustomize?: (item: CustomerMenuItem) => void;
}

export const MenuItemCard: React.FC<MenuItemCardProps> = ({
  item,
  theme: providedTheme,
  lang = "en",
  layout = "grid",
  onCustomize,
}) => {
  const theme = providedTheme || resolveVenueTheme("classic_amber");
  const t = getGuestTranslations(lang);
  const { items, addItem, updateQuantity, removeItem } = useCart();
  const [imageError, setImageError] = useState(false);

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
    if (onCustomize) {
      onCustomize(item);
    } else {
      addItem({
        menuItemId: item.id,
        name: localized.name,
        price: item.price,
        quantity: 1,
        image: item.image,
        modifiers: [],
      });
    }
  };

  const handleIncrement = () => {
    if (primaryCartItem) {
      updateQuantity(primaryCartItem.id, primaryCartItem.quantity + 1);
    }
  };

  const handleDecrement = () => {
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
      className={`w-4 h-4 rounded-[4px] ${
        theme.isDark ? "bg-black/75" : "bg-white"
      } flex items-center justify-center border-[1.5px] shrink-0 ${markerBorder}`}
      title={isVeg ? t.veg : isEgg ? t.egg : t.nonVeg}
    >
      <div className={`w-1.5 h-1.5 rounded-full ${markerDot}`} />
    </div>
  );

  const Thumb = (sizeClass: string) =>
    hasImage ? (
      <img
        src={item.image}
        alt={localized.name}
        className={`${sizeClass} rounded-2xl object-cover shadow-sm shrink-0`}
        onError={() => setImageError(true)}
        loading="lazy"
      />
    ) : (
      <div
        className={`${sizeClass} rounded-2xl flex items-center justify-center shrink-0 border ${theme.border} ${
          isVeg
            ? "bg-emerald-500/10 text-emerald-600"
            : isEgg
              ? "bg-amber-500/10 text-amber-600"
              : "bg-rose-500/10 text-rose-600"
        }`}
      >
        <UtensilsCrossed className="w-6 h-6 opacity-80" />
      </div>
    );

  // QSR POS-style compact horizontal list row
  if (layout === "list") {
    return (
      <Card
        className={`p-2.5 rounded-2xl border ${theme.border} ${theme.surface} shadow-sm flex items-center gap-3`}
      >
        {onCustomize ? (
          <button
            type="button"
            onClick={() => onCustomize(item)}
            aria-label={`Customize ${localized.name}`}
            className="flex-1 min-w-0 flex items-center gap-3 text-left rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#ea580c]"
          >
            <div className="shrink-0">{Thumb("w-16 h-16")}</div>
            <div className="flex-1 min-w-0 space-y-0.5">
              <div className="flex items-center gap-1.5">
                {DietaryMarker}
                <h3 className={`font-extrabold text-xs sm:text-sm ${theme.textPrimary} truncate`}>
                  {localized.name}
                </h3>
                {isBestseller && <Flame className="w-3 h-3 text-[#ea580c] shrink-0" />}
                {!isBestseller && isChefSpecial && <Sparkles className="w-3 h-3 text-amber-500 shrink-0" />}
              </div>
              {localized.description && (
                <p className={`text-[11px] ${theme.textMuted} line-clamp-1`}>
                  {localized.description}
                </p>
              )}
              <div className="flex items-center gap-2 pt-0.5">
                <span className={`font-black text-xs sm:text-sm ${theme.textPrimary} tabular-nums`}>
                  ₹{item.price}
                </span>
                <span className={`text-[10px] font-bold ${theme.accentText} inline-flex items-center gap-0.5`}>
                  <SlidersHorizontal className="w-2.5 h-2.5" />
                  {t.customisable}
                </span>
              </div>
            </div>
          </button>
        ) : (
          <div className="flex-1 min-w-0 flex items-center gap-3">
            <div className="shrink-0">{Thumb("w-16 h-16")}</div>
            <div className="flex-1 min-w-0 space-y-0.5">
              <div className="flex items-center gap-1.5">
                {DietaryMarker}
                <h3 className={`font-extrabold text-xs sm:text-sm ${theme.textPrimary} truncate`}>
                  {localized.name}
                </h3>
                {isBestseller && <Flame className="w-3 h-3 text-[#ea580c] shrink-0" />}
                {!isBestseller && isChefSpecial && <Sparkles className="w-3 h-3 text-amber-500 shrink-0" />}
              </div>
              {localized.description && (
                <p className={`text-[11px] ${theme.textMuted} line-clamp-1`}>
                  {localized.description}
                </p>
              )}
              <div className="flex items-center gap-2 pt-0.5">
                <span className={`font-black text-xs sm:text-sm ${theme.textPrimary} tabular-nums`}>
                  ₹{item.price}
                </span>
              </div>
            </div>
          </div>
        )}

        <div className="shrink-0">
          {quantity === 0 ? (
            <Button
              onClick={handleAdd}
              size="sm"
              className={`h-8 px-3.5 rounded-xl ${theme.ctaGradient} font-extrabold text-xs`}
            >
              <Plus className="w-3.5 h-3.5 mr-0.5" />
              {t.add}
            </Button>
          ) : (
            <div className={`flex items-center gap-1 p-0.5 ${theme.accentSoftBg} rounded-xl border ${theme.accentBorder}`}>
              <Button onClick={handleDecrement} variant="ghost" size="icon" className={`h-7 w-7 rounded-lg ${theme.textPrimary}`}>
                {quantity === 1 ? <Trash2 className="w-3.5 h-3.5 text-rose-500" /> : <Minus className="w-3.5 h-3.5" />}
              </Button>
              <span className={`font-black text-xs w-4 text-center ${theme.textPrimary}`}>{quantity}</span>
              <Button onClick={handleIncrement} size="icon" className={`h-7 w-7 rounded-lg ${theme.accentBg} ${theme.accentHoverBg}`}>
                <Plus className="w-3.5 h-3.5" />
              </Button>
            </div>
          )}
        </div>
      </Card>
    );
  }

  // Default: Compact QSR POS-style Square Image Tile (2-col mobile / 3-col tablet+)
  return (
    <Card
      className={`p-2.5 rounded-2xl border ${theme.border} ${theme.surface} shadow-sm hover:shadow-md transition-all flex flex-col items-center text-center gap-1.5`}
    >
      <div className="w-full flex items-center justify-between gap-1 min-h-[18px]">
        {DietaryMarker}
        {isBestseller ? (
          <span className="inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-full bg-orange-500/15 text-[#ea580c] text-[9px] font-extrabold uppercase max-w-[82px] truncate">
            <Flame className="w-2.5 h-2.5 shrink-0" />
            <span className="truncate">{t.bestseller}</span>
          </span>
        ) : isChefSpecial ? (
          <span className="inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-full bg-amber-500/15 text-amber-600 text-[9px] font-extrabold uppercase max-w-[82px] truncate">
            <Sparkles className="w-2.5 h-2.5 shrink-0" />
            <span className="truncate">{t.chefSpecial}</span>
          </span>
        ) : (
          <span />
        )}
      </div>

      {onCustomize ? (
        <button
          type="button"
          onClick={() => onCustomize(item)}
          aria-label={`Customize ${localized.name}`}
          className="w-full flex flex-col items-center text-center gap-1.5 flex-1 rounded-xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-[#ea580c]"
        >
          <div className="mt-0.5">{Thumb("w-16 h-16 sm:w-20 sm:h-20")}</div>
          <div className="w-full space-y-0.5 flex-1 flex flex-col justify-center">
            <h3 className={`font-extrabold text-xs sm:text-[13px] ${theme.textPrimary} leading-snug line-clamp-2`}>
              {localized.name}
            </h3>
            <span className={`font-black text-xs sm:text-sm ${theme.accentText} tabular-nums`}>
              ₹{item.price}
            </span>
          </div>
        </button>
      ) : (
        <>
          <div className="mt-0.5">{Thumb("w-16 h-16 sm:w-20 sm:h-20")}</div>
          <div className="w-full space-y-0.5 flex-1 flex flex-col justify-center">
            <h3 className={`font-extrabold text-xs sm:text-[13px] ${theme.textPrimary} leading-snug line-clamp-2`}>
              {localized.name}
            </h3>
            <span className={`font-black text-xs sm:text-sm ${theme.accentText} tabular-nums`}>
              ₹{item.price}
            </span>
          </div>
        </>
      )}

      <div className="w-full mt-auto pt-1">
        {quantity === 0 ? (
          <Button
            onClick={handleAdd}
            size="sm"
            className={`w-full h-8 rounded-xl ${theme.ctaGradient} font-extrabold text-[11px] active:scale-95 transition-all`}
          >
            <Plus className="w-3 h-3 mr-0.5" />
            {t.add}
          </Button>
        ) : (
          <div className={`flex items-center justify-between p-0.5 ${theme.accentSoftBg} rounded-xl border ${theme.accentBorder}`}>
            <Button onClick={handleDecrement} variant="ghost" size="icon" className={`h-7 w-7 rounded-lg ${theme.textPrimary}`}>
              {quantity === 1 ? <Trash2 className="w-3.5 h-3.5 text-rose-500" /> : <Minus className="w-3.5 h-3.5" />}
            </Button>
            <span className={`font-black text-xs ${theme.textPrimary}`}>{quantity}</span>
            <Button onClick={handleIncrement} size="icon" className={`h-7 w-7 rounded-lg ${theme.accentBg} ${theme.accentHoverBg}`}>
              <Plus className="w-3.5 h-3.5" />
            </Button>
          </div>
        )}
      </div>
    </Card>
  );
};
