import React, { useState } from "react";
import { useNavigate } from "react-router-dom";
import { Button } from "@/components/ui/button";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import BillingHistory from "@/components/Rooms/BillingHistory";
import SpecialOccasions from "@/components/Rooms/SpecialOccasions";
import RoomsList from "@/components/Rooms/RoomsList";
import { OccupancyChart } from "@/components/Rooms/OccupancyForecast";
import { useRooms } from "@/hooks/useRooms";
import {
  Hotel,
  Receipt,
  Gift,
  QrCode,
  BedDouble,
  CheckCircle2,
  Sparkles,
  ShoppingBag,
  CalendarCheck,
  Megaphone,
} from "lucide-react";
import { FeatureLock } from "@/components/Auth/FeatureLock";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import QRCodeManagement from "@/components/QR/QRCodeManagement";

const Rooms = () => {
  const navigate = useNavigate();
  const { restaurantName } = useRestaurantId();
  const { symbol: currencySymbol } = useCurrencyContext();
  const [activeTab, setActiveTab] = useState("rooms");
  const [statusFilter, setStatusFilter] = useState("all");
  const {
    rooms,
    loading,
    restaurantId,
    authError,
    roomFoodOrders,
    activeReservationsByRoom,
    addRoom,
    editRoom,
    createReservation,
    getRoomFoodOrdersTotal,
    refreshRooms,
  } = useRooms();

  if (loading) {
    return (
      <div className="min-h-screen bg-slate-50 dark:bg-slate-950 flex justify-center items-center p-6">
        <div className="w-10 h-10 rounded-full border-2 border-transparent border-t-[#ea580c] animate-spin" />
      </div>
    );
  }

  if (authError) {
    return (
      <div className="min-h-screen bg-slate-50 dark:bg-slate-950 flex flex-col justify-center items-center p-4">
        <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-lg p-8 text-center max-w-md">
          <div className="w-14 h-14 bg-rose-600 rounded-2xl flex items-center justify-center mx-auto mb-4">
            <Hotel className="h-7 w-7 text-white" />
          </div>
          <h2 className="text-xl font-bold text-rose-600 mb-2">{authError}</h2>
          <p className="mb-4 text-sm text-slate-500">
            Log in with a valid restaurant account to manage rooms.
          </p>
          <Button
            onClick={() => navigate("/auth")}
            className="bg-[#0f2547] hover:bg-[#1e3a8a] text-white font-bold rounded-xl"
          >
            Go to Login
          </Button>
        </div>
      </div>
    );
  }

  const hasRestaurantId = !!restaurantId;
  const totalRooms = rooms.length;
  const occupiedCount = rooms.filter((r) => (r.status || "").toLowerCase() === "occupied").length;
  const availableCount = rooms.filter((r) => (r.status || "available").toLowerCase() === "available").length;
  const cleaningCount = rooms.filter((r) => (r.status || "").toLowerCase() === "cleaning").length;
  const maintenanceCount = rooms.filter((r) => (r.status || "").toLowerCase() === "maintenance").length;
  const cleaningOrMaint = cleaningCount + maintenanceCount;
  const occupancyPct = totalRooms > 0 ? Math.round((occupiedCount / totalRooms) * 100) : 0;
  const liveFoodTotal = rooms
    .filter((r) => (r.status || "").toLowerCase() === "occupied")
    .reduce((sum, r) => sum + getRoomFoodOrdersTotal(r.id), 0);

  const kpis = [
    {
      label: "In-House / Occupancy",
      value: `${occupiedCount} / ${totalRooms}`,
      sub: `${occupancyPct}% occupied right now`,
      icon: BedDouble,
      gradient: "from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8]",
      filterKey: "occupied",
    },
    {
      label: "Ready Rooms",
      value: String(availableCount),
      sub: "Available for check-in",
      icon: CheckCircle2,
      gradient: "from-[#065f46] via-[#059669] to-[#10b981]",
      filterKey: "available",
    },
    {
      label: "Cleaning / Maint.",
      value: String(cleaningOrMaint),
      sub: "Synced with Housekeeping",
      icon: Sparkles,
      gradient: "from-[#b45309] via-[#d97706] to-[#f59e0b]",
      filterKey: cleaningCount > 0 || maintenanceCount === 0 ? "cleaning" : "maintenance",
    },
    {
      label: "Live Room Food",
      value: `${currencySymbol}${liveFoodTotal.toLocaleString("en-IN")}`,
      sub: "Pending in-house folio",
      icon: ShoppingBag,
      gradient: "from-[#c2410c] via-[#ea580c] to-[#f97316]",
      filterKey: "occupied",
    },
  ];

  return (
    <div className="min-h-screen bg-slate-50 dark:bg-slate-950 p-3 sm:p-4 md:p-6 space-y-4">
      {/* Swadeshi Front Desk Header + KPIs */}
      <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] rounded-2xl shadow-sm p-3.5 sm:p-4 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <div className="w-10 h-10 rounded-xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] flex items-center justify-center shadow-sm shrink-0">
              <Hotel className="h-5 w-5 text-white" />
            </div>
            <div className="min-w-0">
              <div className="flex flex-wrap items-center gap-2">
                <h1 className="text-lg sm:text-xl font-extrabold text-[#0f2547] dark:text-white tracking-tight truncate">
                  Rooms &amp; Front Desk
                </h1>
                {restaurantName && (
                  <span className="hidden sm:inline-flex px-2 py-0.5 rounded-md bg-[#1e3a8a] text-white text-[10px] font-bold uppercase tracking-wider truncate max-w-[160px]">
                    {restaurantName}
                  </span>
                )}
                <span className="px-1.5 py-0.5 rounded-md bg-emerald-500/15 text-emerald-700 dark:text-emerald-400 text-[10px] font-extrabold">
                  LIVE
                </span>
              </div>
              <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                Check-ins, running room folios, billing &amp; QR stands
              </p>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => navigate("/reservations")}
              className="rounded-xl text-xs font-bold border-slate-300 dark:border-slate-700"
            >
              <CalendarCheck className="h-3.5 w-3.5 mr-1.5 text-[#1e3a8a]" />
              Table Bookings
            </Button>
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => navigate("/marketing")}
              className="rounded-xl text-xs font-bold border-orange-200 text-[#c2410c] hover:bg-orange-50 dark:border-orange-900 dark:text-orange-300"
            >
              <Megaphone className="h-3.5 w-3.5 mr-1.5" />
              Offers &amp; Promos
            </Button>
          </div>
        </div>

        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
          {kpis.map((k) => {
            const Icon = k.icon;
            const isActiveFilter = activeTab === "rooms" && statusFilter === k.filterKey;
            return (
              <button
                key={k.label}
                type="button"
                onClick={() => {
                  setActiveTab("rooms");
                  setStatusFilter((prev) => (prev === k.filterKey ? "all" : k.filterKey));
                }}
                className={`text-left rounded-2xl p-3.5 sm:p-4 text-white bg-gradient-to-br ${k.gradient} shadow-sm hover:shadow-md hover:-translate-y-0.5 transition-all ${
                  isActiveFilter ? "ring-2 ring-offset-2 ring-[#0f2547] dark:ring-white" : ""
                }`}
              >
                <div className="flex items-center justify-between mb-1">
                  <span className="text-[10px] sm:text-[11px] font-semibold text-white/85 uppercase tracking-wider truncate pr-1">
                    {k.label}
                  </span>
                  <Icon className="h-4 w-4 text-white/80 shrink-0" />
                </div>
                <p className="text-xl sm:text-2xl font-extrabold tabular-nums leading-tight">{k.value}</p>
                <p className="text-[10px] sm:text-[11px] text-white/75 mt-1 truncate">
                  {isActiveFilter ? "Filtered — click to reset" : k.sub}
                </p>
              </button>
            );
          })}
        </div>
      </div>

      {/* 4 Clean Tabs (Promotions moved to Marketing Center — zero duplication) */}
      <Tabs value={activeTab} onValueChange={setActiveTab} className="w-full space-y-4">
        <div className="overflow-x-auto pb-1">
          <TabsList className="inline-flex w-auto min-w-full sm:min-w-0 gap-1 p-1 bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm">
            <FeatureLock feature="rooms.management" interceptClicks={true}>
              <TabsTrigger
                value="rooms"
                className="whitespace-nowrap data-[state=active]:bg-[#0f2547] data-[state=active]:text-white px-4 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5"
              >
                <Hotel className="h-3.5 w-3.5" />
                Rooms ({totalRooms})
              </TabsTrigger>
            </FeatureLock>
            <FeatureLock feature="rooms.management" interceptClicks={true}>
              <TabsTrigger
                value="billing"
                className="whitespace-nowrap data-[state=active]:bg-[#059669] data-[state=active]:text-white px-4 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5"
                disabled={!hasRestaurantId}
              >
                <Receipt className="h-3.5 w-3.5" />
                Billing History
              </TabsTrigger>
            </FeatureLock>
            <FeatureLock feature="rooms.channel_mgmt" interceptClicks={true}>
              <TabsTrigger
                value="occasions"
                className="whitespace-nowrap data-[state=active]:bg-[#ea580c] data-[state=active]:text-white px-4 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5"
                disabled={!hasRestaurantId}
              >
                <Gift className="h-3.5 w-3.5" />
                Special Occasions
              </TabsTrigger>
            </FeatureLock>
            <FeatureLock feature="rooms.channel_mgmt" interceptClicks={true}>
              <TabsTrigger
                value="qr-codes"
                className="whitespace-nowrap data-[state=active]:bg-[#1d4ed8] data-[state=active]:text-white px-4 py-2 rounded-xl text-xs font-bold flex items-center gap-1.5"
                disabled={!hasRestaurantId}
              >
                <QrCode className="h-3.5 w-3.5" />
                QR &amp; NFC Stands
              </TabsTrigger>
            </FeatureLock>
          </TabsList>
        </div>

        <TabsContent value="rooms" className="mt-0 space-y-3">
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-3.5 sm:p-5">
            <RoomsList
              rooms={rooms}
              roomFoodOrders={roomFoodOrders}
              activeReservationsByRoom={activeReservationsByRoom}
              getRoomFoodOrdersTotal={getRoomFoodOrdersTotal}
              onAddRoom={addRoom}
              onEditRoom={editRoom}
              onCreateReservation={createReservation}
              onCheckoutComplete={refreshRooms}
              onOpenQrTab={() => setActiveTab("qr-codes")}
              externalStatusFilter={statusFilter}
              onStatusFilterChange={setStatusFilter}
            />
          </div>
          <OccupancyChart defaultExpanded={false} />
        </TabsContent>

        <TabsContent value="billing" className="mt-0">
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-4 sm:p-6">
            {restaurantId && <BillingHistory restaurantId={restaurantId} />}
          </div>
        </TabsContent>

        <TabsContent value="occasions" className="mt-0">
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-4 sm:p-6">
            {restaurantId && <SpecialOccasions restaurantId={restaurantId} />}
          </div>
        </TabsContent>

        <TabsContent value="qr-codes" className="mt-0">
          <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl shadow-sm p-4 sm:p-6">
            {restaurantId && <QRCodeManagement entityType="room" />}
          </div>
        </TabsContent>
      </Tabs>
    </div>
  );
};

export default Rooms;
