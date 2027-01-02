import React from "react";
import { format, isToday, isWeekend } from "date-fns";
import { cn } from "@/lib/utils";
import {
  CalendarCell as CalendarCellType,
  CellStatus,
} from "@/hooks/useAvailabilityCalendar";
import {
  Tooltip,
  TooltipContent,
  TooltipProvider,
  TooltipTrigger,
} from "@/components/ui/tooltip";
import { User, Calendar, Clock, IndianRupee, Sparkles, Wrench, BedDouble } from "lucide-react";
import { useCurrencyContext } from "@/contexts/CurrencyContext";

interface CalendarCellProps {
  cell: CalendarCellType;
  onClick?: (cell: CalendarCellType) => void;
  showReservationBar?: boolean;
}

const statusConfig: Record<
  CellStatus,
  { bg: string; border: string; text: string; hoverBg: string }
> = {
  available: {
    bg: "bg-emerald-50/70 dark:bg-emerald-950/25",
    border: "border-emerald-200/80 dark:border-emerald-900/60",
    text: "text-emerald-700 dark:text-emerald-300",
    hoverBg: "hover:bg-emerald-100 dark:hover:bg-emerald-900/40",
  },
  reserved: {
    bg: "bg-blue-100 dark:bg-blue-950/50",
    border: "border-blue-300 dark:border-blue-800",
    text: "text-[#0f2547] dark:text-blue-200",
    hoverBg: "hover:bg-blue-200/80 dark:hover:bg-blue-900/60",
  },
  occupied: {
    bg: "bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8]",
    border: "border-[#0f2547] dark:border-blue-500",
    text: "text-white",
    hoverBg: "hover:brightness-110",
  },
  cleaning: {
    bg: "bg-amber-100 dark:bg-amber-950/40",
    border: "border-amber-300 dark:border-amber-800",
    text: "text-amber-800 dark:text-amber-300",
    hoverBg: "hover:bg-amber-200/70 dark:hover:bg-amber-900/60",
  },
  maintenance: {
    bg: "bg-rose-100 dark:bg-rose-950/40",
    border: "border-rose-300 dark:border-rose-800",
    text: "text-rose-700 dark:text-rose-300",
    hoverBg: "hover:bg-rose-200/70 dark:hover:bg-rose-900/60",
  },
  past: {
    bg: "bg-slate-50 dark:bg-slate-900/30",
    border: "border-slate-200 dark:border-slate-800",
    text: "text-slate-400 dark:text-slate-600",
    hoverBg: "",
  },
  checkout: {
    bg: "bg-gradient-to-br from-[#ea580c] to-[#f97316]",
    border: "border-[#c2410c]",
    text: "text-white",
    hoverBg: "hover:brightness-110",
  },
};

const CalendarCell: React.FC<CalendarCellProps> = ({ cell, onClick }) => {
  const { date, room, status, reservation, isSpanStart, isSpanMiddle, isSpanEnd } = cell;
  const config = statusConfig[status];
  const { symbol: currencySymbol } = useCurrencyContext();

  const isClickable = status !== "past";
  const isPast = status === "past";
  const hasReservation = !!reservation;

  const tooltipContent = () => {
    if (reservation) {
      return (
        <div className="space-y-1.5 p-1">
          <div className="flex items-center gap-2 font-bold text-sm">
            <User className="h-3.5 w-3.5" />
            {reservation.customer_name}
          </div>
          <div className="flex items-center gap-2 text-xs opacity-90">
            <Calendar className="h-3 w-3" />
            {format(new Date(reservation.start_time), "MMM d")} –{" "}
            {format(new Date(reservation.end_time), "MMM d")}
          </div>
          {reservation.rooms?.price && (
            <div className="flex items-center gap-2 text-xs opacity-90">
              <IndianRupee className="h-3 w-3" />
              {currencySymbol}
              {Number(reservation.rooms.price).toLocaleString("en-IN")}/night
            </div>
          )}
          <div className="pt-1 border-t border-white/20 text-[11px] opacity-80 capitalize">
            {reservation.status.replace("_", " ")} • Click for actions
          </div>
        </div>
      );
    }

    return (
      <div className="p-1 text-xs">
        <div className="font-bold">{room.name}</div>
        <div className="opacity-80">{format(date, "EEE, MMM d")}</div>
        <div className="mt-1 capitalize font-semibold">
          {status === "available"
            ? "Click to book"
            : status === "occupied"
              ? "Occupied (click to checkout)"
              : status}
        </div>
      </div>
    );
  };

  return (
    <TooltipProvider delayDuration={200}>
      <Tooltip>
        <TooltipTrigger asChild>
          <button
            type="button"
            onClick={() => isClickable && onClick?.(cell)}
            disabled={isPast}
            aria-label={`${room.name} ${format(date, "MMM d")} ${status}`}
            className={cn(
              "relative w-14 min-w-[56px] h-12 transition-all duration-150",
              "border-r border-b",
              "focus:outline-none focus:ring-2 focus:ring-[#1e3a8a] focus:z-10",
              config.bg,
              config.border,
              config.text,
              isClickable && config.hoverBg,
              isClickable && "cursor-pointer",
              isPast && "cursor-default opacity-50",
              isToday(date) && "ring-2 ring-[#ea580c] ring-inset",
              isWeekend(date) &&
                status === "available" &&
                "bg-emerald-100/40 dark:bg-emerald-950/35",
              hasReservation && isSpanStart && "rounded-l-md",
              hasReservation && isSpanEnd && "rounded-r-md",
              hasReservation && isSpanMiddle && "border-l-0 border-r-0",
            )}
          >
            {status === "available" && (
              <span className="absolute inset-0 flex items-center justify-center opacity-0 hover:opacity-100 transition-opacity text-xs font-extrabold text-emerald-700 dark:text-emerald-300">
                +
              </span>
            )}

            {hasReservation && isSpanStart && (
              <span className="absolute inset-0 flex items-center justify-center px-1">
                <span className="text-[11px] font-extrabold truncate">
                  {reservation.customer_name.split(/\s+/)[0].slice(0, 6)}
                </span>
              </span>
            )}

            {!hasReservation && status === "occupied" && (
              <span className="absolute inset-0 flex items-center justify-center">
                <BedDouble className="h-4 w-4 text-white" />
              </span>
            )}

            {status === "checkout" && (
              <span className="absolute inset-0 flex items-center justify-center">
                <Clock className="h-3.5 w-3.5" />
              </span>
            )}

            {status === "cleaning" && (
              <span className="absolute inset-0 flex items-center justify-center">
                <Sparkles className="h-3.5 w-3.5 text-amber-700 dark:text-amber-300" />
              </span>
            )}

            {status === "maintenance" && (
              <span className="absolute inset-0 flex items-center justify-center">
                <Wrench className="h-3.5 w-3.5 text-rose-700 dark:text-rose-300" />
              </span>
            )}
          </button>
        </TooltipTrigger>
        <TooltipContent
          side="top"
          className={cn(
            "max-w-xs border-0 shadow-lg",
            hasReservation || status === "occupied"
              ? "bg-[#0f2547] text-white"
              : "",
          )}
        >
          {tooltipContent()}
        </TooltipContent>
      </Tooltip>
    </TooltipProvider>
  );
};

export default CalendarCell;
