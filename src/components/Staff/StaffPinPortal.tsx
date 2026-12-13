import React, { useState, useEffect, useCallback } from "react";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useToast } from "@/hooks/use-toast";
import { useQueryClient } from "@tanstack/react-query";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  ChefHat,
  CreditCard,
  Delete,
  KeyRound,
  Loader2,
  LogOut,
  MonitorSmartphone,
  ShieldCheck,
  UtensilsCrossed,
  CheckCircle2,
  RotateCcw,
} from "lucide-react";

export type QuickLoginRole = "waiter" | "kitchen" | "counter" | "manager";

export interface StaffPinSession {
  session_id: string;
  session_token: string;
  restaurant_id: string;
  profile_id: string;
  staff_name: string;
  role: string;
  device_label: string | null;
  signed_in_at: string;
}

export const STAFF_PIN_SESSION_KEY = "staff_pin_session";
export const STAFF_PIN_TOKEN_KEY = "staff_pin_session_token";

interface StaffPinPortalProps {
  restaurantId?: string | null;
  onSessionSuccess?: (session: StaffPinSession) => void;
}

const ROLE_CARDS: Array<{
  id: QuickLoginRole;
  title: string;
  subtitle: string;
  icon: React.ComponentType<{ className?: string }>;
  gradient: string;
  ring: string;
}> = [
  {
    id: "waiter",
    title: "Waiter",
    subtitle: "Tables, QR approvals & service",
    icon: UtensilsCrossed,
    gradient: "from-blue-500 to-indigo-600",
    ring: "ring-blue-500 border-blue-400 bg-blue-50/70 dark:bg-blue-950/40",
  },
  {
    id: "kitchen",
    title: "Kitchen",
    subtitle: "KDS tickets & prep queue",
    icon: ChefHat,
    gradient: "from-orange-500 to-amber-600",
    ring: "ring-orange-500 border-orange-400 bg-orange-50/70 dark:bg-orange-950/40",
  },
  {
    id: "counter",
    title: "Counter",
    subtitle: "Cashier, POS & quickserve",
    icon: CreditCard,
    gradient: "from-emerald-500 to-teal-600",
    ring: "ring-emerald-500 border-emerald-400 bg-emerald-50/70 dark:bg-emerald-950/40",
  },
  {
    id: "manager",
    title: "Manager",
    subtitle: "Overrides, shifts & devices",
    icon: ShieldCheck,
    gradient: "from-purple-500 to-pink-600",
    ring: "ring-purple-500 border-purple-400 bg-purple-50/70 dark:bg-purple-950/40",
  },
];

function detectDefaultDeviceLabel(): string {
  if (typeof navigator === "undefined") return "POS Terminal";
  const ua = navigator.userAgent || "";
  const isMobile = /Android|iPhone|iPad|Mobile/i.test(ua);
  const browser = /Edg/i.test(ua)
    ? "Edge"
    : /Chrome/i.test(ua)
      ? "Chrome"
      : /Safari/i.test(ua)
        ? "Safari"
        : /Firefox/i.test(ua)
          ? "Firefox"
          : "Browser";
  return `${isMobile ? "Mobile" : "Terminal"} · ${browser}`;
}

export function readStoredStaffPinSession(): StaffPinSession | null {
  try {
    const raw =
      sessionStorage.getItem(STAFF_PIN_SESSION_KEY) ||
      localStorage.getItem(STAFF_PIN_SESSION_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Partial<StaffPinSession>;
    if (!parsed.session_id || !parsed.session_token || !parsed.profile_id) {
      return null;
    }
    return parsed as StaffPinSession;
  } catch {
    return null;
  }
}

export function clearStoredStaffPinSession(): void {
  try {
    sessionStorage.removeItem(STAFF_PIN_SESSION_KEY);
    sessionStorage.removeItem(STAFF_PIN_TOKEN_KEY);
    localStorage.removeItem(STAFF_PIN_SESSION_KEY);
    localStorage.removeItem(STAFF_PIN_TOKEN_KEY);
    window.dispatchEvent(new Event("staff-pin-session-changed"));
  } catch {
    // Ignore storage errors
  }
}

export const StaffPinPortal: React.FC<StaffPinPortalProps> = ({
  restaurantId: propRestaurantId,
  onSessionSuccess,
}) => {
  const { restaurantId: hookRestaurantId } = useRestaurantId();
  const restaurantId = propRestaurantId || hookRestaurantId;
  const { toast } = useToast();
  const queryClient = useQueryClient();

  const [selectedRole, setSelectedRole] = useState<QuickLoginRole>("waiter");
  const [pin, setPin] = useState<string>("");
  const [deviceLabel, setDeviceLabel] = useState<string>(() =>
    detectDefaultDeviceLabel()
  );
  const [isVerifying, setIsVerifying] = useState(false);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const [activeSession, setActiveSession] = useState<StaffPinSession | null>(() =>
    readStoredStaffPinSession()
  );

  // Sync active session across storage or remote revocation
  useEffect(() => {
    const syncSession = () => setActiveSession(readStoredStaffPinSession());
    window.addEventListener("staff-pin-session-changed", syncSession);
    window.addEventListener("storage", syncSession);
    return () => {
      window.removeEventListener("staff-pin-session-changed", syncSession);
      window.removeEventListener("storage", syncSession);
    };
  }, []);

  // Watch active session row in Supabase so remote manager sign-out revokes this terminal
  useEffect(() => {
    if (!activeSession?.session_id) return;

    const channel = supabase
      .channel(`staff-pin-session-${activeSession.session_id}`)
      .on(
        "postgres_changes",
        {
          event: "UPDATE",
          schema: "public",
          table: "staff_device_sessions",
          filter: `id=eq.${activeSession.session_id}`,
        },
        (payload) => {
          const updated = payload.new as { revoked_at?: string | null };
          if (updated?.revoked_at) {
            clearStoredStaffPinSession();
            setActiveSession(null);
            toast({
              variant: "destructive",
              title: "Terminal Signed Out",
              description: "This device session was remotely signed out by a manager.",
            });
          }
        }
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [activeSession?.session_id, toast]);

  const handleDigit = useCallback((digit: string) => {
    setErrorMsg(null);
    setPin((prev) => (prev.length >= 8 ? prev : prev + digit));
  }, []);

  const handleBackspace = useCallback(() => {
    setErrorMsg(null);
    setPin((prev) => prev.slice(0, -1));
  }, []);

  const handleClear = useCallback(() => {
    setErrorMsg(null);
    setPin("");
  }, []);

  const handleVerifyPin = useCallback(async () => {
    if (!restaurantId) {
      setErrorMsg("No active restaurant selected.");
      return;
    }
    if (pin.trim().length < 4) {
      setErrorMsg("Enter at least a 4-digit PIN.");
      return;
    }

    setIsVerifying(true);
    setErrorMsg(null);
    try {
      const { data, error } = await (supabase as any).rpc(
        "verify_staff_pin_session",
        {
          p_restaurant_id: restaurantId,
          p_pin: pin.trim(),
          p_role: selectedRole,
          p_device_label: deviceLabel.trim() || detectDefaultDeviceLabel(),
        }
      );

      if (error) throw error;

      if (!data?.valid) {
        setErrorMsg(data?.error || "Invalid staff PIN for selected role.");
        setPin("");
        return;
      }

      const sessionObj: StaffPinSession = {
        session_id: data.session_id,
        session_token: data.session_token,
        restaurant_id: data.restaurant_id,
        profile_id: data.profile_id,
        staff_name: data.staff_name || "Staff Member",
        role: data.role || selectedRole,
        device_label: data.device_label || deviceLabel.trim() || null,
        signed_in_at: data.signed_in_at || new Date().toISOString(),
      };

      const serialized = JSON.stringify(sessionObj);
      sessionStorage.setItem(STAFF_PIN_SESSION_KEY, serialized);
      sessionStorage.setItem(STAFF_PIN_TOKEN_KEY, sessionObj.session_token);
      localStorage.setItem(STAFF_PIN_SESSION_KEY, serialized);
      localStorage.setItem(STAFF_PIN_TOKEN_KEY, sessionObj.session_token);
      window.dispatchEvent(new Event("staff-pin-session-changed"));

      setActiveSession(sessionObj);
      setPin("");
      queryClient.invalidateQueries({ queryKey: ["staff-device-sessions", restaurantId] });

      toast({
        title: `Signed in as ${sessionObj.staff_name}`,
        description: `Role: ${sessionObj.role.toUpperCase()} · ${sessionObj.device_label || "Terminal"}`,
      });
      onSessionSuccess?.(sessionObj);
    } catch (err) {
      const message =
        err instanceof Error ? err.message : "Failed to verify staff PIN";
      setErrorMsg(message);
      setPin("");
    } finally {
      setIsVerifying(false);
    }
  }, [restaurantId, pin, selectedRole, deviceLabel, queryClient, toast, onSessionSuccess]);

  const handleLockTerminal = async () => {
    if (!activeSession) return;
    try {
      await (supabase as any)
        .from("staff_device_sessions")
        .update({ revoked_at: new Date().toISOString() })
        .eq("id", activeSession.session_id);
      queryClient.invalidateQueries({ queryKey: ["staff-device-sessions", restaurantId] });
    } catch {
      // Clear local session regardless
    } finally {
      clearStoredStaffPinSession();
      setActiveSession(null);
      toast({
        title: "Terminal Locked",
        description: "Staff PIN session ended on this device.",
      });
    }
  };

  // Keyboard support for keypad
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      const target = e.target as HTMLElement | null;
      if (target && (target.tagName === "INPUT" || target.tagName === "TEXTAREA")) {
        return;
      }
      if (/^[0-9]$/.test(e.key)) {
        handleDigit(e.key);
      } else if (e.key === "Backspace") {
        handleBackspace();
      } else if (e.key === "Enter" && pin.length >= 4 && !isVerifying) {
        void handleVerifyPin();
      }
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [handleDigit, handleBackspace, handleVerifyPin, pin.length, isVerifying]);

  const selectedCard = ROLE_CARDS.find((r) => r.id === selectedRole) || ROLE_CARDS[0];

  return (
    <div className="space-y-6">
      {/* Active Quick Session Banner */}
      {activeSession && (
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 rounded-2xl border border-emerald-200 dark:border-emerald-800/60 bg-gradient-to-r from-emerald-50 to-teal-50 dark:from-emerald-950/40 dark:to-teal-950/30 p-4 shadow-sm">
          <div className="flex items-center gap-3">
            <div className="p-2.5 rounded-xl bg-emerald-600 text-white shadow-sm">
              <CheckCircle2 className="w-5 h-5" />
            </div>
            <div>
              <div className="flex items-center gap-2 flex-wrap">
                <span className="font-bold text-slate-900 dark:text-white">
                  {activeSession.staff_name}
                </span>
                <Badge className="bg-emerald-600 text-white capitalize">
                  {activeSession.role}
                </Badge>
              </div>
              <p className="text-xs text-slate-600 dark:text-slate-300 mt-0.5">
                Active terminal session · {activeSession.device_label || "Web Terminal"} · Since{" "}
                {new Date(activeSession.signed_in_at).toLocaleTimeString()}
              </p>
            </div>
          </div>
          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={handleLockTerminal}
            className="border-red-200 text-red-600 hover:bg-red-50 hover:text-red-700 gap-1.5 self-start sm:self-center"
          >
            <LogOut className="w-4 h-4" />
            Switch / Sign Out
          </Button>
        </div>
      )}

      <div className="grid grid-cols-1 lg:grid-cols-12 gap-6 items-start">
        {/* Left: 4 Role Cards */}
        <div className="lg:col-span-7 space-y-3">
          <div>
            <h3 className="text-lg font-bold text-slate-900 dark:text-white">
              1. Select Staff Role
            </h3>
            <p className="text-xs text-slate-500 dark:text-slate-400">
              Choose your station role and enter your personal POS PIN
            </p>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3.5">
            {ROLE_CARDS.map((card) => {
              const Icon = card.icon;
              const isSelected = selectedRole === card.id;
              return (
                <button
                  key={card.id}
                  type="button"
                  onClick={() => {
                    setSelectedRole(card.id);
                    setErrorMsg(null);
                  }}
                  className={`text-left rounded-2xl border p-4 transition-all duration-200 ${
                    isSelected
                      ? `ring-2 ${card.ring} shadow-md`
                      : "bg-white/80 dark:bg-gray-900/60 border-slate-200 dark:border-gray-700 hover:border-slate-300 hover:shadow-sm"
                  }`}
                >
                  <div className="flex items-start gap-3">
                    <div
                      className={`p-3 rounded-xl bg-gradient-to-br ${card.gradient} text-white shadow-sm flex-shrink-0`}
                    >
                      <Icon className="w-5 h-5" />
                    </div>
                    <div className="min-w-0">
                      <div className="flex items-center gap-2">
                        <span className="font-bold text-base text-slate-900 dark:text-white">
                          {card.title}
                        </span>
                        {isSelected && (
                          <Badge variant="secondary" className="text-[10px]">
                            Selected
                          </Badge>
                        )}
                      </div>
                      <p className="text-xs text-slate-500 dark:text-slate-400 mt-1">
                        {card.subtitle}
                      </p>
                    </div>
                  </div>
                </button>
              );
            })}
          </div>

          <div className="pt-2">
            <Label
              htmlFor="staff-pin-device-label"
              className="text-xs font-semibold text-slate-600 dark:text-slate-300 flex items-center gap-1.5 mb-1.5"
            >
              <MonitorSmartphone className="w-3.5 h-3.5" />
              Device / Terminal Label
            </Label>
            <Input
              id="staff-pin-device-label"
              value={deviceLabel}
              onChange={(e) => setDeviceLabel(e.target.value)}
              placeholder="e.g., Floor iPad 1, Kitchen KDS, Main Counter"
              maxLength={80}
              className="bg-white/90 dark:bg-gray-900/70"
            />
          </div>
        </div>

        {/* Right: PIN Keypad */}
        <Card className="lg:col-span-5 bg-white/90 dark:bg-gray-900/80 border border-slate-200/80 dark:border-gray-700 shadow-lg rounded-2xl">
          <CardHeader className="pb-3">
            <div className="flex items-center justify-between">
              <div className="flex items-center gap-2">
                <div
                  className={`p-2 rounded-lg bg-gradient-to-br ${selectedCard.gradient} text-white`}
                >
                  <KeyRound className="w-4 h-4" />
                </div>
                <div>
                  <CardTitle className="text-base">
                    {selectedCard.title} PIN Login
                  </CardTitle>
                  <CardDescription className="text-xs">
                    Enter 4–8 digit staff POS PIN
                  </CardDescription>
                </div>
              </div>
            </div>
          </CardHeader>

          <CardContent className="space-y-4">
            {/* PIN Dots Display */}
            <div className="rounded-xl bg-slate-100 dark:bg-gray-800 border border-slate-200 dark:border-gray-700 py-3.5 px-4 flex flex-col items-center justify-center min-h-[64px]">
              <div className="flex items-center gap-2.5">
                {[0, 1, 2, 3, 4, 5].map((idx) => {
                  const filled = idx < pin.length;
                  const extraDot = idx >= 4 && !filled;
                  if (extraDot) return null;
                  return (
                    <span
                      key={idx}
                      className={`w-3.5 h-3.5 rounded-full transition-all ${
                        filled
                          ? "bg-indigo-600 scale-110 shadow-sm"
                          : "bg-slate-300 dark:bg-gray-600"
                      }`}
                    />
                  );
                })}
                {pin.length > 6 && (
                  <span className="text-xs font-mono font-bold text-indigo-600">
                    +{pin.length - 6}
                  </span>
                )}
              </div>
              {pin.length === 0 && (
                <span className="text-[11px] text-slate-400 mt-1">
                  Tap digits or type PIN on keyboard
                </span>
              )}
            </div>

            {errorMsg && (
              <div className="rounded-lg bg-red-50 dark:bg-red-950/40 border border-red-200 dark:border-red-800 px-3 py-2 text-xs font-medium text-red-600 dark:text-red-300 text-center">
                {errorMsg}
              </div>
            )}

            {/* Numeric Keypad */}
            <div className="grid grid-cols-3 gap-2">
              {["1", "2", "3", "4", "5", "6", "7", "8", "9"].map((digit) => (
                <Button
                  key={digit}
                  type="button"
                  variant="outline"
                  disabled={isVerifying}
                  onClick={() => handleDigit(digit)}
                  className="h-12 text-lg font-bold rounded-xl bg-white dark:bg-gray-800 hover:bg-slate-50 dark:hover:bg-gray-700"
                >
                  {digit}
                </Button>
              ))}
              <Button
                type="button"
                variant="outline"
                disabled={isVerifying || pin.length === 0}
                onClick={handleClear}
                className="h-12 text-xs font-semibold rounded-xl text-slate-600"
                aria-label="Clear PIN"
              >
                <RotateCcw className="w-4 h-4 mr-1" />
                Clear
              </Button>
              <Button
                type="button"
                variant="outline"
                disabled={isVerifying}
                onClick={() => handleDigit("0")}
                className="h-12 text-lg font-bold rounded-xl bg-white dark:bg-gray-800 hover:bg-slate-50 dark:hover:bg-gray-700"
              >
                0
              </Button>
              <Button
                type="button"
                variant="outline"
                disabled={isVerifying || pin.length === 0}
                onClick={handleBackspace}
                className="h-12 rounded-xl text-slate-600"
                aria-label="Backspace"
              >
                <Delete className="w-5 h-5" />
              </Button>
            </div>

            <Button
              type="button"
              disabled={isVerifying || pin.length < 4 || !restaurantId}
              onClick={handleVerifyPin}
              className={`w-full h-11 rounded-xl font-bold text-white bg-gradient-to-r ${selectedCard.gradient} hover:opacity-95 shadow-md`}
            >
              {isVerifying ? (
                <>
                  <Loader2 className="w-4 h-4 mr-2 animate-spin" />
                  Verifying PIN...
                </>
              ) : (
                `Sign In as ${selectedCard.title}`
              )}
            </Button>
          </CardContent>
        </Card>
      </div>
    </div>
  );
};

export default StaffPinPortal;
