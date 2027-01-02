import React, { useState, useMemo, useEffect } from "react";
import { Link } from "react-router-dom";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { Sheet, SheetContent, SheetTitle } from "@/components/ui/sheet";
import RoomCard from "@/components/Rooms/RoomCard";
import RoomInspectorPanel from "@/components/Rooms/RoomInspectorPanel";
import RoomDialog from "@/components/Rooms/RoomDialog";
import ReservationDialog from "@/components/Rooms/ReservationDialog";
import WalkInCheckInDialog from "@/components/Rooms/WalkInCheckInDialog";
import { AvailabilityCalendarGrid } from "@/components/Rooms/AvailabilityCalendar";
import { GroupReservationDialog } from "@/components/Rooms/GroupReservation";
import { useToast } from "@/hooks/use-toast";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import { supabase } from "@/integrations/supabase/client";
import { Room, RoomFoodOrder, RoomReservationSummary } from "@/hooks/useRooms";
import {
  Search,
  LayoutGrid,
  CalendarDays,
  List,
  Users,
  Plus,
  ShoppingBag,
  LogOut,
  LogIn,
  CalendarCheck,
  Edit3,
  CheckCircle2,
  ArrowUpDown,
  Phone,
  PanelRightOpen,
} from "lucide-react";
import { cn } from "@/lib/utils";

const RoomCheckout = React.lazy(() => import("@/components/Rooms/RoomCheckout"));
const RoomOrdersDialog = React.lazy(() => import("@/components/Rooms/RoomOrdersDialog"));

interface RoomsListProps {
  rooms: Room[];
  roomFoodOrders?: Record<string, RoomFoodOrder[]>;
  activeReservationsByRoom?: Record<string, RoomReservationSummary>;
  getRoomFoodOrdersTotal: (roomId: string) => number;
  onAddRoom: (room: Omit<Room, "id" | "restaurant_id">) => Promise<boolean>;
  onEditRoom: (room: Room) => Promise<boolean>;
  onCreateReservation: (room: Room, reservationData: any) => Promise<boolean>;
  onCheckoutComplete: () => Promise<void>;
  onOpenQrTab?: () => void;
  externalStatusFilter?: string;
  onStatusFilterChange?: (status: string) => void;
}

interface CheckoutRoomState {
  roomId: string;
  reservationId: string;
}

const statusColors = {
  available: "bg-emerald-100 text-emerald-800 dark:bg-emerald-900 dark:text-emerald-200",
  occupied: "bg-blue-100 text-blue-800 dark:bg-blue-900 dark:text-blue-200",
  cleaning: "bg-amber-100 text-amber-800 dark:bg-amber-900 dark:text-amber-200",
  maintenance: "bg-rose-100 text-rose-800 dark:bg-rose-900 dark:text-rose-200",
};

const calcStayNights = (startIso: string, endIso: string) => {
  const s = new Date(startIso);
  const e = new Date(endIso);
  const startDay = Date.UTC(s.getFullYear(), s.getMonth(), s.getDate());
  const endDay = Date.UTC(e.getFullYear(), e.getMonth(), e.getDate());
  return Math.max(1, Math.round((endDay - startDay) / 86400000));
};

const formatShortDate = (iso: string) =>
  new Date(iso).toLocaleDateString("en-IN", { day: "numeric", month: "short" });

const RoomsList: React.FC<RoomsListProps> = ({
  rooms,
  roomFoodOrders = {},
  activeReservationsByRoom = {},
  getRoomFoodOrdersTotal,
  onAddRoom,
  onEditRoom,
  onCreateReservation,
  onCheckoutComplete,
  onOpenQrTab,
  externalStatusFilter,
  onStatusFilterChange,
}) => {
  const { symbol: currencySymbol } = useCurrencyContext();
  const [openAddRoom, setOpenAddRoom] = useState(false);
  const [openEditRoom, setOpenEditRoom] = useState(false);
  const [openReservation, setOpenReservation] = useState(false);
  const [currentRoom, setCurrentRoom] = useState<Room | null>(null);
  const [checkoutRoom, setCheckoutRoom] = useState<CheckoutRoomState | null>(null);
  const [openFoodOrder, setOpenFoodOrder] = useState(false);
  const [openWalkIn, setOpenWalkIn] = useState(false);
  const [walkInRoom, setWalkInRoom] = useState<Room | null>(null);
  const [openGroupReservation, setOpenGroupReservation] = useState(false);
  const { toast } = useToast();

  // Filter / Sort / View states
  const [searchQuery, setSearchQuery] = useState("");
  const [internalStatusFilter, setInternalStatusFilter] = useState("all");
  const statusFilter = externalStatusFilter ?? internalStatusFilter;
  const setStatusFilter = (val: string) => {
    setInternalStatusFilter(val);
    onStatusFilterChange?.(val);
  };
  const [sortBy, setSortBy] = useState<"name" | "price_asc" | "price_desc" | "due_desc">("name");
  const [viewMode, setViewMode] = useState<"cards" | "table" | "calendar">("cards");

  // Interactive Inspector state
  const [selectedRoomId, setSelectedRoomId] = useState<string | null>(null);
  const [inspectorDismissed, setInspectorDismissed] = useState(false);
  const [mobileInspectorOpen, setMobileInspectorOpen] = useState(false);

  // Auto-select first occupied room (or first room) on initial desktop load so split workspace feels alive immediately
  useEffect(() => {
    if (inspectorDismissed || selectedRoomId || rooms.length === 0) return;
    const occupied = rooms.find((r) => (r.status || "").toLowerCase() === "occupied");
    setSelectedRoomId((occupied || rooms[0]).id);
  }, [rooms, selectedRoomId, inspectorDismissed]);

  const selectedRoom = useMemo(
    () => rooms.find((r) => r.id === selectedRoomId) || null,
    [rooms, selectedRoomId],
  );

  const [newRoom, setNewRoom] = useState({
    name: "",
    capacity: 1,
    price: 0,
    status: "available",
  });

  const [editRoom, setEditRoom] = useState({
    id: "",
    name: "",
    capacity: 1,
    price: 0,
    status: "available",
  });

  const [reservation, setReservation] = useState({
    customer_name: "",
    customer_email: "",
    customer_phone: "",
    start_date: new Date(),
    end_date: new Date(),
    notes: "",
    special_occasion: "",
    special_occasion_date: null as Date | null,
    marketing_consent: false,
  });
  const [currentReservationId, setCurrentReservationId] = useState<string | null>(null);

  const statusCounts = useMemo(() => {
    const counts = { all: rooms.length, available: 0, occupied: 0, cleaning: 0, maintenance: 0 };
    for (const r of rooms) {
      const s = (r.status || "available").toLowerCase();
      if (s === "occupied") counts.occupied++;
      else if (s === "cleaning") counts.cleaning++;
      else if (s === "maintenance") counts.maintenance++;
      else counts.available++;
    }
    return counts;
  }, [rooms]);

  const filteredRooms = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    const list = rooms.filter((room) => {
      const res = activeReservationsByRoom[room.id];
      const matchesSearch =
        !q ||
        room.name.toLowerCase().includes(q) ||
        (res?.customer_name || "").toLowerCase().includes(q) ||
        (res?.customer_phone || "").toLowerCase().includes(q);
      const st = (room.status || "available").toLowerCase();
      const matchesStatus = statusFilter === "all" || st === statusFilter;
      return matchesSearch && matchesStatus;
    });

    const getDue = (room: Room) => {
      const st = (room.status || "available").toLowerCase();
      if (st !== "occupied") return 0;
      const res = activeReservationsByRoom[room.id];
      const nights = res ? calcStayNights(res.start_time, res.end_time) : 1;
      return (Number(room.price) || 0) * nights + getRoomFoodOrdersTotal(room.id);
    };

    return [...list].sort((a, b) => {
      if (sortBy === "price_asc") return (Number(a.price) || 0) - (Number(b.price) || 0);
      if (sortBy === "price_desc") return (Number(b.price) || 0) - (Number(a.price) || 0);
      if (sortBy === "due_desc") return getDue(b) - getDue(a);
      return a.name.localeCompare(b.name, undefined, { numeric: true });
    });
  }, [rooms, searchQuery, statusFilter, sortBy, activeReservationsByRoom, getRoomFoodOrdersTotal]);

  const handleSelectRoom = (room: Room) => {
    setInspectorDismissed(false);
    setSelectedRoomId(room.id);
    if (typeof window !== "undefined" && window.innerWidth < 1280) {
      setMobileInspectorOpen(true);
    }
  };

  const handleAddRoom = async () => {
    const success = await onAddRoom(newRoom);
    if (success) {
      setOpenAddRoom(false);
      setNewRoom({ name: "", capacity: 1, price: 0, status: "available" });
    }
  };

  const openEditDialog = (room: Room) => {
    setEditRoom({
      id: room.id,
      name: room.name,
      capacity: room.capacity,
      price: room.price,
      status: room.status,
    });
    setOpenEditRoom(true);
  };

  const handleEditRoom = async () => {
    const success = await onEditRoom(editRoom as Room);
    if (success) setOpenEditRoom(false);
  };

  const handleUpdateRoomStatus = async (room: Room, status: string) => {
    const ok = await onEditRoom({ ...room, status });
    if (ok) {
      await onCheckoutComplete();
    }
  };

  const openReservationDialog = (room: Room, prefillDate?: Date) => {
    setCurrentRoom(room);
    const d = prefillDate ?? new Date();
    setReservation({
      customer_name: "",
      customer_email: "",
      customer_phone: "",
      start_date: d,
      end_date: d,
      notes: "",
      special_occasion: "",
      special_occasion_date: null,
      marketing_consent: false,
    });
    setOpenReservation(true);
  };

  const handleCreateReservation = async () => {
    if (!currentRoom) return;
    const cleanReservation = {
      ...reservation,
      special_occasion:
        reservation.special_occasion === "none" ? "" : reservation.special_occasion,
    };
    const success = await onCreateReservation(currentRoom, cleanReservation);
    if (success) setOpenReservation(false);
  };

  const resolveActiveReservation = async (roomId: string) => {
    const { data, error } = await supabase
      .from("reservations")
      .select("*")
      .eq("room_id", roomId)
      .in("status", ["checked_in", "confirmed"])
      .order("start_time", { ascending: false });
    if (error || !data || data.length === 0) return null;
    return data.find((r: any) => r.status === "checked_in") || data[0];
  };

  const handleCheckout = async (roomId: string) => {
    try {
      const active = await resolveActiveReservation(roomId);
      if (!active) {
        toast({
          variant: "destructive",
          title: "No Active Reservation",
          description: "There is no active reservation for this room.",
        });
        return;
      }
      setMobileInspectorOpen(false);
      setCheckoutRoom({ roomId, reservationId: active.id });
    } catch (error) {
      console.error("Error fetching reservation for checkout:", error);
      toast({
        variant: "destructive",
        title: "Error",
        description: "Failed to prepare checkout. Please try again.",
      });
    }
  };

  const openFoodOrderDialog = async (room: Room) => {
    try {
      const active = await resolveActiveReservation(room.id);
      if (!active) {
        toast({
          variant: "destructive",
          title: "No Active Reservation",
          description: "There is no active reservation for this room.",
        });
        return;
      }
      setMobileInspectorOpen(false);
      setCurrentRoom(room);
      setCurrentReservationId(active.id);
      setReservation((prev) => ({ ...prev, customer_name: active.customer_name }));
      setOpenFoodOrder(true);
    } catch (error) {
      console.error("Error fetching reservation:", error);
      toast({
        variant: "destructive",
        title: "Error",
        description: "Failed to prepare food order. Please try again.",
      });
    }
  };

  const getStatusClass = (status: string) =>
    statusColors[status as keyof typeof statusColors] || "bg-gray-100 text-gray-800";

  if (checkoutRoom) {
    return (
      <React.Suspense
        fallback={
          <div className="flex items-center justify-center h-64">
            <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-[#ea580c]" />
          </div>
        }
      >
        <RoomCheckout
          roomId={checkoutRoom.roomId}
          reservationId={checkoutRoom.reservationId}
          onComplete={async () => {
            await onCheckoutComplete();
            setCheckoutRoom(null);
          }}
          onCancel={() => setCheckoutRoom(null)}
        />
      </React.Suspense>
    );
  }

  if (openFoodOrder && currentRoom && currentReservationId) {
    return (
      <React.Suspense
        fallback={
          <div className="flex items-center justify-center h-64">
            <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-[#ea580c]" />
          </div>
        }
      >
        <RoomOrdersDialog
          roomId={currentRoom.id}
          roomName={currentRoom.name}
          reservationId={currentReservationId}
          open={openFoodOrder}
          onClose={() => {
            setOpenFoodOrder(false);
            setCurrentReservationId(null);
          }}
          onSuccess={() => {
            onCheckoutComplete();
          }}
          restaurantId={currentRoom.restaurant_id}
          customerName={reservation.customer_name}
        />
      </React.Suspense>
    );
  }

  const filterPills = [
    { key: "all", label: "All Rooms", count: statusCounts.all, dot: "bg-[#0f2547]" },
    { key: "available", label: "Ready", count: statusCounts.available, dot: "bg-emerald-500" },
    { key: "occupied", label: "Occupied", count: statusCounts.occupied, dot: "bg-[#1e3a8a]" },
    { key: "cleaning", label: "Cleaning", count: statusCounts.cleaning, dot: "bg-amber-500" },
    { key: "maintenance", label: "Maint.", count: statusCounts.maintenance, dot: "bg-rose-500" },
  ];

  const showDesktopInspector =
    viewMode !== "calendar" && !inspectorDismissed && !!selectedRoom;

  return (
    <>
      {/* Top Action & View Mode Bar */}
      <div className="flex flex-wrap justify-between items-center mb-4 gap-3">
        <div className="flex flex-wrap items-center gap-2">
          <Button
            onClick={() => setOpenAddRoom(true)}
            size="sm"
            className="bg-[#ea580c] hover:bg-[#c2410c] text-white font-bold rounded-xl shadow-sm"
          >
            <Plus className="h-4 w-4 mr-1.5" />
            Add Room
          </Button>
          <Button
            onClick={() => setOpenGroupReservation(true)}
            size="sm"
            className="bg-[#0f2547] hover:bg-[#1e3a8a] text-white font-bold rounded-xl shadow-sm"
          >
            <Users className="h-4 w-4 mr-1.5" />
            Group Booking
          </Button>
          {viewMode !== "calendar" && inspectorDismissed && rooms.length > 0 && (
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => {
                setInspectorDismissed(false);
                if (!selectedRoomId) setSelectedRoomId(rooms[0].id);
              }}
              className="hidden xl:inline-flex rounded-xl font-bold text-xs border-slate-200 dark:border-slate-700"
            >
              <PanelRightOpen className="h-3.5 w-3.5 mr-1.5 text-[#1e3a8a]" />
              Show Inspector
            </Button>
          )}
        </div>

        {/* 3-Way Interactive View Switcher */}
        <div className="flex bg-slate-100 dark:bg-slate-800 rounded-xl p-1 border border-slate-200/70 dark:border-slate-700">
          {[
            { key: "cards" as const, label: "Rack", icon: LayoutGrid },
            { key: "table" as const, label: "Table", icon: List },
            { key: "calendar" as const, label: "Timeline", icon: CalendarDays },
          ].map((v) => {
            const Icon = v.icon;
            const active = viewMode === v.key;
            return (
              <button
                key={v.key}
                type="button"
                onClick={() => setViewMode(v.key)}
                className={cn(
                  "flex items-center gap-1.5 px-3 py-1.5 rounded-lg text-xs font-bold transition-all",
                  active
                    ? "bg-[#0f2547] text-white shadow-sm"
                    : "text-slate-600 dark:text-slate-300 hover:text-[#0f2547] dark:hover:text-white",
                )}
              >
                <Icon className="h-3.5 w-3.5" />
                {v.label}
              </button>
            );
          })}
        </div>
      </div>

      {/* Conditional View Rendering */}
      {viewMode === "calendar" ? (
        <AvailabilityCalendarGrid
          onCreateReservation={(roomId, date) => {
            const room = rooms.find((r) => r.id === roomId);
            if (room) openReservationDialog(room, date);
          }}
          onOpenFoodOrder={(roomId) => {
            const room = rooms.find((r) => r.id === roomId);
            if (room) openFoodOrderDialog(room);
          }}
          onCheckout={(roomId) => handleCheckout(roomId)}
          onCheckIn={(roomId) => {
            const room = rooms.find((r) => r.id === roomId);
            if (room) {
              setWalkInRoom(room);
              setOpenWalkIn(true);
            }
          }}
        />
      ) : (
        <>
          {/* Interactive Status Pills + Smart Search + Sort */}
          <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-3 mb-4">
            <div className="flex flex-wrap items-center gap-1.5">
              {filterPills.map((pill) => {
                const active = statusFilter === pill.key;
                return (
                  <button
                    key={pill.key}
                    type="button"
                    onClick={() => setStatusFilter(pill.key)}
                    className={cn(
                      "inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-xs font-bold border transition-all",
                      active
                        ? "bg-[#0f2547] text-white border-[#0f2547] shadow-sm"
                        : "bg-slate-50 dark:bg-slate-800/70 text-slate-700 dark:text-slate-300 border-slate-200 dark:border-slate-700 hover:bg-slate-100 dark:hover:bg-slate-800",
                    )}
                  >
                    <span className={cn("w-2 h-2 rounded-full", active ? "bg-white" : pill.dot)} />
                    <span>{pill.label}</span>
                    <span
                      className={cn(
                        "px-1.5 py-0.2 rounded-full text-[10px] font-extrabold tabular-nums",
                        active ? "bg-white/20 text-white" : "bg-white dark:bg-slate-900 text-slate-600 dark:text-slate-300",
                      )}
                    >
                      {pill.count}
                    </span>
                  </button>
                );
              })}
            </div>

            <div className="flex items-center gap-2 w-full lg:w-auto">
              <div className="relative flex-1 lg:w-64">
                <Search className="absolute left-3 top-1/2 -translate-y-1/2 h-3.5 w-3.5 text-slate-400" />
                <Input
                  placeholder="Room, guest or phone..."
                  value={searchQuery}
                  onChange={(e) => setSearchQuery(e.target.value)}
                  className="pl-9 h-9 text-xs rounded-xl bg-slate-50 dark:bg-slate-800/60 border-slate-200 dark:border-slate-700"
                />
              </div>
              <Select value={sortBy} onValueChange={(v) => setSortBy(v as any)}>
                <SelectTrigger className="w-[150px] h-9 text-xs font-bold rounded-xl border-slate-200 dark:border-slate-700 shrink-0">
                  <ArrowUpDown className="h-3 w-3 mr-1 text-slate-400" />
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="name">Name (A–Z)</SelectItem>
                  <SelectItem value="due_desc">Highest Due</SelectItem>
                  <SelectItem value="price_desc">Rate: High → Low</SelectItem>
                  <SelectItem value="price_asc">Rate: Low → High</SelectItem>
                </SelectContent>
              </Select>
            </div>
          </div>

          {filteredRooms.length === 0 ? (
            <div className="flex flex-col items-center justify-center py-14 bg-slate-50 dark:bg-slate-800/40 rounded-2xl border border-dashed border-slate-300 dark:border-slate-700">
              <p className="text-sm font-semibold text-slate-600 dark:text-slate-300 mb-2">
                {rooms.length === 0
                  ? "No rooms found. Add your first room to get started."
                  : "No rooms match your filter."}
              </p>
              {rooms.length > 0 && (
                <Button
                  variant="outline"
                  size="sm"
                  className="rounded-xl font-bold"
                  onClick={() => {
                    setSearchQuery("");
                    setStatusFilter("all");
                  }}
                >
                  Clear Filters
                </Button>
              )}
            </div>
          ) : (
            <div
              className={cn(
                "grid gap-4 items-start",
                showDesktopInspector ? "xl:grid-cols-[minmax(0,1fr)_350px]" : "grid-cols-1",
              )}
            >
              {/* Main Rack OR Table View */}
              <div className="min-w-0">
                {viewMode === "cards" ? (
                  <div
                    className={cn(
                      "grid grid-cols-1 md:grid-cols-2 gap-3.5",
                      showDesktopInspector ? "2xl:grid-cols-3" : "lg:grid-cols-3",
                    )}
                  >
                    {filteredRooms.map((room) => (
                      <RoomCard
                        key={room.id}
                        room={room}
                        foodOrdersTotal={getRoomFoodOrdersTotal(room.id)}
                        activeReservation={activeReservationsByRoom[room.id] || null}
                        isSelected={selectedRoom?.id === room.id && !inspectorDismissed}
                        onSelect={handleSelectRoom}
                        onEdit={openEditDialog}
                        onReserve={openReservationDialog}
                        onFoodOrder={openFoodOrderDialog}
                        onCheckout={handleCheckout}
                        onCheckIn={(r) => {
                          setWalkInRoom(r);
                          setOpenWalkIn(true);
                        }}
                        onMarkReady={(r) => handleUpdateRoomStatus(r, "available")}
                        getStatusClass={getStatusClass}
                      />
                    ))}
                  </div>
                ) : (
                  <div className="overflow-x-auto rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900">
                    <table className="w-full text-xs text-left">
                      <thead className="bg-slate-50 dark:bg-slate-800/80 border-b border-slate-200 dark:border-slate-700 text-[10px] font-extrabold uppercase tracking-wider text-slate-500">
                        <tr>
                          <th className="px-3.5 py-2.5">Room</th>
                          <th className="px-3 py-2.5">Status</th>
                          <th className="px-3 py-2.5">Guest / Dates</th>
                          <th className="px-3 py-2.5 text-right">Tariff</th>
                          <th className="px-3 py-2.5 text-right">Food</th>
                          <th className="px-3 py-2.5 text-right">Est. Due</th>
                          <th className="px-3.5 py-2.5 text-right">Quick Action</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-slate-100 dark:divide-slate-800">
                        {filteredRooms.map((room) => {
                          const st = (room.status || "available").toLowerCase();
                          const isOcc = st === "occupied";
                          const res = activeReservationsByRoom[room.id];
                          const nights = isOcc && res ? calcStayNights(res.start_time, res.end_time) : 1;
                          const roomTot = (Number(room.price) || 0) * nights;
                          const foodTot = isOcc ? getRoomFoodOrdersTotal(room.id) : 0;
                          const due = isOcc ? roomTot + foodTot : 0;
                          const selected = selectedRoom?.id === room.id && !inspectorDismissed;

                          return (
                            <tr
                              key={room.id}
                              onClick={() => handleSelectRoom(room)}
                              className={cn(
                                "cursor-pointer transition-colors",
                                selected
                                  ? "bg-blue-50/70 dark:bg-blue-950/30"
                                  : "hover:bg-slate-50 dark:hover:bg-slate-800/50",
                              )}
                            >
                              <td className="px-3.5 py-3">
                                <div className="font-extrabold text-[#0f2547] dark:text-white">{room.name}</div>
                                <div className="text-[11px] text-slate-400">
                                  {room.capacity} {room.capacity === 1 ? "guest" : "guests"}
                                </div>
                              </td>
                              <td className="px-3 py-3">
                                <span
                                  className={cn(
                                    "inline-flex px-2 py-0.5 rounded-full text-[10px] font-extrabold uppercase",
                                    st === "occupied" && "bg-[#1e3a8a] text-white",
                                    st === "available" && "bg-emerald-600 text-white",
                                    st === "cleaning" && "bg-amber-500 text-white",
                                    st === "maintenance" && "bg-rose-600 text-white",
                                  )}
                                >
                                  {st === "available" ? "Ready" : st}
                                </span>
                              </td>
                              <td className="px-3 py-3">
                                {res ? (
                                  <div>
                                    <div className="font-bold text-slate-800 dark:text-slate-100">{res.customer_name}</div>
                                    <div className="text-[11px] text-slate-500 flex items-center gap-1.5">
                                      {res.customer_phone && (
                                        <span className="inline-flex items-center gap-0.5">
                                          <Phone className="h-2.5 w-2.5" />
                                          {res.customer_phone}
                                        </span>
                                      )}
                                      <span>
                                        {formatShortDate(res.start_time)} → {formatShortDate(res.end_time)} ({nights}N)
                                      </span>
                                    </div>
                                  </div>
                                ) : (
                                  <span className="text-slate-400">—</span>
                                )}
                              </td>
                              <td className="px-3 py-3 text-right font-bold tabular-nums text-slate-700 dark:text-slate-200">
                                {currencySymbol}
                                {Number(room.price || 0).toLocaleString("en-IN")}/N
                              </td>
                              <td className="px-3 py-3 text-right font-bold tabular-nums text-[#c2410c] dark:text-orange-300">
                                {foodTot > 0 ? `${currencySymbol}${foodTot.toLocaleString("en-IN")}` : "—"}
                              </td>
                              <td className="px-3 py-3 text-right font-extrabold tabular-nums text-[#0f2547] dark:text-white">
                                {isOcc ? `${currencySymbol}${due.toLocaleString("en-IN")}` : "—"}
                              </td>
                              <td className="px-3.5 py-3 text-right" onClick={(e) => e.stopPropagation()}>
                                <div className="inline-flex items-center justify-end gap-1.5">
                                  {isOcc ? (
                                    <>
                                      <Button
                                        size="sm"
                                        onClick={() => openFoodOrderDialog(room)}
                                        className="h-7 px-2.5 rounded-lg text-[11px] font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
                                      >
                                        <ShoppingBag className="h-3 w-3 mr-1" />
                                        Food
                                      </Button>
                                      <Button
                                        size="sm"
                                        onClick={() => handleCheckout(room.id)}
                                        className="h-7 px-2.5 rounded-lg text-[11px] font-bold bg-[#059669] hover:bg-[#047857] text-white"
                                      >
                                        <LogOut className="h-3 w-3 mr-1" />
                                        Checkout
                                      </Button>
                                    </>
                                  ) : st === "cleaning" ? (
                                    <>
                                      <Button
                                        size="sm"
                                        onClick={() => handleUpdateRoomStatus(room, "available")}
                                        className="h-7 px-2.5 rounded-lg text-[11px] font-bold bg-[#059669] hover:bg-[#047857] text-white"
                                      >
                                        <CheckCircle2 className="h-3 w-3 mr-1" />
                                        Ready
                                      </Button>
                                      <Button variant="outline" size="sm" asChild className="h-7 px-2 rounded-lg text-[11px]">
                                        <Link to="/housekeeping">Tasks</Link>
                                      </Button>
                                    </>
                                  ) : st === "maintenance" ? (
                                    <Button
                                      size="sm"
                                      variant="outline"
                                      onClick={() => handleUpdateRoomStatus(room, "available")}
                                      className="h-7 px-2.5 rounded-lg text-[11px] font-bold border-emerald-300 text-emerald-700"
                                    >
                                      Restore
                                    </Button>
                                  ) : (
                                    <>
                                      <Button
                                        size="sm"
                                        variant="outline"
                                        onClick={() => openReservationDialog(room)}
                                        className="h-7 px-2.5 rounded-lg text-[11px] font-bold border-blue-200 text-[#1e3a8a]"
                                      >
                                        <CalendarCheck className="h-3 w-3 mr-1" />
                                        Reserve
                                      </Button>
                                      <Button
                                        size="sm"
                                        onClick={() => {
                                          setWalkInRoom(room);
                                          setOpenWalkIn(true);
                                        }}
                                        className="h-7 px-2.5 rounded-lg text-[11px] font-bold bg-[#059669] hover:bg-[#047857] text-white"
                                      >
                                        <LogIn className="h-3 w-3 mr-1" />
                                        Check In
                                      </Button>
                                    </>
                                  )}
                                  <Button
                                    variant="ghost"
                                    size="icon"
                                    onClick={() => openEditDialog(room)}
                                    aria-label={`Edit ${room.name}`}
                                    className="h-7 w-7 rounded-lg"
                                  >
                                    <Edit3 className="h-3.5 w-3.5" />
                                  </Button>
                                </div>
                              </td>
                            </tr>
                          );
                        })}
                      </tbody>
                    </table>
                  </div>
                )}
              </div>

              {/* Sticky Desktop Live Inspector Panel */}
              {showDesktopInspector && selectedRoom && (
                <div className="hidden xl:block sticky top-4">
                  <RoomInspectorPanel
                    room={selectedRoom}
                    activeReservation={activeReservationsByRoom[selectedRoom.id] || null}
                    foodOrders={roomFoodOrders[selectedRoom.id] || []}
                    onClose={() => setInspectorDismissed(true)}
                    onEdit={openEditDialog}
                    onReserve={openReservationDialog}
                    onCheckIn={(r) => {
                      setWalkInRoom(r);
                      setOpenWalkIn(true);
                    }}
                    onFoodOrder={openFoodOrderDialog}
                    onCheckout={handleCheckout}
                    onUpdateStatus={handleUpdateRoomStatus}
                    onOpenQrTab={onOpenQrTab}
                  />
                </div>
              )}
            </div>
          )}
        </>
      )}

      {/* Tablet/Mobile Slide-Over Inspector Sheet */}
      <Sheet open={mobileInspectorOpen && !!selectedRoom} onOpenChange={setMobileInspectorOpen}>
        <SheetContent side="right" className="w-[92vw] sm:max-w-[380px] p-3 bg-slate-50 dark:bg-slate-950 border-l overflow-y-auto [&>button]:hidden">
          <SheetTitle className="sr-only">Room Live Inspector</SheetTitle>
          {selectedRoom && (
            <RoomInspectorPanel
              room={selectedRoom}
              activeReservation={activeReservationsByRoom[selectedRoom.id] || null}
              foodOrders={roomFoodOrders[selectedRoom.id] || []}
              onClose={() => setMobileInspectorOpen(false)}
              onEdit={openEditDialog}
              onReserve={openReservationDialog}
              onCheckIn={(r) => {
                setMobileInspectorOpen(false);
                setWalkInRoom(r);
                setOpenWalkIn(true);
              }}
              onFoodOrder={openFoodOrderDialog}
              onCheckout={handleCheckout}
              onUpdateStatus={handleUpdateRoomStatus}
              onOpenQrTab={onOpenQrTab}
            />
          )}
        </SheetContent>
      </Sheet>

      {/* Dialogs */}
      <RoomDialog
        open={openAddRoom}
        onOpenChange={setOpenAddRoom}
        roomData={newRoom}
        setRoomData={setNewRoom}
        onSave={handleAddRoom}
        mode="add"
      />
      <RoomDialog
        open={openEditRoom}
        onOpenChange={setOpenEditRoom}
        roomData={editRoom}
        setRoomData={setEditRoom}
        onSave={handleEditRoom}
        mode="edit"
      />
      {currentRoom && (
        <ReservationDialog
          open={openReservation}
          onOpenChange={setOpenReservation}
          room={currentRoom}
          reservation={reservation}
          setReservation={setReservation}
          handleCreateReservation={handleCreateReservation}
        />
      )}
      {walkInRoom && (
        <WalkInCheckInDialog
          open={openWalkIn}
          onOpenChange={setOpenWalkIn}
          room={{
            id: walkInRoom.id,
            name: walkInRoom.name,
            price: walkInRoom.price,
            restaurant_id: walkInRoom.restaurant_id,
          }}
          onSuccess={async () => {
            await onCheckoutComplete();
            setWalkInRoom(null);
          }}
        />
      )}
      <GroupReservationDialog
        open={openGroupReservation}
        onOpenChange={setOpenGroupReservation}
        onSuccess={onCheckoutComplete}
      />
    </>
  );
};

export default RoomsList;
