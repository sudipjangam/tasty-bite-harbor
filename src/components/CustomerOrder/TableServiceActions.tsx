import React, { useState } from "react";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
} from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
import { Badge } from "@/components/ui/badge";
import {
  BellRing,
  Receipt,
  Droplet,
  UtensilsCrossed,
  Sparkles,
  HelpCircle,
  CreditCard,
  Banknote,
  QrCode,
  CheckCircle2,
  Loader2,
} from "lucide-react";
import { supabase } from "@/integrations/supabase/client";
import { VenueThemeTokens, resolveVenueTheme } from "./venueTheme";
import { GuestLang, getGuestTranslations } from "./venueI18n";
import { formatEntityLabel } from "./entityLabel";

interface TableServiceActionsProps {
  restaurantId: string;
  tableName: string;
  entityType?: "table" | "room";
  entityId?: string;
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  isCallWaiterOpen: boolean;
  onCallWaiterClose: () => void;
  isRequestBillOpen: boolean;
  onRequestBillClose: () => void;
}

export const TableServiceActions: React.FC<TableServiceActionsProps> = ({
  restaurantId,
  tableName,
  entityType = "table",
  entityId,
  theme: providedTheme,
  lang = "en",
  isCallWaiterOpen,
  onCallWaiterClose,
  isRequestBillOpen,
  onRequestBillClose,
}) => {
  const theme = providedTheme || resolveVenueTheme("classic_amber");
  const t = getGuestTranslations(lang);

  const [selectedReason, setSelectedReason] = useState<string>("Water");
  const [customNote, setCustomNote] = useState<string>("");
  const [selectedPayment, setSelectedPayment] = useState<string>("UPI");
  const [submitting, setSubmitting] = useState(false);
  const [submittedType, setSubmittedType] = useState<"waiter" | "bill" | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  const isRoom = entityType === "room";
  const entityLabel = formatEntityLabel(entityType, tableName);

  const waiterOptions = isRoom
    ? [
        { label: "Drinking Water", icon: Droplet, key: "Water" },
        { label: "Extra Towels", icon: Sparkles, key: "Extra Towels" },
        { label: "Clean My Room", icon: UtensilsCrossed, key: "Clean Room" },
        { label: "Call Reception", icon: HelpCircle, key: "Reception" },
      ]
    : [
        { label: "Need Drinking Water", icon: Droplet, key: "Water" },
        { label: "Extra Cutlery / Plates", icon: UtensilsCrossed, key: "Cutlery" },
        { label: "Clean / Clear Table", icon: Sparkles, key: "Clean Table" },
        { label: "Call Server / Help", icon: HelpCircle, key: "Assistance" },
      ];

  const paymentOptions = [
    { label: "Pay via UPI / Online", icon: QrCode, key: "UPI" },
    { label: "Pay by Cash", icon: Banknote, key: "Cash" },
    { label: "Card / POS Machine", icon: CreditCard, key: "Card" },
  ];

  const handleSendWaiterCall = async () => {
    setSubmitting(true);
    try {
      const message = customNote
        ? `${selectedReason}: ${customNote}`
        : selectedReason;

      const { error: insertError } = await supabase.from("owner_notifications").insert({
        restaurant_id: restaurantId,
        title: `🔔 ${isRoom ? "Room Service" : "Call Waiter"} • ${entityLabel}`,
        message: `${entityLabel} requested: ${message}`,
        type: "table_call_waiter",
        staff_name: `Guest (${entityLabel})`,
        reference_id: entityId || null,
        action_url: isRoom ? "/rooms" : "/tables",
      });

      if (insertError) throw insertError;

      setErrorMessage(null);
      setSubmittedType("waiter");
      setTimeout(() => {
        setSubmittedType(null);
        onCallWaiterClose();
        setCustomNote("");
      }, 2000);
    } catch (err: any) {
      console.error("Failed to notify staff:", err);
      setErrorMessage(err.message || "Failed to notify staff. Please alert your server directly.");
    } finally {
      setSubmitting(false);
    }
  };

  const handleSendBillRequest = async () => {
    setSubmitting(true);
    try {
      const { error: insertError } = await supabase.from("owner_notifications").insert({
        restaurant_id: restaurantId,
        title: `🧾 Bill Requested • ${entityLabel}`,
        message: `${entityLabel} requested bill via ${selectedPayment}`,
        type: "table_request_bill",
        staff_name: `Guest (${entityLabel})`,
        reference_id: entityId || null,
        action_url: isRoom ? "/rooms" : "/tables",
      });

      if (insertError) throw insertError;

      setErrorMessage(null);
      setSubmittedType("bill");
      setTimeout(() => {
        setSubmittedType(null);
        onRequestBillClose();
      }, 2000);
    } catch (err: any) {
      console.error("Failed to notify bill request:", err);
      setErrorMessage(err.message || "Failed to request bill. Please alert your server directly.");
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <>
      <Dialog open={isCallWaiterOpen} onOpenChange={onCallWaiterClose}>
        <DialogContent className={`max-w-sm rounded-3xl p-6 ${theme.surface} border ${theme.border} shadow-2xl`}>
          <DialogHeader>
            <div className="flex items-center gap-2 mb-1">
              <div className={`w-8 h-8 rounded-xl ${theme.accentSoftBg} flex items-center justify-center ${theme.accentText}`}>
                <BellRing className="w-4 h-4" />
              </div>
              <DialogTitle className={`text-lg font-bold ${theme.textPrimary}`}>
                {isRoom ? t.roomServiceLabel : t.callWaiter}
              </DialogTitle>
            </div>
            <DialogDescription className={`text-xs ${theme.textMuted}`}>
              Select what you need for {entityLabel}. Staff will be notified immediately.
            </DialogDescription>
          </DialogHeader>

          {submittedType === "waiter" ? (
            <div className="py-8 text-center space-y-2">
              <CheckCircle2 className="w-12 h-12 text-emerald-500 mx-auto animate-bounce" />
              <h4 className={`font-bold ${theme.textPrimary}`}>
                {isRoom ? "Request Sent!" : "Waiter Called!"}
              </h4>
              <p className={`text-xs ${theme.textMuted}`}>
                Staff has been alerted and will arrive at your {isRoom ? "room" : "table"} shortly.
              </p>
            </div>
          ) : (
            <div className="space-y-4 pt-2">
              <div className="grid grid-cols-2 gap-2">
                {waiterOptions.map((opt) => {
                  const Icon = opt.icon;
                  const isSelected = selectedReason === opt.key;
                  return (
                    <button
                      key={opt.key}
                      type="button"
                      onClick={() => setSelectedReason(opt.key)}
                      className={`p-3 rounded-2xl border text-left text-xs font-semibold flex flex-col gap-2 transition-all ${
                        isSelected
                          ? `${theme.accentBorder} ${theme.accentSoftBg} ${theme.textPrimary}`
                          : `${theme.border} ${theme.surfaceElevated} ${theme.textSecondary}`
                      }`}
                    >
                      <Icon className={`w-4 h-4 ${isSelected ? theme.accentText : theme.textMuted}`} />
                      <span>{opt.label}</span>
                    </button>
                  );
                })}
              </div>

              <div>
                <label className={`text-[11px] font-bold ${theme.textMuted} mb-1 block`}>
                  Add Note (Optional)
                </label>
                <Textarea
                  placeholder="e.g. Extra ice, warm water, extra tissues..."
                  value={customNote}
                  onChange={(e) => setCustomNote(e.target.value)}
                  className={`rounded-xl text-xs resize-none h-18 ${theme.inputBg}`}
                  maxLength={100}
                />
              </div>

              {errorMessage && (
                <div className="p-3 rounded-2xl bg-rose-500/10 border border-rose-500/30 text-rose-500 text-xs font-semibold">
                  {errorMessage}
                </div>
              )}

              <Button
                onClick={handleSendWaiterCall}
                disabled={submitting}
                className={`w-full ${theme.ctaGradient} font-bold py-5 rounded-2xl text-xs`}
              >
                {submitting ? (
                  <Loader2 className="w-4 h-4 animate-spin" />
                ) : (
                  <>
                    <BellRing className="w-3.5 h-3.5 mr-2" />
                    {t.callWaiter} ({tableName})
                  </>
                )}
              </Button>
            </div>
          )}
        </DialogContent>
      </Dialog>

      <Dialog open={isRequestBillOpen} onOpenChange={onRequestBillClose}>
        <DialogContent className={`max-w-sm rounded-3xl p-6 ${theme.surface} border ${theme.border} shadow-2xl`}>
          <DialogHeader>
            <div className="flex items-center gap-2 mb-1">
              <div className="w-8 h-8 rounded-xl bg-emerald-500/10 flex items-center justify-center text-emerald-500">
                <Receipt className="w-4 h-4" />
              </div>
              <DialogTitle className={`text-lg font-bold ${theme.textPrimary}`}>
                Request Bill
              </DialogTitle>
            </div>
            <DialogDescription className={`text-xs ${theme.textMuted}`}>
              Ready to wrap up? Choose your preferred payment method.
            </DialogDescription>
          </DialogHeader>

          {submittedType === "bill" ? (
            <div className="py-8 text-center space-y-2">
              <CheckCircle2 className="w-12 h-12 text-emerald-500 mx-auto animate-bounce" />
              <h4 className={`font-bold ${theme.textPrimary}`}>Bill Requested!</h4>
              <p className={`text-xs ${theme.textMuted}`}>
                Staff has been alerted and is bringing your bill.
              </p>
            </div>
          ) : (
            <div className="space-y-4 pt-2">
              <div className="space-y-2">
                {paymentOptions.map((opt) => {
                  const Icon = opt.icon;
                  const isSelected = selectedPayment === opt.key;
                  return (
                    <button
                      key={opt.key}
                      type="button"
                      onClick={() => setSelectedPayment(opt.key)}
                      className={`w-full p-3.5 rounded-2xl border text-left text-xs font-semibold flex items-center justify-between transition-all ${
                        isSelected
                          ? "border-emerald-500 bg-emerald-500/10 text-emerald-500"
                          : `${theme.border} ${theme.surfaceElevated} ${theme.textSecondary}`
                      }`}
                    >
                      <div className="flex items-center gap-3">
                        <Icon className={`w-4 h-4 ${isSelected ? "text-emerald-500" : theme.textMuted}`} />
                        <span>{opt.label}</span>
                      </div>
                      {isSelected && <Badge className="bg-emerald-600 text-white text-[10px]">Selected</Badge>}
                    </button>
                  );
                })}
              </div>

              {errorMessage && (
                <div className="p-3 rounded-2xl bg-rose-500/10 border border-rose-500/30 text-rose-500 text-xs font-semibold">
                  {errorMessage}
                </div>
              )}

              <Button
                onClick={handleSendBillRequest}
                disabled={submitting}
                className="w-full bg-gradient-to-r from-emerald-600 to-teal-600 hover:from-emerald-700 hover:to-teal-700 text-white font-bold py-5 rounded-2xl shadow-lg shadow-emerald-900/20 text-xs"
              >
                {submitting ? (
                  <Loader2 className="w-4 h-4 animate-spin" />
                ) : (
                  <>
                    <Receipt className="w-3.5 h-3.5 mr-2" />
                    Request Bill ({tableName})
                  </>
                )}
              </Button>
            </div>
          )}
        </DialogContent>
      </Dialog>
    </>
  );
};
