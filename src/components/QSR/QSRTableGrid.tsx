import React, { useState } from "react";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from "@/components/ui/alert-dialog";
import {
  Users,
  ShoppingBag,
  RefreshCw,
  Clock,
  AlertTriangle,
  CheckCircle,
  Timer,
  ArrowRightLeft,
  Loader2,
} from "lucide-react";
import { cn } from "@/lib/utils";
import { QSRTable } from "@/types/qsr";
import { CurrencyDisplay } from "@/components/ui/currency-display";
import { Skeleton } from "@/components/ui/skeleton";
import { Button } from "@/components/ui/button";

interface QSRTableGridProps {
  tables: QSRTable[];
  selectedTableId: string | null;
  onSelectTable: (table: QSRTable) => void;
  onShiftTable?: (table: QSRTable) => void;
  isLoading?: boolean;
  loadingTableId?: string | null;
  onRetry?: () => void;
}

export const QSRTableGrid: React.FC<QSRTableGridProps> = ({
  tables,
  selectedTableId,
  onSelectTable,
  onShiftTable,
  isLoading = false,
  loadingTableId = null,
  onRetry,
}) => {
  // M-8: Confirm before opening a table whose occupancy status could not be verified
  const [pendingUnknownTable, setPendingUnknownTable] = useState<QSRTable | null>(null);
  if (isLoading) {
    return (
      <div className="p-4">
        <h2 className="text-lg font-bold text-gray-800 dark:text-gray-200 mb-4 flex items-center gap-2">
          Select Table
        </h2>
        <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5 gap-3">
          {Array.from({ length: 8 }).map((_, i) => (
            <Skeleton key={i} className="h-24 rounded-xl" />
          ))}
        </div>
      </div>
    );
  }

  // Helper: Calculate elapsed time from order creation
  const getElapsedTime = (createdAt: string): string => {
    const mins = Math.floor(
      (Date.now() - new Date(createdAt).getTime()) / 60000
    );
    if (mins < 60) return `${mins}m`;
    const hours = Math.floor(mins / 60);
    const remainingMins = mins % 60;
    return `${hours}h ${remainingMins}m`;
  };

  // Helper: Check if order is late (>30 min without activity)
  const isLateOrder = (lastActivity?: string): boolean => {
    if (!lastActivity) return false;
    return Date.now() - new Date(lastActivity).getTime() > 30 * 60 * 1000;
  };

  return (
    <div className="p-4">
      <div className="flex items-center justify-between mb-4">
        <h2 className="text-lg font-bold text-gray-800 dark:text-gray-200">
          Select Table
        </h2>
        {/* Summary chips */}
        <div className="flex items-center gap-1.5 flex-wrap justify-end">
          <span className="flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-medium bg-gray-100 dark:bg-gray-800 text-gray-600 dark:text-gray-400">
            <span className="w-1.5 h-1.5 rounded-full bg-gray-400" />
            {tables.length} total
          </span>
          {tables.filter(t => t.status === "occupied").length > 0 && (
            <span className="flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-medium bg-orange-100 dark:bg-orange-900/30 text-orange-700 dark:text-orange-400">
              <span className="w-1.5 h-1.5 rounded-full bg-orange-500" />
              {tables.filter(t => t.status === "occupied").length} busy
            </span>
          )}
          {tables.filter(t => t.status === "available").length > 0 && (
            <span className="flex items-center gap-1 px-2 py-0.5 rounded-full text-[11px] font-medium bg-green-100 dark:bg-green-900/30 text-green-700 dark:text-green-400">
              <span className="w-1.5 h-1.5 rounded-full bg-green-500" />
              {tables.filter(t => t.status === "available").length} free
            </span>
          )}
        </div>
      </div>
      <div className="grid grid-cols-2 sm:grid-cols-3 md:grid-cols-4 lg:grid-cols-5 gap-3">
        {tables.map((table, idx) => {
          const isSelected = selectedTableId === table.id;
          const isTableLoading = loadingTableId === table.id;
          const isOccupied = table.status === "occupied";
          const isAvailable = table.status === "available";
          const isUnknown = table.status === "unknown";
          const isLate = isOccupied && isLateOrder(table.lastActivityAt);
          const isDelivered = isOccupied && table.allItemsDelivered;

          return (
            <div key={table.id} className="relative">
              <button
                type="button"
                aria-busy={isTableLoading}
                onClick={() => {
                  if (isTableLoading) return;
                  if (isUnknown) {
                    setPendingUnknownTable(table);
                  } else {
                    onSelectTable(table);
                  }
                }}
                style={{ animationDelay: `${idx * 30}ms` }}
                className={cn(
                  "w-full relative p-3 rounded-xl border-2 transition-all duration-200 touch-manipulation",
                  "flex flex-col items-center justify-center gap-1 min-h-[88px]",
                  "animate-in fade-in duration-200",
                  isTableLoading && "cursor-wait ring-2 ring-offset-2 ring-blue-400",
                  isSelected && "ring-2 ring-offset-2 ring-blue-500",
                  // Available - Green
                  isAvailable &&
                    !isSelected &&
                    "bg-gradient-to-br from-green-100 to-emerald-200 border-green-400 dark:from-green-800/50 dark:to-emerald-800/50 dark:border-green-500 hover:shadow-lg hover:shadow-green-300/60 hover:scale-[1.02]",
                  // Unknown offline occupancy - Neutral slate
                  isUnknown &&
                    !isSelected &&
                    "bg-gradient-to-br from-slate-100 to-gray-200 border-slate-400 dark:from-slate-800/60 dark:to-gray-800/60 dark:border-slate-600 hover:shadow-md",
                  // Occupied & Delivered - Purple (ready for payment)
                  isOccupied &&
                    !isSelected &&
                    isDelivered &&
                    "bg-gradient-to-br from-purple-100 to-indigo-200 border-purple-400 dark:from-purple-800/50 dark:to-indigo-800/50 dark:border-purple-500 hover:shadow-lg hover:shadow-purple-300/60 hover:scale-[1.02]",
                  // Occupied - Orange (pending items)
                  isOccupied &&
                    !isSelected &&
                    !isLate &&
                    !isDelivered &&
                    "bg-gradient-to-br from-amber-100 to-orange-200 border-amber-400 dark:from-amber-800/50 dark:to-orange-800/50 dark:border-amber-500 hover:shadow-lg hover:shadow-amber-300/60 hover:scale-[1.02]",
                  // Occupied & Late - Red
                  isOccupied &&
                    !isSelected &&
                    isLate &&
                    !isDelivered &&
                    "bg-gradient-to-br from-red-100 to-red-200 border-red-400 dark:from-red-800/50 dark:to-red-800/50 dark:border-red-500 hover:shadow-lg hover:shadow-red-300/60 hover:scale-[1.02]",
                  // Selected - Blue
                  isSelected &&
                    "bg-gradient-to-br from-blue-50 to-indigo-100 border-blue-400 dark:from-blue-900/30 dark:to-indigo-900/30 dark:border-blue-600 shadow-lg shadow-blue-200/50"
                )}
              >
              {/* Table Name */}
              <span
                className={cn(
                  "text-lg font-bold",
                  isAvailable && "text-green-700 dark:text-green-400",
                  isUnknown && "text-slate-700 dark:text-slate-300",
                  isOccupied &&
                    isDelivered &&
                    "text-purple-700 dark:text-purple-400",
                  isOccupied &&
                    !isLate &&
                    !isDelivered &&
                    "text-orange-700 dark:text-orange-400",
                  isOccupied &&
                    isLate &&
                    !isDelivered &&
                    "text-red-700 dark:text-red-400",
                  isSelected && "text-blue-700 dark:text-blue-400"
                )}
              >
                {table.name}
              </span>

              {/* Capacity */}
              <div className="flex items-center gap-1 text-xs text-gray-500 dark:text-gray-400">
                <Users className="w-3 h-3" />
                <span>{table.capacity}</span>
              </div>

              {/* Status */}
              <span
                className={cn(
                  "text-[10px] font-medium uppercase tracking-wide mt-1",
                  isAvailable && "text-green-600 dark:text-green-500",
                  isUnknown && "text-slate-600 dark:text-slate-400",
                  isOccupied &&
                    isDelivered &&
                    "text-purple-600 dark:text-purple-500",
                  isOccupied &&
                    !isLate &&
                    !isDelivered &&
                    "text-orange-600 dark:text-orange-500",
                  isOccupied &&
                    isLate &&
                    !isDelivered &&
                    "text-red-600 dark:text-red-500",
                  isSelected && "text-blue-600 dark:text-blue-500"
                )}
              >
                {isSelected
                  ? "SELECTED"
                  : isDelivered
                  ? "READY"
                  : table.status.toUpperCase()}
              </span>

              {/* Ready for Payment Badge */}
              {isDelivered && (
                <div className="flex items-center gap-1 text-[10px] font-medium text-purple-600 dark:text-purple-400 mt-0.5">
                  <CheckCircle className="w-3 h-3" />
                  <span>All Served</span>
                </div>
              )}

              {/* Order Timing - Shows elapsed time for occupied tables (not delivered) */}
              {isOccupied && table.orderCreatedAt && !isDelivered && (
                <div
                  className={cn(
                    "flex items-center gap-1 text-[10px] font-medium mt-0.5",
                    isLate
                      ? "text-red-600 animate-pulse"
                      : "text-orange-600 dark:text-orange-500"
                  )}
                >
                  <Clock className="w-3 h-3" />
                  <span>{getElapsedTime(table.orderCreatedAt)}</span>
                  {isLate && (
                    <>
                      <AlertTriangle className="w-3 h-3 ml-1" />
                      <span>LATE</span>
                    </>
                  )}
                </div>
              )}

              {/* Pending Items Highlight Badge (Top-Left corner) */}
              {isOccupied && !isDelivered && table.totalItemsCount !== undefined && table.servedItemsCount !== undefined && (table.totalItemsCount - table.servedItemsCount) > 0 && (
                <div
                  className={cn(
                    "absolute -top-2 -left-2 flex items-center gap-1 text-white text-xs px-2 py-0.5 rounded-full shadow-md font-semibold",
                    isLate ? "bg-red-500" : "bg-amber-500"
                  )}
                >
                  <Timer className="w-3 h-3" />
                  <span>{table.totalItemsCount - table.servedItemsCount} Pending</span>
                </div>
              )}

              {/* Pending Items Text Line */}
              {isOccupied && !isDelivered && table.totalItemsCount !== undefined && table.servedItemsCount !== undefined && (table.totalItemsCount - table.servedItemsCount) > 0 && (
                <div className="flex items-center gap-1 text-[10px] font-medium text-amber-600 dark:text-amber-500 mt-0.5">
                  <Timer className="w-3 h-3" />
                  <span>{table.totalItemsCount - table.servedItemsCount} pending to serve</span>
                </div>
              )}

              {/* Active Order Info */}
              {isOccupied &&
                table.activeOrderTotal &&
                table.activeOrderTotal > 0 && (
                  <div
                    className={cn(
                      "absolute -top-2 -right-2 flex items-center gap-1 text-white text-xs px-2 py-0.5 rounded-full shadow-md",
                      isDelivered
                        ? "bg-purple-500"
                        : isLate
                        ? "bg-red-500"
                        : "bg-orange-500"
                    )}
                  >
                    <ShoppingBag className="w-3 h-3" />
                    <CurrencyDisplay
                      amount={table.activeOrderTotal}
                      showTooltip={false}
                      className="text-white text-xs"
                    />
                  </div>
                )}

              {/* Immediate Loading Overlay on Tapped Table */}
              {isTableLoading && (
                <div
                  className="absolute inset-0 z-20 rounded-xl bg-white/80 dark:bg-gray-900/80 backdrop-blur-[1px] flex flex-col items-center justify-center gap-1"
                  data-testid={`table-loading-${table.id}`}
                >
                  <Loader2 className="w-5 h-5 animate-spin text-blue-600 dark:text-blue-400" />
                  <span className="text-[10px] font-semibold text-blue-700 dark:text-blue-300">
                    Loading...
                  </span>
                </div>
              )}
            </button>
            {isOccupied && onShiftTable && (
              <button
                type="button"
                disabled={isTableLoading}
                onClick={(e) => {
                  e.stopPropagation();
                  if (!isTableLoading) onShiftTable(table);
                }}
                title={`Shift / Merge ${table.name}`}
                aria-label={`Shift ${table.name}`}
                className={cn(
                  "absolute bottom-1.5 right-1.5 z-10 inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md bg-white/90 dark:bg-gray-900/90 border border-indigo-200 dark:border-indigo-700 text-[10px] font-semibold text-indigo-700 dark:text-indigo-300 hover:bg-indigo-600 hover:text-white shadow-sm transition-colors",
                  isTableLoading && "opacity-50 pointer-events-none",
                )}
              >
                <ArrowRightLeft className="w-3 h-3" />
                <span>Shift</span>
              </button>
            )}
          </div>
          );
        })}
      </div>

      {tables.length === 0 && (
        <div className="text-center py-12 text-gray-500 dark:text-gray-400">
          <Users className="w-12 h-12 mx-auto mb-3 opacity-50" />
          <p className="font-medium">No tables found</p>
          <p className="text-sm mb-4">
            Tables may still be loading or none are configured
          </p>
          {onRetry && (
            <Button
              variant="outline"
              size="sm"
              onClick={onRetry}
              className="gap-2"
            >
              <RefreshCw className="w-4 h-4" />
              Refresh Tables
            </Button>
          )}
        </div>
      )}

      {/* M-8: Confirmation prompt when opening a table with unknown occupancy status */}
      <AlertDialog
        open={Boolean(pendingUnknownTable)}
        onOpenChange={(open) => {
          if (!open) setPendingUnknownTable(null);
        }}
      >
        <AlertDialogContent>
          <AlertDialogHeader>
            <AlertDialogTitle>Table Status Unknown</AlertDialogTitle>
            <AlertDialogDescription>
              Occupancy for {pendingUnknownTable?.name} could not be verified
              offline. Opening it may conflict with an existing ticket on another
              device. Continue anyway?
            </AlertDialogDescription>
          </AlertDialogHeader>
          <AlertDialogFooter>
            <AlertDialogCancel>Cancel</AlertDialogCancel>
            <AlertDialogAction
              onClick={() => {
                if (pendingUnknownTable) {
                  const currentTable = tables.find(
                    (t) => t.id === pendingUnknownTable.id,
                  );
                  if (currentTable) {
                    onSelectTable(currentTable);
                  }
                  setPendingUnknownTable(null);
                }
              }}
            >
              Open Table
            </AlertDialogAction>
          </AlertDialogFooter>
        </AlertDialogContent>
      </AlertDialog>
    </div>
  );
};
