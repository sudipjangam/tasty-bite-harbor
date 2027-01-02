import React, { useState } from "react";
import { Button } from "@/components/ui/button";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import {
  CheckCircle2,
  ClipboardCheck,
  Clock,
  Play,
  Plus,
  Sparkles,
  Wrench,
  AlertTriangle,
  BedDouble,
} from "lucide-react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRealtimeSubscription } from "@/hooks/useRealtimeSubscription";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useAuth } from "@/hooks/useAuth";
import { useHousekeeping } from "@/hooks/useHousekeeping";
import { useToast } from "@/hooks/use-toast";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { cn } from "@/lib/utils";
import {
  formatCleaningType,
  formatShortLocalDate,
  formatTaskTime,
  getChecklistProgress,
  getSlaInfo,
  normalizeMaintStatus,
} from "@/utils/housekeepingUtils";

interface RoomStatusDashboardProps {
  onOpenChecklist?: (schedule: any) => void;
  onAddSchedule?: (roomId?: string) => void;
  onNavigateTab?: (tab: string) => void;
}

const RoomStatusDashboard: React.FC<RoomStatusDashboardProps> = ({
  onOpenChecklist,
  onAddSchedule,
  onNavigateTab,
}) => {
  const { restaurantId } = useRestaurantId();
  const { hasPermission } = useAuth();
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { assignTask, updateStatus } = useHousekeeping();
  const canAssign = hasPermission("housekeeping.assign");
  const [selectedRoomFilter, setSelectedRoomFilter] = useState<string>("all");
  const [pendingTaskIds, setPendingTaskIds] = useState<Record<string, boolean>>({});
  const [pendingAssignIds, setPendingAssignIds] = useState<Record<string, boolean>>({});
  const [, setSlaTick] = useState(0);

  const runTaskAssign = async (taskId: string, staffId: string | null) => {
    if (pendingAssignIds[taskId]) return;
    setPendingAssignIds((prev) => ({ ...prev, [taskId]: true }));
    try {
      await assignTask(taskId, staffId);
    } finally {
      setPendingAssignIds((prev) => {
        const next = { ...prev };
        delete next[taskId];
        return next;
      });
    }
  };

  // Refresh SLA badges every 30s while board stays open
  React.useEffect(() => {
    const id = setInterval(() => setSlaTick((t) => t + 1), 30000);
    return () => clearInterval(id);
  }, []);

  const runTaskStatus = async (taskId: string, status: "in_progress" | "inspected" | "completed") => {
    if (pendingTaskIds[taskId]) return;
    setPendingTaskIds((prev) => ({ ...prev, [taskId]: true }));
    try {
      await updateStatus({ taskId, status });
    } finally {
      setPendingTaskIds((prev) => {
        const next = { ...prev };
        delete next[taskId];
        return next;
      });
    }
  };

  useRealtimeSubscription({
    table: "rooms",
    queryKey: ["rooms-status", restaurantId],
    filter: restaurantId ? { column: "restaurant_id", value: restaurantId } : null,
  });

  useRealtimeSubscription({
    table: "room_cleaning_schedules",
    queryKey: ["cleaning-board", restaurantId],
    filter: restaurantId ? { column: "restaurant_id", value: restaurantId } : null,
  });

  useRealtimeSubscription({
    table: "room_maintenance_requests",
    queryKey: ["maintenance-requests-open", restaurantId],
    filter: restaurantId ? { column: "restaurant_id", value: restaurantId } : null,
  });

  const { data: roomsData = [], isLoading: roomsLoading } = useQuery({
    queryKey: ["rooms-status", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("rooms")
        .select("id, name, status, price, capacity")
        .eq("restaurant_id", restaurantId)
        .order("name");
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  // Distinct key ["cleaning-board"] so 20-completed history limit never collides with CleaningSchedules
  const { data: schedules = [], isLoading: schedulesLoading } = useQuery({
    queryKey: ["cleaning-board", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const cols = `
        *,
        rooms(name),
        assigned_staff:staff!room_cleaning_schedules_assigned_staff_id_fkey(first_name, last_name)
      `;
      const [activeRes, doneRes] = await Promise.all([
        supabase
          .from("room_cleaning_schedules")
          .select(cols)
          .eq("restaurant_id", restaurantId)
          .in("status", ["pending", "in_progress", "inspected"])
          .order("scheduled_date", { ascending: true })
          .order("scheduled_time", { ascending: true }),
        supabase
          .from("room_cleaning_schedules")
          .select(cols)
          .eq("restaurant_id", restaurantId)
          .eq("status", "completed")
          .order("scheduled_date", { ascending: false })
          .order("updated_at", { ascending: false })
          .limit(20),
      ]);
      if (activeRes.error) throw activeRes.error;
      if (doneRes.error) throw doneRes.error;
      return [...(activeRes.data || []), ...(doneRes.data || [])];
    },
    enabled: !!restaurantId,
  });

  const { data: staffList = [] } = useQuery({
    queryKey: ["hk-dialog-staff", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("staff")
        .select("id, first_name, last_name")
        .eq("restaurant_id", restaurantId)
        .eq("status", "active")
        .order("first_name");
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const { data: maintenanceRequests = [] } = useQuery({
    queryKey: ["maintenance-requests-open", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("room_maintenance_requests")
        .select("id, room_id, title, priority, status, estimated_cost, rooms(name)")
        .eq("restaurant_id", restaurantId)
        .in("status", ["open", "pending", "in_progress"])
        .order("created_at", { ascending: false })
        .limit(6);
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const handleMarkRoomReadyDirect = async (room: any) => {
    try {
      const { data: updated, error } = await supabase
        .from("rooms")
        .update({ status: "available" })
        .eq("id", room.id)
        .eq("status", "cleaning")
        .select("id");
      if (error) throw error;
      queryClient.invalidateQueries({ queryKey: ["rooms-status"] });
      queryClient.invalidateQueries({ queryKey: ["hk-summary-rooms"] });
      queryClient.invalidateQueries({ queryKey: ["rooms"] });
      if (!updated || updated.length === 0) {
        toast({
          variant: "destructive",
          title: "Room Status Changed",
          description: `${room.name} is no longer in cleaning state. List refreshed.`,
        });
        return;
      }
      toast({ title: `${room.name} Ready`, description: "Synced straight to Front Desk." });
    } catch {
      toast({ variant: "destructive", title: "Error", description: "Failed to update room status." });
    }
  };

  if (roomsLoading || schedulesLoading) {
    return (
      <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-4 gap-3">
        {[1, 2, 3, 4].map((i) => (
          <div key={i} className="h-56 rounded-2xl bg-slate-100 dark:bg-slate-800 animate-pulse" />
        ))}
      </div>
    );
  }

  const filteredSchedules =
    selectedRoomFilter === "all"
      ? schedules
      : schedules.filter((s: any) => s.room_id === selectedRoomFilter);

  const columns = [
    {
      key: "pending",
      title: "Pending / Dirty",
      dot: "bg-[#ea580c]",
      accent: "border-t-[#ea580c]",
      items: filteredSchedules.filter((s: any) => (s.status || "pending") === "pending"),
    },
    {
      key: "in_progress",
      title: "In Progress",
      dot: "bg-[#1e3a8a]",
      accent: "border-t-[#1e3a8a]",
      items: filteredSchedules.filter((s: any) => s.status === "in_progress"),
    },
    {
      key: "inspected",
      title: "Awaiting Inspect",
      dot: "bg-amber-500",
      accent: "border-t-amber-500",
      items: filteredSchedules.filter((s: any) => s.status === "inspected"),
    },
    {
      key: "completed",
      title: "Ready / Done",
      dot: "bg-emerald-600",
      accent: "border-t-emerald-600",
      items: filteredSchedules.filter((s: any) => s.status === "completed").slice(0, 8),
    },
  ];

  const dotForRoom = (st: string) => {
    const s = (st || "available").toLowerCase();
    if (s === "occupied") return "bg-[#1e3a8a]";
    if (s === "cleaning") return "bg-amber-500";
    if (s === "maintenance") return "bg-rose-600";
    return "bg-emerald-500";
  };

  return (
    <div className="space-y-4">
      {/* Live Room Status Rack Strip (clickable filter!) */}
      <div className="flex flex-wrap items-center justify-between gap-2 p-3 rounded-2xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700">
        <div className="flex flex-wrap items-center gap-1.5">
          <span className="text-[11px] font-extrabold uppercase tracking-wider text-slate-500 dark:text-slate-400 mr-1 flex items-center gap-1">
            <BedDouble className="h-3.5 w-3.5" />
            Rooms
          </span>
          <button
            type="button"
            onClick={() => setSelectedRoomFilter("all")}
            className={cn(
              "px-2.5 py-1 rounded-full text-xs font-bold border transition-all",
              selectedRoomFilter === "all"
                ? "bg-[#0f2547] text-white border-[#0f2547]"
                : "bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-700 text-slate-600 dark:text-slate-300",
            )}
          >
            All ({roomsData.length})
          </button>
          {roomsData.map((room: any) => {
            const active = selectedRoomFilter === room.id;
            const st = (room.status || "available").toLowerCase();
            return (
              <div key={room.id} className="inline-flex items-center">
                <button
                  type="button"
                  onClick={() => setSelectedRoomFilter(active ? "all" : room.id)}
                  className={cn(
                    "inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-xs font-bold border transition-all",
                    active
                      ? "bg-[#0f2547] text-white border-[#0f2547]"
                      : "bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-700 text-slate-700 dark:text-slate-200 hover:bg-slate-100",
                  )}
                >
                  <span className={cn("w-2 h-2 rounded-full", active ? "bg-white" : dotForRoom(st))} />
                  {room.name}
                  <span className={cn("text-[10px] capitalize font-semibold", active ? "text-blue-200" : "text-slate-400")}>
                    {st === "available" ? "Ready" : st}
                  </span>
                </button>
                {st === "cleaning" && (
                  <button
                    type="button"
                    title={`Mark ${room.name} Ready immediately`}
                    onClick={() => handleMarkRoomReadyDirect(room)}
                    className="ml-1 px-1.5 py-0.5 rounded-md bg-emerald-600 text-white text-[10px] font-extrabold hover:bg-emerald-700"
                  >
                    ✓ Ready
                  </button>
                )}
              </div>
            );
          })}
        </div>

        {onAddSchedule && (
          <Button
            size="sm"
            onClick={() => onAddSchedule(selectedRoomFilter === "all" ? undefined : selectedRoomFilter)}
            className="h-8 rounded-xl bg-[#ea580c] hover:bg-[#c2410c] text-white text-xs font-bold shrink-0"
          >
            <Plus className="h-3.5 w-3.5 mr-1" />
            Add Clean Task
          </Button>
        )}
      </div>

      {/* 4-Column Interactive Turnover Kanban Board */}
      <div className="grid grid-cols-1 md:grid-cols-2 xl:grid-cols-4 gap-3.5">
        {columns.map((col) => (
          <div
            key={col.key}
            className={cn(
              "rounded-2xl bg-slate-50/80 dark:bg-slate-800/40 border border-slate-200 dark:border-slate-700 border-t-[3px] p-3 space-y-2.5 min-h-[220px]",
              col.accent,
            )}
          >
            <div className="flex items-center justify-between pb-1.5 border-b border-slate-200/80 dark:border-slate-700">
              <span className="flex items-center gap-2 text-[11px] font-extrabold uppercase tracking-wider text-[#0f2547] dark:text-slate-100">
                <span className={cn("w-2.5 h-2.5 rounded-full", col.dot)} />
                {col.title}
              </span>
              <span className="px-2 py-0.5 rounded-full bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-700 text-[11px] font-extrabold tabular-nums">
                {col.items.length}
              </span>
            </div>

            {col.items.length === 0 ? (
              <p className="text-xs text-slate-400 text-center py-8">No tasks here</p>
            ) : (
              col.items.map((task: any) => {
                const prog = getChecklistProgress(task.checklist_completed);
                const sla = getSlaInfo(
                  task.status,
                  task.priority,
                  task.actual_start_time,
                  task.created_at,
                );
                const isUrgent = (task.priority || "").toLowerCase() === "urgent";
                const isHigh = (task.priority || "").toLowerCase() === "high";

                return (
                  <div
                    key={task.id}
                    className="rounded-xl bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 p-3 space-y-2.5 shadow-sm"
                  >
                    <div className="flex items-start justify-between gap-2">
                      <div className="min-w-0">
                        <h4 className="text-sm font-extrabold text-[#0f2547] dark:text-white truncate">
                          {task.rooms?.name || "Room"}
                        </h4>
                        <p className="text-[11px] text-slate-500 dark:text-slate-400 truncate">
                          {formatCleaningType(task.cleaning_type)} · {formatShortLocalDate(task.scheduled_date)}{" "}
                          {formatTaskTime(task.scheduled_time)}
                        </p>
                      </div>
                      <div className="flex flex-col items-end gap-1 shrink-0">
                        {isUrgent && (
                          <span className="px-1.5 py-0.5 rounded-full bg-rose-600 text-white text-[9px] font-extrabold uppercase">
                            Urgent
                          </span>
                        )}
                        {!isUrgent && isHigh && (
                          <span className="px-1.5 py-0.5 rounded-full bg-[#ea580c] text-white text-[9px] font-extrabold uppercase">
                            High
                          </span>
                        )}
                        {sla && (
                          <span
                            className={cn(
                              "inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-full text-[9px] font-extrabold tabular-nums",
                              sla.level === "overdue"
                                ? "bg-rose-100 text-rose-700 dark:bg-rose-950/60 dark:text-rose-300"
                                : sla.level === "warn"
                                  ? "bg-amber-100 text-amber-800 dark:bg-amber-950/60 dark:text-amber-300"
                                  : "bg-slate-100 text-slate-600 dark:bg-slate-800 dark:text-slate-300",
                            )}
                          >
                            <Clock className="h-2.5 w-2.5" />
                            {sla.label}
                          </span>
                        )}
                      </div>
                    </div>

                    {/* Inline Staff Assign + Progress */}
                    <div className="flex items-center justify-between gap-2">
                      {col.key !== "completed" && canAssign ? (
                        <Select
                          value={task.assigned_staff_id || "unassigned"}
                          disabled={!!pendingAssignIds[task.id]}
                          onValueChange={(val) => {
                            runTaskAssign(task.id, val === "unassigned" ? null : val);
                          }}
                        >
                          <SelectTrigger className="h-7 text-[11px] font-semibold rounded-lg flex-1 min-w-0">
                            <SelectValue placeholder="Assign staff" />
                          </SelectTrigger>
                          <SelectContent>
                            <SelectItem value="unassigned">Unassigned</SelectItem>
                            {staffList.map((s: any) => (
                              <SelectItem key={s.id} value={s.id}>
                                {s.first_name} {s.last_name}
                              </SelectItem>
                            ))}
                          </SelectContent>
                        </Select>
                      ) : (
                        <span className="text-[11px] font-semibold text-slate-500 truncate">
                          {task.assigned_staff
                            ? `${task.assigned_staff.first_name} ${task.assigned_staff.last_name}`
                            : "Completed"}
                        </span>
                      )}
                      <span className="text-[10px] font-extrabold text-slate-400 tabular-nums shrink-0">
                        {prog.done}/{prog.total}
                      </span>
                    </div>

                    <div className="h-1.5 rounded-full bg-slate-100 dark:bg-slate-800 overflow-hidden">
                      <div
                        className={cn("h-full transition-all", col.dot)}
                        style={{ width: `${Math.min(100, (prog.done / prog.total) * 100)}%` }}
                      />
                    </div>

                    {task.notes && (
                      <p className="text-[11px] text-slate-500 dark:text-slate-400 line-clamp-1">
                        {task.notes}
                      </p>
                    )}

                    {/* Direct Action Buttons — Checklist is OPTIONAL, never blocks Room Ready! */}
                    {col.key !== "completed" && (
                      <div className="flex flex-wrap gap-1.5 pt-0.5">
                        {col.key === "pending" && (
                          <>
                            <Button
                              size="sm"
                              disabled={!!pendingTaskIds[task.id]}
                              onClick={() => runTaskStatus(task.id, "in_progress")}
                              className="flex-1 h-7 text-[11px] font-bold rounded-lg bg-[#1e3a8a] hover:bg-[#0f2547] text-white"
                            >
                              <Play className="h-3 w-3 mr-1" />
                              Start
                            </Button>
                            <Button
                              size="sm"
                              disabled={!!pendingTaskIds[task.id]}
                              onClick={() => runTaskStatus(task.id, "completed")}
                              className="flex-1 h-7 text-[11px] font-bold rounded-lg bg-[#059669] hover:bg-[#047857] text-white"
                            >
                              <CheckCircle2 className="h-3 w-3 mr-1" />
                              Ready
                            </Button>
                          </>
                        )}
                        {col.key === "in_progress" && (
                          <>
                            <Button
                              size="sm"
                              variant="outline"
                              disabled={!!pendingTaskIds[task.id]}
                              onClick={() => runTaskStatus(task.id, "inspected")}
                              className="h-7 px-2 text-[11px] font-bold rounded-lg border-amber-300 text-amber-800"
                            >
                              <Sparkles className="h-3 w-3 mr-1" />
                              Inspect
                            </Button>
                            <Button
                              size="sm"
                              disabled={!!pendingTaskIds[task.id]}
                              onClick={() => runTaskStatus(task.id, "completed")}
                              className="flex-1 h-7 text-[11px] font-bold rounded-lg bg-[#059669] hover:bg-[#047857] text-white"
                            >
                              <CheckCircle2 className="h-3 w-3 mr-1" />
                              Mark Ready
                            </Button>
                          </>
                        )}
                        {col.key === "inspected" && (
                          <Button
                            size="sm"
                            disabled={!!pendingTaskIds[task.id]}
                            onClick={() => runTaskStatus(task.id, "completed")}
                            className="flex-1 h-7 text-[11px] font-bold rounded-lg bg-[#059669] hover:bg-[#047857] text-white"
                          >
                            <CheckCircle2 className="h-3 w-3 mr-1" />
                            Approve Ready
                          </Button>
                        )}
                        {onOpenChecklist && (
                          <Button
                            size="sm"
                            variant="outline"
                            onClick={() => onOpenChecklist(task)}
                            className="h-7 px-2 text-[11px] font-bold rounded-lg border-slate-200 dark:border-slate-700"
                            title="Optional 10-item checklist + report defect/lost item"
                          >
                            <ClipboardCheck className="h-3 w-3" />
                          </Button>
                        )}
                      </div>
                    )}
                  </div>
                );
              })
            )}
          </div>
        ))}
      </div>

      {/* Open Maintenance Snapshot Strip */}
      {maintenanceRequests.length > 0 && (
        <div className="rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 p-3.5 space-y-2.5">
          <div className="flex items-center justify-between">
            <h3 className="text-xs font-extrabold uppercase tracking-wider text-[#0f2547] dark:text-white flex items-center gap-1.5">
              <AlertTriangle className="h-4 w-4 text-[#ea580c]" />
              Open Maintenance Alerts ({maintenanceRequests.length})
            </h3>
            {onNavigateTab && (
              <Button
                variant="ghost"
                size="sm"
                onClick={() => onNavigateTab("maintenance")}
                className="h-7 text-xs font-bold text-[#1e3a8a]"
              >
                View All →
              </Button>
            )}
          </div>
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 gap-2">
            {maintenanceRequests.map((req: any) => {
              const st = normalizeMaintStatus(req.status);
              return (
                <div
                  key={req.id}
                  onClick={() => onNavigateTab?.("maintenance")}
                  className="cursor-pointer rounded-xl border border-slate-200 dark:border-slate-700 p-2.5 flex items-center justify-between gap-2 hover:bg-slate-50 dark:hover:bg-slate-800/60"
                >
                  <div className="min-w-0">
                    <p className="text-xs font-extrabold text-slate-900 dark:text-white truncate">
                      {req.rooms?.name || "Room"} — {req.title}
                    </p>
                    <p className="text-[11px] text-slate-500 capitalize">
                      {st.replace("_", " ")}
                      {req.estimated_cost ? ` · Est ${currencySymbol}${Number(req.estimated_cost).toLocaleString("en-IN")}` : ""}
                    </p>
                  </div>
                  <span
                    className={cn(
                      "px-2 py-0.5 rounded-full text-[10px] font-extrabold uppercase shrink-0",
                      req.priority === "high"
                        ? "bg-rose-600 text-white"
                        : req.priority === "medium"
                          ? "bg-amber-500 text-white"
                          : "bg-emerald-600 text-white",
                    )}
                  >
                    <Wrench className="h-2.5 w-2.5 inline mr-0.5" />
                    {req.priority}
                  </span>
                </div>
              );
            })}
          </div>
        </div>
      )}
    </div>
  );
};

export default RoomStatusDashboard;
