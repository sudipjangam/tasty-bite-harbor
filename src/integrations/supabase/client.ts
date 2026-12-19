
import { createClient } from '@supabase/supabase-js';

const ORACLE_ANON_KEY =
  'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJyb2xlIjoiYW5vbiIsImlzcyI6InN1cGFiYXNlIiwiaWF0IjoxNzk2NTI5MzY1LCJleHAiOjE5NTQyMDkzNjV9.-pmTYdgR04r31iQ9VSdYP4y02EObGTDi7XAEdJkx-Ew';
const rawSupabaseUrl =
  import.meta.env.VITE_SUPABASE_URL ||
  'https://api.swadeshisolutions.co.in';
const rawEnvAnonKey =
  import.meta.env.VITE_SUPABASE_ANON_KEY ||
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY;
// Avoid 401s if hosting dashboard env vars still inject the retired Cloud project's anon key.
const isRetiredCloudKey = rawEnvAnonKey?.includes('ImNsbXNvZXRrdG12aGF6Y3RsYW5z');
const supabaseAnonKey =
  rawEnvAnonKey && !isRetiredCloudKey ? rawEnvAnonKey : ORACLE_ANON_KEY;
export const SUPABASE_ANON_KEY = supabaseAnonKey;

if (!rawSupabaseUrl || !supabaseAnonKey) {
  throw new Error(
    'Missing Supabase credentials. Please ensure VITE_SUPABASE_URL and VITE_SUPABASE_ANON_KEY are set in your .env file.'
  );
}

// Support relative proxy URLs (e.g., "/api/supabase") by prepending the current origin.
// This is needed because the Supabase JS client requires a full HTTP/HTTPS URL,
// but we use a relative path to proxy through Vercel/Netlify to bypass ISP blocks (e.g., Jio).
const supabaseUrl = rawSupabaseUrl.startsWith('http')
  ? rawSupabaseUrl
  : `${window.location.origin}${rawSupabaseUrl}`;

export const supabase = createClient(supabaseUrl, supabaseAnonKey, {
  realtime: {
    // Netlify redirects only proxy HTTP, not WebSocket.
    // Point Realtime directly at Supabase to avoid WSS failures through the proxy.
    params: {
      apikey: supabaseAnonKey,
    },
  },
});

// Direct Supabase URL aligned with the configured endpoint (used for direct Storage/WebSocket URLs).
// Preserves direct VITE_SUPABASE_URL overrides and falls back when a relative proxy (/api/supabase) is active.
const rawDirectUrl =
  import.meta.env.VITE_SUPABASE_DIRECT_URL ||
  (rawSupabaseUrl.startsWith('http') && !rawSupabaseUrl.includes('/api/supabase')
    ? rawSupabaseUrl
    : 'https://api.swadeshisolutions.co.in');
export const SUPABASE_DIRECT_URL = rawDirectUrl.replace(/\/+$/, '');

// When using a proxy URL, override the realtime endpoint to connect directly to Supabase.
// Derived from SUPABASE_DIRECT_URL to avoid duplicate hardcoding.
if (!rawSupabaseUrl.startsWith('http')) {
  // @ts-ignore - accessing internal realtime client to set correct WSS endpoint
  supabase.realtime.endPoint = `${SUPABASE_DIRECT_URL.replace(/^http/, 'ws')}/realtime/v1/websocket`;
}

// Re-export types from their proper locations for backwards compatibility
export type { RoomFoodOrder, ReservationWithSpecialOccasion } from '@/types/rooms';
export type { PromotionCampaign, SentPromotion } from '@/types/promotions';
export type { OrderItem } from '@/types/orders';
