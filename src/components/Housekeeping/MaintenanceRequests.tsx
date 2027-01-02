import React, { useState, useMemo } from "react";
import { Button } from "@/components/ui/button";
import { Plus, Edit, Wrench, CheckCircle2, Play, RotateCcw } from "lucide-react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { useRealtimeSubscription } from "@/hooks/useRealtimeSubscription";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import MaintenanceRequestDialog from "./MaintenanceRequestDialog";
import { normalizeMaintStatus, toLocalYmd } from "@/utils/housekeepingUtils";
import { cn } from "@/lib/utils";

const MaintenanceRequests = () => {
  const [openDialog, setOpenDialog] = useState(false);
  const [selectedRequest, setSelectedRequest] = useState<any>(null);
  const [filter, setFilter] = useState<"all" | "open" | "in_progress" | "completed">("all");
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const { restaurantId } = useRestaurantId();
  const { symbol: currencySymbol } = useCurrencyContext();

  useRealtimeSubscription({
    table: "room_maintenance_requests",
    queryKey: ["maintenance-requests", restaurantId],
    filter: restaurantId ? { column: "restaurant_id", value: restaurantId } : null,
  });

  const { data: requests = [], isLoading } = useQuery({
    queryKey: ["maintenance-requests", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("room_maintenance_requests")
        .select(
          `
          *,
          rooms(id, name, status),
          reported_by:staff!reported_by(first_name, last_name),
          assigned_to:staff!assigned_to(first_name, last_name)
        `,
        )
        .eq("restaurant_id", restaurantId)
        .order("created_at", { ascending: false });
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const [failedRestoreIds, setFailedRestoreIds] = useState<Record<string, boolean>>({});
  const updateStatusMutation = useMutation({
    mutationFn: async ({
      req,
      status,
      restoreRoom,
      logExpense,
      retryUnlockOnly,
    }: {
      req: any;
      status: string;
      restoreRoom?: boolean;
      logExpense?: boolean;
      retryUnlockOnly?: boolean;
    }) => {
      if (retryUnlockOnly) {
        const { error: roomErr } = await supabase
          .from("rooms")
          .update({ status: "available" })
          .eq("id", req.room_id)
          .eq("status", "maintenance");
        if (roomErr) throw roomErr;
        return { unlockFailed: false, expenseAlreadyLogged: false };
      }

      // 1. Idempotent expense insert BEFORE completing ticket so failure never leaves ticket closed w/o expense
      let expenseAlreadyLogged = false;
      if (logExpense && restaurantId) {
        const amt = Number(req.actual_cost ?? req.estimated_cost ?? 0);
        if (amt > 0) {
          const marker = `[Ticket:${req.id}]`;
          const { data: existingExp, error: checkErr } = await supabase
            .from("expenses")
            .select("id")
            .eq("restaurant_id", restaurantId)
            .ilike("description", `%${marker}%`)
            .limit(1);
          if (checkErr) throw checkErr;
          if (existingExp && existingExp.length > 0) {
            expenseAlreadyLogged = true;
          } else {
            const { error: expErr } = await supabase.from("expenses").insert({
              restaurant_id: restaurantId,
              category: "maintenance",
              amount: amt,
              description: `Room Maintenance (${req.rooms?.name || "Room"}): ${req.title} ${marker}`,
              expense_date: toLocalYmd(),
              payment_method: "cash",
              status: "paid",
            });
            if (expErr) throw expErr;
          }
        }
      }

      // 2. Commit ticket status change
      const updateData: any = { status };
      if (status === "completed") updateData.completed_date = new Date().toISOString();

      const { error } = await supabase
        .from("room_maintenance_requests")
        .update(updateData)
        .eq("id", req.id);
      if (error) throw error;

      // 3. Guarded room unlock: never overwrite an occupied room, and surface failure with retry
      let unlockFailed = false;
      if (restoreRoom && req.room_id) {
        const { error: roomErr } = await supabase
          .from("rooms")
          .update({ status: "available" })
          .eq("id", req.room_id)
          .eq("status", "maintenance");
        if (roomErr) {
          unlockFailed = true;
        }
      }

      return { unlockFailed, expenseAlreadyLogged };
    },
    onSuccess: (result, vars) => {
      if (vars.retryUnlockOnly) {
        setFailedRestoreIds((prev) => {
          const next = { ...prev };
          delete next[vars.req.id];
          return next;
        });
      } else if (result?.unlockFailed) {
        setFailedRestoreIds((prev) => ({ ...prev, [vars.req.id]: true }));
      }

      queryClient.invalidateQueries({ queryKey: ["maintenance-requests"] });
      queryClient.invalidateQueries({ queryKey: ["maintenance-requests-open"] });
      queryClient.invalidateQueries({ queryKey: ["hk-summary-maint"] });
      queryClient.invalidateQueries({ queryKey: ["hk-summary-rooms"] });
      queryClient.invalidateQueries({ queryKey: ["rooms-status"] });
      queryClient.invalidateQueries({ queryKey: ["rooms"] });
      if (vars.logExpense) {
        queryClient.invalidateQueries({ queryKey: ["expenses"] });
      }
      if (result?.unlockFailed) {
        toast({
          variant: "destructive",
          title: "Ticket Completed, Room Still Locked",
          description: "Could not restore room status. Tap Retry Unlock on the ticket.",
        });
        return;
      }
      toast({
        title: vars.retryUnlockOnly
          ? "Room Restored to Ready"
          : vars.status === "completed"
            ? "Ticket Completed"
            : "Status Updated",
        description: result?.expenseAlreadyLogged
          ? "Expense was already logged for this ticket."
          : vars.logExpense
            ? "Completed & logged cost to Expenses."
            : vars.restoreRoom || vars.retryUnlockOnly
              ? "Room restored to Ready."
              : "Maintenance status saved.",
      });
    },
    onError: () => {
      toast({
        variant: "destructive",
        title: "Error",
        description: "Failed to update ticket status.",
      });
    },
  });

  const filtered = useMemo(() => {
    return requests.filter((req: any) => {
      if (filter === "all") return true;
      return normalizeMaintStatus(req.status) === filter;
    });
  }, [requests, filter]);

  if (isLoading) {
    return <div className="h-40 rounded-2xl bg-slate-100 dark:bg-slate-800 animate-pulse" />;
  }

  const counts = {
    all: requests.length,
    open: requests.filter((r: any) => normalizeMaintStatus(r.status) === "open").length,
    in_progress: requests.filter((r: any) => normalizeMaintStatus(r.status) === "in_progress").length,
    completed: requests.filter((r: any) => normalizeMaintStatus(r.status) === "completed").length,
  };

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-lg font-extrabold text-[#0f2547] dark:text-white">
            Maintenance Requests
          </h2>
          <p className="text-xs text-slate-500">
            Track repairs in {currencySymbol}, lock out-of-service rooms &amp; push completed costs to Expenses
          </p>
        </div>
        <Button
          size="sm"
          onClick={() => {
            setSelectedRequest(null);
            setOpenDialog(true);
          }}
          className="rounded-xl font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
        >
          <Plus className="h-4 w-4 mr-1.5" />
          Log Ticket
        </Button>
      </div>

      {/* Filter Pills */}
      <div className="flex flex-wrap gap-1.5">
        {([
          ["all", "All", counts.all],
          ["open", "Open", counts.open],
          ["in_progress", "In Progress", counts.in_progress],
          ["completed", "Completed", counts.completed],
        ] as const).map(([key, label, count]) => (
          <button
            key={key}
            type="button"
            onClick={() => setFilter(key)}
            className={cn(
              "inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-xs font-bold border transition-all",
              filter === key
                ? "bg-[#0f2547] text-white border-[#0f2547]"
                : "bg-slate-50 dark:bg-slate-800 border-slate-200 dark:border-slate-700 text-slate-600 dark:text-slate-300",
            )}
          >
            {label}
            <span className="px-1.5 rounded-full text-[10px] tabular-nums bg-white/20">{count}</span>
          </button>
        ))}
      </div>

      {filtered.length === 0 ? (
        <div className="rounded-2xl border border-dashed border-slate-300 dark:border-slate-700 p-10 text-center">
          <Wrench className="h-8 w-8 mx-auto mb-2 text-slate-400" />
          <p className="text-sm font-bold text-slate-600 dark:text-slate-300">
            No maintenance tickets found
          </p>
        </div>
      ) : (
        <div className="grid grid-cols-1 lg:grid-cols-2 gap-3">
          {filtered.map((req: any) => {
            const normStatus = normalizeMaintStatus(req.status);
            const roomLocked = (req.rooms?.status || "").toLowerCase() === "maintenance";
            const costVal = Number(req.actual_cost ?? req.estimated_cost ?? 0);

            return (
              <div
                key={req.id}
                className={cn(
                  "rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 p-4 space-y-3 border-l-4 shadow-sm",
                  req.priority === "high"
                    ? "border-l-rose-600"
                    : req.priority === "medium"
                      ? "border-l-amber-500"
                      : "border-l-emerald-500",
                )}
              >
                <div className="flex items-start justify-between gap-2">
                  <div className="min-w-0">
                    <div className="flex flex-wrap items-center gap-1.5">
                      <h3 className="text-sm font-extrabold text-[#0f2547] dark:text-white">
                        {req.title}
                      </h3>
                      {roomLocked && (
                        <span className="px-1.5 py-0.5 rounded bg-rose-100 text-rose-700 text-[10px] font-extrabold uppercase">
                          Room Locked
                        </span>
                      )}
                    </div>
                    <p className="text-[11px] text-slate-500 mt-0.5 capitalize">
                      {req.rooms?.name || "Room"} · {req.request_type} ·{" "}
                      {new Date(req.created_at).toLocaleDateString("en-IN", {
                        day: "numeric",
                        month: "short",
                      })}
                    </p>
                  </div>
                  <div className="flex flex-col items-end gap-1 shrink-0">
                    <span
                      className={cn(
                        "px-2 py-0.5 rounded-full text-[10px] font-extrabold uppercase",
                        req.priority === "high"
                          ? "bg-rose-600 text-white"
                          : req.priority === "medium"
                            ? "bg-amber-500 text-white"
                            : "bg-emerald-600 text-white",
                      )}
                    >
                      {req.priority}
                    </span>
                    <span
                      className={cn(
                        "px-2 py-0.5 rounded-full text-[10px] font-bold uppercase",
                        normStatus === "completed" && "bg-emerald-100 text-emerald-700",
                        normStatus === "in_progress" && "bg-blue-100 text-[#1e3a8a]",
                        normStatus === "open" && "bg-orange-100 text-[#c2410c]",
                      )}
                    >
                      {normStatus.replace("_", " ")}
                    </span>
                  </div>
                </div>

                {req.description && (
                  <p className="text-xs text-slate-600 dark:text-slate-300 line-clamp-2">
                    {req.description}
                  </p>
                )}

                <div className="flex flex-wrap items-center justify-between gap-2 pt-2 border-t border-slate-100 dark:border-slate-800 text-[11px]">
                  <div className="flex flex-wrap items-center gap-3 text-slate-500">
                    <span>
                      Tech:{" "}
                      <strong className="text-slate-700 dark:text-slate-200">
                        {req.assigned_to
                          ? `${req.assigned_to.first_name} ${req.assigned_to.last_name}`
                          : "Unassigned"}
                      </strong>
                    </span>
                    {(req.estimated_cost || req.actual_cost) && (
                      <span className="font-bold tabular-nums text-[#0f2547] dark:text-slate-100">
                        {req.estimated_cost ? `Est ${currencySymbol}${Number(req.estimated_cost).toLocaleString("en-IN")}` : ""}
                        {req.actual_cost
                          ? ` · Actual ${currencySymbol}${Number(req.actual_cost).toLocaleString("en-IN")}`
                          : ""}
                      </span>
                    )}
                  </div>

                  <div className="flex flex-wrap items-center gap-1.5">
                    {normStatus === "open" && (
                      <Button
                        size="sm"
                        disabled={updateStatusMutation.isPending}
                        onClick={() => updateStatusMutation.mutate({ req, status: "in_progress" })}
                        className="h-7 px-2.5 text-[11px] font-bold rounded-lg bg-[#1e3a8a] hover:bg-[#0f2547] text-white"
                      >
                        <Play className="h-3 w-3 mr-1" />
                        Start Work
                      </Button>
                    )}
                    {normStatus === "in_progress" && (
                      <Button
                        size="sm"
                        disabled={updateStatusMutation.isPending}
                        onClick={() =>
                          updateStatusMutation.mutate({
                            req,
                            status: "completed",
                            restoreRoom: roomLocked,
                          })
                        }
                        className="h-7 px-2.5 text-[11px] font-bold rounded-lg bg-[#059669] hover:bg-[#047857] text-white"
                      >
                        <CheckCircle2 className="h-3 w-3 mr-1" />
                        {roomLocked ? "Done & Unlock" : "Complete"}
                      </Button>
                    )}
                    {normStatus === "in_progress" && costVal > 0 && (
                      <Button
                        size="sm"
                        variant="outline"
                        disabled={updateStatusMutation.isPending}
                        onClick={() =>
                          updateStatusMutation.mutate({
                            req,
                            status: "completed",
                            restoreRoom: roomLocked,
                            logExpense: true,
                          })
                        }
                        className="h-7 px-2 text-[11px] font-bold rounded-lg border-orange-300 text-[#c2410c]"
                        title={`Mark complete & add ${currencySymbol}${costVal} to Expenses`}
                      >
                        + Expense
                      </Button>
                    )}
                    {normStatus === "completed" && failedRestoreIds[req.id] && (
                      <Button
                        size="sm"
                        disabled={updateStatusMutation.isPending}
                        onClick={() =>
                          updateStatusMutation.mutate({
                            req,
                            status: "completed",
                            retryUnlockOnly: true,
                          })
                        }
                        className="h-7 px-2.5 text-[11px] font-bold rounded-lg bg-rose-600 hover:bg-rose-700 text-white"
                      >
                        Retry Unlock
                      </Button>
                    )}
                    {normStatus === "completed" && (
                      <Button
                        size="sm"
                        variant="ghost"
                        disabled={updateStatusMutation.isPending}
                        onClick={() => updateStatusMutation.mutate({ req, status: "open" })}
                        className="h-7 px-2 text-[11px] font-bold text-slate-500"
                      >
                        <RotateCcw className="h-3 w-3 mr-1" />
                        Reopen
                      </Button>
                    )}
                    <Button
                      variant="outline"
                      size="icon"
                      onClick={() => {
                        setSelectedRequest(req);
                        setOpenDialog(true);
                      }}
                      className="h-7 w-7 rounded-lg"
                      aria-label="Edit ticket"
                    >
                      <Edit className="h-3.5 w-3.5" />
                    </Button>
                  </div>
                </div>
              </div>
            );
          })}
        </div>
      )}

      <MaintenanceRequestDialog
        open={openDialog}
        onClose={() => setOpenDialog(false)}
        request={selectedRequest}
      />
    </div>
  );
};

export default MaintenanceRequests;
