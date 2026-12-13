import React, { useMemo, useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { Card, CardContent, CardHeader, CardTitle, CardDescription } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import {
  ShieldAlert,
  Ban,
  Banknote,
  UserX,
  Download,
  Search,
  RefreshCw,
  CheckCircle2,
  AlertTriangle,
} from "lucide-react";
import { format, subDays, startOfDay } from "date-fns";
import { formatItemsSummary } from "@/lib/order-utils";

interface BillCancelLogRow {
  id: string;
  restaurant_id: string;
  restaurant_name: string | null;
  order_id: string | null;
  kitchen_order_id: string | null;
  bill_number: string | null;
  customer_name: string | null;
  bill_amount: number;
  payment_method: string | null;
  order_status_before: string | null;
  attempt_status: "approved" | "denied";
  attempted_by: string | null;
  attempted_by_name: string;
  staff_role: string | null;
  approved_by_role: string | null;
  reason: string | null;
  items_summary: string | null;
  amount_missing?: boolean;
  source: string;
  created_at: string;
}

export const BillCancellationReport: React.FC = () => {
  const { restaurantId, restaurantName } = useRestaurantId();
  const { symbol: currencySymbol } = useCurrencyContext();
  const [daysRange, setDaysRange] = useState<string>("30");
  const [statusFilter, setStatusFilter] = useState<string>("all");
  const [search, setSearch] = useState<string>("");

  const { data: queryResult, isLoading, refetch, isFetching } = useQuery({
    queryKey: ["bill-cancellation-logs", restaurantId, daysRange],
    enabled: !!restaurantId,
    queryFn: async () => {
      if (!restaurantId) {
        return { rows: [] as BillCancelLogRow[], migrationPending: false, queryWarnings: [] as string[] };
      }
      const since =
        daysRange === "1"
          ? startOfDay(new Date()).toISOString()
          : startOfDay(subDays(new Date(), Number(daysRange) || 30)).toISOString();

      let migrationPending = false;
      const dedicatedRows: BillCancelLogRow[] = [];

      const { data: cancelData, error: cancelErr } = await supabase
        .from("bill_cancellation_logs" as any)
        .select(
          "id, restaurant_id, restaurant_name, order_id, kitchen_order_id, bill_number, customer_name, bill_amount, payment_method, order_status_before, attempt_status, attempted_by, attempted_by_name, staff_role, approved_by_role, reason, items_summary, source, created_at",
        )
        .eq("restaurant_id", restaurantId)
        .gte("created_at", since)
        .order("created_at", { ascending: false })
        .limit(200);

      if (cancelErr) {
        const msg = `${cancelErr.message || ""} ${cancelErr.code || ""}`.toLowerCase();
        if (
          msg.includes("does not exist") ||
          msg.includes("42p01") ||
          msg.includes("pgrst205") ||
          msg.includes("schema cache")
        ) {
          migrationPending = true;
        } else {
          throw cancelErr;
        }
      } else {
        dedicatedRows.push(...((cancelData || []) as unknown as BillCancelLogRow[]));
      }

      // Also include cancelled orders & historical DELETE audit_logs not yet in bill_cancellation_logs
      const [cancelledOrdersRes, deletedAuditRes] = await Promise.all([
        supabase
          .from("orders")
          .select(
            "id, restaurant_id, customer_name, total, payment_method, status, source, items, created_at, updated_at",
          )
          .eq("restaurant_id", restaurantId)
          .eq("status", "cancelled")
          .gte("created_at", since)
          .order("created_at", { ascending: false })
          .limit(100),
        supabase
          .from("audit_logs")
          .select("id, restaurant_id, user_id, action, table_name, record_id, changes, description, created_at")
          .eq("restaurant_id", restaurantId)
          .eq("table_name", "orders")
          .gte("created_at", since)
          .order("created_at", { ascending: false })
          .limit(200),
      ]);

      const queryWarnings: string[] = [];
      if (cancelledOrdersRes.error) {
        queryWarnings.push(`orders: ${cancelledOrdersRes.error.message}`);
      }
      if (deletedAuditRes.error) {
        queryWarnings.push(`audit_logs: ${deletedAuditRes.error.message}`);
      }

      const relevantAuditRows = (deletedAuditRes.data || []).filter((a: any) => {
        const act = String(a.action || "").trim().toUpperCase();
        const ch = (a.changes && typeof a.changes === "object" ? a.changes : {}) as Record<string, any>;
        const newStatus = String(ch?.new?.status || ch?.new_values?.status || ch?.status || "").trim().toLowerCase();
        return act === "DELETE" || newStatus === "cancelled";
      });

      const auditUserIds = Array.from(
        new Set(
          relevantAuditRows
            .map((a: any) => a.user_id)
            .filter((id: unknown): id is string => typeof id === "string" && id.length > 0),
        ),
      );
      const profileNameMap = new Map<string, { name: string; role: string | null }>();
      if (auditUserIds.length > 0) {
        const { data: profs } = await supabase
          .from("profiles")
          .select("id, first_name, last_name, email, role, role_name_text")
          .in("id", auditUserIds);
        (profs || []).forEach((p: any) => {
          const full = [p.first_name, p.last_name].filter(Boolean).join(" ").trim();
          profileNameMap.set(p.id, {
            name: full || p.email || p.id.slice(0, 8),
            role: p.role_name_text || p.role || null,
          });
        });
      }

      const auditOrderIds = Array.from(
        new Set(
          [
            ...relevantAuditRows.map((a: any) => a.record_id),
            ...(cancelledOrdersRes.data || []).map((o: any) => o.id),
          ].filter((id: unknown): id is string => typeof id === "string" && id.length > 0),
        ),
      );
      const txByOrderId = new Map<string, any>();
      const koByOrderId = new Map<string, any>();
      if (auditOrderIds.length > 0) {
        const [txRes, koRes] = await Promise.all([
          supabase
            .from("pos_transactions")
            .select("order_id, kitchen_order_id, amount, payment_method, customer_name")
            .in("order_id", auditOrderIds),
          supabase
            .from("kitchen_orders")
            .select("id, order_id, table_number, source, items, customer_name")
            .in("order_id", auditOrderIds),
        ]);
        (txRes?.data || []).forEach((t: any) => {
          if (t?.order_id) txByOrderId.set(t.order_id, t);
        });
        (koRes?.data || []).forEach((k: any) => {
          if (k?.order_id) koByOrderId.set(k.order_id, k);
        });
      }

      const seenOrderIds = new Set(
        dedicatedRows.map((r) => r.order_id).filter(Boolean) as string[],
      );
      const merged: BillCancelLogRow[] = [...dedicatedRows];

      for (const o of (cancelledOrdersRes.data || []) as any[]) {
        if (seenOrderIds.has(o.id)) continue;
        seenOrderIds.add(o.id);
        const ko = koByOrderId.get(o.id);
        const tx = txByOrderId.get(o.id);
        const tableOrBill = ko?.table_number || ko?.source;
        const baseBill = o.customer_name || tx?.customer_name || `#${String(o.id).slice(0, 6)}`;
        const billLabel =
          tableOrBill && !String(baseBill).toLowerCase().includes(String(tableOrBill).toLowerCase())
            ? `${tableOrBill} (${baseBill})`
            : baseBill;
        merged.push({
          id: `order-${o.id}`,
          restaurant_id: o.restaurant_id,
          restaurant_name: restaurantName || null,
          order_id: o.id,
          kitchen_order_id: ko?.id || tx?.kitchen_order_id || null,
          bill_number: billLabel,
          customer_name: o.customer_name || tx?.customer_name || null,
          bill_amount: Number(o.total ?? tx?.amount ?? 0) || 0,
          payment_method: o.payment_method || tx?.payment_method || null,
          order_status_before: "cancelled",
          attempt_status: "approved",
          attempted_by: o.cancelled_by || null,
          attempted_by_name: o.cancelled_by_name || "Staff",
          staff_role: null,
          approved_by_role: o.cancel_approved_by || "cancelled_order",
          reason: o.cancellation_reason || "Cancelled order",
          items_summary: formatItemsSummary(o.items || ko?.items),
          source: o.source || ko?.source || "orders",
          created_at: o.cancelled_at || o.updated_at || o.created_at,
        });
      }

      for (const a of relevantAuditRows as any[]) {
        if (a.record_id && seenOrderIds.has(a.record_id)) continue;
        if (a.record_id) seenOrderIds.add(a.record_id);
        const ch = (a.changes && typeof a.changes === "object" ? a.changes : {}) as Record<string, any>;
        const snap =
          ch.old ||
          ch.old_values ||
          ch.deleted ||
          ch.new ||
          ch.new_values ||
          ch;
        const prof = a.user_id ? profileNameMap.get(a.user_id) : undefined;
        const tx = a.record_id ? txByOrderId.get(a.record_id) : undefined;
        const ko = a.record_id ? koByOrderId.get(a.record_id) : undefined;
        const tableLabel =
          ko?.table_number || snap?.table_number || snap?.table_name || ko?.source || null;
        const rawBill =
          snap?.bill_number ||
          snap?.customer_name ||
          tx?.customer_name ||
          ko?.customer_name ||
          null;
        const combinedBill =
          tableLabel &&
          rawBill &&
          !String(rawBill).toLowerCase().includes(String(tableLabel).toLowerCase())
            ? `${tableLabel} (${rawBill})`
            : rawBill ||
              tableLabel ||
              (a.record_id ? `#${String(a.record_id).slice(0, 6)}` : "Order");
        const rawAmount = snap?.total ?? snap?.amount ?? tx?.amount ?? null;
        const amountMissing =
          rawAmount === null || rawAmount === undefined || rawAmount === "";
        const rawReason = snap?.reason || snap?.cancellation_reason || null;
        merged.push({
          id: `audit-${a.id}`,
          restaurant_id: a.restaurant_id,
          restaurant_name: restaurantName || null,
          order_id: a.record_id || null,
          kitchen_order_id: ko?.id || tx?.kitchen_order_id || null,
          bill_number: combinedBill,
          customer_name: snap?.customer_name || tx?.customer_name || ko?.customer_name || null,
          bill_amount: amountMissing ? 0 : Number(rawAmount) || 0,
          amount_missing: amountMissing,
          payment_method: snap?.payment_method || tx?.payment_method || null,
          order_status_before: snap?.status || "deleted",
          attempt_status: "approved",
          attempted_by: a.user_id || null,
          attempted_by_name:
            prof?.name || snap?.attempted_by_name || (a.user_id ? String(a.user_id).slice(0, 8) : "Staff"),
          staff_role: prof?.role || null,
          approved_by_role: "legacy_delete",
          reason:
            rawReason ||
            (a.description && !/^Deleted orders record/i.test(String(a.description))
              ? a.description
              : null),
          items_summary: formatItemsSummary(snap?.items || ko?.items),
          source: snap?.source || ko?.source || "audit_logs",
          created_at: a.created_at,
        });
      }

      merged.sort((x, y) => (y.created_at || "").localeCompare(x.created_at || ""));
      return { rows: merged, migrationPending, queryWarnings };
    },
  });

  const logs = queryResult?.rows || [];
  const migrationPending = Boolean(queryResult?.migrationPending);
  const queryWarnings = queryResult?.queryWarnings || [];

  const filteredLogs = useMemo(() => {
    const q = search.trim().toLowerCase();
    return logs.filter((l) => {
      if (statusFilter !== "all" && l.attempt_status !== statusFilter) return false;
      if (!q) return true;
      return (
        (l.attempted_by_name || "").toLowerCase().includes(q) ||
        (l.bill_number || "").toLowerCase().includes(q) ||
        (l.customer_name || "").toLowerCase().includes(q) ||
        (l.items_summary || "").toLowerCase().includes(q) ||
        (l.reason || "").toLowerCase().includes(q) ||
        (l.payment_method || "").toLowerCase().includes(q)
      );
    });
  }, [logs, statusFilter, search]);

  const metrics = useMemo(() => {
    const approved = logs.filter((l) => l.attempt_status === "approved");
    const denied = logs.filter((l) => l.attempt_status === "denied");
    const cashCancels = approved.filter((l) =>
      (l.payment_method || "").toLowerCase().includes("cash"),
    );
    const totalApprovedAmt = approved.reduce((s, l) => s + Number(l.bill_amount || 0), 0);
    const totalCashCancelledAmt = cashCancels.reduce(
      (s, l) => s + Number(l.bill_amount || 0),
      0,
    );

    const byStaffMap = new Map<
      string,
      {
        key: string;
        name: string;
        approvedCount: number;
        deniedCount: number;
        cashCount: number;
        approvedAmount: number;
        lastAttemptAt: string;
      }
    >();

    for (const l of logs) {
      const displayName = l.attempted_by_name || "Staff";
      const key = l.attempted_by || displayName;
      const cur = byStaffMap.get(key) || {
        key,
        name: displayName,
        approvedCount: 0,
        deniedCount: 0,
        cashCount: 0,
        approvedAmount: 0,
        lastAttemptAt: l.created_at,
      };
      if (l.created_at >= cur.lastAttemptAt && displayName) {
        cur.name = displayName;
      }
      if (l.attempt_status === "approved") {
        cur.approvedCount += 1;
        cur.approvedAmount += Number(l.bill_amount || 0);
        if ((l.payment_method || "").toLowerCase().includes("cash")) {
          cur.cashCount += 1;
        }
      } else {
        cur.deniedCount += 1;
      }
      if (l.created_at > cur.lastAttemptAt) cur.lastAttemptAt = l.created_at;
      byStaffMap.set(key, cur);
    }

    const staffPatterns = Array.from(byStaffMap.values()).sort(
      (a, b) =>
        b.deniedCount * 3 +
        b.cashCount * 2 +
        b.approvedCount -
        (a.deniedCount * 3 + a.cashCount * 2 + a.approvedCount),
    );

    return {
      approvedCount: approved.length,
      deniedCount: denied.length,
      totalApprovedAmt,
      cashCancelsCount: cashCancels.length,
      totalCashCancelledAmt,
      staffPatterns,
    };
  }, [logs]);

  const handleExportCsv = () => {
    const headers = [
      "Timestamp",
      "Restaurant",
      "Status",
      "Cashier / Staff",
      "Staff Role",
      "Bill / Table",
      "Items",
      "Amount",
      "Payment Method",
      "Order Status Before",
      "Reason",
      "Source",
    ];
    const escape = (v: unknown) => {
      let s = String(v ?? "");
      if (/^[=+\-@\t\r]/.test(s)) {
        s = `'${s}`;
      }
      return `"${s.replace(/"/g, '""')}"`;
    };
    const rows = filteredLogs.map((l) => [
      format(new Date(l.created_at), "yyyy-MM-dd HH:mm:ss"),
      l.restaurant_name || restaurantName || l.restaurant_id,
      l.attempt_status.toUpperCase(),
      l.attempted_by_name,
      l.staff_role || "",
      l.bill_number || l.customer_name || "",
      l.items_summary || "",
      l.amount_missing ? "N/A (Pre-PIN delete)" : Number(l.bill_amount || 0).toFixed(2),
      l.payment_method || "unpaid",
      l.order_status_before || "",
      l.reason || "",
      l.source,
    ]);
    const csv = [headers, ...rows].map((r) => r.map(escape).join(",")).join("\n");
    const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `bill-cancellations-${format(new Date(), "yyyy-MM-dd")}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  };

  return (
    <div className="space-y-6">
      {migrationPending && (
        <div className="rounded-xl border border-amber-400/60 bg-amber-50 dark:bg-amber-950/30 p-3 text-xs text-amber-900 dark:text-amber-200 flex items-start gap-2">
          <AlertTriangle className="h-4 w-4 text-amber-600 shrink-0 mt-0.5" />
          <div>
            <span className="font-bold">Database migration pending:</span>{" "}
            Apply{" "}
            <code>20261212000001_fix_kitchen_order_type_and_bill_cancel_theft_prevention.sql</code>{" "}
            in your Supabase SQL Editor and run{" "}
            <code>NOTIFY pgrst, &apos;reload schema&apos;;</code> to enable Manager PIN lock and{" "}
            <code>bill_cancellation_logs</code>.
          </div>
        </div>
      )}

      {queryWarnings.length > 0 && (
        <div className="rounded-xl border border-red-400/60 bg-red-50 dark:bg-red-950/30 p-3 text-xs text-red-900 dark:text-red-200">
          <span className="font-bold">Query warning:</span> {queryWarnings.join(" | ")}
        </div>
      )}

      {/* KPI Cards */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3 sm:gap-4">
        <Card className="border-red-200 dark:border-red-900/40">
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <p className="text-xs font-semibold uppercase text-muted-foreground">
                Blocked Attempts
              </p>
              <ShieldAlert className="h-4 w-4 text-red-500" />
            </div>
            <p className="text-2xl font-extrabold text-red-600 dark:text-red-400 mt-1">
              {metrics.deniedCount}
            </p>
            <p className="text-[11px] text-muted-foreground mt-0.5">
              Access Denied (wrong/no PIN)
            </p>
          </CardContent>
        </Card>

        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <p className="text-xs font-semibold uppercase text-muted-foreground">
                Approved Cancels
              </p>
              <Ban className="h-4 w-4 text-orange-500" />
            </div>
            <p className="text-2xl font-extrabold mt-1">
              {metrics.approvedCount}
            </p>
            <p className="text-[11px] text-muted-foreground mt-0.5">
              Total {currencySymbol}
              {metrics.totalApprovedAmt.toFixed(0)}
            </p>
          </CardContent>
        </Card>

        <Card className="border-amber-200 dark:border-amber-900/40">
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <p className="text-xs font-semibold uppercase text-muted-foreground">
                Cash Bills Cancelled
              </p>
              <Banknote className="h-4 w-4 text-amber-600" />
            </div>
            <p className="text-2xl font-extrabold text-amber-600 dark:text-amber-400 mt-1">
              {metrics.cashCancelsCount}
            </p>
            <p className="text-[11px] text-muted-foreground mt-0.5">
              {currencySymbol}
              {metrics.totalCashCancelledAmt.toFixed(0)} cash voided
            </p>
          </CardContent>
        </Card>

        <Card>
          <CardContent className="p-4">
            <div className="flex items-center justify-between">
              <p className="text-xs font-semibold uppercase text-muted-foreground">
                Top Cancelling Staff
              </p>
              <UserX className="h-4 w-4 text-purple-500" />
            </div>
            <p className="text-lg font-extrabold truncate mt-1">
              {metrics.staffPatterns[0]?.name || "None"}
            </p>
            <p className="text-[11px] text-muted-foreground mt-0.5">
              {metrics.staffPatterns[0]
                ? `${metrics.staffPatterns[0].approvedCount} ok · ${metrics.staffPatterns[0].deniedCount} denied`
                : "No activity in period"}
            </p>
          </CardContent>
        </Card>
      </div>

      {/* Cashier Pattern Detection */}
      {metrics.staffPatterns.length > 0 && (
        <Card>
          <CardHeader className="pb-3">
            <CardTitle className="text-base font-bold flex items-center gap-2">
              <AlertTriangle className="h-4 w-4 text-amber-500" />
              Staff Cancellation Pattern Analysis
            </CardTitle>
            <CardDescription>
              Spot cashiers who frequently attempt or approve cash bill voids.
            </CardDescription>
          </CardHeader>
          <CardContent>
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b text-left text-xs uppercase text-muted-foreground">
                    <th className="py-2 pr-4">Staff / Cashier</th>
                    <th className="py-2 pr-4">Approved Cancels</th>
                    <th className="py-2 pr-4">Cash Cancels</th>
                    <th className="py-2 pr-4">Denied Attempts</th>
                    <th className="py-2 pr-4">Cancelled Value</th>
                    <th className="py-2">Risk Flag</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {metrics.staffPatterns.map((s) => {
                    const highRisk = s.deniedCount >= 2 || s.cashCount >= 3 || s.approvedCount >= 5;
                    const watch = !highRisk && (s.deniedCount >= 1 || s.cashCount >= 1);
                    return (
                      <tr key={s.key}>
                        <td className="py-2.5 pr-4 font-semibold">{s.name}</td>
                        <td className="py-2.5 pr-4">{s.approvedCount}</td>
                        <td className="py-2.5 pr-4 font-medium text-amber-600 dark:text-amber-400">
                          {s.cashCount}
                        </td>
                        <td className="py-2.5 pr-4 font-bold text-red-600 dark:text-red-400">
                          {s.deniedCount}
                        </td>
                        <td className="py-2.5 pr-4 font-semibold">
                          {currencySymbol}
                          {s.approvedAmount.toFixed(2)}
                        </td>
                        <td className="py-2.5">
                          {highRisk ? (
                            <Badge variant="destructive">High Risk</Badge>
                          ) : watch ? (
                            <Badge className="bg-amber-500/15 text-amber-700 dark:text-amber-300 border-amber-500/30">
                              Watch
                            </Badge>
                          ) : (
                            <Badge variant="secondary">Normal</Badge>
                          )}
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

      {/* Full Timestamped Log */}
      <Card>
        <CardHeader className="pb-3">
          <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
            <div>
              <CardTitle className="text-base font-bold">
                Full Bill Cancellation &amp; Access Denied Log
              </CardTitle>
              <CardDescription>
                Every approved void and blocked PIN attempt with timestamp.
              </CardDescription>
            </div>
            <div className="flex flex-wrap items-center gap-2">
              <Button
                variant="outline"
                size="sm"
                onClick={() => refetch()}
                disabled={isFetching}
              >
                <RefreshCw
                  className={`h-3.5 w-3.5 mr-1 ${isFetching ? "animate-spin" : ""}`}
                />
                Refresh
              </Button>
              <Button
                variant="outline"
                size="sm"
                onClick={handleExportCsv}
                disabled={filteredLogs.length === 0}
              >
                <Download className="h-3.5 w-3.5 mr-1" />
                Export CSV
              </Button>
            </div>
          </div>

          <div className="flex flex-col sm:flex-row gap-2 pt-2">
            <div className="relative flex-1">
              <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
              <Input
                placeholder="Search cashier, bill, reason, or payment method..."
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                className="pl-9"
              />
            </div>
            <Select value={statusFilter} onValueChange={setStatusFilter}>
              <SelectTrigger className="w-full sm:w-44">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="all">All Attempts</SelectItem>
                <SelectItem value="denied">Access Denied Only</SelectItem>
                <SelectItem value="approved">Approved Cancels</SelectItem>
              </SelectContent>
            </Select>
            <Select value={daysRange} onValueChange={setDaysRange}>
              <SelectTrigger className="w-full sm:w-36">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="1">Today</SelectItem>
                <SelectItem value="7">Last 7 days</SelectItem>
                <SelectItem value="30">Last 30 days</SelectItem>
                <SelectItem value="90">Last 90 days</SelectItem>
              </SelectContent>
            </Select>
          </div>
        </CardHeader>
        <CardContent>
          {isLoading ? (
            <div className="py-10 text-center text-sm text-muted-foreground">
              Loading audit trail...
            </div>
          ) : filteredLogs.length === 0 ? (
            <div className="py-10 text-center text-sm text-muted-foreground">
              No bill cancellation records in this period.
            </div>
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b text-left text-xs uppercase text-muted-foreground">
                    <th className="py-2 pr-4">Time</th>
                    <th className="py-2 pr-4">Restaurant</th>
                    <th className="py-2 pr-4">Result</th>
                    <th className="py-2 pr-4">Staff (Who)</th>
                    <th className="py-2 pr-4">Table / Bill</th>
                    <th className="py-2 pr-4">Menu Items</th>
                    <th className="py-2 pr-4">Amount</th>
                    <th className="py-2">Method</th>
                  </tr>
                </thead>
                <tbody className="divide-y">
                  {filteredLogs.map((l) => {
                    const isCash = (l.payment_method || "")
                      .toLowerCase()
                      .includes("cash");
                    return (
                      <tr key={l.id} className="hover:bg-muted/40">
                        <td className="py-2.5 pr-4 whitespace-nowrap text-xs text-muted-foreground">
                          {format(new Date(l.created_at), "dd MMM, hh:mm a")}
                        </td>
                        <td className="py-2.5 pr-4 text-xs font-medium">
                          {l.restaurant_name || restaurantName || "—"}
                        </td>
                        <td className="py-2.5 pr-4">
                          {l.attempt_status === "denied" ? (
                            <Badge variant="destructive" className="gap-1">
                              <ShieldAlert className="h-3 w-3" />
                              ACCESS DENIED
                            </Badge>
                          ) : (
                            <Badge
                              variant="outline"
                              className="gap-1 border-amber-500/40 text-amber-700 dark:text-amber-300"
                            >
                              <CheckCircle2 className="h-3 w-3" />
                              CANCELLED
                            </Badge>
                          )}
                        </td>
                        <td className="py-2.5 pr-4 font-medium">
                          <div>{l.attempted_by_name}</div>
                          {(l.staff_role || l.source) && (
                            <div className="text-[11px] text-muted-foreground">
                              {[l.staff_role, l.source].filter(Boolean).join(" · ")}
                            </div>
                          )}
                        </td>
                        <td className="py-2.5 pr-4">
                          <div>{l.bill_number || l.customer_name || "Bill"}</div>
                          {l.customer_name &&
                            l.bill_number &&
                            !l.bill_number.toLowerCase().includes(l.customer_name.toLowerCase()) && (
                              <div className="text-[11px] text-muted-foreground">
                                {l.customer_name}
                              </div>
                            )}
                        </td>
                        <td className="py-2.5 pr-4 text-xs max-w-[260px]">
                          <div
                            className="font-medium text-foreground truncate"
                            title={l.items_summary || ""}
                          >
                            {l.items_summary ||
                              (l.approved_by_role === "legacy_delete"
                                ? "Not recorded (pre-PIN hard delete)"
                                : "—")}
                          </div>
                          {l.reason && (
                            <div
                              className="text-[11px] text-muted-foreground truncate"
                              title={l.reason}
                            >
                              Reason: {l.reason}
                            </div>
                          )}
                        </td>
                        <td
                          className="py-2.5 pr-4 font-bold"
                          title={
                            l.amount_missing
                              ? "No amount saved before theft-prevention update"
                              : ""
                          }
                        >
                          {l.amount_missing ? (
                            <span className="text-xs font-normal text-muted-foreground">
                              N/A
                            </span>
                          ) : (
                            `${currencySymbol}${Number(l.bill_amount || 0).toFixed(2)}`
                          )}
                        </td>
                        <td className="py-2.5">
                          <Badge
                            variant={isCash ? "default" : "secondary"}
                            className={
                              isCash
                                ? "bg-amber-600 hover:bg-amber-600 text-white"
                                : ""
                            }
                          >
                            {(l.payment_method || "unpaid").toUpperCase()}
                          </Badge>
                        </td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </CardContent>
      </Card>
    </div>
  );
};
