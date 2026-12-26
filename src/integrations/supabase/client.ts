
import { createClient } from '@supabase/supabase-js';

export const RESILIENT_GET_TIMEOUT_MS = 10_000;
export const RESILIENT_AUTH_TIMEOUT_MS = 12_000;
export const RESILIENT_MUTATION_TIMEOUT_MS = 25_000;
export const RESILIENT_RETRY_DELAY_MS = 250;

let lastSuccessfulRequestAt = 0;
let lastRealtimeHeartbeatStatus: string = 'init';
let lastRealtimeHeartbeatAt = 0;

export function getLastSuccessfulRequestAt(): number {
  return lastSuccessfulRequestAt;
}

export function getLastRealtimeHeartbeatStatus(): {
  status: string;
  at: number;
} {
  return { status: lastRealtimeHeartbeatStatus, at: lastRealtimeHeartbeatAt };
}

export interface ResilientFetchOptions {
  /** Per-attempt timeout (ms) for idempotent GET/HEAD reads. Default: 10000. */
  getTimeoutMs?: number;
  /** Timeout (ms) for non-idempotent API calls (skipped for Storage/binary uploads). Default: 25000. */
  mutationTimeoutMs?: number;
  /** Delay (ms) before the single retry on idempotent reads. Default: 250. */
  retryDelayMs?: number;
  /** Max retries for idempotent GET/HEAD reads only. Default: 1. */
  maxReadRetries?: number;
}

export function isIdempotentMethod(method: string): boolean {
  const upper = method.toUpperCase();
  return upper === 'GET' || upper === 'HEAD';
}

export function isRetryableReadStatus(status: number): boolean {
  return status === 502 || status === 503 || status === 504;
}

function isAbortError(error: unknown): boolean {
  if (!error || typeof error !== 'object') return false;
  return (error as { name?: unknown }).name === 'AbortError';
}

export function isRetryableReadError(error: unknown, callerAborted: boolean): boolean {
  if (callerAborted) return false;
  if (isAbortError(error)) return true;
  if (error instanceof TypeError) return true;
  if (error instanceof Error) {
    return /failed to fetch|load failed|networkerror|network request failed|fetch failed|econnreset|etimedout|socket hang up/i.test(
      error.message
    );
  }
  return false;
}

function isBinaryUploadBody(body: BodyInit | null | undefined): boolean {
  if (!body) return false;
  if (typeof FormData !== 'undefined' && body instanceof FormData) return true;
  if (typeof Blob !== 'undefined' && body instanceof Blob) return true;
  if (
    typeof ArrayBuffer !== 'undefined' &&
    (body instanceof ArrayBuffer || ArrayBuffer.isView(body))
  ) {
    return true;
  }
  return false;
}

function createTimeoutError(timeoutMs: number): Error {
  const message = `Request timed out after ${timeoutMs}ms`;
  if (typeof DOMException !== 'undefined') {
    return new DOMException(message, 'AbortError');
  }
  const err = new Error(message);
  err.name = 'AbortError';
  return err;
}

function isNavigatorOnline(): boolean {
  return typeof navigator === 'undefined' || navigator.onLine !== false;
}

function delayWithSignal(ms: number, signal?: AbortSignal | null): Promise<void> {
  if (ms <= 0) return Promise.resolve();
  return new Promise((resolve, reject) => {
    if (signal?.aborted) {
      reject(signal.reason ?? createTimeoutError(0));
      return;
    }
    const timer = setTimeout(() => {
      signal?.removeEventListener('abort', onAbort);
      resolve();
    }, ms);
    const onAbort = () => {
      clearTimeout(timer);
      reject(signal?.reason ?? createTimeoutError(0));
    };
    signal?.addEventListener('abort', onAbort, { once: true });
  });
}

function resolveRequestUrl(input: RequestInfo | URL): string {
  if (typeof input === 'string') return input;
  if (typeof URL !== 'undefined' && input instanceof URL) return input.toString();
  if (typeof Request !== 'undefined' && input instanceof Request) return input.url;
  return '';
}

function resolveRequestMethod(input: RequestInfo | URL, init?: RequestInit): string {
  if (init?.method) return init.method.toUpperCase();
  if (typeof Request !== 'undefined' && input instanceof Request) {
    return input.method.toUpperCase();
  }
  return 'GET';
}

/**
 * Wraps fetch with per-attempt timeouts and a SINGLE safe retry for idempotent
 * GET/HEAD reads hitting stale keep-alive sockets (TypeError / AbortError timeout)
 * or transient 502/503/504 gateway errors. Never retries POST/PATCH/PUT/DELETE.
 */
export function createResilientFetch(
  getFetchImpl: () => typeof fetch = () => globalThis.fetch,
  options: ResilientFetchOptions = {}
): typeof fetch {
  const getTimeoutMs = options.getTimeoutMs ?? RESILIENT_GET_TIMEOUT_MS;
  const mutationTimeoutMs = options.mutationTimeoutMs ?? RESILIENT_MUTATION_TIMEOUT_MS;
  const retryDelayMs = options.retryDelayMs ?? RESILIENT_RETRY_DELAY_MS;
  const maxReadRetries = options.maxReadRetries ?? 1;

  return async (input: RequestInfo | URL, init?: RequestInit): Promise<Response> => {
    const method = resolveRequestMethod(input, init);
    const urlStr = resolveRequestUrl(input);
    const idempotent = isIdempotentMethod(method);
    const isAuthRequest = urlStr.includes('/auth/v1/');
    const isStorageUpload =
      !idempotent && (urlStr.includes('/storage/v1/object/') || isBinaryUploadBody(init?.body));
    const timeoutMs = isStorageUpload
      ? 0
      : idempotent
        ? getTimeoutMs
        : isAuthRequest
          ? Math.min(mutationTimeoutMs, RESILIENT_AUTH_TIMEOUT_MS)
          : mutationTimeoutMs;
    const isRequestObj = typeof Request !== 'undefined' && input instanceof Request;
    const canCloneRequest = isRequestObj && !(input as Request).bodyUsed;
    const maxRetries = idempotent && (!isRequestObj || canCloneRequest) ? maxReadRetries : 0;
    const callerSignal = init?.signal ?? (isRequestObj ? (input as Request).signal : undefined);

    if (callerSignal?.aborted) {
      throw callerSignal.reason ?? createTimeoutError(0);
    }

    const fetchImpl = getFetchImpl();
    let lastError: unknown;

    for (let attempt = 0; attempt <= maxRetries; attempt++) {
      const attemptInput: RequestInfo | URL =
        isRequestObj && maxRetries > 0 && attempt < maxRetries
          ? (input as Request).clone()
          : input;

      let timeoutTimer: ReturnType<typeof setTimeout> | null = null;
      let timeoutFired = false;
      let controller: AbortController | null = null;
      let onCallerAbort: (() => void) | null = null;

      if (timeoutMs > 0 || callerSignal) {
        controller = new AbortController();
        if (callerSignal) {
          onCallerAbort = () => {
            controller?.abort(callerSignal.reason);
          };
          if (callerSignal.aborted) {
            onCallerAbort();
          } else {
            callerSignal.addEventListener('abort', onCallerAbort, { once: true });
          }
        }
        if (timeoutMs > 0) {
          timeoutTimer = setTimeout(() => {
            timeoutFired = true;
            controller?.abort(createTimeoutError(timeoutMs));
          }, timeoutMs);
        }
      }

      const attemptInit: RequestInit = controller
        ? { ...init, signal: controller.signal }
        : { ...init };

      try {
        const response = await fetchImpl(attemptInput, attemptInit);
        if (response.status < 500) {
          lastSuccessfulRequestAt = Date.now();
        }
        if (
          idempotent &&
          attempt < maxRetries &&
          isRetryableReadStatus(response.status) &&
          isNavigatorOnline() &&
          !callerSignal?.aborted
        ) {
          response.body?.cancel?.().catch(() => {});
          await delayWithSignal(retryDelayMs, callerSignal);
          continue;
        }
        return response;
      } catch (error) {
        lastError = error;
        const callerAborted = Boolean(callerSignal?.aborted);
        const canRetry =
          idempotent &&
          attempt < maxRetries &&
          !callerAborted &&
          isNavigatorOnline() &&
          (timeoutFired || isRetryableReadError(error, callerAborted));

        if (canRetry) {
          await delayWithSignal(retryDelayMs, callerSignal);
          continue;
        }

        if (timeoutFired && !callerAborted) {
          throw createTimeoutError(timeoutMs);
        }
        throw error;
      } finally {
        if (timeoutTimer !== null) clearTimeout(timeoutTimer);
        if (callerSignal && onCallerAbort) {
          callerSignal.removeEventListener('abort', onCallerAbort);
        }
      }
    }

    throw lastError ?? createTimeoutError(timeoutMs);
  };
}

const resilientFetch = createResilientFetch(() => globalThis.fetch);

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
  global: {
    fetch: resilientFetch,
  },
  realtime: {
    // Netlify redirects only proxy HTTP, not WebSocket.
    // Point Realtime directly at Supabase to avoid WSS failures through the proxy.
    params: {
      apikey: supabaseAnonKey,
    },
    heartbeatCallback: (status) => {
      lastRealtimeHeartbeatStatus = status;
      lastRealtimeHeartbeatAt = Date.now();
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
