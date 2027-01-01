import React, { useState } from "react";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Calendar } from "@/components/ui/calendar";
import {
  Popover,
  PopoverContent,
  PopoverTrigger,
} from "@/components/ui/popover";
import { CalendarIcon, Download, TrendingUp, TrendingDown } from "lucide-react";
import { format, startOfMonth, endOfMonth, subMonths } from "date-fns";
import { useProfitLoss } from "@/hooks/useProfitLoss";
import { useFinancialTabAccess } from "@/hooks/useFinancialTabAccess";
import { Badge } from "@/components/ui/badge";
import { cn } from "@/lib/utils";

export const ProfitLossStatement = () => {
  const [startDate, setStartDate] = useState(startOfMonth(new Date()));
  const [endDate, setEndDate] = useState(endOfMonth(new Date()));
  const [isStartOpen, setIsStartOpen] = useState(false);
  const [isEndOpen, setIsEndOpen] = useState(false);

  const { data: plData, isLoading } = useProfitLoss(startDate, endDate);
  const { data: previousData } = useProfitLoss(
    startOfMonth(subMonths(startDate, 1)),
    endOfMonth(subMonths(startDate, 1)),
  );
  const { hasHotelAccess } = useFinancialTabAccess();

  const formatCurrency = (amount: number) => {
    return new Intl.NumberFormat("en-IN", {
      style: "currency",
      currency: "INR",
    }).format(amount);
  };

  const getPercentageChange = (current: number, previous: number) => {
    if (previous === 0) return 0;
    return ((current - previous) / previous) * 100;
  };

  const renderMetricCard = (
    title: string,
    current: number,
    previous?: number,
    isPositiveGood = true,
    cardIndex = 0,
    isPercent = false,
  ) => {
    const change =
      previous !== undefined && previous !== 0
        ? getPercentageChange(current, previous)
        : 0;
    const hasPrevious = previous !== undefined && previous !== 0;
    const isPositive = change > 0;
    const isGood = isPositiveGood ? isPositive : !isPositive;
    const topBorders = [
      "border-t-emerald-600",
      "border-t-[#1e3a8a]",
      "border-t-blue-600",
      "border-t-orange-500",
    ];
    const valueText = isPercent
      ? `${current.toFixed(1)}%`
      : formatCurrency(current);
    const prevText =
      previous !== undefined
        ? isPercent
          ? `${previous.toFixed(1)}%`
          : formatCurrency(previous)
        : "";

    return (
      <Card
        className={cn(
          "bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] shadow-sm overflow-hidden",
          topBorders[cardIndex % topBorders.length],
        )}
      >
        <CardHeader className="flex flex-row items-center justify-between gap-2 space-y-0 pb-1.5 px-3.5 pt-3.5">
          <CardTitle className="text-xs font-semibold text-slate-600 dark:text-slate-300 truncate">
            {title}
          </CardTitle>
          {hasPrevious && (
            <div
              className={cn(
                "flex items-center text-[11px] px-1.5 py-0.5 rounded-full font-semibold shrink-0 tabular-nums",
                change === 0
                  ? "bg-slate-100 text-slate-600 dark:bg-slate-800 dark:text-slate-300"
                  : isGood
                    ? "bg-emerald-50 text-emerald-700 dark:bg-emerald-950/50 dark:text-emerald-300"
                    : "bg-rose-50 text-rose-700 dark:bg-rose-950/50 dark:text-rose-300",
              )}
            >
              {change !== 0 &&
                (isPositive ? (
                  <TrendingUp className="h-3 w-3 mr-0.5" />
                ) : (
                  <TrendingDown className="h-3 w-3 mr-0.5" />
                ))}
              {Math.abs(change).toFixed(1)}%
            </div>
          )}
        </CardHeader>
        <CardContent className="px-3.5 pb-3.5">
          <div className="text-lg sm:text-2xl font-bold tabular-nums text-slate-900 dark:text-white truncate">
            {valueText}
          </div>
          {previous !== undefined && previous !== 0 && (
            <p className="text-xs text-muted-foreground mt-0.5 tabular-nums truncate">
              Previous: {prevText}
            </p>
          )}
        </CardContent>
      </Card>
    );
  };

  if (isLoading) {
    return <div>Loading P&L statement...</div>;
  }

  if (!plData) {
    return <div>No data available</div>;
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-col sm:flex-row gap-4 items-start sm:items-center justify-between">
        <div>
          <h2 className="text-2xl font-bold bg-gradient-to-r from-emerald-600 via-teal-600 to-cyan-600 bg-clip-text text-transparent">
            Profit & Loss Statement
          </h2>
          <p className="text-muted-foreground">
            {format(startDate, "MMM dd, yyyy")} -{" "}
            {format(endDate, "MMM dd, yyyy")}
          </p>
        </div>

        <div className="flex flex-wrap gap-2">
          <Popover open={isStartOpen} onOpenChange={setIsStartOpen}>
            <PopoverTrigger asChild>
              <Button variant="outline" className="justify-start text-left">
                <CalendarIcon className="mr-2 h-4 w-4" />
                {format(startDate, "MMM dd, yyyy")}
              </Button>
            </PopoverTrigger>
            <PopoverContent className="w-auto p-0">
              <Calendar
                mode="single"
                selected={startDate}
                onSelect={(date) => {
                  if (date) {
                    setStartDate(date);
                    setIsStartOpen(false);
                  }
                }}
                initialFocus
              />
            </PopoverContent>
          </Popover>

          <Popover open={isEndOpen} onOpenChange={setIsEndOpen}>
            <PopoverTrigger asChild>
              <Button variant="outline" className="justify-start text-left">
                <CalendarIcon className="mr-2 h-4 w-4" />
                {format(endDate, "MMM dd, yyyy")}
              </Button>
            </PopoverTrigger>
            <PopoverContent className="w-auto p-0">
              <Calendar
                mode="single"
                selected={endDate}
                onSelect={(date) => {
                  if (date) {
                    setEndDate(date);
                    setIsEndOpen(false);
                  }
                }}
                initialFocus
              />
            </PopoverContent>
          </Popover>

          <Button
            variant="outline"
            className="border-emerald-300 text-emerald-700 hover:bg-emerald-50 hover:border-emerald-400 dark:border-emerald-700 dark:text-emerald-300 dark:hover:bg-emerald-900/30 shadow-md hover:shadow-lg transition-all duration-300"
          >
            <Download className="mr-2 h-4 w-4" />
            Export PDF
          </Button>
        </div>
      </div>

      {/* Key Metrics — compact 2x2 on mobile */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        {renderMetricCard(
          "Total Revenue",
          plData.revenue.totalRevenue,
          previousData?.revenue.totalRevenue,
          true,
          0,
        )}
        {renderMetricCard(
          "Gross Profit",
          plData.grossProfit,
          previousData?.grossProfit,
          true,
          1,
        )}
        {renderMetricCard(
          "Net Profit",
          plData.netProfit,
          previousData?.netProfit,
          true,
          2,
        )}
        {renderMetricCard(
          "Profit Margin",
          plData.profitMargin,
          previousData?.profitMargin,
          true,
          3,
          true,
        )}
      </div>

      {/* Detailed P&L Statement */}
      <Card>
        <CardHeader>
          <CardTitle>Detailed Statement</CardTitle>
          <CardDescription>Complete profit and loss breakdown</CardDescription>
        </CardHeader>
        <CardContent>
          <div className="space-y-6">
            {/* Revenue Section */}
            <div>
              <h3 className="font-semibold text-lg mb-3 text-green-600">
                Revenue
              </h3>
              <div className="space-y-2 pl-4">
                <div className="flex justify-between">
                  <span>Food Sales</span>
                  <span>{formatCurrency(plData.revenue.foodSales)}</span>
                </div>
                {hasHotelAccess && (
                  <div className="flex justify-between">
                    <span>Room Revenue</span>
                    <span>{formatCurrency(plData.revenue.roomRevenue)}</span>
                  </div>
                )}
                <div className="flex justify-between font-semibold border-t pt-2">
                  <span>Total Revenue</span>
                  <span>{formatCurrency(plData.revenue.totalRevenue)}</span>
                </div>
              </div>
            </div>

            {/* Cost of Goods Sold */}
            <div>
              <h3 className="font-semibold text-lg mb-3 text-red-600">
                Cost of Goods Sold
              </h3>
              <div className="space-y-2 pl-4">
                <div className="flex justify-between">
                  <span>Food Costs</span>
                  <span>
                    {formatCurrency(plData.costOfGoodsSold.foodCosts)}
                  </span>
                </div>
                <div className="flex justify-between">
                  <span>Beverage Costs</span>
                  <span>
                    {formatCurrency(plData.costOfGoodsSold.beverageCosts)}
                  </span>
                </div>
                {hasHotelAccess && (
                  <div className="flex justify-between">
                    <span>Room Supplies</span>
                    <span>
                      {formatCurrency(plData.costOfGoodsSold.roomSupplies)}
                    </span>
                  </div>
                )}
                <div className="flex justify-between font-semibold border-t pt-2">
                  <span>Total COGS</span>
                  <span>
                    {formatCurrency(plData.costOfGoodsSold.totalCOGS)}
                  </span>
                </div>
              </div>
            </div>

            {/* Gross Profit */}
            <div className="bg-blue-50 p-4 rounded-lg">
              <div className="flex justify-between font-semibold text-lg">
                <span>Gross Profit</span>
                <span>{formatCurrency(plData.grossProfit)}</span>
              </div>
            </div>

            {/* Operating Expenses */}
            <div>
              <h3 className="font-semibold text-lg mb-3 text-orange-600">
                Operating Expenses
              </h3>
              <div className="space-y-2 pl-4">
                <div className="flex justify-between">
                  <span>Staff Salaries</span>
                  <span>
                    {formatCurrency(plData.operatingExpenses.staffSalaries)}
                  </span>
                </div>
                <div className="flex justify-between">
                  <span>Utilities</span>
                  <span>
                    {formatCurrency(plData.operatingExpenses.utilities)}
                  </span>
                </div>
                <div className="flex justify-between">
                  <span>Rent</span>
                  <span>{formatCurrency(plData.operatingExpenses.rent)}</span>
                </div>
                <div className="flex justify-between">
                  <span>Marketing</span>
                  <span>
                    {formatCurrency(plData.operatingExpenses.marketing)}
                  </span>
                </div>
                <div className="flex justify-between gap-4">
                  <span>Maintenance</span>
                  <span className="tabular-nums">
                    {formatCurrency(plData.operatingExpenses.maintenance)}
                  </span>
                </div>
                <div className="flex justify-between gap-4">
                  <span>Other Expenses</span>
                  <span className="tabular-nums">{formatCurrency(plData.operatingExpenses.other)}</span>
                </div>
                <div className="flex justify-between items-center gap-4">
                  <span className="flex items-center gap-2 min-w-0">
                    <span>Non-Chargeable (NC) Orders</span>
                    {plData.ncOrderCount > 0 && (
                      <Badge variant="secondary" className="text-xs shrink-0">
                        {plData.ncOrderCount}{" "}
                        {plData.ncOrderCount === 1 ? "order" : "orders"}
                      </Badge>
                    )}
                  </span>
                  <span className="tabular-nums shrink-0">
                    {formatCurrency(plData.operatingExpenses.nonChargeableOrders)}
                  </span>
                </div>
                <div className="flex justify-between gap-4 font-semibold border-t pt-2">
                  <span>Total Operating Expenses</span>
                  <span className="tabular-nums shrink-0">
                    {formatCurrency(plData.operatingExpenses.totalExpenses)}
                  </span>
                </div>
              </div>
            </div>

            {/* Net Profit */}
            <div
              className={cn(
                "p-4 rounded-lg",
                plData.netProfit >= 0 ? "bg-green-50" : "bg-red-50",
              )}
            >
              <div className="flex justify-between font-bold text-xl">
                <span>Net Profit</span>
                <span
                  className={
                    plData.netProfit >= 0 ? "text-green-600" : "text-red-600"
                  }
                >
                  {formatCurrency(plData.netProfit)}
                </span>
              </div>
              <div className="text-sm text-muted-foreground mt-1">
                Profit Margin: {plData.profitMargin.toFixed(2)}%
              </div>
            </div>
          </div>
        </CardContent>
      </Card>
    </div>
  );
};
