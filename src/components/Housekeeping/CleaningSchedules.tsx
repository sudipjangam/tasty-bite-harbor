import React, { useState, useMemo } from "react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  Clock,
  Plus,
  Edit,
  CheckCircle2,
  ClipboardCheck,
  Play,
  Search,
  Sparkles,
  Calendar,
} from "lucide-react";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRealtimeSubscription } from "@/hooks/useRealtimeSubscription";
import { useHousekeeping } from "@/hooks/useHousekeeping";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useAuth } from "@/hooks/useAuth";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { cn } from "@/lib/utils";
import {
  formatCleaningType,
  formatShortLocalDate,
  formatTaskTime,
  getChecklistProgress,
  getSlaInfo,
  isCheckoutCleanType,
} from "@/utils/housekeepingUtils";

interface CleaningSchedulesProps {
  onOpenChecklist?: (schedule: any) => void;
  onAddSchedule?: () => void;
  onEditSchedule?: (schedule: any) => void;
  externalFilter?: string;
  onFilterChange?: (filter: string) => void;
}

const CleaningSchedules: React.FC<CleaningSchedulesProps> = ({
  onOpenChecklist,
  onAddSchedule,
  onEditSchedule,
  externalFilter,
  onFilterChange,
}) => {
  const [internalFilter, setInternalFilter] = useState("all");
  const filter = externalFilter ?? internalFilter;
  const setFilter = (v: string) => {
    setInternalFilter(v);
    onFilterChange?.(v);
  };
  const [search, setSearch] = useState("");
  const { restaurantId } = useRestaurantId();
  const { hasPermission } = useAuth();
  const canAssign = hasPermission("housekeeping.assign");
  const { assignTask, updateStatus } = useHousekeeping();

  useRealtimeSubscription({
    table: "room_cleaning_schedules",
    queryKey: ["cleaning-schedules", restaurantId],
    filter: restaurantId ? { column: "restaurant_id", value: restaurantId } : null,
  });

  const { data: schedules = [], isLoading } = useQuery({
    queryKey: ["cleaning-schedules", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("room_cleaning_schedules")
        .select(
          `
          *,
          rooms(name),
          assigned_staff:staff!room_cleaning_schedules_assigned_staff_id_fkey(first_name, last_name)
        `,
        )
        .eq("restaurant_id", restaurantId)
        .order("scheduled_date", { ascending: false })
        .order("scheduled_time", { ascending: true });
      if (error) throw error;
      return data || [];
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

  const filtered = useMemo(() => {
    const q = search.trim().toLowerCase();
    return schedules.filter((s: any) => {
      const staffName = s.assigned_staff
        ? `${s.assigned_staff.first_name} ${s.assigned_staff.last_name}`.toLowerCase()
        : "";
      const matchesQ =
        !q ||
        (s.rooms?.name || "").toLowerCase().includes(q) ||
        staffName.includes(q) ||
        (s.notes || "").toLowerCase().includes(q);
      if (!matchesQ) return false;
      if (filter === "active") return ["pending", "in_progress", "inspected"].includes(s.status);
      if (filter === "urgent") return ["urgent", "high"].includes((s.priority || "").toLowerCase()) && s.status !== "completed";
      if (filter === "unassigned") return !s.assigned_staff_id && s.status !== "completed";
      if (filter === "checkout") return isCheckoutCleanType(s.cleaning_type);
      if (filter === "done") return s.status === "completed";
      return true;
    });
  }, [schedules, filter, search]);

  if (isLoading) {
    return (
      <div className="space-y-2.5">
        {[1, 2, 3].map((i) => (
          <div key={i} className="h-16 rounded-xl bg-slate-100 dark:bg-slate-800 animate-pulse" />
        ))}
      </div>
    );
  }

  const pills = [
    { key: "all", label: "All" },
    { key: "active", label: "Active" },
    { key: "urgent", label: "Urgent / High" },
    { key: "unassigned", label: "Unassigned" },
    { key: "checkout", label: "Post-Checkout" },
    { key: "done", label: "Completed" },
  ];

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-lg font-extrabold text-[#0f2547] dark:text-white">
            Cleaning Queue
          </h2>
          <p className="text-xs text-slate-500">
            Assign staff, run optional checklists, or mark rooms Ready in 1 click
          </p>
        </div>
        {onAddSchedule && (
          <Button
            size="sm"
            onClick={onAddSchedule}
            className="rounded-xl font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
          >
            <Plus className="h-4 w-4 mr-1.5" />
            Add Schedule
          </Button>
        )}
      </div>

      {/* Filter Pills + Search */}
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-2.5">
        <div className="flex flex-wrap gap-1.5">
          {pills.map((p) => (
            <button
              key={p.key}
              type="button"
              onClick={() => setFilter(p.key)}
              className={cn(
                "px-3 py-1.5 rounded-full text-xs font-bold border transition-all",
                filter === p.key
                  ? "bg-[#0f2547] text-white border-[#0f2547]"
                  : "bg-slate-50 dark:bg-slate-800 border-slate-200 dark:border-slate-700 text-slate-600 dark:text-slate-300",
              )}
            >
              {p.label}
            </button>
          ))}
        </div>
        <div className="relative w-full lg:w-60">
          <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-3.5 w-3.5 text-slate-400" />
          <Input
            value={search}
            onChange={(e) => setSearch(e.target.value)}
            placeholder="Search room or staff..."
            className="pl-9 h-9 text-xs rounded-xl bg-slate-50 dark:bg-slate-800"
          />
        </div>
      </div>

      {/* Clean Responsive Table */}
      {filtered.length === 0 ? (
        <div className="rounded-2xl border border-dashed border-slate-300 dark:border-slate-700 p-10 text-center">
          <Calendar className="h-8 w-8 mx-auto mb-2 text-slate-400" />
          <p className="text-sm font-bold text-slate-600 dark:text-slate-300">
            No cleaning tasks match this filter
          </p>
        </div>
      ) : (
        <div className="overflow-x-auto rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900">
          <table className="w-full text-xs text-left min-w-[740px]">
            <thead className="bg-slate-50 dark:bg-slate-800/80 border-b border-slate-200 dark:border-slate-700 text-[10px] font-extrabold uppercase tracking-wider text-slate-500">
              <tr>
                <th className="px-4 py-2.5">Room &amp; Schedule</th>
                <th className="px-3 py-2.5">Type</th>
                <th className="px-3 py-2.5">Priority / SLA</th>
                <th className="px-3 py-2.5">Assigned Staff</th>
                <th className="px-3 py-2.5">Status</th>
                <th className="px-4 py-2.5 text-right">Actions</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-slate-100 dark:divide-slate-800">
              {filtered.map((schedule: any) => {
                const prog = getChecklistProgress(schedule.checklist_completed);
                const sla = getSlaInfo(
                  schedule.status,
                  schedule.priority,
                  schedule.actual_start_time,
                  schedule.created_at,
                );
                return (
                  <tr key={schedule.id} className="hover:bg-slate-50/60 dark:hover:bg-slate-800/40">
                    <td className="px-4 py-3">
                      <div className="font-extrabold text-[#0f2547] dark:text-white">
                        {schedule.rooms?.name || "Room"}
                      </div>
                      <div className="text-[11px] text-slate-500 flex items-center gap-1">
                        <Clock className="h-3 w-3" />
                        {formatShortLocalDate(schedule.scheduled_date)} ·{" "}
                        {formatTaskTime(schedule.scheduled_time)}
                        <span className="text-slate-300">•</span>
                        <span className="tabular-nums">{prog.done}/{prog.total} checks</span>
                      </div>
                      {schedule.notes && (
                        <div className="text-[11px] text-slate-400 truncate max-w-[260px]">
                          {schedule.notes}
                        </div>
                      )}
                    </td>
                    <td className="px-3 py-3 font-semibold text-slate-700 dark:text-slate-200">
                      {formatCleaningType(schedule.cleaning_type)}
                    </td>
                    <td className="px-3 py-3">
                      <div className="flex flex-wrap items-center gap-1">
                        <span
                          className={cn(
                            "px-2 py-0.5 rounded-full text-[10px] font-extrabold uppercase",
                            schedule.priority === "urgent"
                              ? "bg-rose-600 text-white"
                              : schedule.priority === "high"
                                ? "bg-[#ea580c] text-white"
                                : "bg-slate-100 text-slate-600 dark:bg-slate-800 dark:text-slate-300",
                          )}
                        >
                          {schedule.priority || "normal"}
                        </span>
                        {sla && (
                          <span
                            className={cn(
                              "px-1.5 py-0.5 rounded-full text-[10px] font-bold tabular-nums",
                              sla.level === "overdue"
                                ? "bg-rose-100 text-rose-700"
                                : sla.level === "warn"
                                  ? "bg-amber-100 text-amber-800"
                                  : "bg-slate-100 text-slate-500",
                            )}
                          >
                            {sla.label}
                          </span>
                        )}
                      </div>
                    </td>
                    <td className="px-3 py-3">
                      {canAssign ? (
                        <Select
                          value={schedule.assigned_staff_id || "unassigned"}
                          onValueChange={(val) => {
                            assignTask(schedule.id, val === "unassigned" ? null : val);
                          }}
                          disabled={schedule.status === "completed"}
                        >
                          <SelectTrigger className="h-8 w-[150px] text-xs font-semibold rounded-lg">
                            <SelectValue placeholder="Assign Staff" />
                          </SelectTrigger>
                          <SelectContent>
                            <SelectItem value="unassigned">Unassigned</SelectItem>
                            {staffList.map((staff: any) => (
                              <SelectItem key={staff.id} value={staff.id}>
                                {staff.first_name} {staff.last_name}
                              </SelectItem>
                            ))}
                          </SelectContent>
                        </Select>
                      ) : (
                        <span className="text-xs font-semibold text-slate-600 dark:text-slate-300">
                          {schedule.assigned_staff
                            ? `${schedule.assigned_staff.first_name} ${schedule.assigned_staff.last_name}`
                            : "Unassigned"}
                        </span>
                      )}
                    </td>
                    <td className="px-3 py-3">
                      <span
                        className={cn(
                          "px-2 py-0.5 rounded-full text-[10px] font-extrabold uppercase",
                          schedule.status === "completed" && "bg-emerald-600 text-white",
                          schedule.status === "inspected" && "bg-amber-500 text-white",
                          schedule.status === "in_progress" && "bg-[#1e3a8a] text-white",
                          schedule.status === "pending" && "bg-orange-100 text-[#c2410c]",
                          schedule.status === "cancelled" && "bg-slate-200 text-slate-600",
                        )}
                      >
                        {schedule.status === "inspected"
                          ? "Inspect"
                          : schedule.status === "completed"
                            ? "Ready"
                            : schedule.status.replace("_", " ")}
                      </span>
                    </td>
                    <td className="px-4 py-3 text-right">
                      <div className="inline-flex items-center justify-end gap-1.5">
                        {schedule.status !== "completed" && schedule.status !== "cancelled" && (
                          <>
                            {schedule.status === "pending" && (
                              <Button
                                size="sm"
                                onClick={() => updateStatus({ taskId: schedule.id, status: "in_progress" })}
                                className="h-7 px-2.5 text-[11px] font-bold rounded-lg bg-[#1e3a8a] hover:bg-[#0f2547] text-white"
                              >
                                <Play className="h-3 w-3 mr-1" />
                                Start
                              </Button>
                            )}
                            {schedule.status === "in_progress" && (
                              <Button
                                size="sm"
                                variant="outline"
                                onClick={() => updateStatus({ taskId: schedule.id, status: "inspected" })}
                                className="h-7 px-2 text-[11px] font-bold rounded-lg border-amber-300 text-amber-800"
                              >
                                <Sparkles className="h-3 w-3 mr-1" />
                                Inspect
                              </Button>
                            )}
                            <Button
                              size="sm"
                              onClick={() => updateStatus({ taskId: schedule.id, status: "completed" })}
                              className="h-7 px-2.5 text-[11px] font-bold rounded-lg bg-[#059669] hover:bg-[#047857] text-white"
                            >
                              <CheckCircle2 className="h-3 w-3 mr-1" />
                              Ready
                            </Button>
                            {onOpenChecklist && (
                              <Button
                                size="sm"
                                variant="outline"
                                onClick={() => onOpenChecklist(schedule)}
                                className="h-7 px-2 text-[11px] font-bold rounded-lg"
                              >
                                <ClipboardCheck className="h-3.5 w-3.5 mr-1" />
                                Checklist
                              </Button>
                            )}
                          </>
                        )}
                        {onEditSchedule && (
                          <Button
                            variant="ghost"
                            size="icon"
                            onClick={() => onEditSchedule(schedule)}
                            className="h-7 w-7 rounded-lg"
                            aria-label="Edit schedule"
                          >
                            <Edit className="h-3.5 w-3.5" />
                          </Button>
                        )}
                      </div>
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
};

export default CleaningSchedules;
