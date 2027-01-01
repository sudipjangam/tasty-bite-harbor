import { useState, useEffect } from "react";
import { formatDistanceToNow, differenceInMinutes } from "date-fns";
import { DragDropContext, Droppable, Draggable, DropResult } from "@hello-pangea/dnd";
import {
  Check,
  ChevronRight,
  Clock,
  Play,
  CheckCircle2,
  Timer,
  Star,
  Zap,
  AlertTriangle,
  Archive,
  ChevronDown,
  ChevronUp,
  GripVertical,
} from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import type { KitchenOrder } from "./KitchenDisplay";

interface OrderTicketProps {
  order: KitchenOrder;
  onStatusUpdate: (orderId: string, status: KitchenOrder["status"]) => void;
  onBumpOrder: (orderId: string) => void;
  onItemComplete: (
    orderId: string,
    itemIndex: number,
    completed: boolean,
  ) => void;
  onPriorityChange?: (
    orderId: string,
    priority: KitchenOrder["priority"],
  ) => void;
  onUpdateItems?: (
    orderId: string,
    items: any[],
    completionStatus: boolean[],
  ) => void;
  isLate: boolean;
  isCompact?: boolean;
  isExpanded?: boolean;
  onToggleExpand?: (orderId: string) => void;
}

const OrderTicket = ({
  order,
  onStatusUpdate,
  onBumpOrder,
  onItemComplete,
  onPriorityChange,
  onUpdateItems,
  isLate,
  isCompact = false,
  isExpanded = true,
  onToggleExpand,
}: OrderTicketProps) => {
  // Use persisted completion status from database
  const completedItems = new Set(
    (order.item_completion_status || [])
      .map((completed, idx) => (completed ? idx : -1))
      .filter((idx) => idx !== -1),
  );

  const handleDragEnd = (result: DropResult) => {
    if (!result.destination || !onUpdateItems) return;

    const sourceIndex = result.source.index;
    const destinationIndex = result.destination.index;

    if (sourceIndex === destinationIndex) return;

    // Create copies of the arrays
    const newItems = Array.from(order.items);
    const newCompletionStatus = Array.from(order.item_completion_status || new Array(order.items.length).fill(false));

    // Reorder items
    const [reorderedItem] = newItems.splice(sourceIndex, 1);
    newItems.splice(destinationIndex, 0, reorderedItem);

    // Reorder completion status to match
    const [reorderedStatus] = newCompletionStatus.splice(sourceIndex, 1);
    newCompletionStatus.splice(destinationIndex, 0, reorderedStatus);

    onUpdateItems(order.id, newItems, newCompletionStatus);
  };

  // Live ticking timer for precise second-by-second aging
  const [now, setNow] = useState<Date>(() => new Date());
  useEffect(() => {
    const timer = setInterval(() => setNow(new Date()), 1000);
    return () => clearInterval(timer);
  }, []);

  const createdTime = new Date(order.created_at).getTime();
  const elapsedSeconds = Math.max(0, Math.floor((now.getTime() - createdTime) / 1000));
  const elapsedMinutes = Math.floor(elapsedSeconds / 60);
  const remainingSeconds = elapsedSeconds % 60;
  const formattedTimer = `${String(elapsedMinutes).padStart(2, "0")}:${String(remainingSeconds).padStart(2, "0")}`;

  const isCriticalAging = order.status !== "ready" && elapsedMinutes >= 20;
  const isWarningAging = order.status !== "ready" && elapsedMinutes >= 10 && elapsedMinutes < 20;
  const isFreshAging = order.status !== "ready" && elapsedMinutes < 10;

  const orderAge = formatDistanceToNow(new Date(order.created_at), {
    addSuffix: true,
  });
  const minutesSinceCreation = differenceInMinutes(
    now,
    new Date(order.created_at),
  );

  const handleCompleteAll = (e: React.MouseEvent) => {
    e.stopPropagation();
    if (!order.items || order.items.length === 0) return;
    if (onUpdateItems) {
      const allTrue = new Array(order.items.length).fill(true);
      onUpdateItems(order.id, order.items, allTrue);
    } else {
      order.items.forEach((_, idx) => {
        if (!completedItems.has(idx)) {
          onItemComplete(order.id, idx, true);
        }
      });
    }
  };

  const getNextStatus = (): KitchenOrder["status"] => {
    switch (order.status) {
      case "new":
        return "preparing";
      case "preparing":
        return "ready";
      default:
        return "ready";
    }
  };

  const getStatusStyles = () => {
    switch (order.status) {
      case "new":
        return {
          border: isCriticalAging
            ? "border-l-4 border-rose-600"
            : isWarningAging
              ? "border-l-4 border-amber-500"
              : "border-l-4 border-emerald-500",
          statusBadge: isCriticalAging
            ? "bg-gradient-to-r from-rose-600 to-red-600 text-white"
            : isWarningAging
              ? "bg-gradient-to-r from-amber-500 to-orange-500 text-white"
              : "bg-gradient-to-r from-emerald-500 to-teal-600 text-white",
          button:
            "bg-gradient-to-r from-[#0f2547] to-[#1d4ed8] hover:from-[#0b1b36] hover:to-[#1e3a8a] text-white",
          icon: <Play className="w-4 h-4" />,
        };
      case "preparing":
        return {
          border: isCriticalAging
            ? "border-l-4 border-rose-600"
            : isWarningAging
              ? "border-l-4 border-amber-500"
              : "border-l-4 border-[#1d4ed8]",
          statusBadge: isCriticalAging
            ? "bg-gradient-to-r from-rose-600 to-red-600 text-white"
            : isWarningAging
              ? "bg-gradient-to-r from-amber-500 to-orange-500 text-white"
              : "bg-gradient-to-r from-[#0f2547] to-[#1d4ed8] text-white",
          button:
            "bg-gradient-to-r from-emerald-600 to-emerald-700 hover:from-emerald-700 hover:to-emerald-800 text-white",
          icon: <CheckCircle2 className="w-4 h-4" />,
        };
      case "ready":
        return {
          border: "border-l-4 border-emerald-600",
          statusBadge:
            "bg-gradient-to-r from-emerald-600 to-emerald-700 text-white",
          button:
            "bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white",
          icon: <Archive className="w-4 h-4" />,
        };
      default:
        return {
          border: "border-l-4 border-gray-500",
          statusBadge: "bg-gray-500 text-white",
          button: "bg-gray-300 text-gray-500",
          icon: <Clock className="w-4 h-4" />,
        };
    }
  };

  const toggleItemComplete = (index: number) => {
    const newCompleted = !completedItems.has(index);
    onItemComplete(order.id, index, newCompleted);
  };

  const getPriorityBadge = () => {
    switch (order.priority) {
      case "vip":
        return (
          <Badge className="bg-gradient-to-r from-yellow-400 to-amber-500 text-black font-bold shadow-lg animate-pulse">
            <Star className="w-3 h-3 mr-1 fill-current" />
            VIP
          </Badge>
        );
      case "rush":
        return (
          <Badge className="bg-gradient-to-r from-red-500 to-rose-600 text-white font-bold shadow-lg">
            <Zap className="w-3 h-3 mr-1" />
            RUSH
          </Badge>
        );
      default:
        return null;
    }
  };

  const getOrderTypeBadge = () => {
    if (!order.order_type || order.order_type === "dine_in") return null;

    const typeLabels = {
      takeaway: "Takeaway",
      delivery: "Delivery",
      room_service: "Room Service",
    };

    return (
      <Badge
        variant="outline"
        className="text-xs dark:border-gray-600 dark:text-gray-300"
      >
        {typeLabels[order.order_type]}
      </Badge>
    );
  };

  const styles = getStatusStyles();
  const completionPercentage =
    order.items.length > 0
      ? (completedItems.size / order.items.length) * 100
      : 0;

  return (
    <Card
      className={`${styles.border} ${
        isCriticalAging
          ? "ring-2 ring-rose-500 animate-[pulse_2s_cubic-bezier(0.4,0,0.6,1)_infinite] bg-rose-50/70 dark:bg-rose-950/40 shadow-rose-500/25 shadow-xl"
          : isWarningAging
            ? "ring-1 ring-amber-400 bg-amber-50/40 dark:bg-amber-950/20 shadow-amber-500/10 shadow-lg"
            : "bg-white/90 dark:bg-gray-800/90"
      } hover:shadow-xl transition-all duration-300 hover:-translate-y-1 backdrop-blur-sm border border-gray-200/50 dark:border-gray-700/50 rounded-2xl overflow-hidden`}
    >
      <div className="p-4 sm:p-5">
        {/* Order Header */}
        <div className="flex justify-between items-start mb-4">
          <div className="flex-1">
            <div className="flex items-center gap-2 flex-wrap mb-2">
              {getPriorityBadge()}
              {isCriticalAging ? (
                <Badge className="bg-gradient-to-r from-rose-600 to-red-600 text-white font-extrabold shadow-md animate-bounce flex items-center gap-1">
                  <AlertTriangle className="w-3.5 h-3.5" />
                  🔥 DELAYED ({formattedTimer})
                </Badge>
              ) : isWarningAging ? (
                <Badge className="bg-gradient-to-r from-amber-500 to-orange-500 text-white font-bold shadow flex items-center gap-1">
                  <Timer className="w-3 h-3" />
                  ⚠️ WARNING ({formattedTimer})
                </Badge>
              ) : (
                <Badge variant="outline" className="bg-emerald-500/10 text-emerald-700 dark:text-emerald-300 border-emerald-500/30 font-semibold flex items-center gap-1">
                  <Timer className="w-3 h-3 text-emerald-600" />
                  {formattedTimer}
                </Badge>
              )}
              {order.items.some((item: any) => item.is_addition) && (
                <Badge className="bg-gradient-to-r from-amber-500 to-yellow-500 text-black font-bold border border-amber-600 shadow-md">
                  📎 MODIFIED
                </Badge>
              )}
              <div
                className={`px-3 py-1 rounded-full text-sm font-semibold ${styles.statusBadge} shadow-lg`}
              >
                {order.status.toUpperCase()}
              </div>
              {getOrderTypeBadge()}
              {order.station && (
                <Badge
                  variant="secondary"
                  className="text-xs dark:bg-gray-700 dark:text-gray-200"
                >
                  📍 {order.station}
                </Badge>
              )}
            </div>

            <h3 className="text-xl font-bold text-gray-800 dark:text-gray-100">
              {order.source}
            </h3>

            {/* Customer & Server Info */}
            {(order.customer_name || order.server_name) && (
              <div className="text-sm text-gray-600 dark:text-gray-400 mt-1">
                {order.customer_name && (
                  <span>Customer: {order.customer_name}</span>
                )}
                {order.customer_name && order.server_name && (
                  <span className="mx-2">•</span>
                )}
                {order.server_name && <span>Server: {order.server_name}</span>}
              </div>
            )}

            <div className="flex flex-wrap items-center text-xs text-slate-500 dark:text-slate-400 gap-x-3 gap-y-1.5 mt-2">
              <div
                className={`flex items-center gap-1 whitespace-nowrap ${
                  isCriticalAging
                    ? "text-rose-600 dark:text-rose-400 font-bold"
                    : isWarningAging
                      ? "text-amber-600 dark:text-amber-400 font-semibold"
                      : "text-slate-500 dark:text-slate-400"
                }`}
              >
                <Timer className="w-3.5 h-3.5 shrink-0" />
                <span>{orderAge}</span>
              </div>
              <div className="flex items-center gap-2 whitespace-nowrap">
                <span className="font-semibold tabular-nums">
                  {completedItems.size}/{order.items.length} items
                </span>
                {order.items.length > 0 && completedItems.size < order.items.length && (
                  <Button
                    type="button"
                    variant="ghost"
                    size="sm"
                    onClick={handleCompleteAll}
                    className="h-6 px-2 text-[11px] font-bold text-emerald-700 dark:text-emerald-300 hover:text-emerald-800 hover:bg-emerald-50 dark:hover:bg-emerald-950/40 rounded-md border border-emerald-300 dark:border-emerald-700"
                    title="Mark all items completed"
                  >
                    <Check className="w-3 h-3 mr-1" />
                    All Done
                  </Button>
                )}
              </div>
            </div>

            {/* Progress Bar */}
            <div className="mt-3 bg-gray-200 dark:bg-gray-700 rounded-full h-2">
              <div
                className={`h-2 rounded-full transition-all duration-500 ease-out ${
                  completionPercentage === 100
                    ? "bg-gradient-to-r from-green-400 to-green-500"
                    : "bg-gradient-to-r from-blue-400 to-indigo-500"
                }`}
                style={{ width: `${completionPercentage}%` }}
              />
            </div>
          </div>

          <div className="flex flex-col gap-2 ml-4">
            {order.status !== "ready" ? (
              <Button
                className={`rounded-xl font-semibold px-6 py-3 shadow-lg hover:shadow-xl transform hover:-translate-y-0.5 transition-all duration-300 ${styles.button}`}
                onClick={() => onStatusUpdate(order.id, getNextStatus())}
              >
                <div className="flex items-center gap-2">
                  {styles.icon}
                  {order.status === "new" ? "Start" : "Ready"}
                </div>
              </Button>
            ) : (
              <Button
                className={`rounded-xl font-semibold px-6 py-3 shadow-lg hover:shadow-xl transform hover:-translate-y-0.5 transition-all duration-300 ${styles.button}`}
                onClick={() => onBumpOrder(order.id)}
              >
                <div className="flex items-center gap-2">
                  <Archive className="w-4 h-4" />
                  Bump
                </div>
              </Button>
            )}

            {/* Priority Selector */}
            {onPriorityChange && (
              <Select
                value={order.priority}
                onValueChange={(value) =>
                  onPriorityChange(order.id, value as KitchenOrder["priority"])
                }
              >
                <SelectTrigger className="rounded-xl border-2 bg-white/80 dark:bg-gray-700/80">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="vip">
                    <div className="flex items-center gap-2">
                      <Star className="w-4 h-4 text-purple-600 fill-current" />
                      <span className="font-semibold">VIP</span>
                    </div>
                  </SelectItem>
                  <SelectItem value="rush">
                    <div className="flex items-center gap-2">
                      <Zap className="w-4 h-4 text-orange-600" />
                      <span className="font-semibold">RUSH</span>
                    </div>
                  </SelectItem>
                  <SelectItem value="normal">
                    <div className="flex items-center gap-2">
                      <CheckCircle2 className="w-4 h-4 text-green-600" />
                      <span>Normal</span>
                    </div>
                  </SelectItem>
                </SelectContent>
              </Select>
            )}
          </div>
        </div>

        {/* Compact mode: show expand/collapse toggle */}
        {isCompact && (
          <div className="mt-3 mb-2">
            <button
              onClick={(e) => {
                e.stopPropagation();
                onToggleExpand?.(order.id);
              }}
              className="w-full flex items-center justify-center gap-2 py-2 px-3 bg-gray-100 dark:bg-gray-700 hover:bg-gray-200 dark:hover:bg-gray-600 rounded-lg text-sm font-medium text-gray-600 dark:text-gray-300 transition-colors"
            >
              {isExpanded ? (
                <>
                  <ChevronUp className="w-4 h-4" />
                  Collapse Items
                </>
              ) : (
                <>
                  <ChevronDown className="w-4 h-4" />
                  Show {order.items.length} Items
                </>
              )}
            </button>
          </div>
        )}

        {/* Order Items - only show if expanded (or not in compact mode) */}
        {(!isCompact || isExpanded) && (
          <DragDropContext onDragEnd={handleDragEnd}>
            <Droppable droppableId={`order-${order.id}-items`}>
              {(provided) => (
                <div 
                  className="space-y-3"
                  {...provided.droppableProps}
                  ref={provided.innerRef}
                >
                  {order.items.map((item, originalIndex) => {
                    const isCompleted = completedItems.has(originalIndex);
                    const hasAllergy =
                      item.has_allergy ||
                      (item.notes &&
                        item.notes.some((note: string) =>
                          /allerg|gluten|dairy|nut|vegan|vegetarian/i.test(note),
                        ));

                    return (
                      <Draggable key={`${order.id}-item-${originalIndex}`} draggableId={`${order.id}-item-${originalIndex}`} index={originalIndex} isDragDisabled={!onUpdateItems}>
                        {(provided, snapshot) => (
                          <div
                            ref={provided.innerRef}
                            {...provided.draggableProps}
                            className={`flex items-start gap-3 p-4 rounded-xl cursor-pointer transition-all duration-200 ${
                              snapshot.isDragging ? "shadow-xl ring-2 ring-indigo-500/50 rotate-1 z-50" : ""
                            } ${
                              isCompleted
                                ? "bg-green-50 dark:bg-green-900/30 border-2 border-green-200 dark:border-green-700"
                                : hasAllergy
                                  ? "bg-red-50 dark:bg-red-900/20 hover:bg-red-100 dark:hover:bg-red-900/30 border-2 border-red-300 dark:border-red-700"
                                  : item.priority === "first"
                                    ? "bg-rose-50 dark:bg-rose-950/20 hover:bg-rose-100 dark:hover:bg-rose-950/30 border-2 border-rose-200 dark:border-rose-800"
                                    : item.priority === "last"
                                      ? "bg-blue-50 dark:bg-blue-950/20 hover:bg-blue-100 dark:hover:bg-blue-950/30 border-2 border-blue-200 dark:border-blue-800"
                                      : "bg-gray-50 dark:bg-gray-700/50 hover:bg-gray-100 dark:hover:bg-gray-700 border-2 border-transparent hover:border-gray-200 dark:hover:border-gray-600"
                            }`}
                            onClick={() => toggleItemComplete(originalIndex)}
                          >
                            {/* Drag Handle */}
                            {onUpdateItems && (
                              <div 
                                {...provided.dragHandleProps}
                                className="mt-1 cursor-grab active:cursor-grabbing opacity-40 hover:opacity-100 transition-opacity"
                                onClick={(e) => e.stopPropagation()}
                              >
                                <GripVertical className="w-5 h-5 text-gray-500" />
                              </div>
                            )}

                            <div className="flex-1 min-w-0">
                              <div
                                className={`font-semibold text-lg flex flex-wrap items-center gap-1.5 ${
                                  isCompleted
                                    ? "line-through text-gray-500 dark:text-gray-400"
                                    : "text-gray-800 dark:text-gray-100"
                                }`}
                              >
                                <span className={`px-1.5 py-0.5 rounded-md text-xs font-black tabular-nums mr-1 ${isCompleted ? "bg-emerald-600/20 text-emerald-700 dark:text-emerald-300" : "bg-[#1e3a8a] text-white"}`}>
                                  {item.quantity}×
                                </span>
                                <span>{item.name}</span>
                                {hasAllergy && !isCompleted && (
                                  <span className="text-red-500">⚠️</span>
                                )}
                                {!isCompleted && item.priority === "first" && (
                                  <Badge className="bg-rose-500 hover:bg-rose-600 text-white font-bold text-xs uppercase px-2 py-0.5 shadow-sm">
                                    🔴 First
                                  </Badge>
                                )}
                                {!isCompleted && item.priority === "last" && (
                                  <Badge className="bg-blue-500 hover:bg-blue-600 text-white font-bold text-xs uppercase px-2 py-0.5 shadow-sm">
                                    🔵 Last
                                  </Badge>
                                )}
                                {item.is_addition && (
                                  <Badge className="bg-amber-100 dark:bg-amber-950/40 text-amber-800 dark:text-amber-300 border border-amber-300 dark:border-amber-800 text-xs font-semibold px-2 py-0.5">
                                    📎 Addition {item.parent_order_number ? `#${item.parent_order_number}` : ""}
                                  </Badge>
                                )}
                              </div>
                              {item.notes && item.notes.length > 0 && (
                                <div className="mt-2 space-y-1">
                                  {item.notes.map((note: string, noteIndex: number) => {
                                    const isAllergyNote =
                                      /allerg|gluten|dairy|nut|vegan|vegetarian/i.test(
                                        note,
                                      );
                                    return (
                                      <div
                                        key={noteIndex}
                                        className={`text-sm p-2 rounded-lg ${
                                          isCompleted
                                            ? "text-gray-400 dark:text-gray-500 bg-green-100 dark:bg-green-900/50"
                                            : isAllergyNote
                                              ? "text-red-700 dark:text-red-300 bg-red-100 dark:bg-red-900/50 border border-red-300 dark:border-red-600 font-semibold"
                                              : "text-gray-600 dark:text-gray-300 bg-yellow-100 dark:bg-yellow-900/30 border border-yellow-200 dark:border-yellow-700"
                                        }`}
                                      >
                                        <span className="font-medium">
                                          {isAllergyNote ? "⚠️ ALLERGY:" : "Note:"}
                                        </span>{" "}
                                        {note}
                                      </div>
                                    );
                                  })}
                                </div>
                              )}
                            </div>

                            <div
                              className={`flex items-center justify-center w-8 h-8 rounded-full transition-all duration-200 ${
                                isCompleted
                                  ? "bg-green-500 text-white shadow-lg"
                                  : "bg-white dark:bg-gray-600 border-2 border-gray-300 dark:border-gray-500 text-gray-400 dark:text-gray-300 hover:border-green-400 dark:hover:border-green-500"
                              }`}
                            >
                              {isCompleted && <Check className="w-5 h-5" />}
                            </div>
                          </div>
                        )}
                      </Draggable>
                    );
                  })}
                  {provided.placeholder}
                </div>
              )}
            </Droppable>
          </DragDropContext>
        )}
      </div>
    </Card>
  );
};

export default OrderTicket;
