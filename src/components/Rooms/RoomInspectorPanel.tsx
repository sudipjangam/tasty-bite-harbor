import React from "react";
import { Link } from "react-router-dom";
import { Button } from "@/components/ui/button";
import {
  X,
  Users,
  Phone,
  MessageCircle,
  Mail,
  ShoppingBag,
  LogOut,
  LogIn,
  CalendarCheck,
  Edit3,
  QrCode,
  Sparkles,
  Wrench,
  CheckCircle2,
  BedDouble,
  Clock,
  Receipt,
  Gift,
} from "lucide-react";
import { cn } from "@/lib/utils";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import type { Room, RoomFoodOrder, RoomReservationSummary } from "@/types/rooms";

interface RoomInspectorPanelProps {
  room: Room;
  activeReservation?: RoomReservationSummary | null;
  foodOrders?: RoomFoodOrder[];
  onClose: () => void;
  onEdit: (room: Room) => void;
  onReserve: (room: Room) => void;
  onCheckIn: (room: Room) => void;
  onFoodOrder: (room: Room) => void;
  onCheckout: (roomId: string) => void;
  onUpdateStatus: (room: Room, status: string) => Promise<void>;
  onOpenQrTab?: () => void;
}

const calcStayNights = (startIso: string, endIso: string) => {
  const s = new Date(startIso);
  const e = new Date(endIso);
  const startDay = Date.UTC(s.getFullYear(), s.getMonth(), s.getDate());
  const endDay = Date.UTC(e.getFullYear(), e.getMonth(), e.getDate());
  return Math.max(1, Math.round((endDay - startDay) / 86400000));
};

const getInitials = (name: string) => {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return "G";
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
  return `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase();
};

const formatDate = (iso: string) =>
  new Date(iso).toLocaleDateString("en-IN", { day: "numeric", month: "short", year: "numeric" });

const formatWaUrl = (phone?: string | null, guestName?: string, roomName?: string) => {
  if (!phone) return null;
  const digits = phone.replace(/\D/g, "");
  if (digits.length < 10) return null;
  const full = digits.length === 10 ? `91${digits}` : digits;
  const msg = encodeURIComponent(
    `Namaste ${guestName || "Guest"}, greetings from front desk regarding ${roomName || "your room"}.`,
  );
  return `https://wa.me/${full}?text=${msg}`;
};

const formatItemsPreview = (items: any): string => {
  if (!Array.isArray(items) || items.length === 0) return "Room food order";
  return items
    .map((item) => {
      if (typeof item === "string") return item;
      const qty = Number(item?.quantity || 1);
      const name = item?.name || "Item";
      return `${qty}× ${name}`;
    })
    .join(", ");
};

const RoomInspectorPanel: React.FC<RoomInspectorPanelProps> = ({
  room,
  activeReservation,
  foodOrders = [],
  onClose,
  onEdit,
  onReserve,
  onCheckIn,
  onFoodOrder,
  onCheckout,
  onUpdateStatus,
  onOpenQrTab,
}) => {
  const { symbol: currencySymbol } = useCurrencyContext();
  const status = (room.status || "available").toLowerCase();
  const isOccupied = status === "occupied";
  const nights =
    activeReservation && isOccupied
      ? calcStayNights(activeReservation.start_time, activeReservation.end_time)
      : 1;
  const roomSubtotal = (Number(room.price) || 0) * nights;
  const foodSubtotal = foodOrders.reduce((s, o) => s + (Number(o.total) || 0), 0);
  const totalDue = roomSubtotal + foodSubtotal;
  const waUrl = formatWaUrl(
    activeReservation?.customer_phone,
    activeReservation?.customer_name,
    room.name,
  );

  const quickStatuses = [
    { key: "available", label: "Ready", icon: CheckCircle2, active: "bg-emerald-600 text-white border-emerald-600" },
    { key: "cleaning", label: "Cleaning", icon: Sparkles, active: "bg-amber-500 text-white border-amber-500" },
    { key: "maintenance", label: "Maint.", icon: Wrench, active: "bg-rose-600 text-white border-rose-600" },
  ];

  return (
    <aside className="rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 shadow-lg overflow-hidden flex flex-col">
      {/* Swadeshi Navy Inspector Header */}
      <div
        className="p-4 text-white relative"
        style={{
          background: "linear-gradient(135deg, #0f2547 0%, #1e3a8a 65%, #1d4ed8 100%)",
          color: "#ffffff",
        }}
      >
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0">
            <div className="flex items-center gap-2">
              <span className="inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-white/15 text-[10px] font-extrabold uppercase tracking-wider text-white">
                <BedDouble className="h-3 w-3" />
                Live Inspector
              </span>
              <span
                className={cn(
                  "px-2 py-0.5 rounded-full text-[10px] font-extrabold uppercase",
                  status === "occupied" && "bg-[#ea580c] text-white",
                  status === "available" && "bg-emerald-500 text-white",
                  status === "cleaning" && "bg-amber-400 text-slate-900",
                  status === "maintenance" && "bg-rose-500 text-white",
                )}
              >
                {status === "available" ? "Ready" : status}
              </span>
            </div>
            <h2 className="text-lg font-extrabold mt-2 truncate text-white">{room.name}</h2>
            <p className="text-xs text-blue-100 flex items-center gap-2 mt-0.5">
              <span className="inline-flex items-center gap-1">
                <Users className="h-3 w-3" />
                {room.capacity} {room.capacity === 1 ? "guest" : "guests"}
              </span>
              <span>•</span>
              <span className="font-bold text-white tabular-nums">
                {currencySymbol}
                {Number(room.price || 0).toLocaleString("en-IN")} / night
              </span>
            </p>
          </div>
          <Button
            variant="ghost"
            size="icon"
            onClick={onClose}
            aria-label="Close inspector"
            className="h-8 w-8 rounded-xl text-white/80 hover:text-white hover:bg-white/15 shrink-0"
          >
            <X className="h-4 w-4" />
          </Button>
        </div>
      </div>

      {/* Inspector Body */}
      <div className="p-4 space-y-4 overflow-y-auto max-h-[680px]">
        {/* Quick Status Control */}
        <div>
          <p className="text-[10px] font-extrabold uppercase tracking-wider text-slate-500 dark:text-slate-400 mb-2">
            Room Status
          </p>
          {isOccupied ? (
            <div className="rounded-xl bg-blue-50 dark:bg-blue-950/30 border border-blue-200 dark:border-blue-800/60 px-3 py-2 text-xs text-[#1e3a8a] dark:text-blue-200 font-medium">
              Occupied stay active. Complete <strong>Checkout</strong> to release room to Cleaning/Ready.
            </div>
          ) : (
            <div className="grid grid-cols-3 gap-1.5">
              {quickStatuses.map((s) => {
                const Icon = s.icon;
                const active = status === s.key;
                return (
                  <button
                    key={s.key}
                    type="button"
                    onClick={() => {
                      if (!active) onUpdateStatus(room, s.key);
                    }}
                    className={cn(
                      "flex items-center justify-center gap-1 py-2 px-2 rounded-xl border text-[11px] font-bold transition-all",
                      active
                        ? s.active
                        : "bg-slate-50 dark:bg-slate-800/60 border-slate-200 dark:border-slate-700 text-slate-600 dark:text-slate-300 hover:bg-slate-100 dark:hover:bg-slate-800",
                    )}
                  >
                    <Icon className="h-3.5 w-3.5" />
                    {s.label}
                  </button>
                );
              })}
            </div>
          )}
        </div>

        {/* Guest Card (occupied or upcoming confirmed booking) */}
        {activeReservation && (
          <div className="rounded-xl border border-slate-200 dark:border-slate-800 bg-slate-50/70 dark:bg-slate-800/40 p-3 space-y-2.5">
            <div className="flex items-center justify-between gap-2">
              <div className="flex items-center gap-2.5 min-w-0">
                <div className="w-9 h-9 rounded-full bg-gradient-to-br from-[#ea580c] to-[#f97316] text-white text-xs font-extrabold flex items-center justify-center shrink-0">
                  {getInitials(activeReservation.customer_name)}
                </div>
                <div className="min-w-0">
                  <p className="text-[10px] font-extrabold uppercase tracking-wider text-slate-400">
                    {isOccupied ? "Current Guest" : "Upcoming Reservation"}
                  </p>
                  <p className="text-sm font-bold text-slate-900 dark:text-white truncate">
                    {activeReservation.customer_name}
                  </p>
                </div>
              </div>
              {activeReservation.special_occasion && (
                <span className="shrink-0 inline-flex items-center gap-1 px-2 py-0.5 rounded-full bg-orange-100 dark:bg-orange-950/50 text-[#c2410c] dark:text-orange-300 text-[10px] font-bold">
                  <Gift className="h-3 w-3" />
                  {activeReservation.special_occasion}
                </span>
              )}
            </div>

            <div className="grid grid-cols-2 gap-2 text-[11px] bg-white dark:bg-slate-900 rounded-lg p-2 border border-slate-200/70 dark:border-slate-700/70">
              <div>
                <p className="text-slate-400 font-semibold">Check-In</p>
                <p className="font-bold text-slate-800 dark:text-slate-100">
                  {formatDate(activeReservation.start_time)}
                </p>
              </div>
              <div>
                <p className="text-slate-400 font-semibold">Check-Out ({nights}N)</p>
                <p className="font-bold text-slate-800 dark:text-slate-100">
                  {formatDate(activeReservation.end_time)}
                </p>
              </div>
            </div>

            {(activeReservation.customer_phone || activeReservation.customer_email) && (
              <div className="flex flex-wrap items-center gap-1.5">
                {activeReservation.customer_phone && (
                  <a
                    href={`tel:${activeReservation.customer_phone}`}
                    className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-700 text-[11px] font-bold text-[#0f2547] dark:text-slate-200 hover:bg-slate-100"
                  >
                    <Phone className="h-3 w-3 text-[#1e3a8a]" />
                    Call
                  </a>
                )}
                {waUrl && (
                  <a
                    href={waUrl}
                    target="_blank"
                    rel="noreferrer"
                    className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-emerald-600 text-white text-[11px] font-bold hover:bg-emerald-700"
                  >
                    <MessageCircle className="h-3 w-3" />
                    WhatsApp
                  </a>
                )}
                {activeReservation.customer_email && (
                  <a
                    href={`mailto:${activeReservation.customer_email}`}
                    className="inline-flex items-center gap-1 px-2.5 py-1 rounded-lg bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-700 text-[11px] font-bold text-slate-700 dark:text-slate-200 hover:bg-slate-100"
                  >
                    <Mail className="h-3 w-3" />
                    Email
                  </a>
                )}
              </div>
            )}

            {activeReservation.notes && (
              <p className="text-[11px] text-amber-800 dark:text-amber-300 bg-amber-50 dark:bg-amber-950/30 border border-amber-200/70 dark:border-amber-800/50 rounded-lg px-2.5 py-1.5">
                {activeReservation.notes}
              </p>
            )}
          </div>
        )}

        {/* Live Folio Breakdown */}
        {isOccupied && (
          <div className="space-y-2.5">
            <div className="flex items-center justify-between">
              <p className="text-[10px] font-extrabold uppercase tracking-wider text-slate-500 dark:text-slate-400 flex items-center gap-1">
                <Receipt className="h-3 w-3" />
                Live Room Folio
              </p>
              <span className="text-xs font-extrabold text-[#0f2547] dark:text-white tabular-nums">
                {currencySymbol}
                {totalDue.toLocaleString("en-IN")}
              </span>
            </div>

            <div className="rounded-xl border border-slate-200 dark:border-slate-800 divide-y divide-slate-100 dark:divide-slate-800 text-xs">
              <div className="p-2.5 flex items-center justify-between">
                <span className="text-slate-600 dark:text-slate-300">
                  Room Tariff ({nights}N × {currencySymbol}
                  {Number(room.price || 0).toLocaleString("en-IN")})
                </span>
                <span className="font-bold tabular-nums text-slate-900 dark:text-white">
                  {currencySymbol}
                  {roomSubtotal.toLocaleString("en-IN")}
                </span>
              </div>

              {foodOrders.length === 0 ? (
                <div className="p-2.5 text-[11px] text-slate-400 flex items-center justify-between">
                  <span>No pending food orders</span>
                  <button
                    type="button"
                    onClick={() => onFoodOrder(room)}
                    className="font-bold text-[#ea580c] hover:underline"
                  >
                    + Add Order
                  </button>
                </div>
              ) : (
                foodOrders.map((order) => (
                  <div key={order.id} className="p-2.5 flex items-start justify-between gap-2">
                    <div className="min-w-0">
                      <p className="font-semibold text-slate-800 dark:text-slate-200 truncate">
                        {formatItemsPreview(order.items)}
                      </p>
                      <p className="text-[10px] text-slate-400 flex items-center gap-1 mt-0.5 capitalize">
                        <Clock className="h-2.5 w-2.5" />
                        {order.status}
                        {order.created_at && (
                          <>
                            {" · "}
                            {new Date(order.created_at).toLocaleTimeString("en-IN", {
                              hour: "2-digit",
                              minute: "2-digit",
                            })}
                          </>
                        )}
                      </p>
                    </div>
                    <span className="font-bold tabular-nums text-[#c2410c] dark:text-orange-300 shrink-0">
                      {currencySymbol}
                      {Number(order.total || 0).toLocaleString("en-IN")}
                    </span>
                  </div>
                ))
              )}

              <div className="p-2.5 bg-slate-50 dark:bg-slate-800/60 flex items-center justify-between font-extrabold">
                <span className="text-[#0f2547] dark:text-white">Est. Subtotal</span>
                <span className="text-sm text-[#0f2547] dark:text-white tabular-nums">
                  {currencySymbol}
                  {totalDue.toLocaleString("en-IN")}
                </span>
              </div>
            </div>
            <p className="text-[10px] text-slate-400">
              Add Safari, Spa, Laundry, promo codes &amp; discounts at Checkout.
            </p>
          </div>
        )}

        {/* Primary Action Buttons */}
        <div className="space-y-2 pt-1">
          {isOccupied ? (
            <div className="grid grid-cols-2 gap-2">
              <Button
                onClick={() => onFoodOrder(room)}
                className="rounded-xl font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
              >
                <ShoppingBag className="h-4 w-4 mr-1.5" />
                Food Order
              </Button>
              <Button
                onClick={() => onCheckout(room.id)}
                className="rounded-xl font-bold bg-[#059669] hover:bg-[#047857] text-white"
              >
                <LogOut className="h-4 w-4 mr-1.5" />
                Checkout
              </Button>
            </div>
          ) : status === "available" ? (
            <div className="grid grid-cols-2 gap-2">
              <Button
                onClick={() => onCheckIn(room)}
                className="rounded-xl font-bold bg-[#059669] hover:bg-[#047857] text-white"
              >
                <LogIn className="h-4 w-4 mr-1.5" />
                Check In
              </Button>
              <Button
                variant="outline"
                onClick={() => onReserve(room)}
                className="rounded-xl font-bold border-blue-200 text-[#1e3a8a] hover:bg-blue-50 dark:border-blue-800 dark:text-blue-300"
              >
                <CalendarCheck className="h-4 w-4 mr-1.5" />
                Reserve
              </Button>
            </div>
          ) : status === "cleaning" ? (
            <div className="grid grid-cols-2 gap-2">
              <Button
                onClick={() => onUpdateStatus(room, "available")}
                className="rounded-xl font-bold bg-[#059669] hover:bg-[#047857] text-white"
              >
                <CheckCircle2 className="h-4 w-4 mr-1.5" />
                Mark Ready
              </Button>
              <Button variant="outline" asChild className="rounded-xl font-bold">
                <Link to="/housekeeping">Housekeeping</Link>
              </Button>
            </div>
          ) : (
            <Button
              onClick={() => onUpdateStatus(room, "available")}
              className="w-full rounded-xl font-bold bg-[#059669] hover:bg-[#047857] text-white"
            >
              <CheckCircle2 className="h-4 w-4 mr-1.5" />
              Restore to Ready
            </Button>
          )}

          <div className="grid grid-cols-2 gap-2">
            <Button
              variant="outline"
              size="sm"
              onClick={() => onEdit(room)}
              className="rounded-xl font-semibold text-xs"
            >
              <Edit3 className="h-3.5 w-3.5 mr-1.5" />
              Edit Room
            </Button>
            {onOpenQrTab && (
              <Button
                variant="outline"
                size="sm"
                onClick={onOpenQrTab}
                className="rounded-xl font-semibold text-xs"
              >
                <QrCode className="h-3.5 w-3.5 mr-1.5" />
                QR Stand
              </Button>
            )}
          </div>
        </div>
      </div>
    </aside>
  );
};

export default RoomInspectorPanel;
