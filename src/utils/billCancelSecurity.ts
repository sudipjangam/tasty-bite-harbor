import { supabase } from "@/integrations/supabase/client";
import { enqueueWrite, isPermanentSyncError } from "@/utils/syncManager";

const PIN_HASH_KEY_PREFIX = "tbh_mgr_pin_hash_";
const PIN_ATTEMPTS_KEY_PREFIX = "tbh_mgr_pin_attempts_";
const PBKDF2_ITERATIONS = 100_000;
const PBKDF2_PREFIX = `pbkdf2_sha256$${PBKDF2_ITERATIONS}$`;
const MAX_OFFLINE_ATTEMPTS = 5;
const OFFLINE_LOCKOUT_MS = 5 * 60 * 1000;

interface OfflinePinAttemptsState {
  count: number;
  lockoutUntil: number | null;
}

async function derivePinHashHex(
  restaurantId: string,
  pin: string,
): Promise<string> {
  const encoder = new TextEncoder();
  const keyMaterial = await crypto.subtle.importKey(
    "raw",
    encoder.encode(pin.trim()),
    { name: "PBKDF2" },
    false,
    ["deriveBits"],
  );
  const derivedBits = await crypto.subtle.deriveBits(
    {
      name: "PBKDF2",
      salt: encoder.encode(restaurantId),
      iterations: PBKDF2_ITERATIONS,
      hash: "SHA-256",
    },
    keyMaterial,
    256,
  );
  const hex = Array.from(new Uint8Array(derivedBits))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return `${PBKDF2_PREFIX}${hex}`;
}

function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

function readOfflinePinAttempts(restaurantId: string): OfflinePinAttemptsState {
  try {
    const raw = localStorage.getItem(`${PIN_ATTEMPTS_KEY_PREFIX}${restaurantId}`);
    if (!raw) return { count: 0, lockoutUntil: null };
    const parsed = JSON.parse(raw) as Partial<OfflinePinAttemptsState>;
    return {
      count: typeof parsed.count === "number" && parsed.count >= 0 ? parsed.count : 0,
      lockoutUntil: typeof parsed.lockoutUntil === "number" ? parsed.lockoutUntil : null,
    };
  } catch {
    return { count: 0, lockoutUntil: null };
  }
}

function writeOfflinePinAttempts(
  restaurantId: string,
  state: OfflinePinAttemptsState,
): void {
  try {
    localStorage.setItem(
      `${PIN_ATTEMPTS_KEY_PREFIX}${restaurantId}`,
      JSON.stringify(state),
    );
  } catch {
    // Ignore storage errors
  }
}

function clearOfflinePinAttempts(restaurantId: string): void {
  try {
    localStorage.removeItem(`${PIN_ATTEMPTS_KEY_PREFIX}${restaurantId}`);
  } catch {
    // Ignore storage errors
  }
}

function isGenuineNetworkError(err: unknown): boolean {
  if (typeof navigator !== "undefined" && navigator.onLine === false) {
    return true;
  }
  if (!err || typeof err !== "object") return false;
  const e = err as {
    message?: unknown;
    name?: unknown;
    code?: unknown;
    status?: unknown;
  };
  if (typeof e.code === "string" && e.code.trim().length > 0) {
    return false;
  }
  if (typeof e.status === "number" && e.status >= 400) {
    return false;
  }
  const msg = String(e.message ?? "").toLowerCase();
  const name = String(e.name ?? "").toLowerCase();
  if (name === "typeerror" && msg.includes("fetch")) {
    return true;
  }
  return (
    msg.includes("failed to fetch") ||
    msg.includes("networkerror") ||
    msg.includes("network request failed") ||
    msg.includes("load failed") ||
    msg.includes("err_internet_disconnected") ||
    msg.includes("err_network") ||
    msg.includes("fetch failed")
  );
}

export async function cacheManagerPinHash(
  restaurantId: string,
  pin: string,
): Promise<void> {
  try {
    const hash = await derivePinHashHex(restaurantId, pin);
    localStorage.setItem(`${PIN_HASH_KEY_PREFIX}${restaurantId}`, hash);
    clearOfflinePinAttempts(restaurantId);
  } catch {
    // Ignore storage/crypto errors
  }
}

async function verifyManagerPinOfflineDetailed(
  restaurantId: string,
  pin: string,
): Promise<{ status: "missing" | "locked_out" | "valid" | "invalid" }> {
  try {
    const cached = localStorage.getItem(`${PIN_HASH_KEY_PREFIX}${restaurantId}`);
    if (!cached) return { status: "missing" };

    const attempts = readOfflinePinAttempts(restaurantId);
    if (attempts.lockoutUntil !== null && Date.now() < attempts.lockoutUntil) {
      return { status: "locked_out" };
    }

    const hash = await derivePinHashHex(restaurantId, pin);
    if (timingSafeEqual(hash, cached)) {
      clearOfflinePinAttempts(restaurantId);
      return { status: "valid" };
    }

    const nextCount = attempts.count + 1;
    const locked = nextCount >= MAX_OFFLINE_ATTEMPTS;
    writeOfflinePinAttempts(restaurantId, {
      count: nextCount,
      lockoutUntil: locked ? Date.now() + OFFLINE_LOCKOUT_MS : null,
    });
    return { status: locked ? "locked_out" : "invalid" };
  } catch {
    return { status: "missing" };
  }
}

export async function verifyManagerPinOffline(
  restaurantId: string,
  pin: string,
): Promise<boolean | null> {
  const res = await verifyManagerPinOfflineDetailed(restaurantId, pin);
  if (res.status === "missing") return null;
  return res.status === "valid";
}

export interface ManagerPinSettings {
  hasPin: boolean;
  requirePin: boolean;
  alertOwner: boolean;
}

export async function getManagerCancelSettings(
  restaurantId: string,
): Promise<ManagerPinSettings> {
  try {
    const [{ data: hasPinData }, { data: settingsData }] = await Promise.all([
      supabase.rpc("check_manager_pin_exists" as any, {
        p_restaurant_id: restaurantId,
      }),
      supabase
        .from("restaurant_settings")
        .select("require_manager_pin_for_cancel, alert_owner_on_cancel")
        .eq("restaurant_id", restaurantId)
        .maybeSingle(),
    ]);

    const s = settingsData as {
      require_manager_pin_for_cancel?: boolean | null;
      alert_owner_on_cancel?: boolean | null;
    } | null;

    return {
      hasPin: Boolean(hasPinData),
      requirePin: s?.require_manager_pin_for_cancel ?? true,
      alertOwner: s?.alert_owner_on_cancel ?? true,
    };
  } catch {
    const hasOfflineHash = Boolean(
      localStorage.getItem(`${PIN_HASH_KEY_PREFIX}${restaurantId}`),
    );
    return {
      hasPin: hasOfflineHash,
      requirePin: true,
      alertOwner: true,
    };
  }
}

export interface VerifyPinResult {
  valid: boolean;
  lockedOut?: boolean;
  offlineUnavailable?: boolean;
}

async function runOfflinePinVerification(
  restaurantId: string,
  pin: string,
): Promise<VerifyPinResult> {
  const res = await verifyManagerPinOfflineDetailed(restaurantId, pin);
  switch (res.status) {
    case "missing":
      return { valid: false, offlineUnavailable: true };
    case "locked_out":
      return { valid: false, lockedOut: true };
    case "valid":
      return { valid: true };
    case "invalid":
      return { valid: false };
  }
}

export async function verifyManagerCancelPin(
  restaurantId: string,
  pin: string,
  isOffline: boolean,
): Promise<VerifyPinResult> {
  const cleanPin = pin.trim();
  if (!cleanPin) return { valid: false };

  if (isOffline) {
    return runOfflinePinVerification(restaurantId, cleanPin);
  }

  let data: unknown;
  let error: { message?: string; code?: string; status?: number } | null = null;
  try {
    const res = await supabase.rpc("verify_manager_pin" as any, {
      p_restaurant_id: restaurantId,
      p_pin: cleanPin,
    });
    data = res.data;
    error = res.error as typeof error;
  } catch (err) {
    if (isGenuineNetworkError(err)) {
      return runOfflinePinVerification(restaurantId, cleanPin);
    }
    throw err;
  }

  if (error) {
    if (error.message?.includes("LOCKED_OUT")) {
      return { valid: false, lockedOut: true };
    }
    if (isGenuineNetworkError(error)) {
      return runOfflinePinVerification(restaurantId, cleanPin);
    }
    throw error;
  }

  const valid = Boolean(data);
  if (valid) {
    await cacheManagerPinHash(restaurantId, cleanPin);
  }
  return { valid };
}

export interface LogBillCancelParams {
  restaurantId: string;
  restaurantName?: string | null;
  orderId?: string | null;
  kitchenOrderId?: string | null;
  billNumber?: string | null;
  customerName?: string | null;
  billAmount: number;
  paymentMethod?: string | null;
  orderStatusBefore?: string | null;
  attemptStatus: "approved" | "denied";
  attemptedBy?: string | null;
  attemptedByName: string;
  staffRole?: string | null;
  approvedByRole?: string | null;
  reason: string;
  itemsSummary?: string | null;
  source: "qsr_pos" | "orders" | "quickserve" | "rooms" | "pos";
  isOffline?: boolean;
}

const recentLogTimestamps = new Map<string, number>();
const DEDUPE_WINDOW_MS = 3000;

function capStr(value: string | null | undefined, max: number): string | null {
  if (!value) return null;
  const trimmed = value.trim();
  if (!trimmed) return null;
  return trimmed.length > max ? trimmed.slice(0, max) : trimmed;
}

export async function logBillCancellationAndNotify(
  params: LogBillCancelParams,
): Promise<void> {
  // Prevent accidental duplicate log ingestion on rapid double-clicks
  const dedupeKey = `${params.restaurantId}:${params.orderId || params.kitchenOrderId || params.billNumber || "bill"}:${params.attemptStatus}:${params.reason}`;
  const nowMs = Date.now();
  const lastMs = recentLogTimestamps.get(dedupeKey) ?? 0;
  if (nowMs - lastMs < DEDUPE_WINDOW_MS) {
    return;
  }
  recentLogTimestamps.set(dedupeKey, nowMs);
  if (recentLogTimestamps.size > 50) {
    const oldestKey = recentLogTimestamps.keys().next().value;
    if (oldestKey) recentLogTimestamps.delete(oldestKey);
  }

  const nowIso = new Date().toISOString();
  const logRow = {
    restaurant_id: params.restaurantId,
    restaurant_name: capStr(params.restaurantName, 80),
    order_id: params.orderId || null,
    kitchen_order_id: params.kitchenOrderId || null,
    bill_number: capStr(params.billNumber, 60),
    customer_name: capStr(params.customerName, 80),
    bill_amount: Number(params.billAmount) || 0,
    payment_method: capStr(params.paymentMethod, 30),
    order_status_before: capStr(params.orderStatusBefore, 30),
    attempt_status: params.attemptStatus,
    attempted_by: params.attemptedBy || null,
    attempted_by_name: capStr(params.attemptedByName, 80) || "Staff",
    staff_role: capStr(params.staffRole, 40),
    approved_by_role:
      params.attemptStatus === "approved"
        ? capStr(params.approvedByRole, 30) || "manager_pin"
        : null,
    reason: capStr(params.reason, 240),
    items_summary: capStr(params.itemsSummary, 160),
    source: capStr(params.source, 30) || "pos",
    created_at: nowIso,
  };

  if (params.isOffline) {
    await enqueueWrite("bill_cancellation_log", logRow, "insert");
    return;
  }

  try {
    const { error } = await supabase
      .from("bill_cancellation_logs" as any)
      .insert(logRow as any);
    if (error) {
      if (!isPermanentSyncError(error)) {
        await enqueueWrite("bill_cancellation_log", logRow, "insert");
      } else {
        console.warn("[BillCancelSecurity] Dropping unrecoverable audit log write:", error);
      }
    }
  } catch {
    await enqueueWrite("bill_cancellation_log", logRow, "insert");
  }

  // Fire instant WhatsApp alert via Edge Function (DB trigger handles owner_notifications + Push).
  // Single compact log table (bill_cancellation_logs) avoids duplicate audit_logs ingestion bloat.
  try {
    await supabase.functions.invoke("notify-bill-cancel", {
      body: {
        restaurantId: params.restaurantId,
        eventType: "bill_cancel_attempt",
        attemptStatus: params.attemptStatus,
        staffName: logRow.attempted_by_name,
        billNumber: logRow.bill_number || undefined,
        customerName: logRow.customer_name || undefined,
        billAmount: params.billAmount,
        paymentMethod: logRow.payment_method || undefined,
        reason: logRow.reason || params.reason,
        timestamp: nowIso,
      },
    });
  } catch {
    // Non-blocking WhatsApp alert
  }
}
