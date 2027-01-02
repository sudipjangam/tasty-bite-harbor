import { useState, useEffect, useCallback, useRef } from 'react';
import { useToast } from '@/hooks/use-toast';
import { supabase } from '@/integrations/supabase/client';
import { useRestaurantId } from '@/hooks/useRestaurantId';
import type { Room, RoomFoodOrder, RoomReservationSummary } from '@/types/rooms';

export type { Room, RoomFoodOrder, RoomReservationSummary };

interface ReservationFormData {
  customer_name: string;
  customer_email: string;
  customer_phone: string;
  start_date: Date;
  end_date: Date;
  notes: string;
  special_occasion: string;
  special_occasion_date: Date | null;
  marketing_consent: boolean;
}

const toLocalYmd = (d: Date) => {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
};

export const useRooms = () => {
  const { restaurantId, isLoading: restaurantLoading } = useRestaurantId();
  const [rooms, setRooms] = useState<Room[]>([]);
  const [loading, setLoading] = useState(true);
  const [authError, setAuthError] = useState<string | null>(null);
  const [roomFoodOrders, setRoomFoodOrders] = useState<Record<string, RoomFoodOrder[]>>({});
  const [activeReservationsByRoom, setActiveReservationsByRoom] = useState<
    Record<string, RoomReservationSummary>
  >({});
  const [refreshTick, setRefreshTick] = useState(0);
  const requestSeqRef = useRef(0);
  const { toast } = useToast();

  // Track auth/restaurant error once restaurantId hook finishes
  useEffect(() => {
    if (restaurantLoading) return;
    if (!restaurantId) {
      setAuthError('No restaurant associated with your account.');
      setRooms([]);
      setRoomFoodOrders({});
      setActiveReservationsByRoom({});
      setLoading(false);
    } else {
      setAuthError(null);
    }
  }, [restaurantId, restaurantLoading]);

  const fetchRoomFoodOrders = useCallback(
    async (roomIds: string[], reqId?: number) => {
      if (!restaurantId || roomIds.length === 0) {
        if (reqId === undefined || reqId === requestSeqRef.current) {
          setRoomFoodOrders({});
        }
        return;
      }
      try {
        const { data, error } = await supabase
          .from('room_food_orders')
          .select('*')
          .eq('restaurant_id', restaurantId)
          .in('room_id', roomIds)
          .neq('status', 'cancelled')
          .neq('status', 'completed');

        if (error) throw error;
        if (reqId !== undefined && reqId !== requestSeqRef.current) return;

        const ordersByRoom: Record<string, RoomFoodOrder[]> = {};
        (data || []).forEach((order: any) => {
          if (!ordersByRoom[order.room_id]) {
            ordersByRoom[order.room_id] = [];
          }
          ordersByRoom[order.room_id].push(order as RoomFoodOrder);
        });
        setRoomFoodOrders(ordersByRoom);
      } catch (error) {
        console.error('Error fetching room food orders:', error);
      }
    },
    [restaurantId],
  );

  const fetchActiveReservations = useCallback(
    async (roomIds: string[], reqId?: number) => {
      if (!restaurantId || roomIds.length === 0) {
        if (reqId === undefined || reqId === requestSeqRef.current) {
          setActiveReservationsByRoom({});
        }
        return;
      }
      try {
        const { data, error } = await supabase
          .from('reservations')
          .select(
            'id, room_id, customer_name, customer_phone, customer_email, start_time, end_time, status, notes, special_occasion, special_occasion_date, group_id, group_name',
          )
          .eq('restaurant_id', restaurantId)
          .in('room_id', roomIds)
          .in('status', ['checked_in', 'confirmed'])
          .order('start_time', { ascending: false });

        if (error) throw error;
        if (reqId !== undefined && reqId !== requestSeqRef.current) return;

        const map: Record<string, RoomReservationSummary> = {};
        // Prefer checked_in over confirmed when picking active guest card
        for (const row of (data || []) as RoomReservationSummary[]) {
          const existing = map[row.room_id];
          if (!existing || (existing.status !== 'checked_in' && row.status === 'checked_in')) {
            map[row.room_id] = row;
          }
        }
        setActiveReservationsByRoom(map);
      } catch (error) {
        console.error('Error fetching active reservations:', error);
      }
    },
    [restaurantId],
  );

  // Fetch rooms + occupied room food totals + active guest reservations (guarded against stale overlaps)
  useEffect(() => {
    let cancelled = false;
    const reqId = ++requestSeqRef.current;

    const fetchRooms = async () => {
      if (!restaurantId) return;
      try {
        const { data, error } = await supabase
          .from('rooms')
          .select('*')
          .eq('restaurant_id', restaurantId)
          .order('name');

        if (error) throw error;
        if (cancelled || reqId !== requestSeqRef.current) return;

        const normalized = (data || []).map((room) => ({
          ...room,
          price: Number(room.price) || 0,
          status: room.status || 'available',
        })) as Room[];

        setRooms(normalized);

        const allIds = normalized.map((r) => r.id);
        const occupiedIds = normalized
          .filter((r) => (r.status || '').toLowerCase() === 'occupied')
          .map((r) => r.id);

        await Promise.all([
          fetchRoomFoodOrders(occupiedIds, reqId),
          fetchActiveReservations(allIds, reqId),
        ]);
      } catch (error) {
        if (cancelled || reqId !== requestSeqRef.current) return;
        console.error('Error fetching rooms:', error);
        toast({
          variant: 'destructive',
          title: 'Error',
          description: 'Failed to fetch rooms. Please try again.',
        });
      } finally {
        if (!cancelled && reqId === requestSeqRef.current) {
          setLoading(false);
        }
      }
    };

    fetchRooms();
    return () => {
      cancelled = true;
      if (requestSeqRef.current === reqId) {
        requestSeqRef.current++;
      }
    };
  }, [restaurantId, toast, refreshTick, fetchRoomFoodOrders, fetchActiveReservations]);

  // Realtime sync scoped by active restaurantId
  useEffect(() => {
    if (!restaurantId || typeof supabase.channel !== 'function') return;
    let timer: ReturnType<typeof setTimeout> | null = null;
    const triggerRefresh = () => {
      if (timer) clearTimeout(timer);
      timer = setTimeout(() => setRefreshTick((t) => t + 1), 600);
    };
    const channel = supabase
      .channel(`rooms-live-${restaurantId}`)
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'rooms', filter: `restaurant_id=eq.${restaurantId}` },
        triggerRefresh,
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'room_food_orders', filter: `restaurant_id=eq.${restaurantId}` },
        triggerRefresh,
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'reservations', filter: `restaurant_id=eq.${restaurantId}` },
        triggerRefresh,
      )
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'check_ins', filter: `restaurant_id=eq.${restaurantId}` },
        triggerRefresh,
      )
      .subscribe();

    return () => {
      if (timer) clearTimeout(timer);
      supabase.removeChannel?.(channel);
    };
  }, [restaurantId]);

  // Add a new room
  const addRoom = async (newRoomData: Omit<Room, 'id' | 'restaurant_id'>) => {
    if (!restaurantId) {
      toast({
        variant: 'destructive',
        title: 'Error',
        description: 'No restaurant ID available. Please log in again.',
      });
      return false;
    }

    try {
      const { data, error } = await supabase
        .from('rooms')
        .insert([
          {
            name: newRoomData.name,
            capacity: newRoomData.capacity,
            price: newRoomData.price,
            status: newRoomData.status || 'available',
            restaurant_id: restaurantId,
          },
        ])
        .select();

      if (error) throw error;

      if (data?.[0]) {
        setRooms((prev) => [...prev, data[0] as Room]);
      }
      toast({
        title: 'Room Added',
        description: 'New room has been added successfully.',
      });
      return true;
    } catch (error) {
      console.error('Error adding room:', error);
      toast({
        variant: 'destructive',
        title: 'Error',
        description: 'Failed to add room. Please try again.',
      });
      return false;
    }
  };

  // Edit a room
  const editRoom = async (editedRoom: Room) => {
    try {
      const { error } = await supabase
        .from('rooms')
        .update({
          name: editedRoom.name,
          capacity: editedRoom.capacity,
          price: editedRoom.price,
          status: editedRoom.status,
        })
        .eq('id', editedRoom.id);

      if (error) throw error;

      setRooms((prev) =>
        prev.map((room) => (room.id === editedRoom.id ? { ...room, ...editedRoom } : room)),
      );

      toast({
        title: 'Room Updated',
        description: 'Room details have been updated successfully.',
      });
      return true;
    } catch (error) {
      console.error('Error updating room:', error);
      toast({
        variant: 'destructive',
        title: 'Error',
        description: 'Failed to update room. Please try again.',
      });
      return false;
    }
  };

  // Create a reservation — only mark room occupied if start_date is today or earlier
  const createReservation = async (room: Room, reservationData: ReservationFormData) => {
    if (!restaurantId) {
      toast({
        variant: 'destructive',
        title: 'Error',
        description: 'No restaurant ID available. Please log in again.',
      });
      return false;
    }

    try {
      const startTime = new Date(reservationData.start_date);
      startTime.setHours(12, 0, 0, 0);
      const endTime = new Date(reservationData.end_date);
      endTime.setHours(11, 0, 0, 0);
      if (endTime <= startTime) {
        endTime.setDate(startTime.getDate() + 1);
      }

      const todayYmd = toLocalYmd(new Date());
      const isStartingNow = toLocalYmd(startTime) <= todayYmd;

      const { error } = await supabase
        .from('reservations')
        .insert([
          {
            customer_name: reservationData.customer_name,
            customer_email: reservationData.customer_email || null,
            customer_phone: reservationData.customer_phone || null,
            room_id: room.id,
            start_time: startTime.toISOString(),
            end_time: endTime.toISOString(),
            notes: reservationData.notes || null,
            status: isStartingNow ? 'checked_in' : 'confirmed',
            restaurant_id: restaurantId,
            special_occasion: reservationData.special_occasion || null,
            special_occasion_date: reservationData.special_occasion_date
              ? toLocalYmd(reservationData.special_occasion_date)
              : null,
            marketing_consent: reservationData.marketing_consent,
          },
        ])
        .select();

      if (error) throw error;

      if (isStartingNow) {
        const { error: roomError } = await supabase
          .from('rooms')
          .update({ status: 'occupied' })
          .eq('id', room.id);
        if (roomError) throw roomError;
      }

      setRefreshTick((t) => t + 1);

      toast({
        title: isStartingNow ? 'Guest Checked In' : 'Reservation Confirmed',
        description: isStartingNow
          ? `${room.name} is now occupied.`
          : `${room.name} reserved starting ${toLocalYmd(startTime)}.`,
      });
      return true;
    } catch (error) {
      console.error('Error creating reservation:', error);
      toast({
        variant: 'destructive',
        title: 'Error',
        description: 'Failed to create reservation. Please try again.',
      });
      return false;
    }
  };

  // Get live pending food orders total for a room
  const getRoomFoodOrdersTotal = (roomId: string) => {
    const orders = roomFoodOrders[roomId] || [];
    return orders.reduce((sum, order) => sum + (Number(order.total) || 0), 0);
  };

  const refreshRooms = async () => {
    setRefreshTick((t) => t + 1);
  };

  return {
    rooms,
    loading: restaurantLoading || loading,
    restaurantId,
    authError,
    roomFoodOrders,
    activeReservationsByRoom,
    addRoom,
    editRoom,
    createReservation,
    getRoomFoodOrdersTotal,
    refreshRooms,
    fetchRoomFoodOrders,
  };
};
