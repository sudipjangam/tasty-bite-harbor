import React, { useState } from "react";
import { useNavigate } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Button } from "@/components/ui/button";
import CleaningSchedules from "@/components/Housekeeping/CleaningSchedules";
import MaintenanceRequests from "@/components/Housekeeping/MaintenanceRequests";
import AmenityManagement from "@/components/Housekeeping/AmenityManagement";
import RoomStatusDashboard from "@/components/Housekeeping/RoomStatusDashboard";
import CleaningScheduleDialog from "@/components/Housekeeping/CleaningScheduleDialog";
import HousekeepingChecklistDialog from "@/components/Housekeeping/HousekeepingChecklistDialog";
import { LostFoundList } from "@/components/LostFound";
import {
  LayoutGrid,
  Sparkles,
  Wrench,
  Package,
  PackageSearch,
  BedDouble,
  Users,
  AlertTriangle,
  CheckCircle2,
  ClipboardList,
} from "lucide-react";
import { FeatureLock } from "@/components/Auth/FeatureLock";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { supabase } from "@/integrations/supabase/client";
import { normalizeMaintStatus } from "@/utils/housekeepingUtils";

const Housekeeping = () => {
  const navigate = useNavigate();
  const { restaurantId, restaurantName } = useRestaurantId();
  const { symbol: currencySymbol } = useCurrencyContext();
  const [activeTab, setActiveTab] = useState("board");
  const [cleaningFilter, setCleaningFilter] = useState("all");

  // Shared Schedule & Checklist dialogs accessible from both Board and Queue
  const [openScheduleDialog, setOpenScheduleDialog] = useState(false);
  const [editingSchedule, setEditingSchedule] = useState<any>(null);
  const [defaultRoomId, setDefaultRoomId] = useState<string>("");
  const [checklistSchedule, setChecklistSchedule] = useState<any>(null);

  const { data: rooms = [] } = useQuery({
    queryKey: ["hk-summary-rooms", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("rooms")
        .select("id, status")
        .eq("restaurant_id", restaurantId);
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const { data: schedules = [] } = useQuery({
    queryKey: ["hk-summary-schedules", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("room_cleaning_schedules")
        .select("id, status, priority, assigned_staff_id")
        .eq("restaurant_id", restaurantId)
        .neq("status", "cancelled");
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const { data: maint = [] } = useQuery({
    queryKey: ["hk-summary-maint", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("room_maintenance_requests")
        .select("id, status, estimated_cost")
        .eq("restaurant_id", restaurantId);
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const totalRooms = rooms.length;
  const readyRooms = rooms.filter((r: any) => (r.status || "available").toLowerCase() === "available").length;
  const occupiedRooms = rooms.filter((r: any) => (r.status || "").toLowerCase() === "occupied").length;

  const activeTasks = schedules.filter((s: any) =>
    ["pending", "in_progress"].includes((s.status || "").toLowerCase()),
  ).length;
  const inspectCount = schedules.filter((s: any) => s.status === "inspected").length;
  const unassignedUrgent = schedules.filter(
    (s: any) =>
      !s.assigned_staff_id &&
      ["urgent", "high"].includes((s.priority || "").toLowerCase()) &&
      !["completed", "cancelled"].includes(s.status || ""),
  ).length;

  const openMaint = maint.filter((m: any) =>
    ["open", "in_progress"].includes(normalizeMaintStatus(m.status)),
  );
  const openMaintCost = openMaint.reduce(
    (sum: number, m: any) => sum + (Number(m.estimated_cost) || 0),
    0,
  );

  const openAddSchedule = (roomId?: string) => {
    setEditingSchedule(null);
    setDefaultRoomId(roomId || "");
    setOpenScheduleDialog(true);
  };

  const openEditSchedule = (schedule: any) => {
    setEditingSchedule(schedule);
    setDefaultRoomId("");
    setOpenScheduleDialog(true);
  };

  const kpis = [
    {
      label: "Dirty / Active Tasks",
      value: String(activeTasks),
      sub: `${inspectCount} awaiting inspect`,
      icon: Sparkles,
      gradient: "from-[#c2410c] via-[#ea580c] to-[#f97316]",
      onClick: () => setActiveTab("board"),
    },
    {
      label: "Unassigned Urgent",
      value: String(unassignedUrgent),
      sub: "Click to assign staff",
      icon: AlertTriangle,
      gradient: "from-[#b45309] via-[#d97706] to-[#f59e0b]",
      onClick: () => {
        setCleaningFilter("unassigned");
        setActiveTab("cleaning");
      },
    },
    {
      label: "Open Maintenance",
      value: String(openMaint.length),
      sub: `Est. ${currencySymbol}${openMaintCost.toLocaleString("en-IN")}`,
      icon: Wrench,
      gradient: "from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8]",
      onClick: () => setActiveTab("maintenance"),
    },
    {
      label: "Rooms Ready",
      value: `${readyRooms} / ${totalRooms}`,
      sub: `${occupiedRooms} occupied right now`,
      icon: CheckCircle2,
      gradient: "from-[#065f46] via-[#059669] to-[#10b981]",
      onClick: () => setActiveTab("board"),
    },
  ];

  return (
    <FeatureLock feature="rooms.housekeeping" interceptClicks={true}>
      <div className="min-h-screen bg-slate-50 dark:bg-slate-950 p-3 sm:p-4 md:p-6 space-y-4">
        {/* Swadeshi Header + Clickable KPIs */}
        <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] rounded-2xl shadow-sm p-3.5 sm:p-4 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <div className="flex items-center gap-3 min-w-0">
              <div className="w-10 h-10 rounded-xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] flex items-center justify-center shadow-sm shrink-0">
                <Sparkles className="h-5 w-5 text-white" />
              </div>
              <div className="min-w-0">
                <div className="flex flex-wrap items-center gap-2">
                  <h1 className="text-lg sm:text-xl font-extrabold text-[#0f2547] dark:text-white tracking-tight truncate">
                    Housekeeping &amp; Ops
                  </h1>
                  {restaurantName && (
                    <span className="hidden sm:inline-flex px-2 py-0.5 rounded-md bg-[#1e3a8a] text-white text-[10px] font-bold uppercase tracking-wider truncate max-w-[160px]">
                      {restaurantName}
                    </span>
                  )}
                  <span className="px-1.5 py-0.5 rounded-md bg-emerald-500/15 text-emerald-700 dark:text-emerald-400 text-[10px] font-extrabold">
                    LIVE
                  </span>
                </div>
                <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                  Turnovers, inspections, maintenance tickets, amenities &amp; lost items
                </p>
              </div>
            </div>

            {/* Clean links to Rooms (In-House Guests) & Customers — avoids duplicate empty Guests tab */}
            <div className="flex flex-wrap items-center gap-2">
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => navigate("/rooms")}
                className="rounded-xl text-xs font-bold border-slate-300 dark:border-slate-700"
              >
                <BedDouble className="h-3.5 w-3.5 mr-1.5 text-[#1e3a8a]" />
                Front Desk ({occupiedRooms} In-House)
              </Button>
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => navigate("/customers")}
                className="rounded-xl text-xs font-bold border-slate-300 dark:border-slate-700"
              >
                <Users className="h-3.5 w-3.5 mr-1.5 text-[#ea580c]" />
                Guests &amp; CRM
              </Button>
            </div>
          </div>

          <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
            {kpis.map((k) => {
              const Icon = k.icon;
              return (
                <button
                  key={k.label}
                  type="button"
                  onClick={k.onClick}
                  className={`text-left rounded-2xl p-3.5 sm:p-4 text-white bg-gradient-to-br ${k.gradient} shadow-sm hover:shadow-md hover:-translate-y-0.5 transition-all`}
                >
                  <div className="flex items-center justify-between mb-1">
                    <span className="text-[10px] sm:text-[11px] font-semibold text-white/85 uppercase tracking-wider truncate pr-1">
                      {k.label}
                    </span>
                    <Icon className="h-4 w-4 text-white/80 shrink-0" />
                  </div>
                  <p className="text-xl sm:text-2xl font-extrabold tabular-nums leading-tight">
                    {k.value}
                  </p>
                  <p className="text-[10px] sm:text-[11px] text-white/75 mt-1 truncate">{k.sub}</p>
                </button>
              );
            })}
          </div>
        </div>

        {/* 5 Crisp Swadeshi Operational Tabs (Default = Turnover Board) */}
        <Tabs value={activeTab} onValueChange={setActiveTab} className="w-full space-y-4">
          <div className="overflow-x-auto pb-1">
            <TabsList className="inline-flex w-auto min-w-full sm:min-w-0 gap-1 p-1 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm">
              <TabsTrigger
                value="board"
                className="whitespace-nowrap data-[state=active]:bg-[#0f2547] data-[state=active]:text-white px-4 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5"
              >
                <LayoutGrid className="h-3.5 w-3.5" />
                Turnover Board
              </TabsTrigger>
              <TabsTrigger
                value="cleaning"
                className="whitespace-nowrap data-[state=active]:bg-[#ea580c] data-[state=active]:text-white px-4 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5"
              >
                <ClipboardList className="h-3.5 w-3.5" />
                Cleaning Queue ({activeTasks + inspectCount})
              </TabsTrigger>
              <TabsTrigger
                value="maintenance"
                className="whitespace-nowrap data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white px-4 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5"
              >
                <Wrench className="h-3.5 w-3.5" />
                Maintenance ({openMaint.length})
              </TabsTrigger>
              <TabsTrigger
                value="amenities"
                className="whitespace-nowrap data-[state=active]:bg-[#059669] data-[state=active]:text-white px-4 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5"
              >
                <Package className="h-3.5 w-3.5" />
                Amenities
              </TabsTrigger>
              <TabsTrigger
                value="lostfound"
                className="whitespace-nowrap data-[state=active]:bg-[#0f2547] data-[state=active]:text-white px-4 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5"
              >
                <PackageSearch className="h-3.5 w-3.5" />
                Lost &amp; Found
              </TabsTrigger>
            </TabsList>
          </div>

          <TabsContent value="board" className="mt-0">
            <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-3.5 sm:p-5">
              <RoomStatusDashboard
                onOpenChecklist={setChecklistSchedule}
                onAddSchedule={openAddSchedule}
                onNavigateTab={setActiveTab}
              />
            </div>
          </TabsContent>

          <TabsContent value="cleaning" className="mt-0">
            <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-3.5 sm:p-5">
              <CleaningSchedules
                onOpenChecklist={setChecklistSchedule}
                onAddSchedule={() => openAddSchedule()}
                onEditSchedule={openEditSchedule}
                externalFilter={cleaningFilter}
                onFilterChange={setCleaningFilter}
              />
            </div>
          </TabsContent>

          <TabsContent value="maintenance" className="mt-0">
            <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-3.5 sm:p-5">
              <MaintenanceRequests />
            </div>
          </TabsContent>

          <TabsContent value="amenities" className="mt-0">
            <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-3.5 sm:p-5">
              <AmenityManagement />
            </div>
          </TabsContent>

          <TabsContent value="lostfound" className="mt-0">
            <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-3.5 sm:p-5">
              <LostFoundList />
            </div>
          </TabsContent>
        </Tabs>

        <CleaningScheduleDialog
          open={openScheduleDialog}
          onClose={() => {
            setOpenScheduleDialog(false);
            setEditingSchedule(null);
            setDefaultRoomId("");
          }}
          schedule={editingSchedule}
          defaultRoomId={defaultRoomId}
        />

        <HousekeepingChecklistDialog
          open={!!checklistSchedule}
          onClose={() => setChecklistSchedule(null)}
          schedule={checklistSchedule}
        />
      </div>
    </FeatureLock>
  );
};

export default Housekeeping;
