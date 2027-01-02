import React, { useState, useEffect } from "react";
import { Button } from "@/components/ui/button";
import {
  CalendarCheck,
  ShoppingBag,
  Users,
  Edit3,
  LogOut,
  LogIn,
  Clock,
  Sparkles,
  Wrench,
  CheckCircle2,
  Phone,
  BedDouble,
} from "lucide-react";
import { cn } from "@/lib/utils";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { Link } from "react-router-dom";

interface RoomCardProps {
  room: {
    id: string;
    name: string;
    capacity: number;
    status: string;
    price: number;
  };
  foodOrdersTotal?: number;
  activeReservation?: {
    id: string;
    customer_name: string;
    customer_phone?: string | null;
    start_time: string;
    end_time: string;
    status?: string | null;
  } | null;
  isSelected?: boolean;
  onSelect?: (room: any) => void;
  onEdit: (room: any) => void;
  onReserve: (room: any) => void;
  onFoodOrder: (room: any) => void;
  onCheckout: (roomId: string) => void;
  onCheckIn?: (room: any) => void;
  onMarkReady?: (room: any) => void;
  getStatusClass: (status: string) => string;
}

const calcStayNights = (startIso: string, endIso: string) => {
  const s = new Date(startIso);
  const e = new Date(endIso);
  const startDay = Date.UTC(s.getFullYear(), s.getMonth(), s.getDate());
  const endDay = Date.UTC(e.getFullYear(), e.getMonth(), e.getDate());
  return Math.max(1, Math.round((endDay - startDay) / 86400000));
};

const getInitials = (name: string) => {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "G";
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
  return `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase();
};

const formatElapsed = (startTime: string) => {
  const diffMs = Math.max(0, Date.now() - new Date(startTime).getTime());
  const totalMinutes = Math.floor(diffMs / 60000);
  const hours = Math.floor(totalMinutes / 60);
  const minutes = totalMinutes % 60;
  return hours > 0 ? `${hours}h ${minutes}m` : `${minutes}m`;
};

const formatShortDate = (iso: string) =>
  new Date(iso).toLocaleDateString("en-IN", { day: "numeric", month: "short" });

const statusMeta = (status: string) => {
  switch ((status || "available").toLowerCase()) {
    case "occupied":
      return {
        label: "Occupied",
        topBar: "bg-[#1e3a8a]",
        headerBg: "bg-[#eff6ff] dark:bg-blue-950/35",
        badge: "bg-[#1e3a8a] text-white",
        selectedRing: "ring-2 ring-[#1e3a8a] border-[#1e3a8a]",
        Icon: BedDouble,
      };
    case "cleaning":
      return {
        label: "Cleaning",
        topBar: "bg-amber-500",
        headerBg: "bg-amber-50 dark:bg-amber-950/30",
        badge: "bg-amber-500 text-white",
        selectedRing: "ring-2 ring-amber-500 border-amber-500",
        Icon: Sparkles,
      };
    case "maintenance":
      return {
        label: "Maintenance",
        topBar: "bg-rose-600",
        headerBg: "bg-rose-50 dark:bg-rose-950/30",
        badge: "bg-rose-600 text-white",
        selectedRing: "ring-2 ring-rose-500 border-rose-500",
        Icon: Wrench,
      };
    default:
      return {
        label: "Ready",
        topBar: "bg-emerald-600",
        headerBg: "bg-emerald-50/80 dark:bg-emerald-950/30",
        badge: "bg-emerald-600 text-white",
        selectedRing: "ring-2 ring-emerald-600 border-emerald-600",
        Icon: CheckCircle2,
      };
  }
};

const RoomCard: React.FC<RoomCardProps> = ({
  room,
  foodOrdersTotal = 0,
  activeReservation,
  isSelected = false,
  onSelect,
  onEdit,
  onReserve,
  onFoodOrder,
  onCheckout,
  onCheckIn,
  onMarkReady,
}) => {
  const { symbol: currencySymbol } = useCurrencyContext();
  const status = (room.status || "available").toLowerCase();
  const meta = statusMeta(status);
  const StatusIcon = meta.Icon;

  const [, setTick] = useState(0);
  useEffect(() => {
    if (status !== "cleaning") return;
    const interval = setInterval(() => setTick((t) => t + 1), 30000);
    return () => clearInterval(interval);
  }, [status]);

  const { data: cleaningInfo } = useQuery({
    queryKey: ["room-cleaning-info", room.id],
    queryFn: async () => {
      const { data, error } = await supabase
        .from("room_cleaning_schedules")
        .select(
          `id, status, cleaning_type, actual_start_time, updated_at, staff:assigned_staff_id(first_name, last_name)`,
        )
        .eq("room_id", room.id)
        .in("status", ["pending", "in_progress"])
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle();
      if (error) return null;
      return data;
    },
    enabled: status === "cleaning",
    refetchInterval: status === "cleaning" ? 120000 : false,
  });

  const isOccupied = status === "occupied";
  const nights =
    activeReservation && isOccupied
      ? calcStayNights(activeReservation.start_time, activeReservation.end_time)
      : 1;
  const roomSubtotal = (Number(room.price) || 0) * nights;
  const foodSubtotal = Number(foodOrdersTotal) || 0;
  const totalDue = roomSubtotal + foodSubtotal;
  const roomPct = totalDue > 0 ? Math.max(8, Math.round((roomSubtotal / totalDue) * 100)) : 100;
  const upcomingRes =
    !isOccupied && activeReservation?.status === "confirmed" ? activeReservation : null;

  return (
    <div
      role="button"
      tabIndex={0}
      onClick={() => onSelect?.(room)}
      onKeyDown={(e) => {
        if (e.key === "Enter" || e.key === " ") {
          e.preventDefault();
          onSelect?.(room);
        }
      }}
      className={cn(
        "group flex flex-col h-full rounded-2xl bg-white dark:bg-slate-900 border overflow-hidden transition-all duration-200 cursor-pointer text-left outline-none",
        isSelected
          ? `${meta.selectedRing} shadow-lg -translate-y-0.5`
          : "border-slate-200 dark:border-slate-800 hover:border-slate-300 dark:hover:border-slate-700 hover:shadow-md hover:-translate-y-0.5",
      )}
    >
      {/* Top Status Color Bar */}
      <div className={cn("h-1 w-full shrink-0", meta.topBar)} />

      {/* Header Band */}
      <div className={cn("px-3.5 py-2.5 flex items-start justify-between gap-2 border-b border-slate-100 dark:border-slate-800/80", meta.headerBg)}>
        <div className="min-w-0">
          <h3 className="text-[15px] font-extrabold text-[#0f2547] dark:text-white tracking-tight truncate">
            {room.name}
          </h3>
          <div className="flex items-center gap-2 mt-0.5 text-[11px] font-semibold text-slate-600 dark:text-slate-400">
            <span className="inline-flex items-center gap-1">
              <Users className="h-3 w-3" />
              {room.capacity} {room.capacity === 1 ? "guest" : "guests"}
            </span>
            <span className="text-slate-300 dark:text-slate-600">•</span>
            <span className="tabular-nums font-bold text-[#0f2547] dark:text-slate-200">
              {currencySymbol}
              {Number(room.price || 0).toLocaleString("en-IN")}/N
            </span>
          </div>
        </div>
        <span
          className={cn(
            "shrink-0 inline-flex items-center gap-1 px-2 py-0.5 rounded-full text-[10px] font-extrabold uppercase tracking-wide shadow-sm",
            meta.badge,
          )}
        >
          <StatusIcon className="h-2.5 w-2.5" />
          {meta.label}
        </span>
      </div>

      {/* Interactive Content Body */}
      <div className="p-3.5 flex-1 flex flex-col justify-center gap-2.5">
        {isOccupied ? (
          <>
            {/* Guest Identity Row */}
            <div className="flex items-center gap-2.5">
              <div className="w-8 h-8 rounded-full bg-gradient-to-br from-[#0f2547] to-[#1d4ed8] text-white text-[11px] font-extrabold flex items-center justify-center shrink-0 shadow-sm">
                {getInitials(activeReservation?.customer_name || room.name)}
              </div>
              <div className="min-w-0 flex-1">
                <div className="flex items-center justify-between gap-1.5">
                  <span className="text-xs font-bold text-slate-900 dark:text-white truncate">
                    {activeReservation?.customer_name || "In-house guest"}
                  </span>
                  <span className="shrink-0 px-1.5 py-0.5 rounded bg-blue-100 dark:bg-blue-900/50 text-[#1e3a8a] dark:text-blue-200 text-[10px] font-extrabold tabular-nums">
                    {nights}N
                  </span>
                </div>
                <div className="flex items-center justify-between gap-2 text-[11px] text-slate-500 dark:text-slate-400">
                  <span className="truncate inline-flex items-center gap-1">
                    {activeReservation?.customer_phone ? (
                      <>
                        <Phone className="h-2.5 w-2.5 shrink-0" />
                        {activeReservation.customer_phone}
                      </>
                    ) : (
                      "Walk-in folio"
                    )}
                  </span>
                  {activeReservation && (
                    <span className="shrink-0 tabular-nums">
                      {formatShortDate(activeReservation.start_time)} →{" "}
                      {formatShortDate(activeReservation.end_time)}
                    </span>
                  )}
                </div>
              </div>
            </div>

            {/* Live Folio Strip */}
            <div className="space-y-1.5">
              <div className="grid grid-cols-3 gap-1.5 text-center">
                <div className="rounded-lg bg-slate-50 dark:bg-slate-800/80 border border-slate-200/70 dark:border-slate-700/70 py-1.5 px-1">
                  <p className="text-[9px] font-bold uppercase tracking-wider text-slate-400">Room</p>
                  <p className="text-xs font-extrabold tabular-nums text-[#0f2547] dark:text-slate-100">
                    {currencySymbol}
                    {roomSubtotal.toLocaleString("en-IN")}
                  </p>
                </div>
                <div
                  className={cn(
                    "rounded-lg border py-1.5 px-1",
                    foodSubtotal > 0
                      ? "bg-orange-50 dark:bg-orange-950/35 border-orange-200 dark:border-orange-800/60"
                      : "bg-slate-50 dark:bg-slate-800/80 border-slate-200/70 dark:border-slate-700/70",
                  )}
                >
                  <p
                    className={cn(
                      "text-[9px] font-bold uppercase tracking-wider",
                      foodSubtotal > 0 ? "text-[#ea580c]" : "text-slate-400",
                    )}
                  >
                    Food
                  </p>
                  <p
                    className={cn(
                      "text-xs font-extrabold tabular-nums",
                      foodSubtotal > 0 ? "text-[#c2410c] dark:text-orange-300" : "text-slate-500",
                    )}
                  >
                    {currencySymbol}
                    {foodSubtotal.toLocaleString("en-IN")}
                  </p>
                </div>
                <div className="rounded-lg bg-[#0f2547] py-1.5 px-1">
                  <p className="text-[9px] font-bold uppercase tracking-wider text-blue-200/90">Due</p>
                  <p className="text-xs font-extrabold tabular-nums text-white">
                    {currencySymbol}
                    {totalDue.toLocaleString("en-IN")}
                  </p>
                </div>
              </div>
              <div className="h-1.5 w-full rounded-full overflow-hidden bg-slate-200 dark:bg-slate-800 flex">
                <div
                  className="bg-[#1e3a8a] transition-all duration-300"
                  style={{ width: `${roomPct}%` }}
                />
                {foodSubtotal > 0 && (
                  <div
                    className="bg-[#ea580c] transition-all duration-300"
                    style={{ width: `${Math.max(0, 100 - roomPct)}%` }}
                  />
                )}
              </div>
            </div>
          </>
        ) : status === "cleaning" ? (
          <div className="space-y-2 py-1">
            <div className="flex items-center justify-between gap-2 text-xs">
              <span className="inline-flex items-center gap-1.5 font-bold text-amber-800 dark:text-amber-300">
                <Clock className="h-3.5 w-3.5" />
                {cleaningInfo?.actual_start_time || cleaningInfo?.status === "in_progress"
                  ? `Elapsed ${formatElapsed(cleaningInfo.actual_start_time || cleaningInfo.updated_at)}`
                  : "Queued for housekeeping"}
              </span>
              {cleaningInfo?.cleaning_type && (
                <span className="px-2 py-0.5 rounded-full bg-amber-100 dark:bg-amber-900/40 text-amber-800 dark:text-amber-200 text-[10px] font-bold capitalize">
                  {cleaningInfo.cleaning_type}
                </span>
              )}
            </div>
            <p className="text-[11px] text-slate-500 dark:text-slate-400">
              {cleaningInfo?.staff
                ? `Assigned: ${(cleaningInfo.staff as any).first_name} ${(cleaningInfo.staff as any).last_name}`
                : "Assign cleaner in Housekeeping or mark ready."}
            </p>
          </div>
        ) : status === "maintenance" ? (
          <div className="py-2 flex items-start gap-2.5">
            <div className="w-8 h-8 rounded-lg bg-rose-100 dark:bg-rose-900/40 text-rose-600 flex items-center justify-center shrink-0">
              <Wrench className="h-4 w-4" />
            </div>
            <div>
              <p className="text-xs font-bold text-rose-700 dark:text-rose-300">Out of service</p>
              <p className="text-[11px] text-slate-500 dark:text-slate-400">
                Blocked from walk-in check-in until restored.
              </p>
            </div>
          </div>
        ) : upcomingRes ? (
          <div className="rounded-xl bg-blue-50/70 dark:bg-blue-950/25 border border-blue-200/70 dark:border-blue-800/60 p-2.5 flex items-center justify-between gap-2">
            <div className="min-w-0">
              <p className="text-[10px] font-extrabold uppercase tracking-wider text-[#1e3a8a] dark:text-blue-300">
                Upcoming Booking
              </p>
              <p className="text-xs font-bold text-slate-900 dark:text-white truncate">
                {upcomingRes.customer_name}
              </p>
              <p className="text-[11px] text-slate-500 dark:text-slate-400">
                {formatShortDate(upcomingRes.start_time)} → {formatShortDate(upcomingRes.end_time)}
              </p>
            </div>
            <CalendarCheck className="h-5 w-5 text-[#1e3a8a] dark:text-blue-400 shrink-0" />
          </div>
        ) : (
          <div className="py-2.5 flex items-center justify-between gap-2">
            <div>
              <p className="text-xs font-bold text-emerald-700 dark:text-emerald-400">
                Clean &amp; ready to sell
              </p>
              <p className="text-[11px] text-slate-500 dark:text-slate-400">
                Click card for details &amp; quick status
              </p>
            </div>
            <div className="w-8 h-8 rounded-lg bg-emerald-100 dark:bg-emerald-900/40 text-emerald-600 flex items-center justify-center shrink-0">
              <CheckCircle2 className="h-4 w-4" />
            </div>
          </div>
        )}
      </div>

      {/* Pinned Action Bar */}
      <div
        className="mt-auto px-3 py-2.5 border-t border-slate-100 dark:border-slate-800 bg-slate-50/70 dark:bg-slate-900/60 flex items-center gap-1.5"
        onClick={(e) => e.stopPropagation()}
      >
        {isOccupied ? (
          <>
            <Button
              size="sm"
              onClick={() => onFoodOrder(room)}
              className="flex-1 h-8 px-2.5 text-xs font-bold rounded-xl bg-[#ea580c] hover:bg-[#c2410c] text-white"
            >
              <ShoppingBag className="mr-1 h-3.5 w-3.5" />
              Food
            </Button>
            <Button
              size="sm"
              onClick={() => onCheckout(room.id)}
              className="flex-1 h-8 px-2.5 text-xs font-bold rounded-xl bg-[#059669] hover:bg-[#047857] text-white"
            >
              <LogOut className="mr-1 h-3.5 w-3.5" />
              Checkout
            </Button>
            <Button
              variant="outline"
              size="icon"
              onClick={() => onEdit(room)}
              aria-label={`Edit ${room.name}`}
              className="h-8 w-8 rounded-xl shrink-0 border-slate-200 dark:border-slate-700"
            >
              <Edit3 className="h-3.5 w-3.5" />
            </Button>
          </>
        ) : status === "cleaning" ? (
          <>
            <Button
              size="sm"
              onClick={() => onMarkReady?.(room)}
              className="flex-1 h-8 text-xs font-bold rounded-xl bg-[#059669] hover:bg-[#047857] text-white"
            >
              <CheckCircle2 className="mr-1 h-3.5 w-3.5" />
              Mark Ready
            </Button>
            <Button variant="outline" size="sm" asChild className="h-8 text-xs font-semibold rounded-xl">
              <Link to="/housekeeping">Housekeeping</Link>
            </Button>
          </>
        ) : status === "maintenance" ? (
          <>
            <Button
              size="sm"
              variant="outline"
              onClick={() => onMarkReady?.(room)}
              className="flex-1 h-8 text-xs font-bold rounded-xl border-emerald-300 text-emerald-700 hover:bg-emerald-50 dark:border-emerald-800 dark:text-emerald-300"
            >
              <CheckCircle2 className="mr-1 h-3.5 w-3.5" />
              Restore Ready
            </Button>
            <Button
              variant="outline"
              size="icon"
              onClick={() => onEdit(room)}
              aria-label={`Edit ${room.name}`}
              className="h-8 w-8 rounded-xl shrink-0"
            >
              <Edit3 className="h-3.5 w-3.5" />
            </Button>
          </>
        ) : (
          <>
            <Button
              size="sm"
              variant="outline"
              onClick={() => onReserve(room)}
              className="flex-1 h-8 px-2.5 text-xs font-bold rounded-xl border-blue-200 text-[#1e3a8a] hover:bg-blue-50 dark:border-blue-800 dark:text-blue-300"
            >
              <CalendarCheck className="mr-1 h-3.5 w-3.5" />
              Reserve
            </Button>
            <Button
              size="sm"
              onClick={() => onCheckIn?.(room)}
              className="flex-1 h-8 px-2.5 text-xs font-bold rounded-xl bg-[#059669] hover:bg-[#047857] text-white"
            >
              <LogIn className="mr-1 h-3.5 w-3.5" />
              Check In
            </Button>
            <Button
              variant="outline"
              size="icon"
              onClick={() => onEdit(room)}
              aria-label={`Edit ${room.name}`}
              className="h-8 w-8 rounded-xl shrink-0 border-slate-200 dark:border-slate-700"
            >
              <Edit3 className="h-3.5 w-3.5" />
            </Button>
          </>
        )}
      </div>
    </div>
  );
};

export default RoomCard;
