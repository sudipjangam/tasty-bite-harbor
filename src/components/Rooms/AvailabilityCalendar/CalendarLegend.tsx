import React from "react";
import { CellStatus } from "@/hooks/useAvailabilityCalendar";
import { cn } from "@/lib/utils";

interface LegendItem {
  status: CellStatus;
  label: string;
  bg: string;
  border: string;
}

const legendItems: LegendItem[] = [
  { status: "available", label: "Ready", bg: "bg-emerald-100", border: "border-emerald-400" },
  { status: "reserved", label: "Reserved", bg: "bg-blue-100", border: "border-blue-400" },
  { status: "occupied", label: "Occupied", bg: "bg-[#1e3a8a]", border: "border-[#0f2547]" },
  { status: "checkout", label: "Checkout Day", bg: "bg-[#ea580c]", border: "border-[#c2410c]" },
  { status: "cleaning", label: "Cleaning", bg: "bg-amber-100", border: "border-amber-400" },
  { status: "maintenance", label: "Maintenance", bg: "bg-rose-100", border: "border-rose-400" },
];

const CalendarLegend: React.FC = () => {
  return (
    <div className="flex flex-wrap items-center gap-3.5 px-3 py-2 bg-slate-50 dark:bg-slate-800/60 rounded-xl border border-slate-200 dark:border-slate-700">
      <span className="text-[11px] font-extrabold uppercase tracking-wider text-slate-500 dark:text-slate-400">
        Legend
      </span>
      {legendItems.map((item) => (
        <div key={item.status} className="flex items-center gap-1.5">
          <div className={cn("w-4 h-4 rounded border", item.bg, item.border)} />
          <span className="text-xs font-semibold text-slate-700 dark:text-slate-300">
            {item.label}
          </span>
        </div>
      ))}
    </div>
  );
};

export default CalendarLegend;
