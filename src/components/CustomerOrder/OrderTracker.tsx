import { useEffect, useState, useCallback } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import {
  Loader2,
  CheckCircle2,
  ChefHat,
  ShoppingBag,
  Clock,
  XCircle,
  AlertTriangle,
} from "lucide-react";
import { VenueThemeTokens, resolveVenueTheme } from "./venueTheme";
import { GuestLang, getGuestTranslations } from "./venueI18n";

interface OrderTrackerProps {
  orderId: string;
  sessionId?: string;
  entityType?: "table" | "room";
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  onCancelled?: () => void;
}

export const OrderTracker = ({
  orderId,
  sessionId,
  entityType = "table",
  theme: providedTheme,
  lang = "en",
  onCancelled,
}: OrderTrackerProps) => {
  const theme = providedTheme || resolveVenueTheme("classic_amber");
  const t = getGuestTranslations(lang);
  const isRoom = entityType === "room";

  const [status, setStatus] = useState<string>("pending_approval");
  const [rejectedReason, setRejectedReason] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [confirmingCancel, setConfirmingCancel] = useState(false);
  const [cancelling, setCancelling] = useState(false);
  const [cancelError, setCancelError] = useState<string | null>(null);

  const fetchStatus = useCallback(async () => {
    try {
      const { data: fnData, error: fnError } = await supabase.functions.invoke(
        "get-order-status",
        { body: { orderId } },
      );

      if (fnError) throw fnError;
      if (fnData?.order) {
        setStatus(fnData.order.status || "pending_approval");
        setRejectedReason(fnData.order.rejected_reason || null);
      }
    } catch (err) {
      console.error("Error fetching order status:", err);
    } finally {
      setLoading(false);
    }
  }, [orderId]);

  useEffect(() => {
    fetchStatus();

    const channel = supabase
      .channel(`order-status-${orderId}`)
      .on(
        "postgres_changes",
        {
          event: "UPDATE",
          schema: "public",
          table: "orders",
          filter: `id=eq.${orderId}`,
        },
        (payload: any) => {
          if (payload?.new?.status) {
            setStatus(payload.new.status);
          }
          if ("rejected_reason" in (payload?.new || {})) {
            setRejectedReason(payload.new.rejected_reason || null);
          }
        },
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [orderId, fetchStatus]);

  // Fallback poll every 9s while order is active (in case anon RLS blocks Realtime SELECT)
  useEffect(() => {
    const normalized = status?.toLowerCase();
    if (
      normalized === "completed" ||
      normalized === "served" ||
      normalized === "cancelled"
    ) {
      return;
    }

    const timer = setInterval(() => {
      fetchStatus();
    }, 9000);

    return () => clearInterval(timer);
  }, [status, fetchStatus]);

  const handleGuestCancel = async () => {
    if (!sessionId) return;
    setCancelling(true);
    setCancelError(null);
    try {
      const { data, error: fnErr } = await supabase.functions.invoke(
        "manage-qr-order",
        {
          body: {
            action: "cancel",
            orderId,
            order_id: orderId,
            sessionId,
            session_id: sessionId,
          },
        },
      );

      if (fnErr) throw fnErr;
      if (data?.error) throw new Error(data.error);

      setStatus("cancelled");
      setConfirmingCancel(false);
      onCancelled?.();
    } catch (err: any) {
      setCancelError(
        err?.message || "Unable to cancel order. Staff may have already confirmed it.",
      );
      setConfirmingCancel(false);
      fetchStatus();
    } finally {
      setCancelling(false);
    }
  };

  if (loading) {
    return (
      <div className="flex items-center justify-center py-6">
        <Loader2 className={`w-6 h-6 animate-spin ${theme.accentText}`} />
        <span className={`ml-2 text-sm ${theme.textMuted}`}>
          Connecting to kitchen...
        </span>
      </div>
    );
  }

  const normalizedStatus = status?.toLowerCase() || "pending_approval";

  const getStepIndex = (currentStatus: string): number => {
    switch (currentStatus) {
      case "pending_approval":
      case "pending":
      case "new":
      case "held":
        return 0;
      case "confirmed":
      case "preparing":
        return 1;
      case "ready":
        return 2;
      case "served":
      case "completed":
        return 3;
      case "cancelled":
        return -1;
      default:
        return 0;
    }
  };

  const currentStep = getStepIndex(normalizedStatus);

  const steps = [
    {
      label: t.stepPendingApproval,
      desc: t.stepPendingApprovalDesc,
      icon: Clock,
    },
    {
      label: t.stepPreparing,
      desc: t.stepPreparingDesc,
      icon: ChefHat,
    },
    {
      label: t.stepReady,
      desc: t.stepReadyDesc,
      icon: ShoppingBag,
    },
    {
      label: t.stepServed,
      desc: isRoom
        ? lang === "hi"
          ? "आपके रूम में पहुँचा दिया गया। भोजन का आनंद लें!"
          : lang === "mr"
            ? "तुमच्या रूममध्ये पोहोचवले आहे. जेवणाचा आनंद घ्या!"
            : "Delivered to your room. Enjoy your meal!"
        : t.stepServedDesc,
      icon: CheckCircle2,
    },
  ];

  if (normalizedStatus === "cancelled") {
    return (
      <Card className="border border-rose-500/35 bg-rose-500/10 rounded-3xl shadow-sm">
        <CardContent className="flex flex-col items-center justify-center text-center space-y-2.5 p-6">
          <div className="w-12 h-12 rounded-full bg-rose-500/20 flex items-center justify-center text-rose-500">
            <XCircle className="w-7 h-7" />
          </div>
          <h4 className={`font-black text-base ${theme.textPrimary}`}>
            {t.orderCancelled}
          </h4>
          {rejectedReason ? (
            <div className={`text-xs ${theme.textSecondary} bg-rose-500/10 border border-rose-500/20 rounded-xl px-3 py-2 max-w-sm`}>
              <span className="font-bold">{t.rejectionReasonLabel}: </span>
              {rejectedReason}
            </div>
          ) : (
            <p className={`text-xs ${theme.textMuted} max-w-xs`}>
              {t.orderCancelledDefault}
            </p>
          )}
        </CardContent>
      </Card>
    );
  }

  const canGuestCancel =
    normalizedStatus === "pending_approval" && Boolean(sessionId);

  return (
    <Card className={`border ${theme.border} ${theme.surface} shadow-lg rounded-3xl overflow-hidden`}>
      <CardContent className="p-5 space-y-5">
        <div className={`flex items-center justify-between border-b ${theme.border} pb-3`}>
          <h4 className={`font-black text-sm ${theme.textPrimary}`}>
            {t.liveOrderTracker}
          </h4>
          <div className={`flex items-center gap-1.5 px-2.5 py-1 rounded-full text-[11px] font-bold ${theme.accentSoftBg} ${theme.accentText}`}>
            <span className="w-2 h-2 rounded-full bg-current animate-pulse" />
            {t.liveUpdates}
          </div>
        </div>

        {/* 4-Step Timeline */}
        <div className="relative pl-9 space-y-6 before:absolute before:left-[15px] before:top-3 before:bottom-3 before:w-0.5 before:bg-current before:opacity-15">
          {steps.map((step, idx) => {
            const StepIcon = step.icon;
            const isCompleted = idx <= currentStep;
            const isCurrent = idx === currentStep;

            return (
              <div key={idx} className="relative flex gap-3 transition-all duration-300">
                <div
                  className={`absolute -left-[36px] w-8 h-8 rounded-full flex items-center justify-center border-2 transition-all duration-300 ${
                    isCompleted
                      ? `${theme.ctaGradient} border-transparent shadow-sm`
                      : `${theme.surface} ${theme.border} ${theme.textMuted}`
                  } ${isCurrent ? "scale-110 ring-4 ring-current/15" : ""}`}
                >
                  {isCompleted && idx < currentStep ? (
                    <span className="text-xs font-black">✓</span>
                  ) : (
                    <StepIcon className="w-4 h-4" />
                  )}
                </div>

                <div className="flex-1 min-w-0 space-y-0.5">
                  <h5
                    className={`font-extrabold text-xs sm:text-sm leading-snug ${
                      isCompleted ? theme.textPrimary : theme.textMuted
                    }`}
                  >
                    {step.label}
                  </h5>
                  <p
                    className={`text-[11px] leading-snug ${
                      isCompleted ? theme.textSecondary : `${theme.textMuted} opacity-70`
                    }`}
                  >
                    {step.desc}
                  </p>
                </div>
              </div>
            );
          })}
        </div>

        {/* Guest Cancel while pending_approval */}
        {canGuestCancel && (
          <div className={`pt-3 border-t ${theme.border} space-y-2`}>
            {cancelError && (
              <div className="flex items-start gap-2 text-xs text-rose-500 bg-rose-500/10 border border-rose-500/25 rounded-xl p-2.5">
                <AlertTriangle className="w-4 h-4 shrink-0 mt-0.5" />
                <span>{cancelError}</span>
              </div>
            )}

            {confirmingCancel ? (
              <div className="flex items-center gap-2">
                <Button
                  type="button"
                  variant="destructive"
                  size="sm"
                  disabled={cancelling}
                  onClick={handleGuestCancel}
                  className="flex-1 rounded-xl text-xs font-bold h-9"
                >
                  {cancelling ? (
                    <>
                      <Loader2 className="w-3.5 h-3.5 mr-1.5 animate-spin" />
                      {t.cancelling}
                    </>
                  ) : (
                    t.confirmCancel
                  )}
                </Button>
                <Button
                  type="button"
                  variant="outline"
                  size="sm"
                  disabled={cancelling}
                  onClick={() => setConfirmingCancel(false)}
                  className={`flex-1 rounded-xl text-xs font-bold h-9 ${theme.border} ${theme.surfaceElevated}`}
                >
                  {t.keepOrder}
                </Button>
              </div>
            ) : (
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => setConfirmingCancel(true)}
                className="w-full rounded-xl text-xs font-bold text-rose-500 border-rose-500/30 hover:bg-rose-500/10 h-9"
              >
                {t.cancelOrder}
              </Button>
            )}
          </div>
        )}
      </CardContent>
    </Card>
  );
};
