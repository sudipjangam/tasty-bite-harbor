import React, { useMemo, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useAuth } from "@/hooks/useAuth";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useToast } from "@/hooks/use-toast";
import { Card, CardContent, CardHeader, CardTitle, CardDescription } from "@/components/ui/card";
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
  Banknote,
  Calculator,
  CheckCircle2,
  AlertTriangle,
  ShieldAlert,
  Loader2,
  Save,
} from "lucide-react";
import { format, startOfDay, endOfDay } from "date-fns";

interface CashDrawerReconciliationProps {
  reportDate?: Date;
  compact?: boolean;
}

export const CashDrawerReconciliation: React.FC<
  CashDrawerReconciliationProps
> = ({ reportDate, compact = false }) => {
  const { restaurantId } = useRestaurantId();
  const { user } = useAuth();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { toast } = useToast();
  const queryClient = useQueryClient();

  const targetDate = useMemo(() => reportDate || new Date(), [reportDate]);
  const dateStr = format(targetDate, "yyyy-MM-dd");

  const [shiftLabel, setShiftLabel] = useState<string>("Full Day");
  const [openingCash, setOpeningCash] = useState<string>("0");
  const [actualDrawerCash, setActualDrawerCash] = useState<string>("");
  const [notes, setNotes] = useState<string>("");
  const [saving, setSaving] = useState<boolean>(false);

  const staffName =
    [user?.first_name, user?.last_name].filter(Boolean).join(" ") ||
    user?.email ||
    "Staff";

  // Pull POS cash sales, cash expenses, and today's cancellation stats
  const { data: shiftStats, isLoading } = useQuery({
    queryKey: ["cash-drawer-shift-stats", restaurantId, dateStr],
    enabled: !!restaurantId,
    queryFn: async () => {
      if (!restaurantId) return null;
      const dayStart = startOfDay(targetDate).toISOString();
      const dayEnd = endOfDay(targetDate).toISOString();

      const [txRes, ordRes, expRes, cancelRes] = await Promise.all([
        supabase
          .from("pos_transactions")
          .select("order_id, amount, payment_method, status, split_payments")
          .eq("restaurant_id", restaurantId)
          .eq("status", "completed")
          .gte("created_at", dayStart)
          .lte("created_at", dayEnd),
        supabase
          .from("orders")
          .select("id, total, payment_method, payment_status, status, order_type, split_payments")
          .eq("restaurant_id", restaurantId)
          .eq("status", "completed")
          .gte("created_at", dayStart)
          .lte("created_at", dayEnd),
        supabase
          .from("expenses")
          .select("amount, payment_method")
          .eq("restaurant_id", restaurantId)
          .eq("expense_date", dateStr),
        supabase
          .from("bill_cancellation_logs" as any)
          .select("attempt_status, payment_method, bill_amount")
          .eq("restaurant_id", restaurantId)
          .gte("created_at", dayStart)
          .lte("created_at", dayEnd),
      ]);

      let posCashSales = 0;
      const txns = txRes.data || [];
      const seenOrderIds = new Set<string>();

      const addCashFromPayment = (
        splitPayments: unknown,
        paymentMethod: string | null | undefined,
        amount: number | string | null | undefined,
      ) => {
        if (Array.isArray(splitPayments) && splitPayments.length > 0) {
          for (const p of splitPayments) {
            if (String((p as any)?.method || "").toLowerCase().includes("cash")) {
              posCashSales += Number((p as any)?.amount) || 0;
            }
          }
        } else if (String(paymentMethod || "").toLowerCase().includes("cash")) {
          posCashSales += Number(amount) || 0;
        }
      };

      for (const t of txns) {
        if ((t as any).order_id) {
          seenOrderIds.add(String((t as any).order_id));
        }
        addCashFromPayment(
          (t as any).split_payments,
          t.payment_method,
          t.amount,
        );
      }

      for (const o of ordRes.data || []) {
        if (seenOrderIds.has(o.id)) continue;
        if (
          o.order_type === "non-chargeable" ||
          o.order_type === "nc" ||
          (o as any).payment_status === "nc"
        ) {
          continue;
        }
        addCashFromPayment(
          (o as any).split_payments,
          o.payment_method,
          o.total,
        );
      }

      const cashExpenses = (expRes.data || [])
        .filter((e) => String(e.payment_method || "").toLowerCase() === "cash")
        .reduce((s, e) => s + (Number(e.amount) || 0), 0);

      const cancels = (cancelRes.data || []) as Array<{
        attempt_status: string;
        payment_method: string | null;
        bill_amount: number;
      }>;
      const cancelledCash = cancels.filter(
        (c) =>
          c.attempt_status === "approved" &&
          String(c.payment_method || "").toLowerCase().includes("cash"),
      );
      const deniedCount = cancels.filter((c) => c.attempt_status === "denied").length;

      return {
        posCashSales: Math.round(posCashSales * 100) / 100,
        cashExpenses: Math.round(cashExpenses * 100) / 100,
        cancelledCashCount: cancelledCash.length,
        cancelledCashAmount:
          Math.round(
            cancelledCash.reduce((s, c) => s + (Number(c.bill_amount) || 0), 0) *
              100,
          ) / 100,
        deniedCount,
      };
    },
  });

  const { data: history = [] } = useQuery({
    queryKey: ["cash-drawer-recon-history", restaurantId],
    enabled: !!restaurantId && !compact,
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("cash_drawer_reconciliations" as any)
        .select("*")
        .eq("restaurant_id", restaurantId)
        .order("created_at", { ascending: false })
        .limit(15);
      if (error) throw error;
      return (data || []) as any[];
    },
  });

  const clampNonNegativeInput = (raw: string): string => {
    if (raw === "") return "";
    const parsed = Number(raw);
    if (!Number.isFinite(parsed) || parsed < 0) return "0";
    return raw;
  };

  const openingNum = Math.max(0, Number(openingCash) || 0);
  const posCash = shiftStats?.posCashSales || 0;
  const cashExp = shiftStats?.cashExpenses || 0;
  const expectedCash = Math.round((openingNum + posCash - cashExp) * 100) / 100;
  const hasActual = actualDrawerCash.trim() !== "";
  const actualNum = Math.max(0, Number(actualDrawerCash) || 0);
  const variance = hasActual
    ? Math.round((actualNum - expectedCash) * 100) / 100
    : 0;

  const isMatched = hasActual && Math.abs(variance) < 1;
  const isExcess = hasActual && variance >= 1;
  const isShort = hasActual && variance <= -1;

  const handleSaveReconciliation = async () => {
    if (!restaurantId || !hasActual) {
      toast({
        variant: "destructive",
        title: "Enter Drawer Cash",
        description: "Count and enter the physical cash in the drawer first.",
      });
      return;
    }

    setSaving(true);
    try {
      const payload = {
        restaurant_id: restaurantId,
        shift_date: dateStr,
        shift_label: shiftLabel,
        opening_cash: openingNum,
        pos_cash_sales: posCash,
        cash_expenses: cashExp,
        expected_drawer_cash: expectedCash,
        actual_drawer_cash: actualNum,
        variance,
        cancelled_cash_bills_count: shiftStats?.cancelledCashCount || 0,
        cancelled_cash_bills_amount: shiftStats?.cancelledCashAmount || 0,
        denied_cancel_attempts: shiftStats?.deniedCount || 0,
        notes: notes.trim() || null,
        reconciled_by: user?.id || null,
        reconciled_by_name: staffName,
      };

      const { error } = await supabase
        .from("cash_drawer_reconciliations" as any)
        .insert(payload as any);
      if (error) throw error;

      // Fire WhatsApp alert if short or excess >= ₹1
      if (Math.abs(variance) >= 1) {
        supabase.functions
          .invoke("notify-bill-cancel", {
            body: {
              restaurantId,
              eventType: "cash_variance",
              staffName,
              billAmount: Math.abs(variance),
              shiftLabel,
              expectedCash,
              actualCash: actualNum,
              variance,
              cancelledCashBillsCount: shiftStats?.cancelledCashCount || 0,
              timestamp: new Date().toISOString(),
            },
          })
          .catch(() => {});
      }

      queryClient.invalidateQueries({
        queryKey: ["cash-drawer-recon-history", restaurantId],
      });

      toast({
        title: isMatched
          ? "Shift Cash Matched! ✅"
          : isExcess
            ? `Excess Cash Recorded (+${currencySymbol}${variance.toFixed(2)})`
            : `Cash Short Recorded (-${currencySymbol}${Math.abs(variance).toFixed(2)})`,
        description:
          Math.abs(variance) >= 1
            ? "Variance saved and owner notified immediately."
            : "Shift-end cash drawer matches POS cash sales.",
        variant: Math.abs(variance) >= 1 ? "destructive" : "default",
      });
    } catch (err: any) {
      toast({
        variant: "destructive",
        title: "Save Failed",
        description: err?.message || "Could not save shift-end cash match.",
      });
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="space-y-4">
      <Card className={compact ? "border-emerald-200 dark:border-emerald-800/40" : ""}>
        <CardHeader className={compact ? "pb-3" : undefined}>
          <CardTitle className="text-base font-bold flex items-center gap-2">
            <Calculator className="h-4 w-4 text-emerald-600" />
            Shift-End Cash Drawer Match ({format(targetDate, "dd MMM yyyy")})
          </CardTitle>
          <CardDescription>
            Match POS cash sales against counted drawer cash to catch illegal
            bill cancellations immediately.
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-4">
          {isLoading ? (
            <div className="py-6 flex justify-center">
              <Loader2 className="h-5 w-5 animate-spin text-muted-foreground" />
            </div>
          ) : (
            <>
              {/* POS Expected Summary */}
              <div className="grid grid-cols-3 gap-2 text-center">
                <div className="rounded-xl bg-emerald-500/10 border border-emerald-500/20 p-2.5">
                  <p className="text-[10px] font-semibold uppercase text-emerald-700 dark:text-emerald-300">
                    POS Cash Sales
                  </p>
                  <p className="text-sm sm:text-base font-extrabold text-emerald-700 dark:text-emerald-300">
                    {currencySymbol}
                    {posCash.toFixed(2)}
                  </p>
                </div>
                <div className="rounded-xl bg-red-500/10 border border-red-500/20 p-2.5">
                  <p className="text-[10px] font-semibold uppercase text-red-700 dark:text-red-300">
                    Cash Expenses
                  </p>
                  <p className="text-sm sm:text-base font-extrabold text-red-600 dark:text-red-400">
                    -{currencySymbol}
                    {cashExp.toFixed(2)}
                  </p>
                </div>
                <div className="rounded-xl bg-blue-500/10 border border-blue-500/20 p-2.5">
                  <p className="text-[10px] font-semibold uppercase text-blue-700 dark:text-blue-300">
                    Expected Drawer
                  </p>
                  <p className="text-sm sm:text-base font-extrabold text-blue-700 dark:text-blue-300">
                    {currencySymbol}
                    {expectedCash.toFixed(2)}
                  </p>
                </div>
              </div>

              {/* Theft Warning Context if any cancelled cash bills or blocked attempts today */}
              {((shiftStats?.cancelledCashCount || 0) > 0 ||
                (shiftStats?.deniedCount || 0) > 0) && (
                <div className="rounded-xl border border-amber-400/50 bg-amber-50 dark:bg-amber-950/30 p-3 flex items-start gap-2 text-xs text-amber-900 dark:text-amber-200">
                  <ShieldAlert className="h-4 w-4 text-amber-600 shrink-0 mt-0.5" />
                  <div>
                    <span className="font-bold">Today's Void Activity:</span>{" "}
                    {shiftStats?.cancelledCashCount || 0} cash bill(s)
                    cancelled ({currencySymbol}
                    {(shiftStats?.cancelledCashAmount || 0).toFixed(2)}) ·{" "}
                    {shiftStats?.deniedCount || 0} blocked PIN attempt(s).
                  </div>
                </div>
              )}

              {/* Inputs */}
              <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                <div className="space-y-1">
                  <Label className="text-xs">Shift</Label>
                  <Select value={shiftLabel} onValueChange={setShiftLabel}>
                    <SelectTrigger className="h-9">
                      <SelectValue />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="Full Day">Full Day</SelectItem>
                      <SelectItem value="Morning Shift">Morning Shift</SelectItem>
                      <SelectItem value="Evening Shift">Evening Shift</SelectItem>
                      <SelectItem value="Night Shift">Night Shift</SelectItem>
                    </SelectContent>
                  </Select>
                </div>
                <div className="space-y-1">
                  <Label className="text-xs">
                    Opening Float ({currencySymbol})
                  </Label>
                  <Input
                    type="number"
                    min="0"
                    step="0.01"
                    value={openingCash}
                    onChange={(e) => setOpeningCash(clampNonNegativeInput(e.target.value))}
                    className="h-9"
                  />
                </div>
                <div className="space-y-1">
                  <Label className="text-xs font-bold">
                    Counted Drawer Cash ({currencySymbol}) *
                  </Label>
                  <Input
                    type="number"
                    min="0"
                    step="0.01"
                    placeholder="Enter actual cash..."
                    value={actualDrawerCash}
                    onChange={(e) => setActualDrawerCash(clampNonNegativeInput(e.target.value))}
                    className="h-9 font-bold"
                  />
                </div>
              </div>

              {/* Instant Short / Excess Result Banner */}
              {hasActual && (
                <div
                  className={`rounded-xl p-3 border-2 flex items-start gap-2.5 ${
                    isMatched
                      ? "border-emerald-500/50 bg-emerald-50 dark:bg-emerald-950/30 text-emerald-800 dark:text-emerald-200"
                      : isExcess
                        ? "border-amber-500 bg-amber-50 dark:bg-amber-950/40 text-amber-900 dark:text-amber-200"
                        : "border-red-500 bg-red-50 dark:bg-red-950/40 text-red-800 dark:text-red-200"
                  }`}
                >
                  {isMatched ? (
                    <CheckCircle2 className="h-5 w-5 text-emerald-600 shrink-0 mt-0.5" />
                  ) : (
                    <AlertTriangle className="h-5 w-5 shrink-0 mt-0.5" />
                  )}
                  <div className="text-xs">
                    <p className="font-extrabold text-sm">
                      {isMatched
                        ? `MATCHED (${currencySymbol}0.00 variance)`
                        : isExcess
                          ? `EXCESS CASH IN DRAWER: +${currencySymbol}${variance.toFixed(2)}`
                          : `CASH SHORT IN DRAWER: -${currencySymbol}${Math.abs(variance).toFixed(2)}`}
                    </p>
                    {isExcess && (
                      <p className="mt-0.5">
                        Drawer has extra cash compared to POS sales — inspect
                        cancelled cash bills or unrecorded cash orders.
                      </p>
                    )}
                    {isShort && (
                      <p className="mt-0.5">
                        Drawer cash is short of POS sales — check change given or
                        missing cash.
                      </p>
                    )}
                  </div>
                </div>
              )}

              <div className="flex flex-col sm:flex-row gap-2">
                <Input
                  placeholder="Optional shift-end remarks..."
                  value={notes}
                  onChange={(e) => setNotes(e.target.value)}
                  className="h-9 flex-1"
                />
                <Button
                  onClick={handleSaveReconciliation}
                  disabled={saving || !hasActual}
                  className="h-9"
                >
                  {saving ? (
                    <Loader2 className="h-4 w-4 mr-1.5 animate-spin" />
                  ) : (
                    <Save className="h-4 w-4 mr-1.5" />
                  )}
                  Save Shift Match
                </Button>
              </div>
            </>
          )}
        </CardContent>
      </Card>

      {/* Recent Reconciliations History (full view only) */}
      {!compact && history.length > 0 && (
        <Card>
          <CardHeader className="pb-3">
            <CardTitle className="text-base font-bold flex items-center gap-2">
              <Banknote className="h-4 w-4 text-emerald-600" />
              Recent Shift-End Cash Reconciliations
            </CardTitle>
          </CardHeader>
          <CardContent>
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b text-left text-xs uppercase text-muted-foreground">
                    <th className="py-2 pr-4">Date / Shift</th>
                    <th className="py-2 pr-4">Staff</th>
                    <th className="py-2 pr-4">Expected</th>
                    <th className="py-2 pr-4">Drawer</th>
                    <th className="py-2 pr-4">Short / Excess</th>
                    <th className="py-2">Cancelled Cash</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {history.map((h) => {
                    const v = Number(h.variance || 0);
                    return (
                      <tr key={h.id}>
                        <td className="py-2.5 pr-4">
                          <span className="font-medium">{h.shift_date}</span>{" "}
                          <span className="text-xs text-muted-foreground">
                            ({h.shift_label})
                          </span>
                        </td>
                        <td className="py-2.5 pr-4">{h.reconciled_by_name}</td>
                        <td className="py-2.5 pr-4">
                          {currencySymbol}
                          {Number(h.expected_drawer_cash || 0).toFixed(2)}
                        </td>
                        <td className="py-2.5 pr-4 font-semibold">
                          {currencySymbol}
                          {Number(h.actual_drawer_cash || 0).toFixed(2)}
                        </td>
                        <td className="py-2.5 pr-4">
                          {Math.abs(v) < 1 ? (
                            <Badge className="bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 border-emerald-500/30">
                              Matched
                            </Badge>
                          ) : v > 0 ? (
                            <Badge className="bg-amber-500/15 text-amber-700 dark:text-amber-300 border-amber-500/30">
                              Excess +{currencySymbol}
                              {v.toFixed(2)}
                            </Badge>
                          ) : (
                            <Badge variant="destructive">
                              Short -{currencySymbol}
                              {Math.abs(v).toFixed(2)}
                            </Badge>
                          )}
                        </td>
                        <td className="py-2.5 text-xs text-muted-foreground">
                          {h.cancelled_cash_bills_count} ({currencySymbol}
                          {Number(h.cancelled_cash_bills_amount || 0).toFixed(0)})
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          </CardContent>
        </Card>
      )}
    </div>
  );
};
