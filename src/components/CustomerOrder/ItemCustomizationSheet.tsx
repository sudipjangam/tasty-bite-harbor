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
import {
  Plus,
  Minus,
  Check,
  MessageSquare,
} from "lucide-react";
import { CustomerMenuItem, isVegItem } from "./MenuItemCard";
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
  onAddToCart: (customizedItem: {
    menuItemId: string;
    name: string;
    price: number;
    quantity: number;
    image?: string;
    modifiers: string[];
    specialInstructions?: string;
  }, replaceCartItemId?: string) => void;
}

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
  const [portion, setPortion] = useState<string>("Regular");
  const [spiceLevel, setSpiceLevel] = useState<string>("Medium");
  const [selectedAddons, setSelectedAddons] = useState<string[]>([]);
  const [kitchenNote, setKitchenNote] = useState<string>("");

  useEffect(() => {
    if (!isOpen) return;
    if (editingCartItem) {
      setQuantity(editingCartItem.quantity || 1);
      const mods = editingCartItem.modifiers || [];
      const portionMod = mods.find((m) => m.startsWith("Portion: "));
      setPortion(portionMod ? portionMod.replace("Portion: ", "") : "Regular");
      const spiceMod = mods.find((m) => m.startsWith("Spice: "));
      setSpiceLevel(spiceMod ? spiceMod.replace("Spice: ", "") : "Medium");
      setSelectedAddons(
        mods.filter((m) => m.startsWith("+ ")).map((m) => m.replace("+ ", "")),
      );
      setKitchenNote(editingCartItem.specialInstructions || "");
    } else {
      setQuantity(1);
      setPortion("Regular");
      setSpiceLevel("Medium");
      setSelectedAddons([]);
      setKitchenNote("");
    }
  }, [isOpen, item, editingCartItem]);

  if (!item) return null;

  const isVeg = isVegItem(item);
  const localized = getLocalizedItemText(item, lang);

  const isBeverageOrDessert =
    item.category?.toLowerCase().includes("beverage") ||
    item.category?.toLowerCase().includes("drink") ||
    item.category?.toLowerCase().includes("dessert") ||
    item.category?.toLowerCase().includes("sweet");

  const portionOptions = isBeverageOrDessert
    ? [{ label: "Regular", extraPrice: 0 }]
    : [
        { label: "Regular", extraPrice: 0 },
        { label: "Full / Large", extraPrice: Math.round(item.price * 0.4) },
      ];

  const spiceOptions = [
    { label: "Mild", icon: "🌱" },
    { label: "Medium", icon: "🌶️" },
    { label: "Spicy", icon: "🔥" },
  ];

  const addonOptions = [
    { label: "Extra Cheese", price: 40 },
    { label: "Extra Garlic Dip", price: 25 },
    { label: "Peri Peri Seasoning", price: 20 },
    { label: "Extra Butter", price: 20 },
  ];

  const currentPortionExtra =
    portionOptions.find((p) => p.label === portion)?.extraPrice || 0;

  const addonsTotal = selectedAddons.reduce((sum, addonLabel) => {
    const found = addonOptions.find((a) => a.label === addonLabel);
    return sum + (found?.price || 0);
  }, 0);

  const unitPrice = item.price + currentPortionExtra + addonsTotal;
  const totalPrice = unitPrice * quantity;

  const toggleAddon = (addonLabel: string) => {
    setSelectedAddons((prev) =>
      prev.includes(addonLabel)
        ? prev.filter((a) => a !== addonLabel)
        : [...prev, addonLabel],
    );
  };

  const handleConfirm = () => {
    const modifiers: string[] = [];
    if (portion !== "Regular") modifiers.push(`Portion: ${portion}`);
    if (spiceLevel) modifiers.push(`Spice: ${spiceLevel}`);
    selectedAddons.forEach((a) => modifiers.push(`+ ${a}`));

    onAddToCart(
      {
        menuItemId: item.id,
        name: `${localized.name}${portion !== "Regular" ? ` (${portion})` : ""}`,
        price: unitPrice,
        quantity,
        image: item.image,
        modifiers,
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
        className={`max-h-[90vh] flex flex-col rounded-t-3xl border-t p-0 ${theme.surface} ${theme.border} transition-transform duration-300`}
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
          {/* Item Header Banner */}
          <div className="p-5 pb-3">
            <div className="flex items-start justify-between gap-3">
              <div className="min-w-0">
                <div className="flex items-center gap-2 mb-1">
                  <span
                    className={`w-3.5 h-3.5 rounded-sm border-2 flex items-center justify-center ${
                      isVeg ? "border-emerald-600" : "border-rose-600"
                    }`}
                  >
                    <span
                      className={`w-1.5 h-1.5 rounded-full ${
                        isVeg ? "bg-emerald-600" : "bg-rose-600"
                      }`}
                    />
                  </span>
                  <span className={`text-xs font-semibold ${theme.textMuted} uppercase tracking-wider`}>
                    {item.category}
                  </span>
                </div>
                <h3 className={`text-lg font-black ${theme.textPrimary}`}>
                  {localized.name}
                </h3>
                <p className={`text-sm font-bold ${theme.accentText} mt-0.5`}>
                  ₹{unitPrice}
                </p>
              </div>

              {item.image && (
                <img
                  src={item.image}
                  alt={localized.name}
                  className={`w-20 h-20 rounded-2xl object-cover border ${theme.border} shadow-sm shrink-0`}
                />
              )}
            </div>

            {localized.description && (
              <p className={`text-xs ${theme.textMuted} mt-2 line-clamp-2`}>
                {localized.description}
              </p>
            )}
          </div>

          <Separator className={theme.border} />

          <div className="p-5 space-y-5">
            {/* Portion Size */}
            <div>
              <h4 className={`text-xs font-black uppercase tracking-wider ${theme.textMuted} mb-2`}>
                {t.choosePortion}
              </h4>
              <div className="grid grid-cols-2 gap-2">
                {portionOptions.map((opt) => {
                  const selected = portion === opt.label;
                  return (
                    <button
                      key={opt.label}
                      type="button"
                      onClick={() => setPortion(opt.label)}
                      className={`p-3 rounded-2xl border text-xs font-bold flex items-center justify-between transition-all ${
                        selected
                          ? `${theme.accentBorder} ${theme.accentSoftBg} ${theme.textPrimary} ring-2 ring-current/15`
                          : `${theme.border} ${theme.surfaceElevated} ${theme.textSecondary}`
                      }`}
                    >
                      <span>{opt.label}</span>
                      {opt.extraPrice > 0 ? (
                        <span className={`text-[11px] font-semibold ${theme.textMuted}`}>
                          +₹{opt.extraPrice}
                        </span>
                      ) : (
                        <span className="text-[11px] text-emerald-500 font-semibold">
                          {t.base}
                        </span>
                      )}
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Spice Level */}
            <div>
              <h4 className={`text-xs font-black uppercase tracking-wider ${theme.textMuted} mb-2`}>
                {t.spiceLevel}
              </h4>
              <div className="grid grid-cols-3 gap-2">
                {spiceOptions.map((opt) => {
                  const selected = spiceLevel === opt.label;
                  return (
                    <button
                      key={opt.label}
                      type="button"
                      onClick={() => setSpiceLevel(opt.label)}
                      className={`p-2.5 rounded-2xl border text-xs font-bold flex items-center justify-center gap-1.5 transition-all ${
                        selected
                          ? `${theme.accentBorder} ${theme.accentSoftBg} ${theme.textPrimary}`
                          : `${theme.border} ${theme.surfaceElevated} ${theme.textSecondary}`
                      }`}
                    >
                      <span>{opt.icon}</span>
                      <span>{opt.label}</span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Addons */}
            <div>
              <h4 className={`text-xs font-black uppercase tracking-wider ${theme.textMuted} mb-2`}>
                {t.addonsExtras}
              </h4>
              <div className="space-y-2">
                {addonOptions.map((addon) => {
                  const isChecked = selectedAddons.includes(addon.label);
                  return (
                    <button
                      key={addon.label}
                      type="button"
                      onClick={() => toggleAddon(addon.label)}
                      className={`w-full p-3 rounded-2xl border text-xs font-semibold flex items-center justify-between transition-all ${
                        isChecked
                          ? `${theme.accentBorder} ${theme.accentSoftBg} ${theme.textPrimary}`
                          : `${theme.border} ${theme.surfaceElevated} ${theme.textSecondary}`
                      }`}
                    >
                      <div className="flex items-center gap-2.5">
                        <div
                          className={`w-4 h-4 rounded-md border flex items-center justify-center ${
                            isChecked
                              ? `${theme.accentBg} border-transparent`
                              : theme.border
                          }`}
                        >
                          {isChecked && <Check className="w-3 h-3 stroke-[3]" />}
                        </div>
                        <span>{addon.label}</span>
                      </div>
                      <span className={`${theme.textMuted} font-bold`}>
                        +₹{addon.price}
                      </span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Item-level Cooking Instructions */}
            <div>
              <div className={`flex items-center gap-1.5 text-xs font-black uppercase tracking-wider ${theme.textMuted} mb-1.5`}>
                <MessageSquare className={`w-3.5 h-3.5 ${theme.accentText}`} />
                <span>{t.cookingNoteChef}</span>
              </div>
              <Input
                type="text"
                placeholder={t.cookingNotePlaceholder}
                value={kitchenNote}
                onChange={(e) => setKitchenNote(e.target.value)}
                className={`rounded-2xl text-xs h-10 ${theme.inputBg}`}
                maxLength={100}
              />
            </div>
          </div>
        </div>

        {/* Sticky Bottom Actions with Safe Area */}
        <div
          className={`p-4 pb-[calc(1rem+env(safe-area-inset-bottom))] ${theme.surfaceElevated} border-t ${theme.border} flex items-center justify-between gap-4 shrink-0`}
        >
          <div className={`flex items-center gap-2.5 ${theme.surface} border ${theme.border} rounded-2xl p-1 shadow-sm`}>
            <Button
              size="icon"
              variant="ghost"
              disabled={quantity <= 1}
              onClick={() => setQuantity((q) => Math.max(1, q - 1))}
              className={`h-8 w-8 rounded-xl ${theme.textPrimary}`}
            >
              <Minus className="w-3.5 h-3.5" />
            </Button>
            <span className={`font-black text-sm w-5 text-center ${theme.textPrimary}`}>
              {quantity}
            </span>
            <Button
              size="icon"
              variant="ghost"
              onClick={() => setQuantity((q) => q + 1)}
              className={`h-8 w-8 rounded-xl ${theme.textPrimary}`}
            >
              <Plus className="w-3.5 h-3.5" />
            </Button>
          </div>

          <Button
            onClick={handleConfirm}
            className={`flex-1 ${theme.ctaGradient} font-extrabold py-5 rounded-2xl text-xs flex items-center justify-between px-5`}
          >
            <span>{editingCartItem ? t.updateItem : t.addItem}</span>
            <span>₹{totalPrice}</span>
          </Button>
        </div>
      </SheetContent>
    </Sheet>
  );
};
