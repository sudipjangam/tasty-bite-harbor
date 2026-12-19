import React, { useEffect, useMemo, useState } from "react";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
  DialogFooter,
} from "@/components/ui/dialog";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Checkbox } from "@/components/ui/checkbox";
import {
  ArrowRightLeft,
  Merge,
  Users,
  CheckCircle2,
  MoveRight,
  RefreshCw,
  Printer,
  Sparkles,
  Loader2,
  AlertTriangle,
} from "lucide-react";
import type { TableShiftMode, VacatedTableStatus } from "@/utils/tableShiftRpc";
import { thermalPrinterService } from "@/services/thermalPrinterService";

export interface ShiftableTable {
  id: string;
  name: string;
  capacity: number;
  status: string;
  section?: string;
  activeOrder?: {
    items?: unknown[];
    total?: number;
  } | null;
  activeOrderTotal?: number;
  activeOrderItems?: number;
}

export interface TableTransferConfirmParams<T extends ShiftableTable = ShiftableTable> {
  fromTable: T;
  toTable: T;
  mode: TableShiftMode;
  vacatedStatus: VacatedTableStatus;
  reason?: string;
  printSlip?: boolean;
}

interface TableMergeTransferDialogProps<T extends ShiftableTable = ShiftableTable> {
  isOpen: boolean;
  onClose: () => void;
  sourceTable: T | null;
  availableTables: T[];
  onTransfer: (params: TableTransferConfirmParams<T>) => Promise<unknown> | void;
  isSubmitting?: boolean;
}

const OCCUPIED_STATUSES = new Set([
  "occupied",
  "seated",
  "served",
  "billed",
]);

const REASON_PRESETS = [
  "Guest request",
  "AC / Fan",
  "Bigger table",
  "Quieter spot",
];

function getOrderSummary(tbl: ShiftableTable | null) {
  if (!tbl) return { itemCount: 0, total: 0 };
  const itemCount =
    tbl.activeOrder?.items?.length ?? tbl.activeOrderItems ?? 0;
  const total = tbl.activeOrder?.total ?? tbl.activeOrderTotal ?? 0;
  return { itemCount, total };
}

export function TableMergeTransferDialog<T extends ShiftableTable = ShiftableTable>({
  isOpen,
  onClose,
  sourceTable,
  availableTables,
  onTransfer,
  isSubmitting = false,
}: TableMergeTransferDialogProps<T>) {
  const [selectedDestinationTableId, setSelectedDestinationTableId] = useState<string | null>(null);
  const [activeTab, setActiveTab] = useState<TableShiftMode>("shift");
  const [markOldDirty, setMarkOldDirty] = useState(false);
  const [printSlip, setPrintSlip] = useState(() =>
    typeof thermalPrinterService.isConnected === "function"
      ? thermalPrinterService.isConnected()
      : false,
  );
  const [reason, setReason] = useState("");
  const [localSubmitting, setLocalSubmitting] = useState(false);

  useEffect(() => {
    if (isOpen) {
      setSelectedDestinationTableId(null);
      setActiveTab("shift");
      setMarkOldDirty(false);
      setReason("");
      setPrintSlip(
        typeof thermalPrinterService.isConnected === "function"
          ? thermalPrinterService.isConnected()
          : false,
      );
    }
  }, [isOpen, sourceTable?.id]);

  const otherTables = useMemo(
    () => availableTables.filter((t) => t.id !== sourceTable?.id),
    [availableTables, sourceTable?.id],
  );

  const freeTargets = useMemo(
    () =>
      otherTables.filter((t) => {
        const st = (t.status || "available").toLowerCase();
        return st === "available" || st === "reserved" || st === "unknown";
      }),
    [otherTables],
  );

  const occupiedTargets = useMemo(
    () =>
      otherTables.filter((t) =>
        OCCUPIED_STATUSES.has((t.status || "").toLowerCase()),
      ),
    [otherTables],
  );

  const currentCandidates =
    activeTab === "shift"
      ? freeTargets
      : activeTab === "swap"
        ? occupiedTargets
        : occupiedTargets.length > 0
          ? occupiedTargets
          : freeTargets;

  const destinationTable = currentCandidates.find(
    (t) => t.id === selectedDestinationTableId,
  );

  const handleTabChange = (nextTab: string) => {
    const mode = nextTab as TableShiftMode;
    setActiveTab(mode);
    setSelectedDestinationTableId(null);
  };

  const handleExecuteTransfer = async () => {
    if (!sourceTable || !destinationTable || isSubmitting || localSubmitting) return;
    setLocalSubmitting(true);
    try {
      await onTransfer({
        fromTable: sourceTable,
        toTable: destinationTable,
        mode: activeTab,
        vacatedStatus: markOldDirty ? "dirty" : "available",
        reason: reason.trim() || undefined,
        printSlip,
      });
      onClose();
    } catch {
      // Caller handles error toast; keep dialog open so user can pick another table
    } finally {
      setLocalSubmitting(false);
    }
  };

  const busy = isSubmitting || localSubmitting;
  const sourceSummary = getOrderSummary(sourceTable);
  const destSummary = getOrderSummary(destinationTable || null);

  return (
    <Dialog open={isOpen} onOpenChange={(open) => !open && !busy && onClose()}>
      <DialogContent className="max-w-md rounded-3xl p-6">
        <DialogHeader>
          <DialogTitle className="flex items-center gap-2.5 text-base font-bold">
            <div className="p-2 bg-gradient-to-br from-blue-500 to-indigo-600 rounded-xl text-white">
              <ArrowRightLeft className="h-5 w-5" />
            </div>
            <span>Shift / Manage {sourceTable?.name || "Table"}</span>
          </DialogTitle>
          <DialogDescription className="sr-only">
            Shift, merge, or swap dining tables and active orders.
          </DialogDescription>
        </DialogHeader>

        <Tabs value={activeTab} onValueChange={handleTabChange} className="space-y-4">
          <TabsList className="grid grid-cols-3 bg-gray-100 dark:bg-gray-800 rounded-2xl p-1">
            <TabsTrigger
              value="shift"
              className="rounded-xl text-xs font-bold py-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-sm"
            >
              <MoveRight className="h-3.5 w-3.5 mr-1" />
              Shift
            </TabsTrigger>
            <TabsTrigger
              value="merge"
              className="rounded-xl text-xs font-bold py-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-sm"
            >
              <Merge className="h-3.5 w-3.5 mr-1" />
              Merge
            </TabsTrigger>
            <TabsTrigger
              value="swap"
              className="rounded-xl text-xs font-bold py-2 data-[state=active]:bg-white dark:data-[state=active]:bg-gray-700 data-[state=active]:shadow-sm"
            >
              <RefreshCw className="h-3.5 w-3.5 mr-1" />
              Swap
            </TabsTrigger>
          </TabsList>

          <TabsContent value="shift" className="space-y-3 text-xs mt-0">
            <div className="p-3 bg-blue-50/70 dark:bg-blue-950/30 rounded-2xl border border-blue-100 dark:border-blue-900/40">
              <p className="font-semibold text-blue-900 dark:text-blue-200">
                Move guest, running KOT & QR tab from {sourceTable?.name} to a free table.
              </p>
              <p className="text-[11px] text-gray-600 dark:text-gray-400 mt-0.5">
                Active order: {sourceSummary.itemCount} items (₹{sourceSummary.total.toFixed(0)})
              </p>
            </div>
          </TabsContent>

          <TabsContent value="merge" className="space-y-3 text-xs mt-0">
            <div className="p-3 bg-amber-50/70 dark:bg-amber-950/30 rounded-2xl border border-amber-100 dark:border-amber-900/40">
              <p className="font-semibold text-amber-900 dark:text-amber-200">
                Combine {sourceTable?.name} items & bill into another table.
              </p>
              {destinationTable && (
                <p className="text-[11px] text-amber-700 dark:text-amber-300 mt-0.5">
                  Combined bill estimate: ₹{(sourceSummary.total + destSummary.total).toFixed(0)}
                </p>
              )}
            </div>
          </TabsContent>

          <TabsContent value="swap" className="space-y-3 text-xs mt-0">
            <div className="p-3 bg-purple-50/70 dark:bg-purple-950/30 rounded-2xl border border-purple-100 dark:border-purple-900/40">
              <p className="font-semibold text-purple-900 dark:text-purple-200">
                Trade tables between two seated parties ({sourceTable?.name} ⇄ Target).
              </p>
            </div>
          </TabsContent>

          {/* Table Picker Grid */}
          <div className="space-y-2">
            <label className="font-bold text-xs text-gray-700 dark:text-gray-300">
              {activeTab === "shift"
                ? "Select Free Destination Table:"
                : activeTab === "swap"
                  ? "Select Occupied Table to Swap With:"
                  : "Select Target Table to Merge Into:"}
            </label>

            {currentCandidates.length === 0 ? (
              <div className="p-4 rounded-2xl border border-dashed text-center text-xs text-gray-500">
                {activeTab === "swap"
                  ? "No other occupied tables to swap with."
                  : "No eligible destination tables available."}
              </div>
            ) : (
              <div className="grid grid-cols-3 gap-2 max-h-44 overflow-y-auto pr-1">
                {currentCandidates.map((tbl) => {
                  const isReserved = tbl.status?.toLowerCase() === "reserved";
                  const isSelected = selectedDestinationTableId === tbl.id;
                  const summary = getOrderSummary(tbl);
                  return (
                    <button
                      key={tbl.id}
                      type="button"
                      onClick={() => setSelectedDestinationTableId(tbl.id)}
                      className={`relative p-2.5 rounded-2xl border-2 text-center transition-all ${
                        isSelected
                          ? "border-blue-500 bg-blue-50 dark:bg-blue-950/40 text-blue-700 dark:text-blue-300 shadow-sm"
                          : "border-gray-200 dark:border-gray-700 hover:border-gray-300"
                      }`}
                    >
                      <p className="font-bold text-sm truncate">{tbl.name}</p>
                      <span className="text-[10px] text-gray-500 flex items-center justify-center gap-1 mt-0.5">
                        <Users className="h-3 w-3" /> {tbl.capacity} Pax
                      </span>
                      {isReserved && (
                        <Badge className="mt-1 text-[9px] px-1.5 py-0 bg-amber-100 text-amber-800 border-amber-300">
                          Reserved
                        </Badge>
                      )}
                      {summary.total > 0 && (
                        <span className="block text-[10px] font-semibold text-orange-600 dark:text-orange-400 mt-0.5">
                          ₹{summary.total.toFixed(0)}
                        </span>
                      )}
                    </button>
                  );
                })}
              </div>
            )}
          </div>

          {destinationTable?.status?.toLowerCase() === "reserved" && (
            <div className="flex items-center gap-2 p-2.5 rounded-xl bg-amber-50 dark:bg-amber-950/40 border border-amber-200 text-amber-800 dark:text-amber-300 text-[11px]">
              <AlertTriangle className="h-4 w-4 shrink-0" />
              <span>{destinationTable.name} is marked Reserved. Verify booking before seating.</span>
            </div>
          )}

          {/* Reason + Quick Presets */}
          <div className="space-y-1.5">
            <div className="flex flex-wrap gap-1.5">
              {REASON_PRESETS.map((preset) => (
                <button
                  key={preset}
                  type="button"
                  onClick={() => setReason(reason === preset ? "" : preset)}
                  className={`px-2 py-0.5 rounded-full text-[11px] border transition-colors ${
                    reason === preset
                      ? "bg-indigo-100 border-indigo-400 text-indigo-700 dark:bg-indigo-900/40 dark:text-indigo-200 font-semibold"
                      : "border-gray-200 dark:border-gray-700 text-gray-500 hover:border-gray-300"
                  }`}
                >
                  {preset}
                </button>
              ))}
            </div>
            <Input
              value={reason}
              onChange={(e) => setReason(e.target.value)}
              placeholder="Shift reason (optional, printed on kitchen slip)"
              className="h-8 text-xs rounded-xl"
            />
          </div>

          {/* Options */}
          {activeTab !== "swap" && (
            <div className="space-y-2 pt-1">
              <label className="flex items-center gap-2 text-xs text-gray-600 dark:text-gray-300 cursor-pointer">
                <Checkbox
                  checked={markOldDirty}
                  onCheckedChange={(v) => setMarkOldDirty(Boolean(v))}
                />
                <Sparkles className="h-3.5 w-3.5 text-amber-500" />
                <span>Mark {sourceTable?.name} as Needs Cleaning (instead of Available)</span>
              </label>

              <label className="flex items-center gap-2 text-xs text-gray-600 dark:text-gray-300 cursor-pointer">
                <Checkbox
                  checked={printSlip}
                  onCheckedChange={(v) => setPrintSlip(Boolean(v))}
                />
                <Printer className="h-3.5 w-3.5 text-indigo-500" />
                <span>Print Kitchen / Runner Shift Slip</span>
              </label>
            </div>
          )}
        </Tabs>

        <DialogFooter className="flex gap-2 border-t pt-4">
          <Button
            variant="outline"
            onClick={onClose}
            disabled={busy}
            className="flex-1 rounded-xl text-xs"
          >
            Cancel
          </Button>
          <Button
            onClick={handleExecuteTransfer}
            disabled={!selectedDestinationTableId || busy}
            className="flex-1 rounded-xl bg-gradient-to-r from-blue-600 to-indigo-600 hover:from-blue-700 text-white font-bold text-xs shadow-md"
          >
            {busy ? (
              <Loader2 className="h-4 w-4 mr-1.5 animate-spin" />
            ) : (
              <CheckCircle2 className="h-4 w-4 mr-1.5" />
            )}
            {activeTab === "merge"
              ? "Confirm Merge"
              : activeTab === "swap"
                ? "Confirm Swap"
                : "Confirm Shift"}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}
