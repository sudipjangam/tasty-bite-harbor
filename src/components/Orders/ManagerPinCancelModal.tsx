import React, { useEffect, useState } from "react";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Badge } from "@/components/ui/badge";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import {
  ShieldAlert,
  Lock,
  AlertTriangle,
  Loader2,
  Banknote,
  KeyRound,
} from "lucide-react";
import { useAuth } from "@/hooks/useAuth";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useToast } from "@/hooks/use-toast";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useNetworkStatus } from "@/contexts/NetworkStatusContext";
import { supabase } from "@/integrations/supabase/client";
import {
  cacheManagerPinHash,
  getManagerCancelSettings,
  logBillCancellationAndNotify,
  verifyManagerCancelPin,
} from "@/utils/billCancelSecurity";

export interface BillCancelTarget {
  orderId?: string | null;
  kitchenOrderId?: string | null;
  billNumber?: string | null;
  tableName?: string | null;
  customerName?: string | null;
  itemsSummary?: string | null;
  amount: number;
  paymentMethod?: string | null;
  orderStatus?: string | null;
  source: "qsr_pos" | "orders" | "quickserve" | "rooms" | "pos";
}

export type ApprovedByRole = "manager_pin" | "no_pin_policy";

export interface AuthorizedCancelResult {
  clearOrderIdInLog?: boolean;
}

interface ManagerPinCancelModalProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  restaurantId: string | null;
  target: BillCancelTarget | null;
  onAuthorizedCancel: (
    reason: string,
    approvedByRole: ApprovedByRole,
  ) => Promise<void | AuthorizedCancelResult>;
}

const CANCEL_REASONS = [
  "Customer changed mind",
  "Wrong items punched",
  "Duplicate bill / KOT",
  "Kitchen unable to fulfill",
  "Payment method correction",
  "Other",
];

export const ManagerPinCancelModal: React.FC<ManagerPinCancelModalProps> = ({
  open,
  onOpenChange,
  restaurantId,
  target,
  onAuthorizedCancel,
}) => {
  const { user, isRole } = useAuth();
  const { restaurantName } = useRestaurantId();
  const { toast } = useToast();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { isOnline } = useNetworkStatus();

  const [reasonPreset, setReasonPreset] = useState<string>("Wrong items punched");
  const [customReason, setCustomReason] = useState<string>("");
  const [pin, setPin] = useState<string>("");
  const [newPinSetup, setNewPinSetup] = useState<string>("");
  const [loadingSettings, setLoadingSettings] = useState<boolean>(false);
  const [hasPin, setHasPin] = useState<boolean>(true);
  const [requirePin, setRequirePin] = useState<boolean>(true);
  const [submitting, setSubmitting] = useState<boolean>(false);
  const [settingPin, setSettingPin] = useState<boolean>(false);
  const [accessDeniedMsg, setAccessDeniedMsg] = useState<string | null>(null);

  const isOwnerOrAdmin = Boolean(
    user?.role_has_full_access ||
      (typeof isRole === "function" && (isRole("owner") || isRole("admin"))),
  );

  const staffName =
    [user?.first_name, user?.last_name].filter(Boolean).join(" ") ||
    user?.email ||
    "Cashier";
  const staffRole = user?.role_name_text || user?.role || null;

  useEffect(() => {
    if (!open || !restaurantId) return;
    setPin("");
    setNewPinSetup("");
    setCustomReason("");
    setReasonPreset("Wrong items punched");
    setAccessDeniedMsg(null);
    setLoadingSettings(true);

    getManagerCancelSettings(restaurantId)
      .then((s) => {
        setHasPin(s.hasPin);
        setRequirePin(s.requirePin);
      })
      .finally(() => setLoadingSettings(false));
  }, [open, restaurantId]);

  const effectiveReason =
    reasonPreset === "Other"
      ? customReason.trim() || "Other"
      : customReason.trim()
        ? `${reasonPreset} — ${customReason.trim()}`
        : reasonPreset;

  const isOfflineNow =
    !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);

  const handleSetupPinInline = async () => {
    if (!restaurantId) return;
    if (!/^\d{4,6}$/.test(newPinSetup.trim())) {
      toast({
        variant: "destructive",
        title: "Invalid PIN",
        description: "Manager PIN must be 4 to 6 digits.",
      });
      return;
    }

    setSettingPin(true);
    try {
      const { error } = await supabase.rpc("set_manager_pin_by_owner" as any, {
        p_restaurant_id: restaurantId,
        p_pin: newPinSetup.trim(),
      });
      if (error) throw error;
      await cacheManagerPinHash(restaurantId, newPinSetup.trim());
      setHasPin(true);
      setPin(newPinSetup.trim());
      setNewPinSetup("");
      toast({
        title: "Manager PIN Configured",
        description: "All future bill cancellations will require this PIN.",
      });
    } catch (err: any) {
      toast({
        variant: "destructive",
        title: "Setup Failed",
        description: err?.message || "Could not save Manager PIN.",
      });
    } finally {
      setSettingPin(false);
    }
  };

  const handleConfirmCancel = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!restaurantId || !target) return;

    if (reasonPreset === "Other" && !customReason.trim()) {
      toast({
        variant: "destructive",
        title: "Reason Required",
        description: "Please specify a cancellation reason.",
      });
      return;
    }

    if (requirePin && !hasPin) {
      setAccessDeniedMsg(
        "ACCESS DENIED: Manager Cancel PIN is not configured yet. Ask Owner/Admin to set it.",
      );
      return;
    }

    if (requirePin && !pin.trim()) {
      setAccessDeniedMsg("ACCESS DENIED: Manager PIN is required to cancel a bill.");
      return;
    }

    setSubmitting(true);
    setAccessDeniedMsg(null);

    try {
      if (requirePin) {
        const result = await verifyManagerCancelPin(
          restaurantId,
          pin,
          isOfflineNow,
        );

        if (result.lockedOut) {
          setAccessDeniedMsg(
            "ACCESS DENIED: Too many wrong PIN attempts. Locked for 5 minutes. Owner has been alerted.",
          );
          const resolvedBillLabel =
            target.tableName &&
            target.billNumber &&
            !target.billNumber.toLowerCase().includes(target.tableName.toLowerCase())
              ? `${target.tableName} (${target.billNumber})`
              : target.billNumber || target.tableName;
          await logBillCancellationAndNotify({
            restaurantId,
            restaurantName,
            orderId: target.orderId,
            kitchenOrderId: target.kitchenOrderId,
            billNumber: resolvedBillLabel,
            customerName: target.customerName,
            itemsSummary: target.itemsSummary,
            billAmount: target.amount,
            paymentMethod: target.paymentMethod,
            orderStatusBefore: target.orderStatus,
            attemptStatus: "denied",
            attemptedBy: user?.id,
            attemptedByName: staffName,
            staffRole,
            reason: `${effectiveReason} (PIN locked out)`,
            source: target.source,
            isOffline: isOfflineNow,
          });
          return;
        }

        if (result.offlineUnavailable) {
          setAccessDeniedMsg(
            "ACCESS DENIED: Connect to the internet or verify Manager PIN once online before cancelling offline.",
          );
          return;
        }

        if (!result.valid) {
          setAccessDeniedMsg(
            "ACCESS DENIED: Invalid Manager PIN. This attempt has been logged and sent to the owner.",
          );
          setPin("");
          const resolvedBillLabel =
            target.tableName &&
            target.billNumber &&
            !target.billNumber.toLowerCase().includes(target.tableName.toLowerCase())
              ? `${target.tableName} (${target.billNumber})`
              : target.billNumber || target.tableName;
          await logBillCancellationAndNotify({
            restaurantId,
            restaurantName,
            orderId: target.orderId,
            kitchenOrderId: target.kitchenOrderId,
            billNumber: resolvedBillLabel,
            customerName: target.customerName,
            itemsSummary: target.itemsSummary,
            billAmount: target.amount,
            paymentMethod: target.paymentMethod,
            orderStatusBefore: target.orderStatus,
            attemptStatus: "denied",
            attemptedBy: user?.id,
            attemptedByName: staffName,
            staffRole,
            reason: effectiveReason,
            source: target.source,
            isOffline: isOfflineNow,
          });
          toast({
            variant: "destructive",
            title: "ACCESS DENIED",
            description: "Invalid Manager PIN. Owner notified immediately.",
          });
          return;
        }
      }

      const approvedByRole: ApprovedByRole = requirePin
        ? "manager_pin"
        : "no_pin_policy";

      // PIN verified (or PIN enforcement disabled by owner): proceed with soft-cancel + audit log + owner alert
      const cancelResult = await onAuthorizedCancel(
        effectiveReason,
        approvedByRole,
      );

      const resolvedBillLabel =
        target.tableName &&
        target.billNumber &&
        !target.billNumber.toLowerCase().includes(target.tableName.toLowerCase())
          ? `${target.tableName} (${target.billNumber})`
          : target.billNumber || target.tableName;

      await logBillCancellationAndNotify({
        restaurantId,
        restaurantName,
        orderId: cancelResult && cancelResult.clearOrderIdInLog ? null : target.orderId,
        kitchenOrderId: target.kitchenOrderId,
        billNumber: resolvedBillLabel,
        customerName: target.customerName,
        itemsSummary: target.itemsSummary,
        billAmount: target.amount,
        paymentMethod: target.paymentMethod,
        orderStatusBefore: target.orderStatus,
        attemptStatus: "approved",
        attemptedBy: user?.id,
        attemptedByName: staffName,
        staffRole,
        approvedByRole,
        reason: effectiveReason,
        source: target.source,
        isOffline: isOfflineNow,
      });

      onOpenChange(false);
    } catch (err: any) {
      toast({
        variant: "destructive",
        title: "Cancellation Failed",
        description: err?.message || "Could not process cancellation.",
      });
    } finally {
      setSubmitting(false);
    }
  };

  if (!target) return null;

  const isCash = (target.paymentMethod || "").toLowerCase().includes("cash");

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="w-[calc(100vw-1.5rem)] max-w-md rounded-2xl overflow-x-hidden [&>*]:min-w-0">
        <DialogHeader className="text-left">
          <DialogTitle className="flex items-center gap-2 pr-8 text-base sm:text-lg text-red-600 dark:text-red-400">
            <ShieldAlert className="h-5 w-5 shrink-0" />
            <span>Manager Authorization Required</span>
          </DialogTitle>
          <DialogDescription className="text-left">
            Bill cancellations are audited and reported to the owner in real time.
          </DialogDescription>
        </DialogHeader>

        {/* Bill Summary */}
        <div className="min-w-0 rounded-xl border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/60 p-3 space-y-1.5 text-sm">
          <div className="flex items-center justify-between gap-2 min-w-0">
            <span className="font-semibold text-slate-900 dark:text-slate-100 truncate min-w-0">
              {target.tableName &&
              target.billNumber &&
              !target.billNumber.toLowerCase().includes(target.tableName.toLowerCase())
                ? `${target.tableName} · ${target.billNumber}`
                : target.billNumber || target.tableName || target.customerName || "Bill"}
            </span>
            <span className="font-extrabold text-base text-slate-900 dark:text-white shrink-0">
              {currencySymbol}
              {Number(target.amount || 0).toFixed(2)}
            </span>
          </div>
          {target.itemsSummary && (
            <p className="text-xs text-slate-600 dark:text-slate-300 line-clamp-2 break-words">
              Items: {target.itemsSummary}
            </p>
          )}
          <div className="flex flex-wrap items-center justify-between gap-1.5 text-xs text-slate-500 dark:text-slate-400">
            <span className="truncate">Cashier: {staffName}</span>
            <div className="flex items-center gap-1.5">
              {target.paymentMethod && (
                <Badge
                  variant="outline"
                  className={
                    isCash
                      ? "border-amber-500/50 bg-amber-500/10 text-amber-700 dark:text-amber-300 font-bold"
                      : ""
                  }
                >
                  {isCash && <Banknote className="w-3 h-3 mr-1" />}
                  {target.paymentMethod.toUpperCase()}
                </Badge>
              )}
              {target.orderStatus && (
                <Badge variant="secondary" className="capitalize">
                  {target.orderStatus}
                </Badge>
              )}
            </div>
          </div>
        </div>

        {loadingSettings ? (
          <div className="py-6 flex items-center justify-center">
            <Loader2 className="h-6 w-6 animate-spin text-muted-foreground" />
          </div>
        ) : requirePin && !hasPin ? (
          <div className="space-y-3 rounded-xl border border-amber-300 bg-amber-50 dark:bg-amber-950/30 p-3.5">
            <div className="flex items-start gap-2 text-xs text-amber-900 dark:text-amber-200">
              <AlertTriangle className="h-4 w-4 shrink-0 mt-0.5 text-amber-600" />
              <div>
                <p className="font-bold">Manager Cancel PIN Not Set</p>
                <p className="mt-0.5">
                  {isOwnerOrAdmin
                    ? "Set a 4–6 digit Manager PIN now to protect bill cancellations:"
                    : "Ask the Owner or Admin to configure the Manager Cancel PIN in Settings → Security."}
                </p>
              </div>
            </div>
            {isOwnerOrAdmin && (
              <div className="flex gap-2">
                <Input
                  type="password"
                  inputMode="numeric"
                  maxLength={6}
                  placeholder="Enter new 4-6 digit PIN"
                  value={newPinSetup}
                  onChange={(e) =>
                    setNewPinSetup(e.target.value.replace(/\D/g, ""))
                  }
                />
                <Button
                  type="button"
                  onClick={handleSetupPinInline}
                  disabled={settingPin}
                >
                  {settingPin ? (
                    <Loader2 className="h-4 w-4 animate-spin" />
                  ) : (
                    "Save PIN"
                  )}
                </Button>
              </div>
            )}
          </div>
        ) : (
          <form onSubmit={handleConfirmCancel} className="space-y-4">
            <div className="space-y-1.5">
              <Label>Cancellation Reason *</Label>
              <Select value={reasonPreset} onValueChange={setReasonPreset}>
                <SelectTrigger>
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  {CANCEL_REASONS.map((r) => (
                    <SelectItem key={r} value={r}>
                      {r}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
              <Input
                placeholder={
                  reasonPreset === "Other"
                    ? "Enter mandatory reason..."
                    : "Optional details / notes..."
                }
                value={customReason}
                onChange={(e) => setCustomReason(e.target.value)}
              />
            </div>

            {requirePin && (
              <div className="space-y-1.5">
                <Label htmlFor="manager-cancel-pin" className="flex items-center gap-1.5">
                  <Lock className="h-3.5 w-3.5 text-red-500" />
                  Manager PIN *
                </Label>
                <div className="relative">
                  <KeyRound className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
                  <Input
                    id="manager-cancel-pin"
                    type="password"
                    inputMode="numeric"
                    autoComplete="off"
                    maxLength={6}
                    placeholder="Enter 4–6 digit Manager PIN"
                    value={pin}
                    onChange={(e) => {
                      setPin(e.target.value.replace(/\D/g, ""));
                      if (accessDeniedMsg) setAccessDeniedMsg(null);
                    }}
                    className="pl-9 tracking-widest text-base font-bold"
                    autoFocus
                  />
                </div>
              </div>
            )}

            {accessDeniedMsg && (
              <div className="rounded-xl border-2 border-red-500 bg-red-50 dark:bg-red-950/40 p-3 flex items-start gap-2.5 text-red-700 dark:text-red-300">
                <ShieldAlert className="h-5 w-5 shrink-0 mt-0.5" />
                <div className="text-xs font-bold leading-relaxed">
                  {accessDeniedMsg}
                </div>
              </div>
            )}

            <DialogFooter className="flex-col-reverse sm:flex-row gap-2">
              <Button
                type="button"
                variant="outline"
                onClick={() => onOpenChange(false)}
                disabled={submitting}
                className="w-full sm:w-auto"
              >
                Keep Bill
              </Button>
              <Button
                type="submit"
                variant="destructive"
                disabled={submitting}
                className="w-full sm:w-auto"
              >
                {submitting && (
                  <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                )}
                Authorize &amp; Cancel Bill
              </Button>
            </DialogFooter>
          </form>
        )}
      </DialogContent>
    </Dialog>
  );
};
