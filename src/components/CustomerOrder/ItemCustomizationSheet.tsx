import React, { useState, useEffect } from "react";
import {
  Sheet,
  SheetContent,
  SheetHeader,
  SheetTitle,
} from "@/components/ui/sheet";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Separator } from "@/components/ui/separator";
import { Plus, Minus, MessageSquare, Check } from "lucide-react";
import { CustomerMenuItem, isVegItem, isEggItem } from "./MenuItemCard";
import { VenueThemeTokens, resolveVenueTheme } from "./venueTheme";
import {
  GuestLang,
  getGuestTranslations,
  getLocalizedItemText,
} from "./venueI18n";
import type { CartItem } from "@/contexts/CartContext";

interface ItemCustomizationSheetProps {
  item: CustomerMenuItem | null;
  editingCartItem?: CartItem | null;
  isOpen: boolean;
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  onClose: () => void;
  onAddToCart: (
    customizedItem: {
      menuItemId: string;
      variantId?: string;
      variantName?: string;
      name: string;
      price: number;
      quantity: number;
      image?: string;
      modifiers: string[];
      specialInstructions?: string;
    },
    replaceCartItemId?: string,
  ) => void;
}

/**
 * Shows ONLY real menu_item_variants (sizes/prices saved by the restaurant)
 * plus an optional cooking note for the chef. Zero hardcoded add-ons/spice/portions.
 */
export const ItemCustomizationSheet: React.FC<ItemCustomizationSheetProps> = ({
  item,
  editingCartItem,
  isOpen,
  theme: providedTheme,
  lang = "en",
  onClose,
  onAddToCart,
}) => {
  const theme = providedTheme || resolveVenueTheme("classic_amber");
  const t = getGuestTranslations(lang);

  const [quantity, setQuantity] = useState(1);
  const [selectedVariantId, setSelectedVariantId] = useState<string | null>(null);
  const [kitchenNote, setKitchenNote] = useState<string>("");
  const [imgFailed, setImgFailed] = useState(false);

  const variants = (item?.variants || []).filter((v) => v.is_available !== false);

  useEffect(() => {
    if (!isOpen || !item) return;
    setImgFailed(false);
    const activeVariants = (item.variants || []).filter((v) => v.is_available !== false);
    if (editingCartItem) {
      setQuantity(editingCartItem.quantity || 1);
      const matched = editingCartItem.variantId
        ? activeVariants.find((v) => v.id === editingCartItem.variantId)
        : editingCartItem.variantName
          ? activeVariants.find((v) => v.name === editingCartItem.variantName)
          : undefined;
      setSelectedVariantId(matched?.id ?? activeVariants[0]?.id ?? null);
      setKitchenNote(editingCartItem.specialInstructions || "");
    } else {
      setQuantity(1);
      setSelectedVariantId(activeVariants[0]?.id ?? null);
      setKitchenNote("");
    }
  }, [isOpen, item, editingCartItem]);

  if (!item) return null;

  const isVeg = isVegItem(item);
  const isEgg = isEggItem(item);
  const localized = getLocalizedItemText(item, lang);
  const hasVariants = variants.length > 0;
  const activeVariant = hasVariants
    ? variants.find((v) => v.id === selectedVariantId) || variants[0]
    : undefined;

  const unitPrice = activeVariant ? Number(activeVariant.price) : Number(item.price);
  const totalPrice = unitPrice * quantity;
  const hasImage = Boolean(item.image && !imgFailed);

  const handleConfirm = () => {
    onAddToCart(
      {
        menuItemId: item.id,
        variantId: activeVariant?.id,
        variantName: activeVariant?.name,
        name: localized.name,
        price: unitPrice,
        quantity,
        image: item.image,
        modifiers: activeVariant ? [activeVariant.name] : [],
        specialInstructions: kitchenNote.trim() || undefined,
      },
      editingCartItem?.id,
    );
    onClose();
  };

  return (
    <Sheet open={isOpen} onOpenChange={onClose}>
      <SheetContent
        side="bottom"
        className={`max-h-[88vh] flex flex-col rounded-t-3xl border-t p-0 ${theme.surface} ${theme.border} transition-transform duration-300`}
      >
        {/* Pull Handle */}
        <div className="flex justify-center pt-3 pb-1 shrink-0">
          <div className="w-10 h-1.5 bg-current opacity-20 rounded-full" />
        </div>

        <SheetHeader className="sr-only">
          <SheetTitle>{localized.name}</SheetTitle>
        </SheetHeader>

        {/* Scrollable Content */}
        <div className="flex-1 overflow-y-auto">
          <div className="px-5 pt-2 pb-4">
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0 flex-1">
                <div className="flex items-center gap-2 mb-1">
                  <span
                    className={`w-3.5 h-3.5 rounded-[4px] border-2 flex items-center justify-center shrink-0 ${
                      isVeg
                        ? "border-emerald-600"
                        : isEgg
                          ? "border-amber-500"
                          : "border-rose-600"
                    }`}
                  >
                    <span
                      className={`w-1.5 h-1.5 rounded-full ${
                        isVeg
                          ? "bg-emerald-600"
                          : isEgg
                            ? "bg-amber-500"
                            : "bg-rose-600"
                      }`}
                    />
                  </span>
                  <span className={`text-xs font-semibold ${theme.textMuted} uppercase tracking-wider truncate`}>
                    {item.category}
                  </span>
                </div>
                <h3 className={`text-lg font-black ${theme.textPrimary} leading-snug`}>
                  {localized.name}
                </h3>
                {localized.description && (
                  <p className={`text-xs ${theme.textMuted} mt-1 leading-relaxed`}>
                    {localized.description}
                  </p>
                )}
              </div>

              {hasImage && (
                <img
                  src={item.image}
                  alt={localized.name}
                  onError={() => setImgFailed(true)}
                  className={`w-20 h-20 rounded-2xl object-cover border ${theme.border} shadow-sm shrink-0`}
                />
              )}
            </div>
          </div>

          <Separator className={theme.border} />

          <div className="p-5 space-y-5">
            {/* Real Sizes / Variants (only when saved by the restaurant) */}
            {hasVariants ? (
              <div className="space-y-2.5">
                <div className="flex items-center justify-between gap-2">
                  <h4 className={`text-xs font-black uppercase tracking-wider ${theme.textMuted}`}>
                    {t.choosePortion}
                  </h4>
                  <span className="text-[11px] font-bold text-[#ea580c]">
                    {t.selectOne}
                  </span>
                </div>
                <div className="space-y-2">
                  {variants.map((variant) => {
                    const selected = activeVariant?.id === variant.id;
                    return (
                      <button
                        key={variant.id}
                        type="button"
                        onClick={() => setSelectedVariantId(variant.id)}
                        className={`w-full px-3.5 py-3 rounded-2xl border-2 text-xs font-bold flex items-center justify-between gap-3 transition-all ${
                          selected
                            ? "border-[#ea580c] bg-orange-500/10"
                            : `${theme.border} ${theme.surfaceElevated}`
                        }`}
                      >
                        <span className="flex items-center gap-2.5 min-w-0">
                          <span
                            className={`w-4 h-4 rounded-full border-2 flex items-center justify-center shrink-0 ${
                              selected
                                ? "border-[#ea580c] bg-[#ea580c] text-white"
                                : "border-slate-400/60"
                            }`}
                          >
                            {selected && <Check className="w-2.5 h-2.5" />}
                          </span>
                          <span className={`${theme.textPrimary} truncate`}>
                            {variant.name}
                          </span>
                        </span>
                        <span
                          className={`font-black tabular-nums shrink-0 ${
                            selected ? "text-[#ea580c]" : theme.textPrimary
                          }`}
                        >
                          ₹{Number(variant.price).toFixed(2).replace(/\.00$/, "")}
                        </span>
                      </button>
                    );
                  })}
                </div>
              </div>
            ) : (
              <div
                className={`rounded-2xl px-3.5 py-2.5 border ${theme.border} ${theme.surfaceElevated} flex items-center justify-between text-xs`}
              >
                <span className={`font-semibold ${theme.textSecondary}`}>
                  {t.regularSize}
                </span>
                <span className={`font-black tabular-nums ${theme.textPrimary}`}>
                  ₹{Number(item.price).toFixed(2).replace(/\.00$/, "")}
                </span>
              </div>
            )}

            {/* Optional Cooking Note for Chef */}
            <div className="space-y-1.5">
              <label
                className={`text-xs font-black uppercase tracking-wider ${theme.textMuted} flex items-center gap-1.5`}
              >
                <MessageSquare className="w-3.5 h-3.5 text-[#ea580c]" />
                {t.cookingNoteChef}
              </label>
              <Input
                value={kitchenNote}
                onChange={(e) => setKitchenNote(e.target.value)}
                placeholder={t.cookingNotePlaceholder}
                maxLength={150}
                className={`rounded-xl text-xs h-10 ${theme.inputBg}`}
              />
            </div>
          </div>
        </div>

        {/* Sticky Bottom Add Bar */}
        <div
          className={`shrink-0 px-5 pt-3 pb-[calc(1rem+env(safe-area-inset-bottom))] border-t ${theme.border} ${theme.surfaceElevated} flex items-center gap-3`}
        >
          <div
            className={`inline-flex items-center rounded-xl border ${theme.border} ${theme.surface} h-11 shrink-0`}
          >
            <Button
              type="button"
              variant="ghost"
              size="icon"
              className={`h-10 w-9 rounded-xl ${theme.textPrimary}`}
              onClick={() => setQuantity((q) => Math.max(1, q - 1))}
            >
              <Minus className="w-4 h-4" />
            </Button>
            <span className={`font-black text-sm w-6 text-center tabular-nums ${theme.textPrimary}`}>
              {quantity}
            </span>
            <Button
              type="button"
              variant="ghost"
              size="icon"
              className={`h-10 w-9 rounded-xl ${theme.textPrimary}`}
              onClick={() => setQuantity((q) => q + 1)}
            >
              <Plus className="w-4 h-4" />
            </Button>
          </div>

          <Button
            type="button"
            onClick={handleConfirm}
            className="flex-1 h-11 rounded-xl bg-[#ea580c] hover:bg-[#c2410c] text-white font-extrabold text-xs sm:text-sm shadow-md"
            style={{ color: "#ffffff" }}
          >
            {editingCartItem ? t.updateItem : t.addItem} • ₹
            {totalPrice.toFixed(2).replace(/\.00$/, "")}
          </Button>
        </div>
      </SheetContent>
    </Sheet>
  );
};
