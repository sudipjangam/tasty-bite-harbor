import React, { useState, useEffect } from "react";
import { format, addDays, startOfDay, eachDayOfInterval } from "date-fns";
import Highcharts from "highcharts";
import HighchartsReact from "highcharts-react-official";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import {
  TrendingUp,
  Loader2,
  ChevronLeft,
  ChevronRight,
  ChevronDown,
  ChevronUp,
} from "lucide-react";
import { cn } from "@/lib/utils";

interface OccupancyData {
  date: string;
  dateLabel: string;
  occupancy: number;
  bookedRooms: number;
  totalRooms: number;
}

interface OccupancyChartProps {
  className?: string;
  defaultExpanded?: boolean;
}

const OccupancyChart: React.FC<OccupancyChartProps> = ({
  className,
  defaultExpanded = false,
}) => {
  const { restaurantId } = useRestaurantId();
  const [expanded, setExpanded] = useState(defaultExpanded);
  const [loading, setLoading] = useState(true);
  const [data, setData] = useState<OccupancyData[]>([]);
  const [startDate, setStartDate] = useState<Date>(startOfDay(new Date()));
  const [totalRooms, setTotalRooms] = useState(0);

  const daysToShow = 14;

  useEffect(() => {
    if (!restaurantId) return;

    const fetchData = async () => {
      setLoading(true);
      try {
        const { data: rooms, error: roomsError } = await supabase
          .from("rooms")
          .select("id, status")
          .eq("restaurant_id", restaurantId)
          .neq("status", "maintenance");

        if (roomsError) throw roomsError;
        const roomCount = rooms?.length || 0;
        const occupiedTodayIds = new Set(
          (rooms || [])
            .filter((r) => (r.status || "").toLowerCase() === "occupied")
            .map((r) => r.id),
        );
        setTotalRooms(roomCount);

        if (roomCount === 0) {
          setData([]);
          setLoading(false);
          return;
        }

        const endDate = addDays(startDate, daysToShow - 1);
        const dates = eachDayOfInterval({ start: startDate, end: endDate });
        const todayMidnight = startOfDay(new Date()).getTime();

        const { data: reservations, error: resError } = await supabase
          .from("reservations")
          .select("room_id, start_time, end_time, status")
          .eq("restaurant_id", restaurantId)
          .not("status", "in", '("cancelled","checked_out")')
          .lte("start_time", addDays(endDate, 1).toISOString())
          .gte("end_time", startDate.toISOString());

        if (resError) throw resError;

        const occupancyData: OccupancyData[] = dates.map((date) => {
          const checkDate = startOfDay(date).getTime();
          const bookedSet = new Set(
            (reservations || [])
              .filter((res) => {
                const resStart = startOfDay(new Date(res.start_time)).getTime();
                const resEnd = startOfDay(new Date(res.end_time)).getTime();
                return checkDate >= resStart && checkDate < resEnd;
              })
              .map((res) => res.room_id),
          );

          if (checkDate === todayMidnight) {
            occupiedTodayIds.forEach((id) => bookedSet.add(id));
          }

          const bookedRooms = bookedSet.size;
          return {
            date: format(date, "yyyy-MM-dd"),
            dateLabel: format(date, "MMM d"),
            occupancy: Math.round((bookedRooms / roomCount) * 100),
            bookedRooms,
            totalRooms: roomCount,
          };
        });

        setData(occupancyData);
      } catch (error) {
        console.error("Error fetching occupancy data:", error);
      } finally {
        setLoading(false);
      }
    };

    fetchData();
  }, [restaurantId, startDate]);

  const navigatePrevious = () => setStartDate(addDays(startDate, -daysToShow));
  const navigateNext = () => setStartDate(addDays(startDate, daysToShow));
  const navigateToday = () => setStartDate(startOfDay(new Date()));

  const averageOccupancy =
    data.length > 0
      ? Math.round(data.reduce((sum, d) => sum + d.occupancy, 0) / data.length)
      : 0;
  const maxOccupancy =
    data.length > 0 ? Math.max(...data.map((d) => d.occupancy)) : 0;
  const peakDate = data.find((d) => d.occupancy === maxOccupancy);

  const isDark =
    typeof document !== "undefined" &&
    document.documentElement.classList.contains("dark");

  const chartOptions: Highcharts.Options = {
    chart: {
      type: "area",
      height: 175,
      backgroundColor: "transparent",
      style: { fontFamily: "inherit" },
      spacing: [10, 6, 6, 6],
    },
    title: { text: undefined },
    credits: { enabled: false },
    xAxis: {
      categories: data.map((d) => d.dateLabel),
      labels: {
        style: { color: isDark ? "#94a3b8" : "#64748b", fontSize: "11px" },
      },
      lineColor: isDark ? "#334155" : "#e2e8f0",
      tickColor: "transparent",
    },
    yAxis: {
      min: 0,
      max: 100,
      title: { text: undefined },
      labels: {
        format: "{value}%",
        style: { color: isDark ? "#94a3b8" : "#64748b", fontSize: "11px" },
      },
      gridLineColor: isDark ? "#1e293b" : "#f1f5f9",
      plotLines: [
        {
          value: 80,
          color: "#ea580c",
          dashStyle: "Dash",
          width: 1,
          label: {
            text: "Peak 80%",
            align: "right",
            style: { color: "#ea580c", fontSize: "10px", fontWeight: "700" },
          },
        },
      ],
    },
    tooltip: {
      backgroundColor: isDark ? "rgba(15, 23, 42, 0.96)" : "rgba(255, 255, 255, 0.98)",
      borderWidth: 1,
      borderColor: isDark ? "#334155" : "#e2e8f0",
      borderRadius: 10,
      shadow: true,
      useHTML: true,
      formatter: function () {
        const p = this as any;
        const d = data[p.point?.index ?? 0];
        if (!d) return "";
        return `
          <div style="padding: 6px 8px;">
            <p style="font-weight: 700; color: ${isDark ? "#f8fafc" : "#0f2547"}; margin: 0 0 2px 0;">${d.dateLabel}</p>
            <p style="margin: 0; color: ${isDark ? "#cbd5e1" : "#475569"}; font-size: 12px;">
              <strong style="color: #1e3a8a;">${d.occupancy}%</strong> (${d.bookedRooms}/${d.totalRooms} rooms)
            </p>
          </div>
        `;
      },
    },
    legend: { enabled: false },
    plotOptions: {
      area: {
        fillColor: {
          linearGradient: { x1: 0, y1: 0, x2: 0, y2: 1 },
          stops: [
            [0, "rgba(30, 58, 138, 0.32)"],
            [1, "rgba(30, 58, 138, 0.02)"],
          ],
        },
        lineWidth: 2,
        marker: {
          enabled: true,
          radius: 2.5,
          fillColor: "#ea580c",
          states: { hover: { enabled: true, radius: 5 } },
        },
      },
    },
    series: [
      {
        type: "area",
        name: "Occupancy",
        data: data.map((d) => d.occupancy),
        color: "#1e3a8a",
      },
    ],
  };

  return (
    <Card
      className={cn(
        "bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm overflow-hidden",
        className,
      )}
    >
      {/* Compact Ribbon Header — keeps rooms above the fold when collapsed */}
      <div className="px-3.5 sm:px-4 py-2.5 flex flex-wrap items-center justify-between gap-3">
        <button
          type="button"
          onClick={() => setExpanded((e) => !e)}
          className="flex flex-wrap items-center gap-2.5 text-left min-w-0 flex-1"
        >
          <div className="w-8 h-8 rounded-xl bg-gradient-to-br from-[#0f2547] to-[#1d4ed8] flex items-center justify-center shrink-0">
            <TrendingUp className="h-4 w-4 text-white" />
          </div>
          <span className="text-sm font-extrabold text-[#0f2547] dark:text-white whitespace-nowrap">
            14-Day Forecast
          </span>
          <span className="px-2 py-0.5 rounded-full bg-slate-100 dark:bg-slate-800 text-[11px] font-bold text-[#0f2547] dark:text-slate-200 tabular-nums">
            Avg {averageOccupancy}%
          </span>
          {peakDate && (
            <span className="px-2 py-0.5 rounded-full bg-orange-50 dark:bg-orange-950/40 text-[11px] font-bold text-[#c2410c] dark:text-orange-300 tabular-nums">
              Peak {peakDate.dateLabel} ({maxOccupancy}%)
            </span>
          )}
          <span className="hidden md:inline-block px-2 py-0.5 rounded-full border border-slate-200 dark:border-slate-700 text-[11px] font-semibold text-slate-500">
            {totalRooms} active rooms
          </span>
        </button>

        <div className="flex items-center gap-1.5">
          {expanded && (
            <>
              <Button variant="ghost" size="icon" className="h-7 w-7 rounded-lg" onClick={navigatePrevious} aria-label="Previous 14 days">
                <ChevronLeft className="h-4 w-4" />
              </Button>
              <Button variant="outline" size="sm" className="h-7 px-2.5 text-xs font-bold rounded-lg" onClick={navigateToday}>
                Today
              </Button>
              <Button variant="ghost" size="icon" className="h-7 w-7 rounded-lg" onClick={navigateNext} aria-label="Next 14 days">
                <ChevronRight className="h-4 w-4" />
              </Button>
            </>
          )}
          <Button
            variant="outline"
            size="sm"
            onClick={() => setExpanded((e) => !e)}
            className="h-7 px-2.5 text-xs font-bold rounded-lg border-slate-200 dark:border-slate-700 text-[#0f2547] dark:text-slate-200"
          >
            {expanded ? (
              <>
                Hide Chart
                <ChevronUp className="h-3.5 w-3.5 ml-1" />
              </>
            ) : (
              <>
                Show Chart
                <ChevronDown className="h-3.5 w-3.5 ml-1" />
              </>
            )}
          </Button>
        </div>
      </div>

      {/* Mini inline spark bar when collapsed so owner sees 14-day density at zero vertical cost */}
      {!expanded && data.length > 0 && (
        <div className="px-4 pb-2.5 flex items-end gap-1 h-5">
          {data.map((d) => (
            <div
              key={d.date}
              title={`${d.dateLabel}: ${d.occupancy}% (${d.bookedRooms}/${d.totalRooms})`}
              className={cn(
                "flex-1 rounded-sm transition-all",
                d.occupancy >= 80
                  ? "bg-[#ea580c]"
                  : d.occupancy > 0
                    ? "bg-[#1e3a8a]"
                    : "bg-slate-200 dark:bg-slate-800",
              )}
              style={{ height: `${Math.max(20, d.occupancy)}%` }}
            />
          ))}
        </div>
      )}

      {expanded && (
        <CardContent className="pt-1 pb-3 px-3 sm:px-4 border-t border-slate-100 dark:border-slate-800">
          {loading ? (
            <div className="flex items-center justify-center h-[175px]">
              <Loader2 className="h-6 w-6 animate-spin text-[#1e3a8a]" />
            </div>
          ) : data.length === 0 ? (
            <div className="flex items-center justify-center h-[175px] text-xs text-slate-500">
              No forecast data available
            </div>
          ) : (
            <HighchartsReact highcharts={Highcharts} options={chartOptions} />
          )}
        </CardContent>
      )}
    </Card>
  );
};

export default OccupancyChart;
