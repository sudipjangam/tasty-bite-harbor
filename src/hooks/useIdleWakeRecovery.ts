import { useCallback, useEffect, useRef } from "react";
import { App as CapacitorApp } from "@capacitor/app";
import { useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { isNativeApp } from "@/utils/platform";

export const APP_WAKE_EVENT = "app:wake";
/** Minimum idle time before visibility/focus/appStateChange triggers recovery (Oracle perf guard). */
export const WAKE_IDLE_THRESHOLD_MS = 60_000;
/** Minimum screen-on inactivity before the next pointerdown/touchstart triggers wake recovery. */
export const INTERACTION_IDLE_THRESHOLD_MS = 120_000;
/** Minimum spacing between recovery runs to prevent duplicate wake bursts. */
export const RECOVERY_COOLDOWN_MS = 10_000;
/** Coalescing debounce for simultaneous focus/visibility/appStateChange events. */
export const RECOVERY_DEBOUNCE_MS = 300;
/** Refresh auth token when expiring within this window (or already expired). */
export const SESSION_REFRESH_BUFFER_SEC = 120;
const ACTIVITY_UPDATE_THROTTLE_MS = 5_000;

export type WakeReason =
  | "visibilitychange"
  | "focus"
  | "pageshow"
  | "online"
  | "appStateChange"
  | "interaction"
  | "manual";

export interface AppWakeEventDetail {
  reason: WakeReason;
  idleMs: number;
  timestamp: number;
}

interface SupabaseLike {
  auth?: {
    getSession?: () => Promise<{
      data?: {
        session?: { expires_at?: number | null; access_token?: string | null } | null;
      };
    }>;
    refreshSession?: () => Promise<{
      data?: {
        session?: { access_token?: string | null } | null;
      };
    }>;
  };
  realtime?: {
    isConnected?: () => boolean;
    isConnecting?: () => boolean;
    connectionState?: () => string;
    connect?: () => void;
    setAuth?: (token: string) => unknown;
  };
}

export function isSessionExpiringSoon(
  expiresAtSec: number | null | undefined,
  nowMs: number = Date.now(),
  bufferSec: number = SESSION_REFRESH_BUFFER_SEC,
): boolean {
  if (typeof expiresAtSec !== "number" || !Number.isFinite(expiresAtSec)) {
    return false;
  }
  return expiresAtSec * 1000 - nowMs <= bufferSec * 1000;
}

export function shouldTriggerWakeRecovery(params: {
  reason: WakeReason;
  idleMs: number;
  sinceLastRecoveryMs: number;
  isOnline?: boolean;
}): boolean {
  const { reason, idleMs, sinceLastRecoveryMs, isOnline = true } = params;
  if (!isOnline) return false;
  if (reason !== "manual" && sinceLastRecoveryMs < RECOVERY_COOLDOWN_MS) {
    return false;
  }
  if (reason === "online" || reason === "manual") return true;
  if (reason === "interaction") {
    return idleMs >= INTERACTION_IDLE_THRESHOLD_MS;
  }
  return idleMs >= WAKE_IDLE_THRESHOLD_MS;
}

export async function refreshSessionIfNeeded(
  client: SupabaseLike = supabase as unknown as SupabaseLike,
  nowMs: number = Date.now(),
): Promise<boolean> {
  if (
    typeof client?.auth?.getSession !== "function" ||
    typeof client?.auth?.refreshSession !== "function"
  ) {
    return false;
  }
  try {
    const { data } = await client.auth.getSession();
    const session = data?.session;
    if (!session || !isSessionExpiringSoon(session.expires_at, nowMs)) {
      return false;
    }
    const refreshed = await client.auth.refreshSession();
    const newToken = refreshed?.data?.session?.access_token;
    if (newToken && typeof client.realtime?.setAuth === "function") {
      client.realtime.setAuth(newToken);
    }
    return Boolean(newToken);
  } catch {
    return false;
  }
}

export function reconnectRealtimeIfNeeded(
  client: SupabaseLike = supabase as unknown as SupabaseLike,
): boolean {
  const rt = client?.realtime;
  if (!rt || typeof rt.connect !== "function") return false;
  const state =
    typeof rt.connectionState === "function" ? rt.connectionState() : undefined;
  const isConnected =
    typeof rt.isConnected === "function" ? rt.isConnected() : state === "open";
  const isConnecting =
    (typeof rt.isConnecting === "function" && rt.isConnecting()) ||
    state === "connecting";

  if (!isConnected && !isConnecting) {
    try {
      rt.connect();
      return true;
    } catch {
      return false;
    }
  }
  return false;
}

/**
 * Single app-wide idle-wake coordinator for both Web and Capacitor Android.
 *
 * Handles:
 * - visibilitychange, focus, pageshow (bfcache), online, Capacitor appStateChange (>=60s idle)
 * - screen-on idle recovery on the next pointerdown/touchstart (>=2 min inactivity)
 *
 * On wake: refreshes Supabase auth session only if nearing expiry, reconnects dead
 * Realtime sockets, invalidates stale active React Query caches without spamming DB,
 * and dispatches `window` `'app:wake'` so non-RQ views can resubscribe/refetch.
 */
export function useIdleWakeRecovery() {
  const queryClient = useQueryClient();
  const lastActivityAtRef = useRef<number>(Date.now());
  const lastHiddenAtRef = useRef<number | null>(null);
  const lastRecoveryAtRef = useRef<number>(0);
  const inFlightRef = useRef<boolean>(false);
  const debounceTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const runRecovery = useCallback(
    async (reason: WakeReason, idleMsOverride?: number) => {
      const now = Date.now();
      const idleMs = idleMsOverride ?? now - lastActivityAtRef.current;
      const sinceLastRecoveryMs = now - lastRecoveryAtRef.current;
      const isOnline =
        typeof navigator === "undefined" || navigator.onLine !== false;

      if (inFlightRef.current) return;
      if (
        !shouldTriggerWakeRecovery({
          reason,
          idleMs,
          sinceLastRecoveryMs,
          isOnline,
        })
      ) {
        return;
      }

      inFlightRef.current = true;
      lastRecoveryAtRef.current = now;
      lastActivityAtRef.current = now;
      lastHiddenAtRef.current = null;

      try {
        await refreshSessionIfNeeded(supabase as unknown as SupabaseLike, now);
        reconnectRealtimeIfNeeded(supabase as unknown as SupabaseLike);

        // Only refetch active stale queries on idle wake (respects Oracle perf tuning).
        // On explicit 'online' recovery, refresh all active queries in case mutations were missed.
        if (reason === "online") {
          await queryClient.invalidateQueries({
            type: "active",
            refetchType: "active",
          });
        } else {
          await queryClient.invalidateQueries({
            type: "active",
            stale: true,
          });
        }

        if (typeof window !== "undefined") {
          window.dispatchEvent(
            new CustomEvent<AppWakeEventDetail>(APP_WAKE_EVENT, {
              detail: { reason, idleMs, timestamp: now },
            }),
          );
        }
      } catch {
        // Never let wake recovery crash the app shell
      } finally {
        inFlightRef.current = false;
      }
    },
    [queryClient],
  );

  const scheduleRecovery = useCallback(
    (reason: WakeReason, idleMsOverride?: number) => {
      if (reason === "interaction" || reason === "manual") {
        if (debounceTimerRef.current) {
          clearTimeout(debounceTimerRef.current);
          debounceTimerRef.current = null;
        }
        void runRecovery(reason, idleMsOverride);
        return;
      }

      if (debounceTimerRef.current) {
        clearTimeout(debounceTimerRef.current);
      }
      debounceTimerRef.current = setTimeout(() => {
        debounceTimerRef.current = null;
        void runRecovery(reason, idleMsOverride);
      }, RECOVERY_DEBOUNCE_MS);
    },
    [runRecovery],
  );

  useEffect(() => {
    const computeIdleMs = (now: number) => {
      const sinceActivity = now - lastActivityAtRef.current;
      const sinceHidden =
        lastHiddenAtRef.current !== null ? now - lastHiddenAtRef.current : 0;
      return Math.max(sinceActivity, sinceHidden);
    };

    const handleVisibilityChange = () => {
      const now = Date.now();
      if (document.visibilityState === "hidden") {
        lastHiddenAtRef.current = now;
      } else if (document.visibilityState === "visible") {
        scheduleRecovery("visibilitychange", computeIdleMs(now));
      }
    };

    const handleFocus = () => {
      scheduleRecovery("focus", computeIdleMs(Date.now()));
    };

    const handlePageShow = (event: PageTransitionEvent) => {
      if (event.persisted) {
        scheduleRecovery("pageshow", computeIdleMs(Date.now()));
      }
    };

    const handleOnline = () => {
      scheduleRecovery("online", computeIdleMs(Date.now()));
    };

    const handleInteraction = () => {
      const now = Date.now();
      const idleMs = now - lastActivityAtRef.current;
      if (idleMs >= INTERACTION_IDLE_THRESHOLD_MS) {
        lastActivityAtRef.current = now;
        scheduleRecovery("interaction", idleMs);
      } else if (idleMs >= ACTIVITY_UPDATE_THROTTLE_MS) {
        lastActivityAtRef.current = now;
      }
    };

    document.addEventListener("visibilitychange", handleVisibilityChange);
    window.addEventListener("focus", handleFocus);
    window.addEventListener("pageshow", handlePageShow);
    window.addEventListener("online", handleOnline);
    window.addEventListener("pointerdown", handleInteraction, {
      passive: true,
      capture: true,
    });
    window.addEventListener("touchstart", handleInteraction, {
      passive: true,
      capture: true,
    });

    let appListenerPromise: Promise<{ remove: () => Promise<void> }> | null =
      null;
    if (isNativeApp()) {
      const auth = supabase.auth as unknown as {
        startAutoRefresh?: () => void;
        stopAutoRefresh?: () => void;
      };
      auth?.startAutoRefresh?.();
      appListenerPromise = CapacitorApp.addListener(
        "appStateChange",
        ({ isActive }) => {
          const now = Date.now();
          if (!isActive) {
            lastHiddenAtRef.current = now;
            auth?.stopAutoRefresh?.();
          } else {
            auth?.startAutoRefresh?.();
            scheduleRecovery("appStateChange", computeIdleMs(now));
          }
        },
      );
    }

    return () => {
      if (debounceTimerRef.current) {
        clearTimeout(debounceTimerRef.current);
        debounceTimerRef.current = null;
      }
      document.removeEventListener("visibilitychange", handleVisibilityChange);
      window.removeEventListener("focus", handleFocus);
      window.removeEventListener("pageshow", handlePageShow);
      window.removeEventListener("online", handleOnline);
      window.removeEventListener("pointerdown", handleInteraction, true);
      window.removeEventListener("touchstart", handleInteraction, true);
      if (appListenerPromise) {
        appListenerPromise.then((l) => l.remove()).catch(() => {});
      }
    };
  }, [scheduleRecovery]);

  return { triggerRecovery: runRecovery };
}
