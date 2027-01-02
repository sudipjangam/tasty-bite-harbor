
import React from "react";
import { useAuth } from "@/hooks/useAuth";
import { StandardizedButton } from "@/components/ui/standardized-button";
import { useReservations } from "@/hooks/useReservations";
import { useTables } from "@/hooks/useTables";
import { useRooms } from "@/hooks/useRooms";
import UnifiedReservationsList from "@/components/Reservations/UnifiedReservationsList";
import UnifiedReservationDialog from "@/components/UnifiedReservationDialog";
import { WaitlistManager } from "@/components/Reservations/WaitlistManager";
import { TableAvailabilityHeatMap } from "@/components/Reservations/TableAvailabilityHeatMap";
import { ReservationConfirmations } from "@/components/Reservations/ReservationConfirmations";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Calendar, Users, Clock, CalendarCheck, UtensilsCrossed, Building, Hotel } from "lucide-react";
import { useState } from "react";
import { useNavigate } from "react-router-dom";
import { FeatureLock } from "@/components/Auth/FeatureLock";
import { useRestaurantId } from "@/hooks/useRestaurantId";

const toLocalYmd = (d: Date) => {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, "0");
  const day = String(d.getDate()).padStart(2, "0");
  return `${y}-${m}-${day}`;
};

const Reservations = () => {
  const navigate = useNavigate();
  const { restaurantName } = useRestaurantId();
  const { user } = useAuth();
  const { 
    reservations, 
    roomReservations,
    isLoading, 
    createReservation, 
    updateReservationStatus,
    updateRoomReservationStatus,
    deleteReservation,
    deleteRoomReservation
  } = useReservations();
  const { tables } = useTables();
  const { rooms, createReservation: roomCreateReservation } = useRooms();
  
  const [openReservationDialog, setOpenReservationDialog] = useState(false);
  const [reservationType, setReservationType] = useState<'table' | 'room'>('table');

  const handleCreateReservation = async (data) => {
    try {
      if (reservationType === 'table') {
        await createReservation.mutateAsync({
          customer_name: data.customer_name,
          customer_phone: data.customer_phone,
          customer_email: data.customer_email,
          party_size: data.party_size,
          reservation_date: data.reservation_date,
          reservation_time: data.reservation_time,
          duration_minutes: data.duration_minutes,
          special_requests: data.special_requests,
          table_id: data.table_id,
        });
      } else {
        const room = rooms.find(r => r.id === data.room_id);
        if (!room) {
          console.error('Room not found');
          return;
        }
        
        const parseLocalDate = (val: string | Date): Date => {
          if (val instanceof Date) return val;
          const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(String(val).trim());
          if (m) return new Date(Number(m[1]), Number(m[2]) - 1, Number(m[3]));
          return new Date(val);
        };
        await roomCreateReservation(room, {
          customer_name: data.customer_name,
          customer_email: data.customer_email || '',
          customer_phone: data.customer_phone,
          start_date: parseLocalDate(data.reservation_date),
          end_date: parseLocalDate(data.end_date),
          notes: data.special_requests || '',
          special_occasion: '',
          special_occasion_date: null,
          marketing_consent: false,
        });
      }
      setOpenReservationDialog(false);
    } catch (error) {
      console.error('Error creating reservation:', error);
    }
  };

  const handleUpdateTableStatus = (id: string, status: 'pending' | 'confirmed' | 'seated' | 'completed' | 'cancelled' | 'no_show') => {
    updateReservationStatus.mutateAsync({ id, status });
  };

  const handleUpdateRoomStatus = (id: string, status: 'pending' | 'confirmed' | 'cancelled' | 'checked_in' | 'checked_out', room_id: string) => {
    updateRoomReservationStatus.mutateAsync({ id, status, room_id });
  };

  const handleDeleteTable = (id: string) => {
    deleteReservation.mutateAsync(id);
  };

  const handleDeleteRoom = (id: string) => {
    deleteRoomReservation.mutateAsync(id);
  };

  const safeTableReservations = reservations ?? [];
  const safeRoomReservations = roomReservations ?? [];
  const safeTables = tables ?? [];
  const safeRooms = rooms ?? [];

  const todayYmd = toLocalYmd(new Date());
  const isValidDate = (value?: string | null) => {
    if (!value) return false;
    const d = new Date(value);
    return !Number.isNaN(d.getTime());
  };

  // Calculate stats using local calendar dates (no UTC midnight skew)
  const todayTableReservations = safeTableReservations.filter(
    r => r.reservation_date === todayYmd
  );
  const seatedToday = todayTableReservations.filter(r => r.status === 'seated').length;

  const todayRoomReservations = safeRoomReservations.filter(r => {
    if (!isValidDate(r.start_time)) return false;
    return toLocalYmd(new Date(r.start_time)) === todayYmd;
  });
  const checkedInToday = safeRoomReservations.filter(r => r.status === 'checked_in').length;

  const totalTodayReservations = todayTableReservations.length + todayRoomReservations.length;
  const upcomingTableReservations = safeTableReservations.filter(
    r =>
      r.reservation_date > todayYmd &&
      r.status !== 'cancelled' &&
      r.status !== 'completed' &&
      r.status !== 'no_show'
  );
  const upcomingRoomReservations = safeRoomReservations.filter(
    r =>
      isValidDate(r.start_time) &&
      toLocalYmd(new Date(r.start_time)) > todayYmd &&
      r.status !== 'cancelled' &&
      r.status !== 'checked_out'
  );
  const totalUpcoming = upcomingTableReservations.length + upcomingRoomReservations.length;

  // Available resources
  const availableTables = safeTables.filter(t => t.status === 'available').length;
  const availableRooms = safeRooms.filter(r => r.status === 'available').length;
  const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? '' : 's'}`;

  if (isLoading) {
    return (
      <div className="min-h-screen bg-gradient-to-br from-slate-50 via-blue-50 to-indigo-100 dark:from-gray-900 dark:via-slate-900 dark:to-indigo-950 p-6">
        <div className="flex items-center justify-center h-64">
          <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-purple-600"></div>
        </div>
      </div>
    );
  }

  return (
    <FeatureLock feature="reservations.basic" interceptClicks={true}>
    <div className="min-h-screen bg-slate-50 dark:bg-slate-950 p-3 sm:p-4 md:p-6 space-y-4">
      {/* Header */}
      <div className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] rounded-2xl shadow-sm p-4 space-y-4">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex items-center gap-3 min-w-0">
            <div className="w-10 h-10 rounded-xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] flex items-center justify-center shadow-sm shrink-0">
              <CalendarCheck className="h-5 w-5 text-white" />
            </div>
            <div className="min-w-0">
              <div className="flex flex-wrap items-center gap-2">
                <h1 className="text-lg sm:text-xl font-extrabold text-[#0f2547] dark:text-white tracking-tight truncate">
                  Reservations &amp; Waitlist
                </h1>
                {restaurantName && (
                  <span className="hidden sm:inline-flex px-2 py-0.5 rounded-md bg-[#1e3a8a] text-white text-[10px] font-bold uppercase tracking-wider truncate max-w-[160px]">
                    {restaurantName}
                  </span>
                )}
              </div>
              <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                Table bookings, waitlist queue &amp; synced room arrivals
              </p>
            </div>
          </div>

          <StandardizedButton
            variant="secondary"
            onClick={() => navigate('/rooms')}
            className="rounded-xl text-xs font-bold border-slate-300 dark:border-slate-700"
          >
            <Hotel className="h-3.5 w-3.5 mr-1.5 text-[#1e3a8a]" />
            Front Desk (Rooms)
          </StandardizedButton>
        </div>

        {/* High-Contrast Swadeshi Stats Cards */}
        <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
          <div className="rounded-2xl p-4 text-white bg-gradient-to-br from-[#1e3a8a] via-[#2563eb] to-[#0284c7] shadow-sm">
            <div className="flex items-center justify-between">
              <div>
                <p className="text-white/85 text-[11px] font-semibold uppercase tracking-wider">Today</p>
                <p className="text-2xl font-extrabold tabular-nums">{totalTodayReservations}</p>
                <p className="text-white/80 text-[11px]">{plural(todayTableReservations.length, 'table')} • {plural(todayRoomReservations.length, 'room')}</p>
              </div>
              <Calendar className="h-7 w-7 text-white/75" />
            </div>
          </div>

          <div className="rounded-2xl p-4 text-white bg-gradient-to-br from-[#065f46] via-[#059669] to-[#10b981] shadow-sm">
            <div className="flex items-center justify-between">
              <div>
                <p className="text-white/85 text-[11px] font-semibold uppercase tracking-wider">Active Now</p>
                <p className="text-2xl font-extrabold tabular-nums">{seatedToday + checkedInToday}</p>
                <p className="text-white/80 text-[11px]">{seatedToday} seated • {checkedInToday} checked in</p>
              </div>
              <Users className="h-7 w-7 text-white/75" />
            </div>
          </div>

          <div
            className="rounded-2xl p-4 text-white shadow-sm"
            style={{ background: "linear-gradient(135deg, #0f2547 0%, #1e3a8a 60%, #1d4ed8 100%)", color: "#ffffff" }}
          >
            <div className="flex items-center justify-between">
              <div>
                <p className="text-white/85 text-[11px] font-semibold uppercase tracking-wider" style={{ color: "rgba(255,255,255,0.85)" }}>Upcoming</p>
                <p className="text-2xl font-extrabold tabular-nums text-white" style={{ color: "#ffffff" }}>{totalUpcoming}</p>
                <p className="text-white/80 text-[11px]" style={{ color: "rgba(255,255,255,0.80)" }}>{plural(upcomingTableReservations.length, 'table')} • {plural(upcomingRoomReservations.length, 'room')}</p>
              </div>
              <Clock className="h-7 w-7 text-white/75" />
            </div>
          </div>

          <div className="rounded-2xl p-4 text-white bg-gradient-to-br from-[#c2410c] via-[#ea580c] to-[#f97316] shadow-sm">
            <div className="flex items-center justify-between">
              <div>
                <p className="text-white/85 text-[11px] font-semibold uppercase tracking-wider">Available</p>
                <p className="text-2xl font-extrabold tabular-nums">{availableTables + availableRooms}</p>
                <p className="text-white/80 text-[11px]">{plural(availableTables, 'table')} • {plural(availableRooms, 'room')}</p>
              </div>
              <Building className="h-7 w-7 text-white/75" />
            </div>
          </div>
        </div>
      </div>

      {/* Main Content */}
      <div className="bg-white/90 dark:bg-gray-800/90 backdrop-blur-sm border border-white/30 dark:border-gray-700/30 rounded-3xl shadow-xl overflow-hidden">
        <div className="p-6">
          <Tabs defaultValue="reservations" className="space-y-6">
            <TabsList className="grid w-full grid-cols-4 bg-gradient-to-r from-blue-50 to-indigo-50 dark:from-blue-900/20 dark:to-indigo-900/20 p-1 rounded-xl">
              <TabsTrigger value="reservations" className="rounded-lg">All Bookings</TabsTrigger>
              <TabsTrigger value="waitlist" className="rounded-lg">Waitlist</TabsTrigger>
              <TabsTrigger value="availability" className="rounded-lg">Availability</TabsTrigger>
              <TabsTrigger value="communications" className="rounded-lg">Messages</TabsTrigger>
            </TabsList>

            <TabsContent value="reservations" className="space-y-4">
              {/* Quick Actions */}
              <div className="flex flex-wrap gap-3">
                <StandardizedButton
                  onClick={() => {
                    setReservationType('table');
                    setOpenReservationDialog(true);
                  }}
                  className="bg-gradient-to-r from-slate-50/80 via-white to-blue-50/80 hover:from-blue-50 hover:to-indigo-100 text-gray-800 font-semibold px-5 py-2.5 rounded-xl shadow-md hover:shadow-lg border border-blue-200/50 transition-all duration-300 flex items-center gap-2"
                >
                  <UtensilsCrossed className="h-4 w-4 text-blue-600" />
                  Book Table
                </StandardizedButton>
                <StandardizedButton
                  onClick={() => {
                    setReservationType('room');
                    setOpenReservationDialog(true);
                  }}
                  className="bg-gradient-to-r from-purple-500 to-pink-500 hover:from-purple-600 hover:to-pink-600 text-white font-semibold px-5 py-2.5 rounded-xl shadow-md hover:shadow-lg transition-all duration-300 flex items-center gap-2"
                >
                  <Building className="h-4 w-4" />
                  Book Room
                </StandardizedButton>
              </div>

              {/* Unified Reservations List */}
              <UnifiedReservationsList
                tableReservations={reservations}
                roomReservations={roomReservations}
                onUpdateTableStatus={handleUpdateTableStatus}
                onUpdateRoomStatus={handleUpdateRoomStatus}
                onDeleteTable={handleDeleteTable}
                onDeleteRoom={handleDeleteRoom}
              />
            </TabsContent>

            <TabsContent value="waitlist">
              <WaitlistManager />
            </TabsContent>

            <TabsContent value="availability">
              <TableAvailabilityHeatMap />
            </TabsContent>

            <TabsContent value="communications">
              <ReservationConfirmations />
            </TabsContent>
          </Tabs>
        </div>
      </div>

      {/* Reservation Dialog */}
      <UnifiedReservationDialog
        isOpen={openReservationDialog}
        onOpenChange={setOpenReservationDialog}
        type={reservationType}
        onSubmit={handleCreateReservation}
      />
    </div>
    </FeatureLock>
  );
};

export default Reservations;

