import React, { useState, useEffect } from "react";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Button } from "@/components/ui/button";
import { ScrollArea } from "@/components/ui/scroll-area";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useAuth } from "@/hooks/useAuth";
import { BillCancellationReport } from "@/components/Reporting/BillCancellationReport";
import {
  Shield,
  Search,
  Download,
  Eye,
  EyeOff,
  Calendar,
  Loader2,
  RefreshCw,
  Database,
  Edit,
  Trash2,
  Plus,
  ChevronDown,
  FileText,
  User,
  Banknote,
  ShieldAlert,
  Clock,
} from "lucide-react";
import { format, subDays, startOfDay, endOfDay } from "date-fns";

interface AuditLog {
  id: string;
  action: string;
  table_name: string;
  record_id: string | null;
  changes: Record<string, any> | null;
  description?: string | null;
  old_values: Record<string, any> | null;
  new_values: Record<string, any> | null;
  ip_address?: string | null;
  created_at: string;
  user_id: string | null;
  // Enriched UI fields (resolved via batched lookups)
  user_name?: string | null;
  user_email?: string | null;
  user_role?: string | null;
  order_summary?: {
    total: number | null;
    payment_method: string | null;
    customer_name: string | null;
    table_name: string | null;
    status: string | null;
    reason: string | null;
    items: string[];
    cancelled_by_name: string | null;
  } | null;
}

interface ProfileLookup {
  id: string;
  first_name: string | null;
  last_name: string | null;
  email: string | null;
  role: string | null;
  role_name_text: string | null;
}

function extractOrderSnapshot(
  primary: Record<string, any> | null | undefined,
  fallback?: Record<string, any> | null | undefined,
  cancelLog?: Record<string, any> | null | undefined,
  posTx?: Record<string, any> | null | undefined,
  kitchenOrder?: Record<string, any> | null | undefined,
): AuditLog["order_summary"] {
  const src =
    primary && Object.keys(primary).length > 0
      ? primary
      : fallback && Object.keys(fallback).length > 0
        ? fallback
        : null;

  if (!src && !cancelLog && !posTx && !kitchenOrder) return null;

  const rawTotal =
    src?.total ?? src?.amount ?? fallback?.total ?? fallback?.amount ?? posTx?.amount ?? cancelLog?.bill_amount ?? null;
  const total =
    rawTotal !== null && rawTotal !== undefined && !Number.isNaN(Number(rawTotal))
      ? Number(rawTotal)
      : null;

  const payment_method =
    src?.payment_method || fallback?.payment_method || posTx?.payment_method || cancelLog?.payment_method || null;
  const table_name =
    kitchenOrder?.table_number ||
    src?.table_number ||
    src?.table_name ||
    fallback?.table_number ||
    kitchenOrder?.source ||
    null;
  const customer_name =
    src?.customer_name ||
    fallback?.customer_name ||
    posTx?.customer_name ||
    kitchenOrder?.customer_name ||
    cancelLog?.customer_name ||
    cancelLog?.bill_number ||
    null;
  const status = src?.status || fallback?.status || kitchenOrder?.status || cancelLog?.attempt_status || null;
  const reason =
    src?.cancellation_reason || src?.nc_reason || fallback?.cancellation_reason || cancelLog?.reason || null;
  const cancelled_by_name =
    src?.cancelled_by_name || fallback?.cancelled_by_name || cancelLog?.attempted_by_name || null;

  const rawItems = Array.isArray(src?.items)
    ? src.items
    : Array.isArray(fallback?.items)
      ? fallback.items
      : Array.isArray(kitchenOrder?.items)
        ? kitchenOrder.items
        : null;

  let items: string[] = [];
  if (rawItems) {
    items = rawItems.map((item: any) =>
      typeof item === "string"
        ? item
        : `${item?.quantity ?? 1}x ${item?.name ?? "Item"}${item?.price != null ? ` @${item.price}` : ""}`,
    );
  } else if (typeof cancelLog?.items_summary === "string" && cancelLog.items_summary) {
    items = [cancelLog.items_summary];
  }

  return {
    total,
    payment_method,
    customer_name,
    table_name,
    status,
    reason,
    items,
    cancelled_by_name,
  };
}

export function AuditLogTab() {
  const { restaurantId, restaurantName } = useRestaurantId();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { user, isRole } = useAuth();
  const [auditLogs, setAuditLogs] = useState<AuditLog[]>([]);
  const [loading, setLoading] = useState(true);
  const [searchTerm, setSearchTerm] = useState("");
  const [actionFilter, setActionFilter] = useState("all");
  const [tableFilter, setTableFilter] = useState("all");
  const [dateFilter, setDateFilter] = useState("7days");
  const [showLoadMore, setShowLoadMore] = useState(false);
  const [offset, setOffset] = useState(0);
  const LIMIT = 50;

  const canViewCancellations = Boolean(
    user?.role_has_full_access ||
      (typeof isRole === "function" &&
        (isRole("owner") || isRole("admin") || isRole("manager"))),
  );

  useEffect(() => {
    loadAuditLogs(true);
  }, [restaurantId, dateFilter]);

  const getDateRange = () => {
    const now = new Date();
    switch (dateFilter) {
      case "today":
        return { start: startOfDay(now), end: endOfDay(now) };
      case "7days":
        return { start: startOfDay(subDays(now, 7)), end: endOfDay(now) };
      case "30days":
        return { start: startOfDay(subDays(now, 30)), end: endOfDay(now) };
      case "90days":
        return { start: startOfDay(subDays(now, 90)), end: endOfDay(now) };
      default:
        return { start: startOfDay(subDays(now, 7)), end: endOfDay(now) };
    }
  };

  const enrichLogs = async (rawRows: any[]): Promise<AuditLog[]> => {
    if (rawRows.length === 0) return [];

    const userIds = Array.from(
      new Set(
        rawRows
          .map((r) => r.user_id)
          .filter((id): id is string => typeof id === "string" && id.length > 0),
      ),
    );
    const orderRecordIds = Array.from(
      new Set(
        rawRows
          .filter((r) => r.table_name === "orders" && r.record_id)
          .map((r) => String(r.record_id)),
      ),
    );

    const profileMap = new Map<string, ProfileLookup>();
    const orderMap = new Map<string, Record<string, any>>();
    const cancelLogMap = new Map<string, Record<string, any>>();
    const txMap = new Map<string, Record<string, any>>();
    const koMap = new Map<string, Record<string, any>>();

    const lookups: Promise<void>[] = [];

    if (userIds.length > 0) {
      lookups.push(
        (async () => {
          const { data: profiles } = await supabase
            .from("profiles")
            .select("id, first_name, last_name, email, role, role_name_text")
            .in("id", userIds);
          (profiles || []).forEach((p: any) => {
            profileMap.set(p.id, p);
          });
        })(),
      );
    }

    if (orderRecordIds.length > 0) {
      lookups.push(
        (async () => {
          const { data: ordersData } = await supabase
            .from("orders")
            .select(
              "id, customer_name, total, payment_method, status, order_type, cancellation_reason, cancelled_by_name, cancelled_at, items",
            )
            .in("id", orderRecordIds);
          (ordersData || []).forEach((o: any) => {
            orderMap.set(o.id, o);
          });
        })(),
      );

      lookups.push(
        (async () => {
          const res = await supabase
            .from("pos_transactions")
            .select("order_id, kitchen_order_id, amount, payment_method, customer_name")
            .in("order_id", orderRecordIds);
          (res?.data || []).forEach((t: any) => {
            if (t?.order_id) txMap.set(t.order_id, t);
          });
        })(),
        (async () => {
          const res = await supabase
            .from("kitchen_orders")
            .select("id, order_id, table_number, source, items, customer_name, status")
            .in("order_id", orderRecordIds);
          (res?.data || []).forEach((k: any) => {
            if (k?.order_id) koMap.set(k.order_id, k);
          });
        })(),
      );

      if (canViewCancellations) {
        lookups.push(
          (async () => {
            const { data: cancelData } = await supabase
              .from("bill_cancellation_logs" as any)
              .select(
                "order_id, attempt_status, attempted_by_name, staff_role, bill_amount, payment_method, reason, items_summary, bill_number, customer_name",
              )
              .in("order_id", orderRecordIds);
            (cancelData || []).forEach((c: any) => {
              if (c.order_id) cancelLogMap.set(c.order_id, c);
            });
          })(),
        );
      }
    }

    await Promise.all(lookups);

    return rawRows.map((log) => {
      const prof = log.user_id ? profileMap.get(log.user_id) : undefined;
      const fullName = prof
        ? [prof.first_name, prof.last_name].filter(Boolean).join(" ").trim()
        : "";
      const cancelLog = log.record_id ? cancelLogMap.get(log.record_id) : undefined;
      const liveOrder = log.record_id ? orderMap.get(log.record_id) : undefined;
      const posTx = log.record_id ? txMap.get(log.record_id) : undefined;
      const kitchenOrder = log.record_id ? koMap.get(log.record_id) : undefined;

      const ch = (log.changes && typeof log.changes === "object" ? log.changes : null) as Record<
        string,
        any
      > | null;
      const oldValues =
        log.old_values ||
        ch?.old ||
        ch?.old_values ||
        ch?.deleted ||
        (String(log.action || "").toUpperCase() === "DELETE" && ch && !ch.new && !ch.new_values
          ? ch
          : null);
      const newValues =
        log.new_values ||
        ch?.new ||
        ch?.new_values ||
        (String(log.action || "").toUpperCase() !== "DELETE" && ch && !ch.old && !ch.old_values
          ? ch
          : null);

      const isOrderLog = log.table_name === "orders";
      const orderSummary = isOrderLog
        ? extractOrderSnapshot(
            oldValues,
            newValues || liveOrder,
            cancelLog,
            posTx,
            kitchenOrder,
          ) ||
          (liveOrder || cancelLog || posTx || kitchenOrder
            ? extractOrderSnapshot(liveOrder || null, null, cancelLog, posTx, kitchenOrder)
            : null)
        : null;

      return {
        ...log,
        old_values: oldValues,
        new_values: newValues,
        user_name:
          fullName ||
          orderSummary?.cancelled_by_name ||
          newValues?.attempted_by_name ||
          oldValues?.attempted_by_name ||
          prof?.email ||
          null,
        user_email: prof?.email || null,
        user_role: prof?.role_name_text || prof?.role || cancelLog?.staff_role || null,
        order_summary: orderSummary,
      };
    });
  };

  const [loadError, setLoadError] = useState<string | null>(null);

  const loadAuditLogs = async (reset = false) => {
    if (!restaurantId) return;

    setLoading(true);
    setLoadError(null);
    const currentOffset = reset ? 0 : offset;
    const { start, end } = getDateRange();

    const { data, error, count } = await supabase
      .from("audit_logs")
      .select(
        "id, action, table_name, record_id, changes, description, ip_address, created_at, user_id",
        { count: "exact" },
      )
      .eq("restaurant_id", restaurantId)
      .gte("created_at", start.toISOString())
      .lte("created_at", end.toISOString())
      .order("created_at", { ascending: false })
      .range(currentOffset, currentOffset + LIMIT - 1);

    if (error) {
      setLoadError(error.message);
    } else if (data) {
      const enriched = await enrichLogs(data);
      if (reset) {
        setAuditLogs(enriched);
        setOffset(LIMIT);
      } else {
        setAuditLogs((prev) => [...prev, ...enriched]);
        setOffset(currentOffset + LIMIT);
      }
      setShowLoadMore((count || 0) > currentOffset + LIMIT);
    }
    setLoading(false);
  };

  const filteredLogs = auditLogs.filter((log) => {
    const q = searchTerm.trim().toLowerCase();
    const matchesSearch =
      !q ||
      (log.table_name || "").toLowerCase().includes(q) ||
      (log.action || "").toLowerCase().includes(q) ||
      (log.user_name || "").toLowerCase().includes(q) ||
      (log.user_email || "").toLowerCase().includes(q) ||
      (log.record_id || "").toLowerCase().includes(q) ||
      (log.order_summary?.customer_name || "").toLowerCase().includes(q) ||
      (log.order_summary?.reason || "").toLowerCase().includes(q);
    const matchesAction = actionFilter === "all" || log.action === actionFilter;
    const matchesTable = tableFilter === "all" || log.table_name === tableFilter;

    return matchesSearch && matchesAction && matchesTable;
  });

  const getActionColor = (action: string) => {
    switch (action?.toUpperCase()) {
      case "INSERT":
      case "CREATE":
        return "bg-gradient-to-r from-green-500 to-emerald-600 text-white";
      case "UPDATE":
        return "bg-gradient-to-r from-blue-500 to-indigo-600 text-white";
      case "DELETE":
        return "bg-gradient-to-r from-red-500 to-pink-600 text-white";
      default:
        return "bg-gray-500 text-white";
    }
  };

  const getActionIcon = (action: string) => {
    switch (action?.toUpperCase()) {
      case "INSERT":
      case "CREATE":
        return <Plus className="h-3 w-3" />;
      case "UPDATE":
        return <Edit className="h-3 w-3" />;
      case "DELETE":
        return <Trash2 className="h-3 w-3" />;
      default:
        return <Database className="h-3 w-3" />;
    }
  };

  const exportLogs = () => {
    const escape = (v: unknown) => {
      let s = String(v ?? "");
      if (/^[=+\-@\t\r]/.test(s)) {
        s = `'${s}`;
      }
      return `"${s.replace(/"/g, '""')}"`;
    };
    const headers = [
      "Timestamp",
      "Restaurant",
      "Action",
      "Table",
      "Record ID",
      "User Name",
      "User Role",
      "User ID",
      "Order Total",
      "Payment Method",
      "Customer",
      "Reason",
    ];
    const csvRows = filteredLogs.map((log) => [
      format(new Date(log.created_at), "yyyy-MM-dd HH:mm:ss"),
      restaurantName || restaurantId || "",
      log.action,
      log.table_name,
      log.record_id || "",
      log.user_name || "System",
      log.user_role || "",
      log.user_id || "",
      log.order_summary?.total !== null && log.order_summary?.total !== undefined
        ? log.order_summary.total.toFixed(2)
        : "",
      log.order_summary?.payment_method || "",
      log.order_summary?.customer_name || "",
      log.order_summary?.reason || "",
    ]);

    const csvContent = [headers, ...csvRows]
      .map((row) => row.map(escape).join(","))
      .join("\n");

    const blob = new Blob([csvContent], { type: "text/csv;charset=utf-8;" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `audit-logs-${format(new Date(), "yyyy-MM-dd")}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  };

  const uniqueTables = [...new Set(auditLogs.map((log) => log.table_name).filter(Boolean))];
  const uniqueActions = [...new Set(auditLogs.map((log) => log.action).filter(Boolean))];

  return (
    <div className="space-y-6">
      <Card className="bg-white/90 dark:bg-gray-800/90 backdrop-blur-lg border border-white/30 dark:border-gray-700/30 rounded-3xl shadow-2xl">
        <CardHeader className="pb-4 border-b border-gray-100 dark:border-gray-700">
          <CardTitle className="text-2xl font-bold text-gray-900 dark:text-white flex items-center gap-3">
            <div className="p-3 bg-gradient-to-r from-purple-500 to-indigo-600 rounded-xl shadow-lg">
              <Shield className="h-6 w-6 text-white" />
            </div>
            System Audit Log
          </CardTitle>
          <CardDescription className="text-gray-600 dark:text-gray-400 mt-2 text-base">
            Track critical changes, order deletions, staff details, amounts, and reasons
            {restaurantName ? ` for ${restaurantName}` : ""}.
          </CardDescription>
        </CardHeader>
        <CardContent className="p-6">
          <Tabs defaultValue="system" className="space-y-5">
            {canViewCancellations && (
              <TabsList className="grid w-full max-w-md grid-cols-2">
                <TabsTrigger value="system" className="flex items-center gap-2">
                  <Database className="h-4 w-4" />
                  All System Logs
                </TabsTrigger>
                <TabsTrigger value="cancellations" className="flex items-center gap-2">
                  <ShieldAlert className="h-4 w-4 text-red-500" />
                  Order Cancellations
                </TabsTrigger>
              </TabsList>
            )}

            <TabsContent value="system" className="space-y-6 mt-0">
              {/* Filters */}
              <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-5 gap-4">
                <div className="lg:col-span-2">
                  <Label className="text-sm font-semibold text-gray-700 dark:text-gray-300 mb-2 block">
                    Search
                  </Label>
                  <div className="relative">
                    <Search className="absolute left-3 top-1/2 transform -translate-y-1/2 h-4 w-4 text-gray-400" />
                    <Input
                      placeholder="Search by staff name, table, customer, reason, ID..."
                      value={searchTerm}
                      onChange={(e) => setSearchTerm(e.target.value)}
                      className="pl-10 bg-white dark:bg-gray-700 border-gray-200 dark:border-gray-600 rounded-xl"
                    />
                  </div>
                </div>

                <div>
                  <Label className="text-sm font-semibold text-gray-700 dark:text-gray-300 mb-2 block">
                    <Calendar className="h-4 w-4 inline mr-1" />
                    Date Range
                  </Label>
                  <Select value={dateFilter} onValueChange={(value) => setDateFilter(value)}>
                    <SelectTrigger className="bg-white dark:bg-gray-700 border-gray-200 dark:border-gray-600 rounded-xl">
                      <SelectValue placeholder="Select range" />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="today">Today</SelectItem>
                      <SelectItem value="7days">Last 7 Days</SelectItem>
                      <SelectItem value="30days">Last 30 Days</SelectItem>
                      <SelectItem value="90days">Last 90 Days</SelectItem>
                    </SelectContent>
                  </Select>
                </div>

                <div>
                  <Label className="text-sm font-semibold text-gray-700 dark:text-gray-300 mb-2 block">
                    Action
                  </Label>
                  <Select value={actionFilter} onValueChange={setActionFilter}>
                    <SelectTrigger className="bg-white dark:bg-gray-700 border-gray-200 dark:border-gray-600 rounded-xl">
                      <SelectValue placeholder="All Actions" />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="all">All Actions</SelectItem>
                      {uniqueActions.map((action) => (
                        <SelectItem key={action} value={action}>
                          {action}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>

                <div>
                  <Label className="text-sm font-semibold text-gray-700 dark:text-gray-300 mb-2 block">
                    Table
                  </Label>
                  <Select value={tableFilter} onValueChange={setTableFilter}>
                    <SelectTrigger className="bg-white dark:bg-gray-700 border-gray-200 dark:border-gray-600 rounded-xl">
                      <SelectValue placeholder="All Tables" />
                    </SelectTrigger>
                    <SelectContent>
                      <SelectItem value="all">All Tables</SelectItem>
                      {uniqueTables.map((table) => (
                        <SelectItem key={table} value={table}>
                          {table}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
              </div>

              {/* Action Buttons */}
              <div className="flex items-center justify-between">
                <div className="flex items-center gap-2">
                  <Badge
                    variant="secondary"
                    className="bg-purple-100 dark:bg-purple-900/30 text-purple-700 dark:text-purple-300"
                  >
                    {filteredLogs.length} records
                  </Badge>
                </div>
                <div className="flex gap-2">
                  <Button
                    variant="outline"
                    onClick={() => loadAuditLogs(true)}
                    className="bg-white dark:bg-gray-700 border-gray-200 dark:border-gray-600 rounded-xl"
                  >
                    <RefreshCw className="h-4 w-4 mr-2" />
                    Refresh
                  </Button>
                  <Button
                    variant="outline"
                    onClick={exportLogs}
                    className="bg-white dark:bg-gray-700 border-gray-200 dark:border-gray-600 rounded-xl"
                  >
                    <Download className="h-4 w-4 mr-2" />
                    Export CSV
                  </Button>
                </div>
              </div>

              {/* Audit Log List */}
              {loadError && (
                <div className="rounded-xl border border-red-400/60 bg-red-50 dark:bg-red-950/30 p-3 text-xs text-red-900 dark:text-red-200">
                  Failed to load audit logs: {loadError}
                </div>
              )}
              <ScrollArea className="h-[520px] pr-4">
                <div className="space-y-3">
                  {loading && auditLogs.length === 0 ? (
                    <div className="flex flex-col items-center justify-center py-12">
                      <Loader2 className="w-8 h-8 animate-spin text-indigo-600 mb-4" />
                      <p className="text-gray-600 dark:text-gray-400">Loading audit logs...</p>
                    </div>
                  ) : filteredLogs.length === 0 ? (
                    <div className="flex flex-col items-center justify-center py-12">
                      <FileText className="w-12 h-12 text-gray-300 dark:text-gray-600 mb-4" />
                      <p className="text-gray-600 dark:text-gray-400">No audit logs found</p>
                      <p className="text-sm text-gray-500 dark:text-gray-500">
                        Try adjusting your filters
                      </p>
                    </div>
                  ) : (
                    <>
                      {filteredLogs.map((log) => (
                        <AuditLogItem
                          key={log.id}
                          log={log}
                          restaurantName={restaurantName}
                          currencySymbol={currencySymbol}
                          getActionColor={getActionColor}
                          getActionIcon={getActionIcon}
                        />
                      ))}
                      {showLoadMore && (
                        <div className="flex justify-center pt-4">
                          <Button
                            variant="outline"
                            onClick={() => loadAuditLogs(false)}
                            disabled={loading}
                            className="bg-white dark:bg-gray-700 border-gray-200 dark:border-gray-600 rounded-xl"
                          >
                            {loading ? (
                              <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                            ) : (
                              <ChevronDown className="h-4 w-4 mr-2" />
                            )}
                            Load More
                          </Button>
                        </div>
                      )}
                    </>
                  )}
                </div>
              </ScrollArea>
            </TabsContent>

            {canViewCancellations && (
              <TabsContent value="cancellations" className="mt-0">
                <BillCancellationReport />
              </TabsContent>
            )}
          </Tabs>
        </CardContent>
      </Card>
    </div>
  );
}

function AuditLogItem({
  log,
  restaurantName,
  currencySymbol,
  getActionColor,
  getActionIcon,
}: {
  log: AuditLog;
  restaurantName: string | null;
  currencySymbol: string;
  getActionColor: (action: string) => string;
  getActionIcon: (action: string) => React.ReactNode;
}) {
  const [showDetails, setShowDetails] = useState(false);
  const os = log.order_summary;
  const displayUser =
    log.user_name || (log.user_id ? `${log.user_id.substring(0, 8)}...` : "System");

  return (
    <div className="bg-white dark:bg-gray-800 border border-gray-200 dark:border-gray-700 rounded-xl p-4 transition-all duration-200 hover:shadow-md">
      <div className="flex items-start justify-between gap-2">
        <div className="flex items-center gap-3 flex-wrap">
          <Badge
            className={`${getActionColor(log.action)} flex items-center gap-1 px-3 py-1`}
          >
            {getActionIcon(log.action)}
            {log.action}
          </Badge>
          <div className="flex items-center gap-2 flex-wrap">
            <span className="font-semibold text-gray-900 dark:text-white">
              {log.table_name}
            </span>
            <span className="text-sm text-gray-500 dark:text-gray-400 flex items-center gap-1">
              <Clock className="h-3.5 w-3.5" />
              {format(new Date(log.created_at), "MMM dd, yyyy HH:mm:ss")}
            </span>
            {os?.total !== null && os?.total !== undefined && (
              <Badge variant="secondary" className="font-bold">
                {currencySymbol}
                {os.total.toFixed(2)}
              </Badge>
            )}
            {os?.payment_method && (
              <Badge
                variant="outline"
                className={
                  os.payment_method.toLowerCase().includes("cash")
                    ? "border-amber-500/50 bg-amber-500/10 text-amber-700 dark:text-amber-300 font-semibold"
                    : ""
                }
              >
                <Banknote className="h-3 w-3 mr-1" />
                {os.payment_method.toUpperCase()}
              </Badge>
            )}
          </div>
        </div>

        <Button
          variant="ghost"
          size="sm"
          onClick={() => setShowDetails(!showDetails)}
          className="text-gray-500 hover:text-gray-700 dark:text-gray-400 dark:hover:text-gray-200 shrink-0"
        >
          {showDetails ? (
            <>
              <EyeOff className="h-4 w-4 mr-1" />
              Hide
            </>
          ) : (
            <>
              <Eye className="h-4 w-4 mr-1" />
              Details
            </>
          )}
        </Button>
      </div>

      {/* Key summary row: Staff name, role, customer, reason, ID */}
      <div className="flex items-center flex-wrap gap-x-4 gap-y-1 mt-2 text-sm text-gray-600 dark:text-gray-300">
        <span className="flex items-center gap-1 font-medium">
          <User className="h-3.5 w-3.5 text-indigo-500" />
          {displayUser}
          {log.user_role ? ` (${log.user_role})` : ""}
        </span>
        {os?.table_name && (
          <span className="text-gray-500 dark:text-gray-400">
            Table: <strong className="text-foreground">{os.table_name}</strong>
          </span>
        )}
        {os?.customer_name && (
          <span className="text-gray-500 dark:text-gray-400">
            Bill/Customer: <strong className="text-foreground">{os.customer_name}</strong>
          </span>
        )}
        {os && os.items.length > 0 && !showDetails && (
          <span className="text-xs text-muted-foreground max-w-xs truncate">
            Items: {os.items.slice(0, 3).join(", ")}
            {os.items.length > 3 ? ` (+${os.items.length - 3} more)` : ""}
          </span>
        )}
        {os?.reason && (
          <span className="text-amber-700 dark:text-amber-300 text-xs font-medium">
            Reason: {os.reason}
          </span>
        )}
        <span className="flex items-center gap-1 text-xs text-gray-400">
          <Database className="h-3 w-3" />
          ID: {log.record_id ? `${log.record_id.substring(0, 8)}...` : "N/A"}
        </span>
      </div>

      {showDetails && (
        <div className="mt-4 space-y-3 border-t border-gray-200 dark:border-gray-700 pt-4">
          {/* Structured Order & Actor Summary */}
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-3 gap-3 bg-slate-50 dark:bg-slate-900/50 rounded-xl p-3 text-xs border border-slate-200 dark:border-slate-700">
            <div>
              <span className="text-muted-foreground block">Performed By</span>
              <span className="font-semibold text-foreground">
                {displayUser}
                {log.user_role ? ` (${log.user_role})` : ""}
              </span>
              {log.user_email && (
                <span className="block text-muted-foreground">{log.user_email}</span>
              )}
              {log.user_id && (
                <span className="block font-mono text-[10px] text-muted-foreground">
                  UID: {log.user_id}
                </span>
              )}
            </div>

            <div>
              <span className="text-muted-foreground block">Restaurant &amp; Time</span>
              <span className="font-semibold text-foreground">
                {restaurantName || "Restaurant"}
              </span>
              <span className="block text-muted-foreground">
                {format(new Date(log.created_at), "dd MMM yyyy, hh:mm:ss a")}
              </span>
              {log.ip_address && (
                <span className="block font-mono text-[10px] text-muted-foreground">
                  IP: {String(log.ip_address)}
                </span>
              )}
            </div>

            <div>
              <span className="text-muted-foreground block">Record ID</span>
              <span className="font-mono text-[11px] break-all text-foreground">
                {log.record_id || "N/A"}
              </span>
              {os && (
                <div className="mt-1 space-y-0.5">
                  <div>
                    <span className="font-bold text-foreground">
                      Total:{" "}
                      {os.total !== null ? `${currencySymbol}${os.total.toFixed(2)}` : "N/A"}
                    </span>
                    {os.status && (
                      <span className="ml-2 capitalize text-muted-foreground">
                        ({os.status})
                      </span>
                    )}
                  </div>
                  {os.table_name && (
                    <div className="text-muted-foreground">
                      Table/Source: <strong className="text-foreground">{os.table_name}</strong>
                    </div>
                  )}
                </div>
              )}
            </div>
          </div>

          {/* Order Items Summary */}
          {os && os.items.length > 0 && (
            <div className="rounded-xl bg-amber-50/70 dark:bg-amber-950/20 border border-amber-200 dark:border-amber-800/40 p-3">
              <h5 className="font-semibold text-xs text-amber-900 dark:text-amber-300 mb-1.5">
                Order Items ({os.items.length})
              </h5>
              <ul className="text-xs text-gray-700 dark:text-gray-300 space-y-0.5 list-disc list-inside">
                {os.items.map((item, idx) => (
                  <li key={idx}>{item}</li>
                ))}
              </ul>
            </div>
          )}

          {log.old_values && Object.keys(log.old_values).length > 0 && (
            <div>
              <h5 className="font-semibold text-sm mb-2 text-red-600 dark:text-red-400 flex items-center gap-1">
                <Trash2 className="h-3 w-3" />
                Old Values (Before Change / Delete):
              </h5>
              <pre className="bg-gradient-to-br from-red-50 to-pink-50 dark:from-red-900/20 dark:to-pink-900/20 p-3 rounded-lg text-xs overflow-x-auto border border-red-200 dark:border-red-800 text-gray-800 dark:text-gray-200">
                {JSON.stringify(log.old_values, null, 2)}
              </pre>
            </div>
          )}

          {log.new_values && Object.keys(log.new_values).length > 0 && (
            <div>
              <h5 className="font-semibold text-sm mb-2 text-green-600 dark:text-green-400 flex items-center gap-1">
                <Plus className="h-3 w-3" />
                New Values:
              </h5>
              <pre className="bg-gradient-to-br from-green-50 to-emerald-50 dark:from-green-900/20 dark:to-emerald-900/20 p-3 rounded-lg text-xs overflow-x-auto border border-green-200 dark:border-green-800 text-gray-800 dark:text-gray-200">
                {JSON.stringify(log.new_values, null, 2)}
              </pre>
            </div>
          )}

          {log.description && (
            <div className="rounded-xl bg-slate-50 dark:bg-slate-900/40 border border-slate-200 dark:border-slate-700 p-3 text-xs text-foreground">
              <span className="font-semibold">Description: </span>
              {log.description}
            </div>
          )}

          {!os &&
            !log.description &&
            (!log.old_values || Object.keys(log.old_values).length === 0) &&
            (!log.new_values || Object.keys(log.new_values).length === 0) && (
              <p className="text-xs text-muted-foreground italic">
                No field snapshot was stored in this legacy audit log entry.
              </p>
            )}
        </div>
      )}
    </div>
  );
}
