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

interface CartDrawerProps {
  isOpen: boolean;
  onClose: () => void;
  onCheckout: () => void;
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  orderNote?: string;
  onOrderNoteChange?: (note: string) => void;
  onEditCartItem?: (cartItem: CartItem) => void;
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
              {items.map((item) => (
                <div
                  key={item.id}
                  className={`flex gap-3 p-3 ${theme.surfaceElevated} rounded-2xl border ${theme.border} shadow-xs`}
                >
                  {item.image ? (
                    <div className="w-16 h-16 flex-shrink-0 rounded-xl overflow-hidden shadow-xs">
                      <img
                        src={item.image}
                        alt={item.name}
                        className="w-full h-full object-cover"
                      />
                    </div>
                  ) : (
                    <div
                      className={`w-16 h-16 flex-shrink-0 rounded-xl ${theme.surfaceMuted} flex items-center justify-center`}
                    >
                      <span className="text-xl">🍽️</span>
                    </div>
                  )}

                  <div className="flex-1 min-w-0">
                    <h4 className={`font-bold ${theme.textPrimary} text-sm leading-snug line-clamp-1`}>
                      {item.name}
                    </h4>
                    {item.modifiers && item.modifiers.length > 0 && (
                      <div className="flex flex-wrap gap-1 my-1">
                        {item.modifiers.map((mod, mi) => (
                          <span
                            key={mi}
                            className={`text-[10px] ${theme.accentSoftBg} ${theme.accentText} px-1.5 py-0.5 rounded-md font-semibold`}
                          >
                            {mod}
                          </span>
                        ))}
                      </div>
                    )}
                    {item.specialInstructions && (
                      <p className={`text-[11px] ${theme.textMuted} italic mb-1 line-clamp-2`}>
                        {t.itemNoteLabel}: {item.specialInstructions}
                      </p>
                    )}
                    <div className="flex items-center gap-2 mt-1">
                      <span className={`${theme.accentText} font-extrabold text-sm`}>
                        ₹{(item.price * item.quantity).toFixed(2)}
                      </span>
                      {onEditCartItem && (
                        <button
                          type="button"
                          onClick={() => onEditCartItem(item)}
                          className={`inline-flex items-center gap-1 text-[10px] font-bold ${theme.textMuted} hover:underline`}
                        >
                          <Pencil className="w-2.5 h-2.5" />
                          {t.editOptions}
                        </button>
                      )}
                    </div>
                  </div>

                  <div className="flex flex-col items-end justify-between gap-2 shrink-0">
                    <div className={`flex items-center gap-1 ${theme.surface} border ${theme.border} rounded-full`}>
                      <Button
                        size="icon"
                        variant="ghost"
                        className={`h-7 w-7 rounded-full ${theme.textPrimary}`}
                        onClick={() => updateQuantity(item.id, item.quantity - 1)}
                      >
                        <Minus className="w-3.5 h-3.5" />
                      </Button>
                      <span className={`text-xs font-black w-5 text-center ${theme.textPrimary}`}>
                        {item.quantity}
                      </span>
                      <Button
                        size="icon"
                        variant="ghost"
                        className={`h-7 w-7 rounded-full ${theme.textPrimary}`}
                        onClick={() => updateQuantity(item.id, item.quantity + 1)}
                      >
                        <Plus className="w-3.5 h-3.5" />
                      </Button>
                    </div>

                    <Button
                      size="icon"
                      variant="ghost"
                      className="h-7 w-7 text-rose-500 hover:bg-rose-500/10 rounded-full"
                      onClick={() => removeItem(item.id)}
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                    </Button>
                  </div>
                </div>
              ))}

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
