import React, { useState, useMemo } from "react";
import {
  X,
  ShoppingCart,
  ChevronUp,
  Plus,
  Minus,
  Trash2,
  Edit2,
  Search,
  PackagePlus,
  Utensils,
  Package,
  Truck,
  Gift,
  ChevronRight,
  ChevronDown,
  MessageSquare,
  GripVertical,
  Loader2,
  ArrowRightLeft,
} from "lucide-react";
import { DragDropContext, Droppable, Draggable, DropResult } from "@hello-pangea/dnd";
import { cn } from "@/lib/utils";
import { QSROrderItem, QSROrderMode, QSRTable } from "@/types/qsr";
import { QSRMenuItem } from "@/hooks/useQSRMenuItems";
import { CurrencyDisplay } from "@/components/ui/currency-display";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { NC_REASON_OPTIONS } from "@/constants/ncReasons";

interface QSRCartBottomSheetProps {
  isOpen: boolean;
  onClose: () => void;
  items: QSROrderItem[];
  mode: QSROrderMode;
  selectedTable: QSRTable | null;
  subtotal: number;
  tax: number;
  total: number;
  onIncrement: (id: string) => void;
  onDecrement: (id: string) => void;
  onRemove: (id: string) => void;
  onAddNote: (id: string, note: string) => void;
  onSendToKitchen: () => void;
  onHoldOrder: () => void;
  onProceedToPayment: () => void;
  onClearOrder: () => void;
  onAddCustomItem: () => void;
  onChangeTable?: () => void;
  onShiftTable?: () => void;
  isRecalledOrder?: boolean;
  isLoading?: boolean;
  // New props for menu search
  menuItems?: QSRMenuItem[];
  onAddMenuItem?: (item: QSRMenuItem) => void;
  // NC reason tracking
  ncReason?: string;
  onNcReasonChange?: (reason: string) => void;
  // Customer name tracking
  customerName?: string;
  onCustomerNameChange?: (name: string) => void;
  customerPhone?: string;
  onCustomerPhoneChange?: (phone: string) => void;
  isLookingUpCustomer?: boolean;
  onSetItemPriority?: (id: string, priority: 'first' | 'normal' | 'last') => void;
  onReorderItems?: (startIndex: number, endIndex: number) => void;
}

const modeIcons: Record<
  QSROrderMode,
  React.ComponentType<{ className?: string }>
> = {
  dine_in: Utensils,
  takeaway: Package,
  delivery: Truck,
  nc: Gift,
};

const modeLabels: Record<QSROrderMode, string> = {
  dine_in: "Dine In",
  takeaway: "Takeaway",
  delivery: "Delivery",
  nc: "Non-Chargeable",
};

export const QSRCartBottomSheet: React.FC<QSRCartBottomSheetProps> = ({
  isOpen,
  onClose,
  items,
  mode,
  selectedTable,
  subtotal,
  tax,
  total,
  onIncrement,
  onDecrement,
  onRemove,
  onAddNote,
  onSendToKitchen,
  onHoldOrder,
  onProceedToPayment,
  onClearOrder,
  onAddCustomItem,
  onChangeTable,
  onShiftTable,
  isRecalledOrder = false,
  isLoading = false,
  menuItems = [],
  onAddMenuItem,
  ncReason = "",
  onNcReasonChange,
  customerName = "",
  onCustomerNameChange,
  customerPhone,
  onCustomerPhoneChange,
  isLookingUpCustomer = false,
  onSetItemPriority,
  onReorderItems,
}) => {
  const [editingNoteId, setEditingNoteId] = useState<string | null>(null);
  const [noteText, setNoteText] = useState("");
  const [showAddItems, setShowAddItems] = useState(false);
  const [searchQuery, setSearchQuery] = useState("");

  const ModeIcon = modeIcons[mode];

  const handleDragEnd = (result: DropResult) => {
    if (!result.destination) return;
    if (result.source.index === result.destination.index) return;
    
    if (onReorderItems) {
      onReorderItems(result.source.index, result.destination.index);
    }
  };

  // Filter menu items by search
  const filteredMenuItems = useMemo(() => {
    if (!searchQuery) return menuItems.slice(0, 20); // Show first 20 if no search
    const query = searchQuery.toLowerCase();
    return menuItems
      .filter(
        (item) =>
          item.name.toLowerCase().includes(query) ||
          item.category.toLowerCase().includes(query),
      )
      .slice(0, 20);
  }, [menuItems, searchQuery]);

  const handleSaveNote = (id: string) => {
    onAddNote(id, noteText);
    setEditingNoteId(null);
    setNoteText("");
  };

  const handleAddItem = (item: QSRMenuItem) => {
    if (onAddMenuItem) {
      onAddMenuItem(item);
      // Haptic feedback
      if (navigator.vibrate) {
        navigator.vibrate(50);
      }
    }
  };

  if (!isOpen) return null;

  return (
    <>
      {/* Backdrop */}
      <div
        className="fixed inset-0 bg-black/50 z-40 md:hidden"
        onClick={onClose}
      />

      {/* Bottom Sheet */}
      <div
        className={cn(
          "fixed inset-x-0 bottom-0 z-50 md:hidden",
          "bg-white dark:bg-gray-900 rounded-t-3xl shadow-2xl",
          "transition-transform duration-300 ease-out",
          "max-h-[88vh] h-[88vh] flex flex-col",
          isOpen ? "translate-y-0" : "translate-y-full",
        )}
      >
        {/* Drag Handle */}
        <div className="flex justify-center py-2 flex-shrink-0">
          <div className="w-12 h-1.5 bg-gray-300 dark:bg-gray-600 rounded-full" />
        </div>

        {/* Header */}
        <div className="flex items-center justify-between px-4 pb-2 flex-shrink-0">
          <div className="flex items-center gap-2">
            <ShoppingCart className="w-5 h-5 text-indigo-500" />
            <span className="font-semibold text-gray-800 dark:text-gray-200">
              Order ({items.length} items)
            </span>
          </div>
          <div className="flex items-center gap-1.5">
            {items.length > 0 && (
              <button
                onClick={onClearOrder}
                disabled={isLoading}
                className="text-xs text-red-500 hover:text-red-600 hover:bg-red-50 dark:hover:bg-red-900/30 px-2 py-1 rounded-md transition-colors flex items-center gap-1 font-medium disabled:opacity-50"
                title="Clear entire order"
              >
                <Trash2 className="w-3.5 h-3.5" />
                <span>Clear</span>
              </button>
            )}
            <button
              onClick={onClose}
              className="p-1.5 hover:bg-gray-100 dark:hover:bg-gray-800 rounded-lg transition-colors"
            >
              <X className="w-5 h-5 text-gray-500" />
            </button>
          </div>
        </div>

        {/* Mode Header */}
        <div className="flex-shrink-0 mx-4 mb-2 p-3 bg-gradient-to-r from-indigo-500 to-purple-600 rounded-xl">
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2">
              <ModeIcon className="w-5 h-5 text-white" />
              <span className="text-white font-semibold">
                MODE <span className="opacity-80 ml-1">{modeLabels[mode]}</span>
              </span>
            </div>
            {mode === "dine_in" && selectedTable && (
              <div className="flex items-center gap-1.5">
                {onShiftTable && (isRecalledOrder || selectedTable.status === "occupied") && (
                  <button
                    type="button"
                    onClick={onShiftTable}
                    title="Shift / Merge Table"
                    className="flex items-center gap-1 px-2 py-1 rounded-lg bg-white/25 hover:bg-white/35 text-white text-xs font-semibold transition-colors"
                  >
                    <ArrowRightLeft className="w-3.5 h-3.5" />
                    <span>Shift</span>
                  </button>
                )}
                <button
                  type="button"
                  onClick={onChangeTable}
                  className="flex items-center gap-1 px-2 py-1 rounded-lg bg-white/20 hover:bg-white/30 text-white text-sm transition-colors"
                >
                  <span>{selectedTable.name}</span>
                  <ChevronRight className="w-4 h-4" />
                </button>
              </div>
            )}
          </div>
        </div>

        {/* Customer Details Input */}
        <div className="flex-shrink-0 mx-4 mb-2 p-3 bg-gray-50 dark:bg-gray-800/50 border border-gray-100 dark:border-gray-800 rounded-xl flex gap-2">
          <div className="flex-1 relative">
            <Input
              type="tel"
              placeholder="Phone (Optional)"
              value={customerPhone || ""}
              onChange={(e) => onCustomerPhoneChange?.(e.target.value)}
              className="h-9 text-sm bg-white dark:bg-gray-900 pr-7"
            />
            {isLookingUpCustomer && (
              <span className="absolute right-2 top-1/2 -translate-y-1/2">
                <Loader2 className="w-3.5 h-3.5 text-indigo-500 animate-spin" />
              </span>
            )}
          </div>
          <div className="flex-1">
            <Input
              type="text"
              placeholder="Customer Name (Optional)"
              value={customerName || ""}
              onChange={(e) => onCustomerNameChange?.(e.target.value)}
              className="h-9 text-sm bg-white dark:bg-gray-900"
            />
          </div>
        </div>

        {/* Scrollable Content Area */}
        <div className="flex-1 overflow-y-auto px-4">
          {/* Cart Items */}
          <DragDropContext onDragEnd={handleDragEnd}>
            <Droppable droppableId="qsr-cart-bottom-sheet-items">
              {(provided) => (
                <div 
                  className="space-y-2 pb-4"
                  {...provided.droppableProps}
                  ref={provided.innerRef}
                >
                  {items.length === 0 ? (
                    <div className="text-center py-8">
                      <div className="w-16 h-16 mx-auto mb-4 bg-gray-100 dark:bg-gray-800 rounded-full flex items-center justify-center">
                        <Package className="w-8 h-8 text-gray-400" />
                      </div>
                      <p className="text-gray-500 dark:text-gray-400 font-medium">
                        Order is empty
                      </p>
                      <p className="text-sm text-gray-400 dark:text-gray-500">
                        Add items below or from the menu
                      </p>
                    </div>
                  ) : (
                    items.map((item, index) => (
                      <Draggable key={item.id} draggableId={item.id} index={index} isDragDisabled={isLoading}>
                        {(provided, snapshot) => (
                          <div
                            ref={provided.innerRef}
                            {...provided.draggableProps}
                            className={cn(
                              "rounded-xl border transition-all",
                              "border-gray-100 dark:border-gray-700 bg-gray-50 dark:bg-gray-800",
                              snapshot.isDragging ? "shadow-xl ring-2 ring-indigo-500/50 rotate-1 z-50" : ""
                            )}
                          >
                            {/* ─── LINE 1: drag · name · badges · qty stepper ─── */}
                            <div className="flex items-center gap-2 px-2 pt-2.5 pb-1">
                              {/* Drag handle */}
                              <div
                                {...provided.dragHandleProps}
                                className="cursor-grab active:cursor-grabbing opacity-30 hover:opacity-80 transition-opacity shrink-0"
                              >
                                <GripVertical className="w-4 h-4 text-gray-500" />
                              </div>

                              {/* Item name — full width, wraps 2 lines max */}
                              <div className="flex-1 min-w-0">
                                <span
                                  className="font-semibold text-sm leading-snug line-clamp-2 block text-gray-800 dark:text-gray-100"
                                  title={item.name}
                                >
                                  {item.name}
                                </span>
                                {/* Inline micro-badges */}
                                <div className="flex items-center gap-1.5 mt-0.5 flex-wrap">
                                  {item.isCustom && (
                                    <span className="px-1.5 py-px text-[9px] bg-amber-100 dark:bg-amber-900/50 text-amber-700 dark:text-amber-400 rounded-full font-medium">
                                      Custom
                                    </span>
                                  )}
                                  {item.notes && (
                                    <span className="flex items-center gap-0.5 text-[10px] text-indigo-500 dark:text-indigo-400 truncate max-w-[140px]">
                                      <MessageSquare className="w-2.5 h-2.5 shrink-0" />
                                      {item.notes}
                                    </span>
                                  )}
                                </div>
                              </div>

                              {/* Qty stepper — compact, touch-friendly */}
                              <div className="flex items-center gap-1 shrink-0">
                                <button
                                  onClick={() => onDecrement(item.id)}
                                  disabled={isLoading}
                                  className="w-8 h-8 rounded-full bg-red-100 dark:bg-red-900/50 text-red-600 dark:text-red-400 flex items-center justify-center touch-manipulation disabled:opacity-40"
                                >
                                  <Minus className="w-4 h-4" />
                                </button>
                                <span className="w-7 text-center font-bold text-gray-800 dark:text-gray-100 text-sm tabular-nums">
                                  {item.quantity}
                                </span>
                                <button
                                  onClick={() => onIncrement(item.id)}
                                  disabled={isLoading}
                                  className="w-8 h-8 rounded-full bg-green-100 dark:bg-green-900/50 text-green-600 dark:text-green-400 flex items-center justify-center touch-manipulation disabled:opacity-40"
                                >
                                  <Plus className="w-4 h-4" />
                                </button>
                              </div>
                            </div>

                            {/* ─── LINE 2: @unit · total · priority · ½ · note · delete ─── */}
                            <div className="flex items-center gap-1.5 px-2 pb-2.5 border-t border-gray-100 dark:border-gray-700/60 mt-1 pt-1.5">
                              {/* Unit price */}
                              <span className="text-[11px] text-gray-400 dark:text-gray-500 shrink-0">
                                @<CurrencyDisplay amount={item.price} showTooltip={false} className="text-[11px]" />
                              </span>

                              <span className="text-gray-300 dark:text-gray-600 text-xs">·</span>

                              {/* Total */}
                              <CurrencyDisplay
                                amount={item.price * item.quantity}
                                showTooltip={false}
                                className="font-bold text-sm text-gray-800 dark:text-gray-200 shrink-0"
                              />

                              <div className="flex-1" />

                              {/* Priority cycle */}
                              {onSetItemPriority && (
                                <button
                                  onClick={() => {
                                    const priorities: ('first' | 'normal' | 'last')[] = ['normal', 'first', 'last'];
                                    const current = item.priority || 'normal';
                                    const next = priorities[(priorities.indexOf(current) + 1) % priorities.length];
                                    onSetItemPriority(item.id, next);
                                  }}
                                  className={cn(
                                    "h-6 px-1.5 rounded-md text-[10px] font-bold border flex items-center touch-manipulation transition-colors",
                                    item.priority === 'first'
                                      ? "bg-rose-100 text-rose-700 border-rose-300 dark:bg-rose-900/50 dark:text-rose-300 dark:border-rose-700"
                                      : item.priority === 'last'
                                        ? "bg-blue-100 text-blue-700 border-blue-300 dark:bg-blue-900/50 dark:text-blue-300 dark:border-blue-700"
                                        : "bg-transparent text-gray-400 border-gray-200 dark:border-gray-600 hover:border-gray-400",
                                  )}
                                >
                                  {item.priority === 'first' ? '🔴 1st' : item.priority === 'last' ? '🔵 Lst' : '⚪'}
                                </button>
                              )}

                              {/* ½ toggle */}
                              <button
                                onClick={() => {
                                  const tag = "1/2";
                                  const cur = item.notes || "";
                                  onAddNote(item.id, cur.includes(tag)
                                    ? cur.replace(tag, "").trim().replace(/,\s*$/, "")
                                    : cur ? `${cur}, ${tag}` : tag);
                                }}
                                className={cn(
                                  "h-6 w-7 rounded-md text-[11px] font-bold border flex items-center justify-center touch-manipulation transition-colors",
                                  item.notes?.includes("1/2")
                                    ? "bg-indigo-100 text-indigo-700 border-indigo-300 dark:bg-indigo-900/50 dark:text-indigo-300 dark:border-indigo-700"
                                    : "bg-transparent text-gray-400 border-gray-200 dark:border-gray-600 hover:border-gray-400",
                                )}
                                title="Toggle ½"
                              >
                                ½
                              </button>

                              {/* Note edit */}
                              <button
                                onClick={() => { setEditingNoteId(item.id); setNoteText(item.notes || ""); }}
                                className={cn(
                                  "h-6 w-6 rounded-md flex items-center justify-center touch-manipulation transition-colors border",
                                  item.notes && !item.notes.match(/^1\/2$/)
                                    ? "bg-indigo-50 text-indigo-600 border-indigo-200 dark:bg-indigo-900/30 dark:text-indigo-400 dark:border-indigo-700"
                                    : "text-gray-400 border-gray-200 dark:border-gray-600 hover:text-gray-600 hover:border-gray-400",
                                )}
                              >
                                <Edit2 className="w-3 h-3" />
                              </button>

                              {/* Delete */}
                              <button
                                onClick={() => onRemove(item.id)}
                                className="h-6 w-6 rounded-md flex items-center justify-center text-red-400 hover:bg-red-100 dark:hover:bg-red-900/40 hover:text-red-600 touch-manipulation transition-colors border border-transparent hover:border-red-200"
                              >
                                <Trash2 className="w-3 h-3" />
                              </button>
                            </div>

                            {/* ─── Inline note editor ─── */}
                            {editingNoteId === item.id && (
                              <div className="mx-2 mb-2 flex gap-1.5">
                                <input
                                  type="text"
                                  value={noteText}
                                  onChange={(e) => setNoteText(e.target.value)}
                                  onKeyDown={(e) => {
                                    if (e.key === 'Enter') handleSaveNote(item.id);
                                    if (e.key === 'Escape') setEditingNoteId(null);
                                  }}
                                  placeholder="Add a note…"
                                  className="flex-1 px-2.5 py-1.5 text-xs rounded-lg border border-indigo-300 dark:border-indigo-600 bg-white dark:bg-gray-700 focus:outline-none focus:ring-2 focus:ring-indigo-400"
                                  autoFocus
                                />
                                <button
                                  onClick={() => handleSaveNote(item.id)}
                                  className="px-2.5 py-1.5 text-xs bg-indigo-500 text-white rounded-lg hover:bg-indigo-600 font-medium"
                                >
                                  Save
                                </button>
                                <button
                                  onClick={() => setEditingNoteId(null)}
                                  className="px-2 py-1.5 text-xs bg-gray-100 dark:bg-gray-700 rounded-lg hover:bg-gray-200"
                                >
                                  ✕
                                </button>
                              </div>
                            )}
                          </div>
                        )}
                      </Draggable>
                    ))
                  )}
                </div>
              )}
            </Droppable>
          </DragDropContext>

          {/* Add More Items Section */}
          <div className="pb-4">
            <button
              onClick={() => setShowAddItems(!showAddItems)}
              className="w-full flex items-center justify-between p-3 bg-indigo-50 dark:bg-indigo-900/30 rounded-xl border-2 border-dashed border-indigo-300 dark:border-indigo-700 text-indigo-600 dark:text-indigo-400 touch-manipulation"
            >
              <div className="flex items-center gap-2">
                <Plus className="w-5 h-5" />
                <span className="font-medium">Add More Items</span>
              </div>
              {showAddItems ? (
                <ChevronUp className="w-5 h-5" />
              ) : (
                <ChevronDown className="w-5 h-5" />
              )}
            </button>

            {showAddItems && menuItems.length > 0 && (
              <div className="mt-3 p-3 bg-gray-50 dark:bg-gray-800 rounded-xl border border-gray-200 dark:border-gray-700">
                {/* Search Input */}
                <div className="relative mb-3">
                  <Search className="absolute left-3 top-1/2 -translate-y-1/2 w-4 h-4 text-gray-400" />
                  <Input
                    type="text"
                    placeholder="Search menu items..."
                    value={searchQuery}
                    onChange={(e) => setSearchQuery(e.target.value)}
                    className="pl-10 h-10 rounded-lg"
                    autoFocus
                  />
                </div>

                {/* Menu Items Grid */}
                <div className="grid grid-cols-2 gap-2 max-h-[55vh] overflow-y-auto">
                  {filteredMenuItems.map((item) => (
                    <button
                      key={item.id}
                      onClick={() => handleAddItem(item)}
                      className="p-2 bg-white dark:bg-gray-700 rounded-lg border border-gray-200 dark:border-gray-600 text-left hover:border-indigo-400 dark:hover:border-indigo-500 transition-colors touch-manipulation active:scale-95"
                    >
                      <div className="font-medium text-sm text-gray-800 dark:text-gray-200 truncate">
                        {item.name}
                      </div>
                      <CurrencyDisplay
                        amount={item.price}
                        showTooltip={false}
                        className="text-xs text-indigo-600 dark:text-indigo-400"
                      />
                    </button>
                  ))}
                </div>

                {filteredMenuItems.length === 0 && (
                  <p className="text-center py-4 text-gray-500 text-sm">
                    No items found
                  </p>
                )}

                {/* Custom Item Button */}
                <button
                  onClick={onAddCustomItem}
                  className="w-full mt-3 flex items-center justify-center gap-2 py-2 px-4 border-2 border-dashed border-gray-300 dark:border-gray-600 rounded-xl text-gray-600 dark:text-gray-400 hover:border-indigo-400 hover:text-indigo-600 transition-colors touch-manipulation"
                >
                  <PackagePlus className="w-4 h-4" />
                  <span className="text-sm font-medium">Add Custom Item</span>
                </button>
              </div>
            )}

            {showAddItems && menuItems.length === 0 && (
              <div className="mt-3 p-3 bg-gray-50 dark:bg-gray-800 rounded-xl text-center">
                <p className="text-gray-500 text-sm mb-2">
                  Menu items loading...
                </p>
                <button
                  onClick={onAddCustomItem}
                  className="flex items-center justify-center gap-2 py-2 px-4 mx-auto border-2 border-dashed border-gray-300 dark:border-gray-600 rounded-xl text-gray-600 dark:text-gray-400 touch-manipulation"
                >
                  <PackagePlus className="w-4 h-4" />
                  <span className="text-sm font-medium">Add Custom Item</span>
                </button>
              </div>
            )}
          </div>
        </div>

        {/* Fixed Footer - Totals & Actions (docked to bottom with safe-area padding) */}
        <div
          className="flex-shrink-0 border-t border-gray-200 dark:border-gray-700 bg-white dark:bg-gray-900 px-4 pt-3 space-y-2.5 max-h-[55vh] overflow-y-auto"
          style={{ paddingBottom: 'calc(5.25rem + env(safe-area-inset-bottom, 0px))' }}
        >
          {/* Calculations */}
          <div className="flex items-center justify-between">
            <span className="text-sm font-semibold text-gray-600 dark:text-gray-300">
              {mode === "nc" ? "Non-Chargeable Total:" : "Total:"}
            </span>
            {mode === "nc" ? (
              <div className="flex items-center gap-2">
                <span className="line-through opacity-50 text-base">
                  <CurrencyDisplay amount={total} showTooltip={false} />
                </span>
                <span className="text-purple-600 dark:text-purple-400 font-bold text-xl">
                  <CurrencyDisplay amount={0} showTooltip={false} />
                </span>
              </div>
            ) : (
              <CurrencyDisplay amount={total} showTooltip={false} className="text-2xl font-black text-gray-900 dark:text-gray-100" />
            )}
          </div>

          {/* NC Reason Selector - Only shown in NC mode — before action buttons */}
          {mode === "nc" && (
            <div className="space-y-1.5">
              <label className="text-xs font-medium text-gray-700 dark:text-gray-300">
                Non-Chargeable Reason <span className="text-red-500">*</span>
              </label>
              <Select value={ncReason} onValueChange={onNcReasonChange}>
                <SelectTrigger className="w-full h-9 text-sm">
                  <SelectValue placeholder="Select reason for non-chargeable order" />
                </SelectTrigger>
                <SelectContent>
                  {NC_REASON_OPTIONS.map((option) => (
                    <SelectItem key={option.value} value={option.value}>
                      {option.label}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
          )}

          {/* Action Buttons */}
          <div className="grid grid-cols-2 gap-2">
            <Button
              onClick={() => {
                onSendToKitchen();
                onClose();
              }}
              disabled={items.length === 0 || isLoading}
              className="bg-gradient-to-r from-orange-500 to-amber-500 hover:from-orange-600 hover:to-amber-600 text-white font-semibold py-2.5 rounded-xl shadow-md shadow-orange-500/25 touch-manipulation text-sm"
            >
              Send to Kitchen
            </Button>
            <Button
              onClick={() => {
                onHoldOrder();
                onClose();
              }}
              disabled={items.length === 0 || isLoading}
              variant="outline"
              className="border-2 border-amber-400 text-amber-600 dark:text-amber-400 hover:bg-amber-50 dark:hover:bg-amber-900/20 font-semibold py-2.5 rounded-xl touch-manipulation text-sm"
            >
              Hold Order
            </Button>
          </div>

          <Button
            onClick={() => {
              onProceedToPayment();
              onClose();
            }}
            disabled={
              items.length === 0 ||
              isLoading ||
              (mode === "nc" && !ncReason) ||
              ((mode === "takeaway" || mode === "delivery" || mode === "nc") &&
                !customerName?.trim())
            }
            className="w-full bg-gradient-to-r from-emerald-500 to-teal-500 hover:from-emerald-600 hover:to-teal-600 text-white font-bold py-3.5 rounded-xl shadow-lg shadow-emerald-500/25 text-base touch-manipulation flex items-center justify-center gap-2"
          >
            <span>💳 Proceed to Payment</span>
          </Button>

          <button
            onClick={onClearOrder}
            disabled={items.length === 0 || isLoading}
            className="w-full text-center text-xs text-gray-400 hover:text-red-500 dark:hover:text-red-400 py-0.5 transition-colors disabled:opacity-50"
          >
            Clear Order
          </button>
        </div>
      </div>
    </>
  );
};

// Floating Cart Button for Mobile
interface QSRCartFABProps {
  itemCount: number;
  total: number;
  onClick: () => void;
}

export const QSRCartFAB: React.FC<QSRCartFABProps> = ({
  itemCount,
  total,
  onClick,
}) => {
  if (itemCount === 0) return null;

  return (
    <button
      onClick={onClick}
      className={cn(
        "fixed bottom-[4.5rem] left-4 right-4 z-30 md:hidden",
        "bg-gradient-to-r from-indigo-500 to-purple-600 text-white",
        "rounded-2xl shadow-2xl shadow-indigo-500/30",
        "flex items-center justify-between p-4",
        "transition-all duration-300 active:scale-95",
      )}
    >
      <div className="flex items-center gap-3">
        <div className="relative">
          <ShoppingCart className="w-6 h-6" />
          <span className="absolute -top-2 -right-2 w-5 h-5 bg-white text-indigo-600 text-xs font-bold rounded-full flex items-center justify-center">
            {itemCount}
          </span>
        </div>
        <span className="font-medium">
          {itemCount} item{itemCount !== 1 ? "s" : ""}
        </span>
      </div>
      <div className="flex items-center gap-2">
        <CurrencyDisplay
          amount={total}
          showTooltip={false}
          className="text-white font-bold text-lg"
        />
        <ChevronUp className="w-5 h-5" />
      </div>
    </button>
  );
};
