import React, { useState } from "react";
import { Plus, Minus, Trash2, Flame, SlidersHorizontal, Sparkles } from "lucide-react";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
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
  onCustomize?: (item: CustomerMenuItem) => void;
}

export const MenuItemCard: React.FC<MenuItemCardProps> = ({
  item,
  theme: providedTheme,
  lang = "en",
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
  const isBestseller =
    !!item.is_bestseller || normalizedTags.has("bestseller");
  const isChefSpecial =
    !!item.is_special || normalizedTags.has("chef_special");

  const displayTags: { key: string; label: string }[] = [];
  if (normalizedTags.has("spicy")) displayTags.push({ key: "spicy", label: `🌶️ ${t.spicy}` });
  if (normalizedTags.has("jain")) displayTags.push({ key: "jain", label: t.jain });
  if (normalizedTags.has("gluten_free")) displayTags.push({ key: "gluten_free", label: t.glutenFree });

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

  return (
    <Card
      className={`overflow-hidden group rounded-3xl border ${theme.border} ${theme.surface} shadow-sm hover:shadow-lg transition-all duration-300 flex flex-col justify-between`}
    >
      {/* Image & Badges Section */}
      <div
        className={`relative aspect-[16/10] overflow-hidden ${theme.surfaceMuted} cursor-pointer`}
        onClick={() => onCustomize && onCustomize(item)}
      >
        {hasImage ? (
          <img
            src={item.image}
            alt={localized.name}
            className="w-full h-full object-cover group-hover:scale-105 transition-transform duration-500"
            onError={() => setImageError(true)}
            loading="lazy"
          />
        ) : (
          <div className="w-full h-full flex flex-col items-center justify-center p-3 text-center">
            <span className="text-3xl filter drop-shadow-sm mb-1">
              {isVeg ? "🥗" : isEgg ? "🍳" : "🍗"}
            </span>
            <span className={`text-[10px] ${theme.textMuted} font-bold uppercase tracking-wider line-clamp-1`}>
              {item.category}
            </span>
          </div>
        )}

        {/* Dietary Marker Top-Left */}
        <div className="absolute top-2.5 left-2.5 z-10">
          <div
            className={`w-5 h-5 rounded-md ${
              theme.isDark ? "bg-black/80" : "bg-white/95"
            } backdrop-blur-md flex items-center justify-center border-2 shadow-sm ${
              isVeg
                ? "border-emerald-600"
                : isEgg
                  ? "border-amber-500"
                  : "border-rose-600"
            }`}
            title={isVeg ? t.veg : isEgg ? t.egg : t.nonVeg}
          >
            <div
              className={`w-2 h-2 rounded-full ${
                isVeg
                  ? "bg-emerald-600"
                  : isEgg
                    ? "bg-amber-500"
                    : "bg-rose-600"
              }`}
            />
          </div>
        </div>

        {/* Top-Right Badge */}
        {(isBestseller || isChefSpecial) && (
          <Badge
            className={`absolute top-2.5 right-2.5 ${theme.ctaGradient} font-black text-[9px] uppercase tracking-wider px-2 py-0.5 shadow-md flex items-center gap-1 border-0`}
          >
            {isBestseller ? (
              <>
                <Flame className="w-3 h-3" /> {t.bestseller}
              </>
            ) : (
              <>
                <Sparkles className="w-3 h-3" /> {t.chefSpecial}
              </>
            )}
          </Badge>
        )}
      </div>

      {/* Item Details */}
      <div className="p-3.5 flex flex-col flex-1 justify-between space-y-3">
        <div
          className="space-y-1.5 cursor-pointer"
          onClick={() => onCustomize && onCustomize(item)}
        >
          <div className="flex items-start justify-between gap-2">
            <h3 className={`font-extrabold text-sm ${theme.textPrimary} leading-snug line-clamp-2`}>
              {localized.name}
            </h3>
            <span className={`font-black text-sm ${theme.textPrimary} shrink-0`}>
              ₹{item.price}
            </span>
          </div>

          {localized.description && (
            <p className={`text-[11px] ${theme.textMuted} line-clamp-2 leading-snug`}>
              {localized.description}
            </p>
          )}

          {displayTags.length > 0 && (
            <div className="flex flex-wrap gap-1 pt-0.5">
              {displayTags.map((tag) => (
                <span
                  key={tag.key}
                  className={`text-[10px] font-bold px-2 py-0.5 rounded-full ${theme.surfaceMuted} ${theme.textSecondary}`}
                >
                  {tag.label}
                </span>
              ))}
            </div>
          )}
        </div>

        {/* Add Button or Stepper */}
        <div>
          {quantity === 0 ? (
            <div className="space-y-1.5">
              <Button
                onClick={handleAdd}
                size="sm"
                className={`w-full rounded-2xl ${theme.ctaGradient} font-extrabold text-xs active:scale-95 transition-all`}
              >
                <Plus className="w-3.5 h-3.5 mr-1" />
                {t.add}
              </Button>
              {onCustomize && (
                <button
                  type="button"
                  onClick={() => onCustomize(item)}
                  className={`w-full text-center text-[10px] ${theme.accentText} font-bold hover:underline flex items-center justify-center gap-1`}
                >
                  <SlidersHorizontal className="w-2.5 h-2.5" />
                  {t.customisable}
                </button>
              )}
            </div>
          ) : (
            <div className="space-y-1.5">
              <div
                className={`flex items-center justify-between p-1 ${theme.accentSoftBg} rounded-2xl border ${theme.accentBorder}`}
              >
                <Button
                  onClick={handleDecrement}
                  variant="ghost"
                  size="icon"
                  className={`h-7 w-7 rounded-xl ${theme.textPrimary}`}
                >
                  {quantity === 1 ? (
                    <Trash2 className="w-3.5 h-3.5 text-rose-500" />
                  ) : (
                    <Minus className="w-3.5 h-3.5" />
                  )}
                </Button>

                <span className={`font-black text-sm ${theme.textPrimary}`}>
                  {quantity}
                </span>

                <Button
                  onClick={handleIncrement}
                  size="icon"
                  className={`h-7 w-7 rounded-xl ${theme.accentBg} ${theme.accentHoverBg} shadow-xs`}
                >
                  <Plus className="w-3.5 h-3.5" />
                </Button>
              </div>

              {onCustomize && (
                <button
                  type="button"
                  onClick={() => onCustomize(item)}
                  className={`w-full text-center text-[10px] ${theme.textMuted} font-semibold hover:underline`}
                >
                  {t.editOptions}
                </button>
              )}
            </div>
          )}
        </div>
      </div>
    </Card>
  );
};
