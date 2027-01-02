import {
  Sheet,
  SheetContent,
  SheetHeader,
  SheetTitle,
} from "@/components/ui/sheet";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Separator } from "@/components/ui/separator";
import { Textarea } from "@/components/ui/textarea";
import {
  ShoppingCart,
  Plus,
  Minus,
  Trash2,
  X,
  PercentCircle,
  MessageSquare,
  Pencil,
} from "lucide-react";
import { useCart, CartItem } from "@/contexts/CartContext";
import { VenueThemeTokens, resolveVenueTheme } from "./venueTheme";
import { GuestLang, getGuestTranslations } from "./venueI18n";
import type { CustomerMenuItem } from "./MenuItemCard";

interface CartDrawerProps {
  isOpen: boolean;
  onClose: () => void;
  onCheckout: () => void;
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  orderNote?: string;
  onOrderNoteChange?: (note: string) => void;
  onEditCartItem?: (cartItem: CartItem) => void;
  variantItemIds?: Set<string>;
  upsellItems?: CustomerMenuItem[];
  onQuickAddUpsell?: (item: CustomerMenuItem) => void;
}

export const CartDrawer = ({
  isOpen,
  onClose,
  onCheckout,
  theme: providedTheme,
  lang = "en",
  orderNote = "",
  onOrderNoteChange,
  onEditCartItem,
  variantItemIds,
  upsellItems = [],
  onQuickAddUpsell,
}: CartDrawerProps) => {
  const theme = providedTheme || resolveVenueTheme("classic_amber");
  const t = getGuestTranslations(lang);
  const {
    items,
    removeItem,
    updateQuantity,
    clearCart,
    subtotal,
    serviceCharge,
    total,
    itemCount,
  } = useCart();

  const handleCheckout = () => {
    onClose();
    onCheckout();
  };

  return (
    <Sheet open={isOpen} onOpenChange={onClose}>
      <SheetContent
        side="bottom"
        className={`h-[90vh] flex flex-col rounded-t-3xl border-t-4 ${theme.accentBorder} p-0 ${theme.surface} transition-transform duration-300 [&>button]:hidden`}
      >
        {/* Pull Handle */}
        <div className="flex justify-center pt-3 pb-2 shrink-0">
          <div className="w-12 h-1.5 bg-current opacity-20 rounded-full" />
        </div>

        {/* Header */}
        <SheetHeader className="flex-shrink-0 px-5 pb-3">
          <div className="flex items-center justify-between gap-2">
            <SheetTitle className={`flex items-center gap-2.5 text-lg sm:text-xl font-black ${theme.textPrimary}`}>
              <div className={`p-2 ${theme.ctaGradient} rounded-xl shadow-md`}>
                <ShoppingCart className="w-5 h-5" />
              </div>
              <span>{t.yourCart}</span>
              {itemCount > 0 && (
                <Badge className={`${theme.accentSoftBg} ${theme.accentText} border ${theme.accentBorder} font-bold`}>
                  {itemCount}
                </Badge>
              )}
            </SheetTitle>
            <Button
              variant="ghost"
              size="icon"
              onClick={onClose}
              className={`rounded-full ${theme.textPrimary}`}
            >
              <X className="w-5 h-5" />
            </Button>
          </div>
        </SheetHeader>

        {items.length === 0 ? (
          <div className="flex-1 flex items-center justify-center px-6">
            <div className="text-center max-w-sm">
              <div className="text-6xl mb-4">🛒</div>
              <h3 className={`text-lg font-bold ${theme.textPrimary} mb-1`}>
                {t.cartEmptyTitle}
              </h3>
              <p className={`text-xs ${theme.textMuted} mb-6`}>
                {t.cartEmptySubtitle}
              </p>
              <Button
                onClick={onClose}
                className={`${theme.ctaGradient} font-bold rounded-2xl px-6 py-5`}
              >
                {t.browseMenu}
              </Button>
            </div>
          </div>
        ) : (
          <>
            {/* Scrollable Items + Order Note */}
            <div className="flex-1 overflow-y-auto px-5 py-2 space-y-3">
              {items.map((item) => {
                const hasSize =
                  Boolean(item.variantId || item.variantName) ||
                  Boolean(variantItemIds?.has(item.menuItemId));
                return (
                  <div
                    key={item.id}
                    className={`p-3 ${theme.surfaceElevated} rounded-2xl border ${theme.border} shadow-xs space-y-2`}
                  >
                    <div className="flex items-start gap-3">
                      {item.image && (
                        <div className="w-14 h-14 flex-shrink-0 rounded-xl overflow-hidden shadow-xs">
                          <img
                            src={item.image}
                            alt={item.name}
                            className="w-full h-full object-cover"
                            onError={(e) => {
                              (e.currentTarget.parentElement as HTMLElement | null)?.classList.add("hidden");
                            }}
                          />
                        </div>
                      )}

                      <div className="flex-1 min-w-0">
                        <h4 className={`font-bold ${theme.textPrimary} text-sm leading-snug line-clamp-1`}>
                          {item.name}
                          {item.variantName ? (
                            <span className={`font-semibold ${theme.textMuted}`}> ({item.variantName})</span>
                          ) : null}
                        </h4>
                        {item.specialInstructions && (
                          <p className={`text-[11px] ${theme.textMuted} italic mt-0.5 line-clamp-2`}>
                            {t.itemNoteLabel}: {item.specialInstructions}
                          </p>
                        )}
                        <span className="text-[#ea580c] font-extrabold text-sm tabular-nums block mt-0.5">
                          ₹{(item.price * item.quantity).toFixed(2)}
                        </span>
                      </div>

                      <div className={`inline-flex items-center gap-0.5 ${theme.surface} border ${theme.border} rounded-xl shrink-0`}>
                        <Button
                          size="icon"
                          variant="ghost"
                          className={`h-7 w-7 rounded-xl ${theme.textPrimary}`}
                          onClick={() => updateQuantity(item.id, item.quantity - 1)}
                        >
                          <Minus className="w-3.5 h-3.5" />
                        </Button>
                        <span className={`text-xs font-black w-5 text-center tabular-nums ${theme.textPrimary}`}>
                          {item.quantity}
                        </span>
                        <Button
                          size="icon"
                          variant="ghost"
                          className={`h-7 w-7 rounded-xl ${theme.textPrimary}`}
                          onClick={() => updateQuantity(item.id, item.quantity + 1)}
                        >
                          <Plus className="w-3.5 h-3.5" />
                        </Button>
                      </div>
                    </div>

                    <div className="flex items-center gap-4 text-[11px] font-bold">
                      {onEditCartItem && (
                        <button
                          type="button"
                          onClick={() => onEditCartItem(item)}
                          className="inline-flex items-center gap-1 text-[#1d4ed8] dark:text-blue-400 hover:underline whitespace-nowrap"
                        >
                          <Pencil className="w-3 h-3" />
                          <span>{hasSize ? t.editSizeNote : t.addNote}</span>
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => removeItem(item.id)}
                        className="text-rose-500 hover:underline whitespace-nowrap"
                      >
                        {t.removeItem}
                      </button>
                    </div>
                  </div>
                );
              })}

              {/* Complete Your Meal Upsell Strip */}
              {upsellItems.length > 0 && onQuickAddUpsell && (
                <div className="space-y-1.5 pt-1">
                  <p className={`text-[11px] font-extrabold uppercase tracking-wider ${theme.textMuted}`}>
                    {t.completeYourMeal}
                  </p>
                  <div className="flex gap-2 overflow-x-auto scrollbar-hide pb-0.5">
                    {upsellItems.map((u) => (
                      <div
                        key={u.id}
                        className={`min-w-[148px] max-w-[168px] rounded-xl border ${theme.border} ${theme.surfaceElevated} p-2.5 flex items-center justify-between gap-2 shrink-0`}
                      >
                        <div className="min-w-0">
                          <p className={`text-xs font-bold ${theme.textPrimary} truncate`}>
                            {u.name}
                          </p>
                          <p className={`text-[11px] font-black tabular-nums ${theme.textMuted}`}>
                            ₹{Number(u.price).toFixed(2).replace(/\.00$/, "")}
                          </p>
                        </div>
                        <button
                          type="button"
                          onClick={() => onQuickAddUpsell(u)}
                          aria-label={`Add ${u.name}`}
                          className="h-7 w-7 rounded-lg bg-[#ea580c] hover:bg-[#c2410c] text-white font-black text-sm flex items-center justify-center shrink-0"
                          style={{ color: "#ffffff" }}
                        >
                          +
                        </button>
                      </div>
                    ))}
                  </div>
                </div>
              )}

              {/* Order-Level Note */}
              {onOrderNoteChange && (
                <div className={`p-3 rounded-2xl border ${theme.border} ${theme.surfaceElevated} space-y-1.5`}>
                  <label className={`text-[11px] font-extrabold uppercase tracking-wider ${theme.textMuted} flex items-center gap-1.5`}>
                    <MessageSquare className={`w-3.5 h-3.5 ${theme.accentText}`} />
                    {t.orderNoteLabel}
                  </label>
                  <Textarea
                    value={orderNote}
                    onChange={(e) => onOrderNoteChange(e.target.value)}
                    placeholder={t.orderNotePlaceholder}
                    rows={2}
                    maxLength={250}
                    className={`rounded-xl text-xs resize-none ${theme.inputBg}`}
                  />
                </div>
              )}

              {items.length > 1 && (
                <Button
                  variant="outline"
                  size="sm"
                  className="w-full text-rose-500 border-rose-500/30 hover:bg-rose-500/10 rounded-xl font-semibold text-xs"
                  onClick={clearCart}
                >
                  <Trash2 className="w-3.5 h-3.5 mr-1.5" />
                  {t.clearAll}
                </Button>
              )}
            </div>

            {/* Sticky Footer */}
            <div
              className={`flex-shrink-0 space-y-3 px-5 pt-4 pb-[calc(1rem+env(safe-area-inset-bottom))] ${theme.surfaceElevated} border-t ${theme.border}`}
            >
              <div className="space-y-2 text-sm">
                <div className="flex justify-between">
                  <span className={theme.textSecondary}>{t.subtotal}</span>
                  <span className={`font-bold ${theme.textPrimary}`}>
                    ₹{subtotal.toFixed(2)}
                  </span>
                </div>

                {serviceCharge > 0 && (
                  <div className="flex justify-between">
                    <span className={`${theme.textSecondary} flex items-center gap-1.5`}>
                      <PercentCircle className={`w-3.5 h-3.5 ${theme.accentText}`} />
                      {t.serviceCharge}
                    </span>
                    <span className={`font-bold ${theme.textPrimary}`}>
                      ₹{serviceCharge.toFixed(2)}
                    </span>
                  </div>
                )}

                <Separator className={theme.border} />

                <div className="flex justify-between text-base sm:text-lg font-black">
                  <span className={theme.textPrimary}>{t.total}</span>
                  <span className={theme.accentText}>₹{total.toFixed(2)}</span>
                </div>
              </div>

              <Button
                className={`w-full ${theme.ctaGradient} font-extrabold py-6 text-sm sm:text-base rounded-2xl`}
                onClick={handleCheckout}
              >
                <ShoppingCart className="w-4 h-4 mr-2" />
                {t.proceedCheckout}
              </Button>
            </div>
          </>
        )}
      </SheetContent>
    </Sheet>
  );
};
