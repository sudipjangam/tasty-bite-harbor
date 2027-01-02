import React, { useState } from "react";
import { format, isToday, isWeekend } from "date-fns";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import {
  ChevronLeft,
  ChevronRight,
  Calendar as CalendarIcon,
  RefreshCw,
  Bed,
  LayoutGrid,
  ShoppingBag,
  LogOut,
  LogIn,
} from "lucide-react";
import { cn } from "@/lib/utils";
import {
  useAvailabilityCalendar,
  CalendarCell as CalendarCellType,
  ViewMode,
} from "@/hooks/useAvailabilityCalendar";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import CalendarCell from "./CalendarCell";
import CalendarLegend from "./CalendarLegend";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";

interface AvailabilityCalendarGridProps {
  onCellClick?: (cell: CalendarCellType) => void;
  onCreateReservation?: (roomId: string, date: Date) => void;
  onOpenFoodOrder?: (roomId: string) => void;
  onCheckout?: (roomId: string) => void;
  onCheckIn?: (roomId: string) => void;
}

const viewModeLabels: Record<ViewMode, string> = {
  week: "7 Days",
  twoWeek: "14 Days",
  month: "30 Days",
};

const AvailabilityCalendarGrid: React.FC<AvailabilityCalendarGridProps> = ({
  onCellClick,
  onCreateReservation,
  onOpenFoodOrder,
  onCheckout,
  onCheckIn,
}) => {
  const { symbol: currencySymbol } = useCurrencyContext();
  const {
    rooms,
    dates,
    calendarGrid,
    loading,
    startDate,
    endDate,
    viewMode,
    setViewMode,
    goToToday,
    goToPrevious,
    goToNext,
    refresh,
  } = useAvailabilityCalendar();

  const [selectedCell, setSelectedCell] = useState<CalendarCellType | null>(null);
  const [showDetails, setShowDetails] = useState(false);

  const handleCellClick = (cell: CalendarCellType) => {
    if (cell.status === "available") {
      onCreateReservation?.(cell.room.id, cell.date);
    } else if (cell.reservation) {
      setSelectedCell(cell);
      setShowDetails(true);
    } else if (cell.status === "occupied" && onCheckout) {
      // Occupied today without matching booking window -> jump straight to checkout/lookup
      onCheckout(cell.room.id);
    }

    onCellClick?.(cell);
  };

  return (
    <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 shadow-md rounded-2xl overflow-hidden">
      {/* High-Contrast Swadeshi Navy Header (explicit white overriding CardTitle base color) */}
      <CardHeader
        className="pb-4 text-white"
        style={{
          background: "linear-gradient(135deg, #0f2547 0%, #1e3a8a 60%, #1d4ed8 100%)",
          color: "#ffffff",
        }}
      >
        <div className="flex flex-col md:flex-row md:items-center justify-between gap-4">
          <CardTitle
            className="flex items-center gap-3 text-xl font-extrabold text-white"
            style={{ color: "#ffffff" }}
          >
            <div className="p-2 bg-white/15 rounded-xl backdrop-blur-sm">
              <LayoutGrid className="h-5 w-5 text-white" />
            </div>
            Room Availability Timeline
          </CardTitle>

          <div className="flex items-center gap-2">
            <div className="flex bg-white/15 rounded-xl p-1">
              {(["week", "twoWeek", "month"] as ViewMode[]).map((mode) => (
                <button
                  key={mode}
                  type="button"
                  onClick={() => setViewMode(mode)}
                  className={cn(
                    "px-3 py-1.5 text-xs font-bold rounded-lg transition-all",
                    viewMode === mode
                      ? "bg-[#ea580c] text-white shadow-sm"
                      : "text-white/85 hover:text-white hover:bg-white/10",
                  )}
                >
                  {viewModeLabels[mode]}
                </button>
              ))}
            </div>

            <Button
              variant="ghost"
              size="icon"
              onClick={refresh}
              disabled={loading}
              aria-label="Refresh timeline"
              className="text-white hover:bg-white/15 rounded-xl"
            >
              <RefreshCw className={cn("h-4 w-4", loading && "animate-spin")} />
            </Button>
          </div>
        </div>

        <div className="flex flex-wrap items-center justify-between gap-2 mt-3">
          <div className="flex items-center gap-1.5">
            <Button
              variant="ghost"
              size="icon"
              onClick={goToPrevious}
              aria-label="Previous range"
              className="h-8 w-8 text-white hover:bg-white/15 rounded-lg"
            >
              <ChevronLeft className="h-4 w-4" />
            </Button>
            <div className="text-sm sm:text-base font-bold min-w-[180px] text-center text-white">
              {format(startDate, "MMM d")} – {format(endDate, "MMM d, yyyy")}
            </div>
            <Button
              variant="ghost"
              size="icon"
              onClick={goToNext}
              aria-label="Next range"
              className="h-8 w-8 text-white hover:bg-white/15 rounded-lg"
            >
              <ChevronRight className="h-4 w-4" />
            </Button>
          </div>

          <Button
            variant="secondary"
            size="sm"
            onClick={goToToday}
            className="bg-white/15 text-white border border-white/25 hover:bg-white/25 rounded-xl text-xs font-bold"
          >
            <CalendarIcon className="h-3.5 w-3.5 mr-1.5" />
            Today
          </Button>
        </div>
      </CardHeader>

      <CardContent className="p-0">
        <div className="p-3 border-b border-slate-100 dark:border-slate-800">
          <CalendarLegend />
        </div>

        <div className="overflow-x-auto">
          <div className="min-w-max">
            {/* Date Headers */}
            <div className="flex sticky top-0 z-20 bg-slate-50 dark:bg-slate-800 border-b border-slate-200 dark:border-slate-700">
              <div className="w-48 min-w-[192px] flex-shrink-0 p-3 font-extrabold text-xs uppercase tracking-wider text-[#0f2547] dark:text-slate-200 border-r border-slate-200 dark:border-slate-700 bg-slate-100 dark:bg-slate-800 sticky left-0 z-20">
                <div className="flex items-center gap-2">
                  <Bed className="h-4 w-4 text-[#1e3a8a] dark:text-blue-300" />
                  Room &amp; Rate
                </div>
              </div>

              {dates.map((date) => (
                <div
                  key={date.toISOString()}
                  className={cn(
                    "w-14 min-w-[56px] flex-shrink-0 py-2 px-1 text-center border-r border-slate-200 dark:border-slate-700",
                    isToday(date) && "bg-blue-100 dark:bg-blue-900/40",
                    isWeekend(date) && !isToday(date) && "bg-slate-100/70 dark:bg-slate-800/80",
                  )}
                >
                  <div className="text-[10px] font-bold uppercase text-slate-500 dark:text-slate-400">
                    {format(date, "EEE")}
                  </div>
                  <div
                    className={cn(
                      "text-sm font-extrabold mt-0.5 tabular-nums",
                      isToday(date)
                        ? "text-[#0f2547] dark:text-blue-200"
                        : "text-slate-800 dark:text-slate-200",
                    )}
                  >
                    {format(date, "d")}
                  </div>
                  <div className="text-[10px] text-slate-400">{format(date, "MMM")}</div>
                </div>
              ))}
            </div>

            {loading ? (
              <div className="p-8 text-center text-slate-500 text-sm">
                <RefreshCw className="h-6 w-6 animate-spin mx-auto mb-2 text-[#1e3a8a]" />
                Loading timeline...
              </div>
            ) : rooms.length === 0 ? (
              <div className="p-8 text-center text-slate-500 text-sm">
                <Bed className="h-7 w-7 mx-auto mb-2 opacity-40" />
                No rooms found
              </div>
            ) : (
              calendarGrid.map(({ room, cells }) => (
                <div
                  key={room.id}
                  className="flex border-b border-slate-100 dark:border-slate-800 hover:bg-slate-50/50 dark:hover:bg-slate-800/30 transition-colors"
                >
                  <div className="w-48 min-w-[192px] flex-shrink-0 px-3 py-2.5 border-r border-slate-200 dark:border-slate-700 bg-white dark:bg-slate-900 sticky left-0 z-10 flex flex-col justify-center">
                    <div className="font-extrabold text-sm text-[#0f2547] dark:text-slate-100 truncate">
                      {room.name}
                    </div>
                    <div className="text-[11px] font-medium text-slate-500 dark:text-slate-400 whitespace-nowrap mt-0.5">
                      {room.capacity} {room.capacity === 1 ? "guest" : "guests"} • {currencySymbol}
                      {Number(room.price || 0).toLocaleString("en-IN")}/N
                    </div>
                  </div>

                  {cells.map((cell) => (
                    <CalendarCell
                      key={`${room.id}-${cell.date.toISOString()}`}
                      cell={cell}
                      onClick={handleCellClick}
                    />
                  ))}
                </div>
              ))
            )}
          </div>
        </div>

        <div className="px-4 py-3 border-t border-slate-100 dark:border-slate-800 bg-slate-50/60 dark:bg-slate-800/30 flex items-center justify-between text-xs text-slate-600 dark:text-slate-400">
          <span>
            <strong className="text-[#0f2547] dark:text-white">{rooms.length}</strong> rooms total
          </span>
          <span>
            {format(startDate, "MMM d")} – {format(endDate, "MMM d, yyyy")}
          </span>
        </div>
      </CardContent>

      {/* Interactive Reservation Details Dialog */}
      <Dialog open={showDetails} onOpenChange={setShowDetails}>
        <DialogContent className="sm:max-w-md rounded-2xl">
          <DialogHeader>
            <DialogTitle className="flex items-center gap-2 text-[#0f2547] dark:text-white">
              <Bed className="h-5 w-5 text-[#1e3a8a]" />
              Reservation Details
            </DialogTitle>
          </DialogHeader>

          {selectedCell?.reservation && (
            <div className="space-y-4">
              <div className="p-4 bg-blue-50/80 dark:bg-blue-950/30 rounded-xl border border-blue-200/70 dark:border-blue-800">
                <div className="text-lg font-extrabold text-[#0f2547] dark:text-white">
                  {selectedCell.reservation.customer_name}
                </div>
                {selectedCell.reservation.customer_phone && (
                  <div className="text-xs font-medium text-slate-600 dark:text-slate-300 mt-1">
                    {selectedCell.reservation.customer_phone}
                  </div>
                )}
                {selectedCell.reservation.customer_email && (
                  <div className="text-xs text-slate-500 dark:text-slate-400">
                    {selectedCell.reservation.customer_email}
                  </div>
                )}
              </div>

              <div className="grid grid-cols-2 gap-2.5 text-xs">
                <div className="p-2.5 bg-slate-50 dark:bg-slate-800 rounded-xl">
                  <div className="text-[10px] font-bold text-slate-400 uppercase">Room</div>
                  <div className="font-bold text-slate-800 dark:text-slate-100 mt-0.5">
                    {selectedCell.room.name}
                  </div>
                </div>
                <div className="p-2.5 bg-slate-50 dark:bg-slate-800 rounded-xl">
                  <div className="text-[10px] font-bold text-slate-400 uppercase">Status</div>
                  <Badge
                    className={cn(
                      "capitalize mt-0.5 text-white",
                      selectedCell.reservation.status === "checked_in" && "bg-[#1e3a8a]",
                      selectedCell.reservation.status === "confirmed" && "bg-emerald-600",
                      selectedCell.reservation.status === "pending" && "bg-amber-500",
                    )}
                  >
                    {selectedCell.reservation.status.replace("_", " ")}
                  </Badge>
                </div>
                <div className="p-2.5 bg-slate-50 dark:bg-slate-800 rounded-xl">
                  <div className="text-[10px] font-bold text-slate-400 uppercase">Check-in</div>
                  <div className="font-bold text-slate-800 dark:text-slate-100 mt-0.5">
                    {format(new Date(selectedCell.reservation.start_time), "MMM d, yyyy")}
                  </div>
                </div>
                <div className="p-2.5 bg-slate-50 dark:bg-slate-800 rounded-xl">
                  <div className="text-[10px] font-bold text-slate-400 uppercase">Check-out</div>
                  <div className="font-bold text-slate-800 dark:text-slate-100 mt-0.5">
                    {format(new Date(selectedCell.reservation.end_time), "MMM d, yyyy")}
                  </div>
                </div>
              </div>

              {selectedCell.reservation.notes && (
                <div className="p-2.5 bg-amber-50 dark:bg-amber-950/30 rounded-xl border border-amber-200 dark:border-amber-800 text-xs text-amber-900 dark:text-amber-200">
                  {selectedCell.reservation.notes}
                </div>
              )}

              {/* Direct actions straight from Timeline */}
              {selectedCell.reservation.status === "checked_in" && (
                <div className="grid grid-cols-2 gap-2 pt-1">
                  {onOpenFoodOrder && (
                    <Button
                      onClick={() => {
                        setShowDetails(false);
                        onOpenFoodOrder(selectedCell.room.id);
                      }}
                      className="rounded-xl font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
                    >
                      <ShoppingBag className="h-4 w-4 mr-1.5" />
                      Food Order
                    </Button>
                  )}
                  {onCheckout && (
                    <Button
                      onClick={() => {
                        setShowDetails(false);
                        onCheckout(selectedCell.room.id);
                      }}
                      className="rounded-xl font-bold bg-[#059669] hover:bg-[#047857] text-white"
                    >
                      <LogOut className="h-4 w-4 mr-1.5" />
                      Checkout
                    </Button>
                  )}
                </div>
              )}

              {selectedCell.reservation.status === "confirmed" && onCheckIn && (
                <Button
                  onClick={() => {
                    setShowDetails(false);
                    onCheckIn(selectedCell.room.id);
                  }}
                  className="w-full rounded-xl font-bold bg-[#059669] hover:bg-[#047857] text-white"
                >
                  <LogIn className="h-4 w-4 mr-1.5" />
                  Walk-In / Check In
                </Button>
              )}
            </div>
          )}
        </DialogContent>
      </Dialog>
    </Card>
  );
};

export default AvailabilityCalendarGrid;
