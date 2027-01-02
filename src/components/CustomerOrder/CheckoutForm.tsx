import { useState, useEffect } from "react";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
import { Separator } from "@/components/ui/separator";
import { Alert, AlertDescription } from "@/components/ui/alert";
import {
  ArrowLeft,
  User,
  Phone,
  MessageSquare,
  Loader2,
  AlertCircle,
  CheckCircle2,
  MapPin,
} from "lucide-react";
import { useCart } from "@/contexts/CartContext";
import {
  validateName,
  validatePhone,
  handlePhoneInput,
} from "@/utils/formValidation";
import { VenueThemeTokens, resolveVenueTheme } from "./venueTheme";
import { GuestLang, getGuestTranslations } from "./venueI18n";
import { formatEntityLabel } from "./entityLabel";

interface CustomerInfo {
  name: string;
  phone: string;
  specialInstructions?: string;
  paymentPreference?: "room_bill" | "upi";
}

interface CheckoutFormProps {
  orderData: any;
  onBack: () => void;
  onSubmit: (customerInfo: CustomerInfo) => Promise<void>;
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  initialOrderNote?: string;
  initialCustomerName?: string;
  initialCustomerPhone?: string;
  onOrderNoteChange?: (note: string) => void;
}

export const CheckoutForm = ({
  orderData,
  onBack,
  onSubmit,
  theme: providedTheme,
  lang = "en",
  initialOrderNote = "",
  initialCustomerName = "",
  initialCustomerPhone = "",
  onOrderNoteChange,
}: CheckoutFormProps) => {
  const theme = providedTheme || resolveVenueTheme("classic_amber");
  const t = getGuestTranslations(lang);
  const { items, subtotal, serviceCharge, total } = useCart();
  const isRoom = orderData.entityType === "room";
  const entityLabel = formatEntityLabel(orderData.entityType, orderData.entityName, t.room, t.table);

  const [customerInfo, setCustomerInfo] = useState<CustomerInfo>({
    name: initialCustomerName,
    phone: initialCustomerPhone,
    specialInstructions: initialOrderNote,
    paymentPreference: isRoom ? "room_bill" : "upi",
  });
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [fieldErrors, setFieldErrors] = useState<{
    name?: string;
    phone?: string;
  }>({});

  useEffect(() => {
    setCustomerInfo((prev) => ({
      ...prev,
      specialInstructions: initialOrderNote,
    }));
  }, [initialOrderNote]);

  const validateForm = (): boolean => {
    const errors: { name?: string; phone?: string } = {};

    const nameValidation = validateName(customerInfo.name, true, 2);
    if (!nameValidation.isValid) {
      errors.name = nameValidation.error;
    }

    const phoneValidation = validatePhone(customerInfo.phone, true);
    if (!phoneValidation.isValid) {
      errors.phone = phoneValidation.error;
    }

    setFieldErrors(errors);
    return Object.keys(errors).length === 0;
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);

    if (!validateForm()) {
      return;
    }

    setIsSubmitting(true);
    try {
      await onSubmit(customerInfo);
    } catch (err: any) {
      setError(err.message || "Failed to submit order. Please try again.");
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <div className="space-y-4 pb-[calc(2rem+env(safe-area-inset-bottom))]">
      {/* Header */}
      <div className="flex items-center gap-3">
        <Button
          variant="ghost"
          size="icon"
          onClick={onBack}
          disabled={isSubmitting}
          className={`rounded-2xl ${theme.textPrimary}`}
        >
          <ArrowLeft className="w-5 h-5" />
        </Button>
        <h1 className={`text-xl font-black ${theme.textPrimary}`}>{t.checkout}</h1>
      </div>

      {/* Order Location Info */}
      <Card className={`border ${theme.accentBorder} ${theme.surface} rounded-3xl shadow-sm`}>
        <CardHeader className="pb-2">
          <CardTitle className={`text-sm font-bold flex items-center gap-2 ${theme.textPrimary}`}>
            <div className={`p-2 ${theme.ctaGradient} rounded-xl`}>
              <MapPin className="w-4 h-4" />
            </div>
            {t.orderLocation}
          </CardTitle>
        </CardHeader>
        <CardContent className="text-sm">
          <div className={`${theme.surfaceElevated} rounded-2xl p-3.5 border ${theme.border} flex items-center justify-between`}>
            <span className={`${theme.textSecondary} font-medium`}>
              {isRoom ? t.deliverTo : t.servingAt}
            </span>
            <span className={`text-xl font-black ${theme.accentText}`}>
              {entityLabel}
            </span>
          </div>
        </CardContent>
      </Card>

      {/* Hotel Room Payment Preference (default: Add to Room Bill!) */}
      {isRoom && (
        <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm`}>
          <CardHeader className="pb-2">
            <CardTitle className={`text-sm font-bold ${theme.textPrimary}`}>
              {t.paymentOptionTitle}
            </CardTitle>
          </CardHeader>
          <CardContent className="space-y-2">
            <button
              type="button"
              onClick={() => setCustomerInfo((p) => ({ ...p, paymentPreference: "room_bill" }))}
              className={`w-full text-left p-3 rounded-2xl border-2 transition-all ${
                customerInfo.paymentPreference === "room_bill"
                  ? "border-[#0f2547] bg-blue-500/10"
                  : `${theme.border} ${theme.surfaceElevated}`
              }`}
            >
              <div className="flex items-center justify-between gap-2">
                <span className={`text-xs font-black ${theme.textPrimary}`}>
                  {t.addToRoomBillTitle}
                </span>
                <span className="px-2 py-0.5 rounded-full bg-emerald-600 text-white text-[10px] font-bold shrink-0">
                  {t.recommended}
                </span>
              </div>
              <p className={`text-[11px] ${theme.textMuted} mt-0.5`}>
                {entityLabel} • {t.addToRoomBillDesc}
              </p>
            </button>
            <button
              type="button"
              onClick={() => setCustomerInfo((p) => ({ ...p, paymentPreference: "upi" }))}
              className={`w-full text-left p-3 rounded-2xl border-2 transition-all ${
                customerInfo.paymentPreference === "upi"
                  ? "border-[#ea580c] bg-orange-500/10"
                  : `${theme.border} ${theme.surfaceElevated}`
              }`}
            >
              <span className={`text-xs font-black ${theme.textPrimary}`}>
                {t.payNowUpiTitle}
              </span>
              <p className={`text-[11px] ${theme.textMuted} mt-0.5`}>
                {t.payNowUpiDesc}
              </p>
            </button>
          </CardContent>
        </Card>
      )}

      {/* Customer Information Form */}
      <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm`}>
        <CardHeader className="pb-2">
          <CardTitle className={`text-sm font-bold ${theme.textPrimary}`}>
            {t.yourInfo}
          </CardTitle>
        </CardHeader>
        <CardContent>
          <form onSubmit={handleSubmit} className="space-y-4">
            <div className="space-y-1.5">
              <Label htmlFor="name" className={`text-xs font-bold ${theme.textSecondary}`}>
                <User className="w-3.5 h-3.5 inline mr-1.5" />
                {t.nameLabel}
              </Label>
              <Input
                id="name"
                type="text"
                placeholder={t.namePlaceholder}
                value={customerInfo.name}
                onChange={(e) => {
                  setCustomerInfo({ ...customerInfo, name: e.target.value });
                  if (fieldErrors.name) {
                    setFieldErrors({ ...fieldErrors, name: undefined });
                  }
                }}
                onBlur={() => {
                  const validation = validateName(customerInfo.name, true, 2);
                  if (!validation.isValid) {
                    setFieldErrors({ ...fieldErrors, name: validation.error });
                  }
                }}
                disabled={isSubmitting}
                required
                className={`rounded-xl h-10 text-xs ${theme.inputBg} ${
                  fieldErrors.name ? "border-rose-500" : ""
                }`}
              />
              {fieldErrors.name && (
                <p className="text-xs text-rose-500 flex items-center gap-1">
                  <AlertCircle className="h-3 w-3" />
                  {fieldErrors.name}
                </p>
              )}
            </div>

            <div className="space-y-1.5">
              <Label htmlFor="phone" className={`text-xs font-bold ${theme.textSecondary}`}>
                <Phone className="w-3.5 h-3.5 inline mr-1.5" />
                {t.phoneLabel}
              </Label>
              <Input
                id="phone"
                type="tel"
                placeholder={t.phonePlaceholder}
                value={customerInfo.phone}
                onChange={(e) => {
                  const sanitized = handlePhoneInput(e.target.value);
                  setCustomerInfo({ ...customerInfo, phone: sanitized });
                  if (fieldErrors.phone) {
                    setFieldErrors({ ...fieldErrors, phone: undefined });
                  }
                }}
                onBlur={() => {
                  const validation = validatePhone(customerInfo.phone, true);
                  if (!validation.isValid) {
                    setFieldErrors({ ...fieldErrors, phone: validation.error });
                  }
                }}
                disabled={isSubmitting}
                required
                maxLength={10}
                className={`rounded-xl h-10 text-xs ${theme.inputBg} ${
                  fieldErrors.phone ? "border-rose-500" : ""
                }`}
              />
              {fieldErrors.phone ? (
                <p className="text-xs text-rose-500 flex items-center gap-1">
                  <AlertCircle className="h-3 w-3" />
                  {fieldErrors.phone}
                </p>
              ) : (
                <p className={`text-[11px] ${theme.textMuted}`}>
                  {t.phoneUpdatesHint}
                </p>
              )}
            </div>

            <div className="space-y-1.5">
              <Label htmlFor="instructions" className={`text-xs font-bold ${theme.textSecondary}`}>
                <MessageSquare className="w-3.5 h-3.5 inline mr-1.5" />
                {t.specialInstructions}
              </Label>
              <Textarea
                id="instructions"
                placeholder={t.specialInstructionsPlaceholder}
                value={customerInfo.specialInstructions}
                onChange={(e) => {
                  const val = e.target.value;
                  setCustomerInfo({
                    ...customerInfo,
                    specialInstructions: val,
                  });
                  onOrderNoteChange?.(val);
                }}
                disabled={isSubmitting}
                rows={3}
                className={`rounded-xl text-xs ${theme.inputBg}`}
              />
            </div>

            {error && (
              <Alert variant="destructive" className="rounded-2xl">
                <AlertDescription className="text-xs">{error}</AlertDescription>
              </Alert>
            )}
          </form>
        </CardContent>
      </Card>

      {/* Order Summary */}
      <Card className={`${theme.surface} border ${theme.border} rounded-3xl shadow-sm`}>
        <CardHeader className="pb-2">
          <CardTitle className={`text-sm font-bold ${theme.textPrimary}`}>
            {t.orderSummary}
          </CardTitle>
        </CardHeader>
        <CardContent className="space-y-3">
          <div className="space-y-2">
            {items.map((item) => (
              <div key={item.id} className="space-y-0.5 text-xs">
                <div className="flex justify-between gap-2">
                  <span className={`${theme.textSecondary} font-medium`}>
                    {item.quantity}x {item.name}
                  </span>
                  <span className={`font-bold ${theme.textPrimary} shrink-0`}>
                    ₹{(item.price * item.quantity).toFixed(2)}
                  </span>
                </div>
                {item.specialInstructions && (
                  <p className={`text-[11px] italic ${theme.textMuted}`}>
                    {t.itemNoteLabel}: {item.specialInstructions}
                  </p>
                )}
              </div>
            ))}
          </div>

          <Separator className={theme.border} />

          <div className="space-y-1.5 text-xs">
            <div className="flex justify-between">
              <span className={theme.textSecondary}>{t.subtotal}</span>
              <span className={`font-bold ${theme.textPrimary}`}>₹{subtotal.toFixed(2)}</span>
            </div>
            {serviceCharge > 0 && (
              <div className="flex justify-between">
                <span className={theme.textSecondary}>{t.serviceCharge}</span>
                <span className={`font-bold ${theme.textPrimary}`}>₹{serviceCharge.toFixed(2)}</span>
              </div>
            )}
            <Separator className={theme.border} />
            <div className="flex justify-between text-base font-black pt-1">
              <span className={theme.textPrimary}>{t.totalAmount}</span>
              <span className={theme.accentText}>₹{total.toFixed(2)}</span>
            </div>
          </div>
        </CardContent>
      </Card>

      {/* Staff Approval Notice */}
      <Alert className={`rounded-2xl ${theme.surfaceElevated} border ${theme.accentBorder}`}>
        <CheckCircle2 className={`w-4 h-4 ${theme.accentText}`} />
        <AlertDescription className={`text-xs ${theme.textSecondary}`}>
          {isRoom ? t.roomApprovalNotice : t.payNoticeApproval}
        </AlertDescription>
      </Alert>

      {/* Submit Button */}
      <Button
        className={`w-full ${theme.ctaGradient} font-extrabold py-6 rounded-2xl text-sm`}
        onClick={handleSubmit}
        disabled={isSubmitting}
      >
        {isSubmitting ? (
          <>
            <Loader2 className="w-4 h-4 mr-2 animate-spin" />
            {t.processing}
          </>
        ) : (
          <>
            <CheckCircle2 className="w-4 h-4 mr-2" />
            {isRoom && customerInfo.paymentPreference === "room_bill"
              ? `${t.placeOrderRoomBill} (₹${total.toFixed(2)})`
              : `${t.placeOrder} (₹${total.toFixed(2)})`}
          </>
        )}
      </Button>
    </div>
  );
};
