/**
 * Room & Hotel types matching Supabase schema (src/integrations/supabase/types.ts).
 */

export type RoomStatus = 'available' | 'occupied' | 'cleaning' | 'maintenance';

export interface Room {
  id: string;
  name: string;
  capacity: number;
  price: number;
  status: string | null;
  restaurant_id: string;
  created_at?: string;
  updated_at?: string;
}

export interface RoomFoodOrder {
  id: string;
  created_at: string;
  updated_at?: string;
  room_id: string;
  order_id: string | null;
  restaurant_id: string;
  customer_name: string;
  items: any;
  total: number;
  status: string;
}

export interface RoomReservationSummary {
  id: string;
  room_id: string;
  customer_name: string;
  customer_phone: string | null;
  customer_email: string | null;
  start_time: string;
  end_time: string;
  status: string | null;
  notes: string | null;
  special_occasion: string | null;
  special_occasion_date: string | null;
  group_id?: string | null;
  group_name?: string | null;
}

export interface ReservationWithSpecialOccasion {
  id: string;
  customer_name: string;
  customer_phone: string | null;
  special_occasion: string;
  special_occasion_date: string;
  room_id: string;
}
