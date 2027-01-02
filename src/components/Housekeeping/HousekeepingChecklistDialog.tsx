import React, { useState, useEffect, useRef } from "react";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Progress } from "@/components/ui/progress";
import { Checkbox } from "@/components/ui/checkbox";
import { Textarea } from "@/components/ui/textarea";
import { Input } from "@/components/ui/input";
import { ScrollArea } from "@/components/ui/scroll-area";
import {
  ChevronDown,
  ChevronUp,
  CheckCircle2,
  Sparkles,
  Wrench,
  MinusCircle,
  Timer,
  PackageSearch,
  Zap,
} from "lucide-react";
import { useToast } from "@/hooks/use-toast";
import { supabase } from "@/integrations/supabase/client";
import { useMutation, useQueryClient } from "@tanstack/react-query";
import { toLocalYmd } from "@/utils/housekeepingUtils";

interface CleaningSchedule {
  id: string;
  room_id: string;
  rooms?: { name: string };
  status: string;
  cleaning_type: string;
  notes?: string;
  checklist_completed?: any;
  actual_start_time?: string;
  actual_end_time?: string;
  restaurant_id: string;
}

interface ChecklistPhase {
  name: string;
  items: string[];
}

interface HousekeepingChecklistDialogProps {
  open: boolean;
  onClose: () => void;
  schedule: CleaningSchedule | null;
}

export const DEFAULT_CHECKLIST: ChecklistPhase[] = [
  {
    name: "Strip & Clear",
    items: [
      "Empty all trash bins & collect dirty linens",
      "Check under bed, drawers & closet for lost items",
    ],
  },
  {
    name: "Bedroom Clean",
    items: [
      "Make bed with fresh linens",
      "Dust & sanitize surfaces (remote, switches, handles)",
      "Restock amenities & check closet/safe",
    ],
  },
  {
    name: "Bathroom Clean",
    items: [
      "Deep clean toilet, shower & sink",
      "Polish mirrors & chrome",
      "Stock fresh towels & toiletries",
    ],
  },
  {
    name: "Final Touches",
    items: [
      "Vacuum/mop floors & set AC to 22°C",
      "Final visual inspection from doorway",
    ],
  },
];

type ItemStatus = "checked" | "skipped" | "unchecked";

const HousekeepingChecklistDialog: React.FC<HousekeepingChecklistDialogProps> = ({
  open,
  onClose,
  schedule,
}) => {
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const [expandedPhases, setExpandedPhases] = useState<number[]>([0, 1, 2, 3]);
  const [itemStatuses, setItemStatuses] = useState<Record<string, ItemStatus>>({});
  const [conditionNotes, setConditionNotes] = useState("");
  const [newIssue, setNewIssue] = useState("");
  const [newLostItem, setNewLostItem] = useState("");
  const [creatingIssue, setCreatingIssue] = useState(false);
  const [creatingLost, setCreatingLost] = useState(false);
  const [isStarted, setIsStarted] = useState(false);
  const [elapsedTime, setElapsedTime] = useState(0);
  const timerRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const startPromiseRef = useRef<Promise<void> | null>(null);
  const issueBusyRef = useRef(false);
  const lostBusyRef = useRef(false);

  useEffect(() => {
    if (!open || !schedule) return;
    const init: Record<string, ItemStatus> = {};
    if (Array.isArray(schedule.checklist_completed)) {
      schedule.checklist_completed.forEach((item: any) => {
        if (item?.key) {
          init[item.key] = item.skipped ? "skipped" : item.checked ? "checked" : "unchecked";
        }
      });
    }
    setItemStatuses(init);
    // Preserve saved condition notes when inspector opens the checklist
    setConditionNotes((schedule as any).room_condition_notes || "");
    setNewIssue("");
    setNewLostItem("");
    startPromiseRef.current = null;
    if (schedule.status === "in_progress") {
      setIsStarted(true);
      if (schedule.actual_start_time) {
        const diff = Math.floor((Date.now() - new Date(schedule.actual_start_time).getTime()) / 1000);
        setElapsedTime(Math.max(0, diff));
      } else {
        setElapsedTime(0);
      }
    } else {
      setIsStarted(false);
      setElapsedTime(0);
    }
  }, [schedule, open]);

  useEffect(() => {
    if (open && isStarted && schedule?.status !== "completed") {
      timerRef.current = setInterval(() => setElapsedTime((prev) => prev + 1), 1000);
    }
    return () => {
      if (timerRef.current) clearInterval(timerRef.current);
    };
  }, [open, isStarted, schedule?.status]);

  const formatTimer = (seconds: number) => {
    const mins = Math.floor(seconds / 60);
    const secs = seconds % 60;
    return `${String(mins).padStart(2, "0")}:${String(secs).padStart(2, "0")}`;
  };

  const totalItems = DEFAULT_CHECKLIST.reduce((acc, p) => acc + p.items.length, 0);
  const completedCount = Object.values(itemStatuses).filter(
    (s) => s === "checked" || s === "skipped",
  ).length;
  const progressPercent = totalItems > 0 ? Math.round((completedCount / totalItems) * 100) : 0;

  const startCleaningMutation = useMutation({
    mutationFn: async () => {
      if (!schedule) return;
      const { error } = await supabase
        .from("room_cleaning_schedules")
        .update({ status: "in_progress", actual_start_time: new Date().toISOString() })
        .eq("id", schedule.id);
      if (error) throw error;
    },
    onSuccess: () => {
      setIsStarted(true);
      queryClient.invalidateQueries({ queryKey: ["cleaning-schedules"] });
      queryClient.invalidateQueries({ queryKey: ["housekeeping_tasks"] });
    },
  });

  const triggerStartIfNeeded = () => {
    if (isStarted || schedule?.status !== "pending" || startPromiseRef.current) return;
    const p = startCleaningMutation.mutateAsync().catch(() => {
      toast({
        variant: "destructive",
        title: "Could not auto-start timer",
        description: "Checklist still saved locally; try checking another item to retry.",
      });
    }).finally(() => {
      startPromiseRef.current = null;
    });
    startPromiseRef.current = p;
  };

  const setItemStatus = (phaseIndex: number, itemIndex: number, status: ItemStatus) => {
    const key = `${phaseIndex}-${itemIndex}`;
    triggerStartIfNeeded();
    setItemStatuses((prev) => ({ ...prev, [key]: status }));
  };

  const completePhase = (phaseIndex: number) => {
    const phase = DEFAULT_CHECKLIST[phaseIndex];
    triggerStartIfNeeded();
    const updates: Record<string, ItemStatus> = {};
    phase.items.forEach((_, idx) => {
      const k = `${phaseIndex}-${idx}`;
      if (itemStatuses[k] !== "skipped") updates[k] = "checked";
    });
    setItemStatuses((prev) => ({ ...prev, ...updates }));
  };

  // REAL DB insert into room_maintenance_requests (guarded against Enter spam)
  const handleCreateMaintenanceTicket = async () => {
    if (!schedule || !newIssue.trim() || issueBusyRef.current) return;
    issueBusyRef.current = true;
    setCreatingIssue(true);
    try {
      const { error } = await supabase.from("room_maintenance_requests").insert({
        restaurant_id: schedule.restaurant_id,
        room_id: schedule.room_id,
        title: newIssue.trim().slice(0, 80),
        description: `Reported during housekeeping checklist for ${schedule.rooms?.name || "Room"}: ${newIssue.trim()}`,
        request_type: "other",
        priority: "high",
        status: "open",
      });
      if (error) throw error;
      queryClient.invalidateQueries({ queryKey: ["maintenance-requests"] });
      queryClient.invalidateQueries({ queryKey: ["maintenance-requests-open"] });
      queryClient.invalidateQueries({ queryKey: ["hk-summary-maint"] });
      setNewIssue("");
      toast({
        title: "Maintenance Ticket Created",
        description: "Logged as Open in Maintenance tab.",
      });
    } catch (err: any) {
      toast({
        variant: "destructive",
        title: "Error",
        description: err.message || "Failed to log maintenance ticket.",
      });
    } finally {
      issueBusyRef.current = false;
      setCreatingIssue(false);
    }
  };

  // REAL DB insert into lost_found_items (guarded against Enter spam)
  const handleLogLostItem = async () => {
    if (!schedule || !newLostItem.trim() || lostBusyRef.current) return;
    lostBusyRef.current = true;
    setCreatingLost(true);
    try {
      const { error } = await supabase.from("lost_found_items").insert({
        restaurant_id: schedule.restaurant_id,
        room_id: schedule.room_id,
        item_name: newLostItem.trim(),
        found_location: schedule.rooms?.name || "Guest Room",
        found_date: toLocalYmd(),
        status: "stored",
        notes: "Logged during housekeeping checklist",
      });
      if (error) throw error;
      queryClient.invalidateQueries({ queryKey: ["lost-found-items"] });
      setNewLostItem("");
      toast({
        title: "Lost Item Logged",
        description: "Added to Lost & Found tab.",
      });
    } catch (err: any) {
      toast({
        variant: "destructive",
        title: "Error",
        description: err.message || "Failed to log lost item.",
      });
    } finally {
      lostBusyRef.current = false;
      setCreatingLost(false);
    }
  };

  const buildChecklistJson = () =>
    DEFAULT_CHECKLIST.flatMap((phase, pi) =>
      phase.items.map((item, ii) => {
        const key = `${pi}-${ii}`;
        const st = itemStatuses[key] || "unchecked";
        return {
          key,
          phase: phase.name,
          item,
          checked: st === "checked",
          skipped: st === "skipped",
          completedAt: st !== "unchecked" ? new Date().toISOString() : null,
        };
      }),
    );

  // Optional completion: allows Send to Inspect OR Mark Ready directly without blocking room status!
  const finishMutation = useMutation({
    mutationFn: async (targetStatus: "inspected" | "completed") => {
      if (!schedule) return;
      // Wait for any in-flight auto-start update so it can never overwrite completed/inspected
      if (startPromiseRef.current) {
        await startPromiseRef.current;
      }
      const nowIso = new Date().toISOString();
      const updatePayload: any = {
        status: targetStatus,
        checklist_completed: buildChecklistJson(),
        room_condition_notes: conditionNotes.trim() || null,
        updated_at: nowIso,
      };
      if (targetStatus === "completed") {
        updatePayload.actual_end_time = nowIso;
      } else {
        updatePayload.inspected_at = null;
      }

      const { error: schedErr } = await supabase
        .from("room_cleaning_schedules")
        .update(updatePayload)
        .eq("id", schedule.id);
      if (schedErr) throw schedErr;

      let roomUpdated = true;
      if (targetStatus === "completed") {
        const { data: updatedRooms, error: roomErr } = await supabase
          .from("rooms")
          .update({ status: "available" })
          .eq("id", schedule.room_id)
          .neq("status", "occupied")
          .select("id");
        if (roomErr) throw roomErr;
        roomUpdated = !!updatedRooms && updatedRooms.length > 0;
      }
      return { targetStatus, roomUpdated };
    },
    onSuccess: (result) => {
      const targetStatus = result?.targetStatus;
      const roomUpdated = result?.roomUpdated ?? true;
      queryClient.invalidateQueries({ queryKey: ["cleaning-schedules"] });
      queryClient.invalidateQueries({ queryKey: ["cleaning-board"] });
      queryClient.invalidateQueries({ queryKey: ["hk-summary-schedules"] });
      queryClient.invalidateQueries({ queryKey: ["hk-summary-rooms"] });
      queryClient.invalidateQueries({ queryKey: ["housekeeping_tasks"] });
      queryClient.invalidateQueries({ queryKey: ["rooms-status"] });
      queryClient.invalidateQueries({ queryKey: ["rooms"] });
      toast({
        title:
          targetStatus === "completed"
            ? (roomUpdated ? "Room Marked Ready" : "Checklist Saved (Room Occupied)")
            : "Sent for Inspection",
        description:
          targetStatus === "completed"
            ? (roomUpdated
                ? `${schedule?.rooms?.name || "Room"} is now available on Front Desk.`
                : "Task closed, but room stayed Occupied because a guest is checked in.")
            : "Waiting for manager approval.",
      });
      onClose();
    },
    onError: () => {
      toast({
        variant: "destructive",
        title: "Error",
        description: "Failed to save checklist status.",
      });
    },
  });

  if (!schedule) return null;

  return (
    <Dialog open={open} onOpenChange={(isOpen) => !isOpen && onClose()}>
      <DialogContent className="max-w-2xl max-h-[92vh] p-0 gap-0 overflow-hidden rounded-2xl flex flex-col">
        {/* Swadeshi Navy Header */}
        <DialogHeader
          className="px-5 py-4 text-white shrink-0"
          style={{
            background: "linear-gradient(135deg, #0f2547 0%, #1e3a8a 65%, #1d4ed8 100%)",
            color: "#ffffff",
          }}
        >
          <div className="flex items-center justify-between gap-2 pr-6">
            <div className="min-w-0">
              <DialogTitle
                className="text-lg font-extrabold flex items-center gap-2 text-white"
                style={{ color: "#ffffff" }}
              >
                <Sparkles className="h-5 w-5 text-orange-400" />
                {schedule.rooms?.name || "Room"} — Cleaning Checklist
              </DialogTitle>
              <p className="text-xs text-blue-100 mt-0.5">
                Optional checklist ({completedCount}/{totalItems} done) — never blocks marking room Ready
              </p>
            </div>
            {isStarted && (
              <span className="inline-flex items-center gap-1 px-2.5 py-1 rounded-full bg-white/15 font-mono text-xs font-extrabold text-white shrink-0">
                <Timer className="h-3.5 w-3.5" />
                {formatTimer(elapsedTime)}
              </span>
            )}
          </div>
          <Progress value={progressPercent} className="h-2 mt-3 bg-white/20" />
        </DialogHeader>

        <ScrollArea className="flex-1 overflow-y-auto px-5 py-4" style={{ maxHeight: "calc(92vh - 200px)" }}>
          <div className="space-y-3">
            {DEFAULT_CHECKLIST.map((phase, pi) => {
              const expanded = expandedPhases.includes(pi);
              const doneInPhase = phase.items.filter((_, ii) => {
                const s = itemStatuses[`${pi}-${ii}`];
                return s === "checked" || s === "skipped";
              }).length;
              const phaseDone = doneInPhase === phase.items.length;

              return (
                <div
                  key={phase.name}
                  className={`rounded-xl border overflow-hidden ${
                    phaseDone
                      ? "border-emerald-300 dark:border-emerald-800 bg-emerald-50/40 dark:bg-emerald-950/20"
                      : "border-slate-200 dark:border-slate-700"
                  }`}
                >
                  <div className="px-3 py-2.5 flex items-center justify-between gap-2 bg-slate-50/80 dark:bg-slate-800/50">
                    <button
                      type="button"
                      onClick={() =>
                        setExpandedPhases((prev) =>
                          prev.includes(pi) ? prev.filter((x) => x !== pi) : [...prev, pi],
                        )
                      }
                      className="flex items-center gap-2 text-left flex-1"
                    >
                      <span className="text-xs font-extrabold uppercase tracking-wider text-[#0f2547] dark:text-white">
                        {phase.name}
                      </span>
                      <span className="text-[11px] font-bold text-slate-400">
                        {doneInPhase}/{phase.items.length}
                      </span>
                      {phaseDone && <CheckCircle2 className="h-4 w-4 text-emerald-600" />}
                    </button>
                    <div className="flex items-center gap-1.5">
                      {!phaseDone && (
                        <Button
                          size="sm"
                          variant="ghost"
                          onClick={() => completePhase(pi)}
                          className="h-6 px-2 text-[11px] font-bold bg-emerald-100 hover:bg-emerald-200 text-emerald-800 rounded-lg"
                        >
                          <Zap className="h-3 w-3 mr-1" />
                          All
                        </Button>
                      )}
                      {expanded ? (
                        <ChevronUp className="h-4 w-4 text-slate-400" />
                      ) : (
                        <ChevronDown className="h-4 w-4 text-slate-400" />
                      )}
                    </div>
                  </div>
                  {expanded && (
                    <div className="p-2.5 space-y-1.5">
                      {phase.items.map((item, ii) => {
                        const key = `${pi}-${ii}`;
                        const st = itemStatuses[key] || "unchecked";
                        return (
                          <div
                            key={key}
                            className={`flex items-center gap-2.5 p-2 rounded-lg text-xs ${
                              st === "checked"
                                ? "bg-emerald-50 dark:bg-emerald-950/30"
                                : st === "skipped"
                                  ? "bg-slate-100 dark:bg-slate-800 opacity-75"
                                  : "hover:bg-slate-50 dark:hover:bg-slate-800/50"
                            }`}
                          >
                            <Checkbox
                              checked={st === "checked"}
                              disabled={st === "skipped"}
                              onCheckedChange={() =>
                                setItemStatus(pi, ii, st === "checked" ? "unchecked" : "checked")
                              }
                            />
                            <span
                              className={`flex-1 ${st !== "unchecked" ? "line-through text-slate-400" : "text-slate-700 dark:text-slate-200"}`}
                            >
                              {item}
                            </span>
                            <Button
                              size="sm"
                              variant="ghost"
                              onClick={() =>
                                setItemStatus(pi, ii, st === "skipped" ? "unchecked" : "skipped")
                              }
                              className="h-6 px-2 text-[10px] font-bold rounded-md text-slate-500"
                            >
                              <MinusCircle className="h-3 w-3 mr-1" />
                              {st === "skipped" ? "Undo" : "N/A"}
                            </Button>
                          </div>
                        );
                      })}
                    </div>
                  )}
                </div>
              );
            })}

            {/* Live Ticket & Lost-Item Quick Actions */}
            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3 pt-1">
              <div className="rounded-xl border border-orange-200 dark:border-orange-900 bg-orange-50/70 dark:bg-orange-950/25 p-3 space-y-2">
                <p className="text-xs font-extrabold text-[#c2410c] dark:text-orange-300 flex items-center gap-1.5">
                  <Wrench className="h-3.5 w-3.5" />
                  Report Broken Item
                </p>
                <div className="flex gap-1.5">
                  <Input
                    value={newIssue}
                    onChange={(e) => setNewIssue(e.target.value)}
                    placeholder="e.g., Shower leaking"
                    className="h-8 text-xs rounded-lg bg-white dark:bg-slate-900"
                    onKeyDown={(e) => e.key === "Enter" && handleCreateMaintenanceTicket()}
                  />
                  <Button
                    size="sm"
                    disabled={!newIssue.trim() || creatingIssue}
                    onClick={handleCreateMaintenanceTicket}
                    className="h-8 rounded-lg bg-[#ea580c] hover:bg-[#c2410c] text-white text-xs font-bold"
                  >
                    Log
                  </Button>
                </div>
              </div>

              <div className="rounded-xl border border-blue-200 dark:border-blue-900 bg-blue-50/70 dark:bg-blue-950/25 p-3 space-y-2">
                <p className="text-xs font-extrabold text-[#1e3a8a] dark:text-blue-300 flex items-center gap-1.5">
                  <PackageSearch className="h-3.5 w-3.5" />
                  Log Lost &amp; Found
                </p>
                <div className="flex gap-1.5">
                  <Input
                    value={newLostItem}
                    onChange={(e) => setNewLostItem(e.target.value)}
                    placeholder="e.g., USB-C Charger"
                    className="h-8 text-xs rounded-lg bg-white dark:bg-slate-900"
                    onKeyDown={(e) => e.key === "Enter" && handleLogLostItem()}
                  />
                  <Button
                    size="sm"
                    disabled={!newLostItem.trim() || creatingLost}
                    onClick={handleLogLostItem}
                    className="h-8 rounded-lg bg-[#1e3a8a] hover:bg-[#0f2547] text-white text-xs font-bold"
                  >
                    Log
                  </Button>
                </div>
              </div>
            </div>

            <div className="space-y-1.5">
              <label className="text-xs font-bold text-slate-600 dark:text-slate-300">
                Room Condition Notes (Optional)
              </label>
              <Textarea
                value={conditionNotes}
                onChange={(e) => setConditionNotes(e.target.value)}
                placeholder="Any notes for Front Desk or supervisor..."
                rows={2}
                className="rounded-xl resize-none text-xs"
              />
            </div>
          </div>
        </ScrollArea>

        <div className="px-5 py-3 border-t border-slate-200 dark:border-slate-800 bg-slate-50/80 dark:bg-slate-900 flex flex-wrap justify-end gap-2 shrink-0">
          <Button variant="outline" size="sm" onClick={onClose} className="rounded-xl font-bold">
            Close
          </Button>
          <Button
            size="sm"
            disabled={finishMutation.isPending}
            onClick={() => finishMutation.mutate("inspected")}
            className="rounded-xl font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
          >
            Send to Inspect
          </Button>
          <Button
            size="sm"
            disabled={finishMutation.isPending}
            onClick={() => finishMutation.mutate("completed")}
            className="rounded-xl font-bold bg-[#059669] hover:bg-[#047857] text-white"
          >
            <CheckCircle2 className="h-4 w-4 mr-1.5" />
            {finishMutation.isPending ? "Saving..." : "Mark Room Ready"}
          </Button>
        </div>
      </DialogContent>
    </Dialog>
  );
};

export default HousekeepingChecklistDialog;
