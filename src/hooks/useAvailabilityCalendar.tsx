import { useState, useEffect, useMemo } from "react";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import {
  addDays,
  startOfDay,
  eachDayOfInterval,
  isSameDay,
  isWithinInterval,
  isBefore,
} from "date-fns";

export interface Room {
  id: string;
  name: string;
  capacity: number;
  status: string;
  price: number;
  restaurant_id: string;
}

export interface Reservation {
  id: string;
  room_id: string;
  customer_name: string;
  customer_phone?: string;
  customer_email?: string;
  start_time: string;
  end_time: string;
  status: "pending" | "confirmed" | "checked_in" | "checked_out" | "cancelled";
  notes?: string;
  rooms?: { name: string; price: number };
}

export type CellStatus =
  | "available"
  | "reserved"
  | "occupied"
  | "cleaning"
  | "maintenance"
  | "past"
  | "checkout";

export interface CalendarCell {
  date: Date;
  room: Room;
  status: CellStatus;
  reservation?: Reservation;
  isSpanStart?: boolean;
  isSpanMiddle?: boolean;
  isSpanEnd?: boolean;
  spanLength?: number;
}

export type ViewMode = "week" | "twoWeek" | "month";

interface UseAvailabilityCalendarOptions {
  initialDate?: Date;
  initialViewMode?: ViewMode;
}

export const useAvailabilityCalendar = (
  options: UseAvailabilityCalendarOptions = {},
) => {
  const { initialDate = new Date(), initialViewMode = "twoWeek" } = options;
  const { restaurantId } = useRestaurantId();

  const [startDate, setStartDate] = useState<Date>(startOfDay(initialDate));
  const [viewMode, setViewMode] = useState<ViewMode>(initialViewMode);
  const [rooms, setRooms] = useState<Room[]>([]);
  const [reservations, setReservations] = useState<Reservation[]>([]);
  const [loading, setLoading] = useState(true);
  const { toast } = useToast();

  const endDate = useMemo(() => {
    switch (viewMode) {
      case "week":
        return addDays(startDate, 6);
      case "twoWeek":
        return addDays(startDate, 13);
      case "month":
        return addDays(startDate, 29);
      default:
        return addDays(startDate, 13);
    }
  }, [startDate, viewMode]);

  const dates = useMemo(
    () => eachDayOfInterval({ start: startDate, end: endDate }),
    [startDate, endDate],
  );

  // Fetch rooms scoped to active outlet
  useEffect(() => {
    if (!restaurantId) {
      setRooms([]);
      return;
    }

    const fetchRooms = async () => {
      try {
        const { data, error } = await supabase
          .from("rooms")
          .select("*")
          .eq("restaurant_id", restaurantId)
          .order("name");

        if (error) throw error;
        setRooms(data || []);
      } catch (error) {
        console.error("Error fetching rooms:", error);
        toast({
          variant: "destructive",
          title: "Error",
          description: "Failed to fetch rooms",
        });
      }
    };

    fetchRooms();
  }, [restaurantId, toast]);

  // Fetch reservations for the date range (inclusive end-of-day boundary)
  useEffect(() => {
    if (!restaurantId) {
      setReservations([]);
      setLoading(false);
      return;
    }

    const fetchReservations = async () => {
      setLoading(true);
      try {
        const rangeEnd = addDays(endDate, 1);
        const { data, error } = await supabase
          .from("reservations")
          .select(`*, rooms(name, price)`)
          .eq("restaurant_id", restaurantId)
          .gte("end_time", startDate.toISOString())
          .lte("start_time", rangeEnd.toISOString())
          .not("status", "in", '("cancelled","checked_out")');

        if (error) throw error;
        setReservations(data || []);
      } catch (error) {
        console.error("Error fetching reservations:", error);
        toast({
          variant: "destructive",
          title: "Error",
          description: "Failed to fetch reservations",
        });
      } finally {
        setLoading(false);
      }
    };

    fetchReservations();
  }, [restaurantId, startDate, endDate, toast]);

  const getCellStatus = (room: Room, date: Date): CalendarCell => {
    const today = startOfDay(new Date());
    const cellDate = startOfDay(date);

    if (isBefore(cellDate, today)) {
      return { date, room, status: "past" };
    }

    const matching = reservations.filter((res) => {
      if (res.room_id !== room.id) return false;
      const resStart = startOfDay(new Date(res.start_time));
      const resEnd = startOfDay(new Date(res.end_time));
      return (
        isWithinInterval(cellDate, { start: resStart, end: resEnd }) ||
        isSameDay(cellDate, resStart) ||
        isSameDay(cellDate, resEnd)
      );
    });

    const reservation =
      matching.find((r) => r.status === "checked_in") || matching[0];

    if (reservation) {
      const resStart = startOfDay(new Date(reservation.start_time));
      const resEnd = startOfDay(new Date(reservation.end_time));
      const isSpanStart = isSameDay(cellDate, resStart);
      const isSpanEnd = isSameDay(cellDate, resEnd);
      const isSpanMiddle = !isSpanStart && !isSpanEnd;
      const spanLength =
        Math.ceil((resEnd.getTime() - resStart.getTime()) / 86400000) + 1;

      let status: CellStatus = "reserved";
      if (reservation.status === "checked_in") {
        status = "occupied";
      } else if (isSameDay(cellDate, resEnd)) {
        status = "checkout";
      }

      return {
        date,
        room,
        status,
        reservation,
        isSpanStart,
        isSpanMiddle,
        isSpanEnd,
        spanLength,
      };
    }

    // Always reflect live physical room status on Today even if booking dates drifted
    if (isSameDay(cellDate, today)) {
      const st = (room.status || "available").toLowerCase();
      if (st === "occupied") {
        return { date, room, status: "occupied" };
      }
      if (st === "cleaning") {
        return { date, room, status: "cleaning" };
      }
      if (st === "maintenance") {
        return { date, room, status: "maintenance" };
      }
    }

    return { date, room, status: "available" };
  };

  const calendarGrid = useMemo(
    () =>
      rooms.map((room) => ({
        room,
        cells: dates.map((date) => getCellStatus(room, date)),
      })),
    [rooms, dates, reservations],
  );

  const goToToday = () => setStartDate(startOfDay(new Date()));

  const goToPrevious = () => {
    const delta = viewMode === "week" ? -7 : viewMode === "twoWeek" ? -14 : -30;
    setStartDate(addDays(startDate, delta));
  };

  const goToNext = () => {
    const delta = viewMode === "week" ? 7 : viewMode === "twoWeek" ? 14 : 30;
    setStartDate(addDays(startDate, delta));
  };

  const refresh = async () => {
    if (!restaurantId) return;
    setLoading(true);
    try {
      const rangeEnd = addDays(endDate, 1);
      const [roomsData, reservationsData] = await Promise.all([
        supabase
          .from("rooms")
          .select("*")
          .eq("restaurant_id", restaurantId)
          .order("name"),
        supabase
          .from("reservations")
          .select(`*, rooms(name, price)`)
          .eq("restaurant_id", restaurantId)
          .gte("end_time", startDate.toISOString())
          .lte("start_time", rangeEnd.toISOString())
          .not("status", "in", '("cancelled","checked_out")'),
      ]);

      if (roomsData.data) setRooms(roomsData.data);
      if (reservationsData.data) setReservations(reservationsData.data);
    } catch (error) {
      console.error("Error refreshing data:", error);
    } finally {
      setLoading(false);
    }
  };

  return {
    rooms,
    dates,
    calendarGrid,
    reservations,
    loading,
    startDate,
    endDate,
    viewMode,
    setViewMode,
    goToToday,
    goToPrevious,
    goToNext,
    refresh,
    restaurantId,
  };
};
