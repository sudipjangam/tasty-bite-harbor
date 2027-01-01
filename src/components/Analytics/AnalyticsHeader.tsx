import React from "react";
import { Button } from "@/components/ui/button";
import { FileSpreadsheet, FileText, TrendingUp, CalendarRange } from "lucide-react";
import { DatePickerWithRange } from "@/components/ui/date-picker-with-range";
import { DateRange } from "react-day-picker";
import { subDays } from "date-fns";
import { useRestaurantId } from "@/hooks/useRestaurantId";

interface AnalyticsHeaderProps {
  exportToExcel: () => void;
  exportToPDF: () => void;
  dateRange?: DateRange;
  onDateRangeChange?: (range: DateRange | undefined) => void;
}

const QUICK_RANGES = [
  { label: "7D", days: 7 },
  { label: "30D", days: 30 },
  { label: "90D", days: 90 },
  { label: "1Y", days: 365 },
];

const AnalyticsHeader = ({
  exportToExcel,
  exportToPDF,
  dateRange,
  onDateRangeChange,
}: AnalyticsHeaderProps) => {
  const { restaurantName } = useRestaurantId();
  const activeDays = dateRange?.from
    ? Math.round(
        ((dateRange.to || new Date()).getTime() - dateRange.from.getTime()) /
          (1000 * 60 * 60 * 24),
      ) + 1
    : 30;

  return (
    <div className="flex flex-col gap-3">
      <div className="flex flex-col md:flex-row justify-between items-start md:items-center gap-3">
        <div className="flex items-center gap-3 min-w-0">
          <div className="w-10 h-10 rounded-xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] flex items-center justify-center shadow-sm shrink-0">
            <TrendingUp className="h-5 w-5 text-white" />
          </div>
          <div className="min-w-0">
            <div className="flex flex-wrap items-center gap-2">
              <h1 className="text-lg sm:text-xl font-extrabold text-[#0f2547] dark:text-white tracking-tight truncate">
                Analytics &amp; Insights
              </h1>
              {restaurantName && (
                <span className="hidden sm:inline-flex px-2 py-0.5 rounded-md bg-[#1e3a8a] text-white text-[10px] font-bold uppercase tracking-wider truncate max-w-[160px]">
                  {restaurantName}
                </span>
              )}
              <span className="px-1.5 py-0.5 rounded-md bg-emerald-500/15 text-emerald-700 dark:text-emerald-400 text-[10px] font-extrabold whitespace-nowrap shrink-0">
                LIVE
              </span>
            </div>
            <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
              Unified sales, menu performance, NFC/QR stands &amp; AI forecast
            </p>
          </div>
        </div>

        <div className="flex flex-wrap items-center gap-2 w-full md:w-auto justify-start md:justify-end">
          <Button
            size="sm"
            className="h-8 flex items-center gap-1.5 bg-[#059669] hover:bg-[#047857] text-white shadow-sm text-xs font-semibold"
            onClick={exportToExcel}
          >
            <FileSpreadsheet className="h-3.5 w-3.5" />
            <span>Excel</span>
          </Button>
          <Button
            size="sm"
            className="h-8 flex items-center gap-1.5 bg-[#ea580c] hover:bg-[#c2410c] text-white shadow-sm text-xs font-semibold"
            onClick={exportToPDF}
          >
            <FileText className="h-3.5 w-3.5" />
            <span>PDF</span>
          </Button>
        </div>
      </div>

      {/* Unified Global Date Range Bar */}
      <div className="flex flex-wrap items-center gap-2 pt-2.5 border-t border-slate-200 dark:border-slate-800">
        <CalendarRange className="h-4 w-4 text-[#1e3a8a] dark:text-blue-400 shrink-0" />
        <span className="text-xs font-semibold text-slate-500 dark:text-slate-400">
          Period:
        </span>

        <div className="flex items-center bg-slate-100 dark:bg-slate-800 rounded-xl p-0.5">
          {QUICK_RANGES.map((qr) => {
            const isActive = Math.abs(activeDays - qr.days) <= 1;
            return (
              <button
                key={qr.label}
                type="button"
                className={`px-2.5 py-1 rounded-lg text-xs font-bold transition-colors ${
                  isActive
                    ? "bg-[#0f2547] text-white shadow-sm"
                    : "text-slate-600 dark:text-slate-300 hover:text-[#0f2547] dark:hover:text-white"
                }`}
                onClick={() =>
                  onDateRangeChange?.({
                    from: subDays(new Date(), qr.days - 1),
                    to: new Date(),
                  })
                }
              >
                {qr.label}
              </button>
            );
          })}
        </div>

        <DatePickerWithRange
          onDateRangeChange={onDateRangeChange}
          initialDateRange={dateRange}
        />
      </div>
    </div>
  );
};

export default AnalyticsHeader;
