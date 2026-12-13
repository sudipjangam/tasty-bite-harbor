import React, { useState, useEffect, useMemo } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useAuth } from "@/hooks/useAuth";
import { useToast } from "@/hooks/use-toast";
import { formatDistanceToNow } from "date-fns";
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
  AlertDialogTrigger,
} from "@/components/ui/alert-dialog";
import {
  Laptop,
  Loader2,
  LogOut,
  RefreshCw,
  ShieldAlert,
  ShieldCheck,
  Smartphone,
  Clock,
  UserCheck,
} from "lucide-react";
import {
  clearStoredStaffPinSession,
  readStoredStaffPinSession,
} from "./StaffPinPortal";

interface DeviceSessionRow {
  id: string;
  restaurant_id: string;
  profile_id: string;
  role: string | null;
  device_label: string | null;
  signed_in_at: string;
  last_seen_at: string;
  revoked_at: string | null;
  staff_name?: string;
}

interface SignedInDevicesPanelProps {
  restaurantId?: string | null;
}

export const SignedInDevicesPanel: React.FC<SignedInDevicesPanelProps> = ({
  restaurantId: propRestaurantId,
}) => {
  const { restaurantId: hookRestaurantId } = useRestaurantId();
  const restaurantId = propRestaurantId || hookRestaurantId;
  const { user, isRole } = useAuth();
  const { toast } = useToast();
  const queryClient = useQueryClient();

  const [showRevoked, setShowRevoked] = useState(false);
  const [revokingId, setRevokingId] = useState<string | null>(null);
  const [revokingAll, setRevokingAll] = useState(false);

  const isManager = Boolean(
    user?.role_has_full_access ||
      isRole("owner") ||
      isRole("admin") ||
      isRole("manager")
  );

  const queryKey = useMemo(
    () => ["staff-device-sessions", restaurantId],
    [restaurantId]
  );

  const {
    data: sessions = [],
    isLoading,
    refetch,
  } = useQuery<DeviceSessionRow[]>({
    queryKey,
    enabled: Boolean(restaurantId && user),
    queryFn: async () => {
      if (!restaurantId) return [];

      const { data: rows, error } = await (supabase as any)
        .from("staff_device_sessions")
        .select("id, restaurant_id, profile_id, role, device_label, signed_in_at, last_seen_at, revoked_at")
        .eq("restaurant_id", restaurantId)
        .order("signed_in_at", { ascending: false })
        .limit(100);

      if (error) throw error;
      const sessionRows = (rows || []) as DeviceSessionRow[];
      if (sessionRows.length === 0) return [];

      const profileIds = Array.from(
        new Set(sessionRows.map((r) => r.profile_id).filter(Boolean))
      );

      const { data: profiles } = await supabase
        .from("profiles")
        .select("id, first_name, last_name, email")
        .in("id", profileIds);

      const nameMap = new Map<string, string>();
      for (const p of profiles || []) {
        const full = [p.first_name, p.last_name].filter(Boolean).join(" ").trim();
        nameMap.set(p.id, full || p.email || "Staff Member");
      }

      return sessionRows.map((row) => ({
        ...row,
        staff_name: nameMap.get(row.profile_id) || "Staff Member",
      }));
    },
    staleTime: 10_000,
  });

  // Realtime sync on staff_device_sessions
  useEffect(() => {
    if (!restaurantId || !user) return;
    const channel = supabase
      .channel(`staff-devices-${restaurantId}`)
      .on(
        "postgres_changes",
        {
          event: "*",
          schema: "public",
          table: "staff_device_sessions",
          filter: `restaurant_id=eq.${restaurantId}`,
        },
        () => {
          queryClient.invalidateQueries({ queryKey });
        }
      )
      .subscribe();

    return () => {
      supabase.removeChannel(channel);
    };
  }, [restaurantId, user, queryClient, queryKey]);

  const activeSessions = useMemo(
    () => sessions.filter((s) => !s.revoked_at),
    [sessions]
  );

  const displayedSessions = useMemo(
    () => (showRevoked ? sessions : activeSessions),
    [showRevoked, sessions, activeSessions]
  );

  const currentLocalSessionId = readStoredStaffPinSession()?.session_id || null;

  const handleSignOutDevice = async (session: DeviceSessionRow) => {
    if (!isManager) return;
    setRevokingId(session.id);
    try {
      const { error } = await (supabase as any)
        .from("staff_device_sessions")
        .update({ revoked_at: new Date().toISOString() })
        .eq("id", session.id)
        .is("revoked_at", null);

      if (error) throw error;

      if (currentLocalSessionId && currentLocalSessionId === session.id) {
        clearStoredStaffPinSession();
      }

      toast({
        title: "Device Signed Out",
        description: `${session.staff_name || "Staff"} on ${session.device_label || "device"} has been signed out.`,
      });
      queryClient.invalidateQueries({ queryKey });
    } catch (err) {
      toast({
        variant: "destructive",
        title: "Sign Out Failed",
        description:
          err instanceof Error ? err.message : "Could not revoke device session",
      });
    } finally {
      setRevokingId(null);
    }
  };

  const handleSignOutAll = async () => {
    if (!isManager || !restaurantId) return;
    setRevokingAll(true);
    try {
      const { error } = await (supabase as any)
        .from("staff_device_sessions")
        .update({ revoked_at: new Date().toISOString() })
        .eq("restaurant_id", restaurantId)
        .is("revoked_at", null);

      if (error) throw error;

      clearStoredStaffPinSession();
      toast({
        title: "All Devices Signed Out",
        description: "All active staff terminal sessions have been revoked.",
      });
      queryClient.invalidateQueries({ queryKey });
    } catch (err) {
      toast({
        variant: "destructive",
        title: "Sign Out All Failed",
        description:
          err instanceof Error ? err.message : "Could not revoke all sessions",
      });
    } finally {
      setRevokingAll(false);
    }
  };

  if (!isManager) {
    return (
      <Card className="bg-white/80 dark:bg-gray-900/70 border border-amber-200/70 dark:border-amber-800/40">
        <CardContent className="p-6 flex items-center gap-3 text-amber-800 dark:text-amber-200">
          <ShieldAlert className="w-5 h-5 flex-shrink-0" />
          <p className="text-sm font-medium">
            Manager or Owner access is required to view and remotely sign out staff devices.
          </p>
        </CardContent>
      </Card>
    );
  }

  return (
    <Card className="bg-white/85 dark:bg-gray-900/80 backdrop-blur-xl border border-white/30 dark:border-gray-700/60 shadow-xl rounded-2xl">
      <CardHeader className="pb-4">
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <div className="flex items-center gap-3">
            <div className="p-2.5 bg-gradient-to-br from-indigo-500 to-purple-600 rounded-xl shadow-md text-white">
              <Laptop className="w-5 h-5" />
            </div>
            <div>
              <div className="flex items-center gap-2">
                <CardTitle className="text-lg">Signed-In Staff Devices</CardTitle>
                <Badge className="bg-emerald-600 text-white text-xs">
                  {activeSessions.length} Active
                </Badge>
              </div>
              <CardDescription className="text-xs mt-0.5">
                Monitor active PIN sessions across floor tablets, kitchen KDS, and counters
              </CardDescription>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => setShowRevoked((v) => !v)}
              className="h-8 text-xs"
            >
              {showRevoked ? "Active Only" : "Show History"}
            </Button>
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => refetch()}
              disabled={isLoading}
              className="h-8 text-xs gap-1"
            >
              <RefreshCw className={`w-3.5 h-3.5 ${isLoading ? "animate-spin" : ""}`} />
              Refresh
            </Button>

            <AlertDialog>
              <AlertDialogTrigger asChild>
                <Button
                  type="button"
                  variant="destructive"
                  size="sm"
                  disabled={activeSessions.length === 0 || revokingAll}
                  className="h-8 text-xs gap-1.5"
                >
                  {revokingAll ? (
                    <Loader2 className="w-3.5 h-3.5 animate-spin" />
                  ) : (
                    <LogOut className="w-3.5 h-3.5" />
                  )}
                  Sign Out All Devices
                </Button>
              </AlertDialogTrigger>
              <AlertDialogContent>
                <AlertDialogHeader>
                  <AlertDialogTitle>Sign out all active devices?</AlertDialogTitle>
                  <AlertDialogDescription>
                    This will immediately revoke {activeSessions.length} active staff PIN{" "}
                    {activeSessions.length === 1 ? "session" : "sessions"} across all
                    terminals. Staff will need to re-enter their PIN to continue.
                  </AlertDialogDescription>
                </AlertDialogHeader>
                <AlertDialogFooter>
                  <AlertDialogCancel>Cancel</AlertDialogCancel>
                  <AlertDialogAction
                    onClick={handleSignOutAll}
                    className="bg-red-600 hover:bg-red-700"
                  >
                    Sign Out All Devices
                  </AlertDialogAction>
                </AlertDialogFooter>
              </AlertDialogContent>
            </AlertDialog>
          </div>
        </div>
      </CardHeader>

      <CardContent>
        {isLoading ? (
          <div className="flex items-center justify-center py-10 text-slate-500 text-sm gap-2">
            <Loader2 className="w-4 h-4 animate-spin" />
            Loading device sessions...
          </div>
        ) : displayedSessions.length === 0 ? (
          <div className="text-center py-10 border border-dashed border-slate-200 dark:border-gray-700 rounded-xl">
            <Smartphone className="w-8 h-8 text-slate-400 mx-auto mb-2" />
            <p className="text-sm font-medium text-slate-600 dark:text-slate-300">
              {showRevoked
                ? "No device login history yet"
                : "No active staff PIN device sessions"}
            </p>
            <p className="text-xs text-slate-400 mt-1">
              Staff sign-ins from the 4-Role PIN Portal appear here in real time.
            </p>
          </div>
        ) : (
          <div className="space-y-2.5">
            {displayedSessions.map((session) => {
              const isRevoked = Boolean(session.revoked_at);
              const isCurrentDevice = currentLocalSessionId === session.id;
              return (
                <div
                  key={session.id}
                  className={`flex flex-col sm:flex-row sm:items-center justify-between gap-3 rounded-xl border p-3.5 transition-colors ${
                    isRevoked
                      ? "bg-slate-50/70 dark:bg-gray-800/40 border-slate-200/70 dark:border-gray-800 opacity-75"
                      : "bg-white dark:bg-gray-900/70 border-slate-200 dark:border-gray-700"
                  }`}
                >
                  <div className="flex items-start gap-3 min-w-0">
                    <div
                      className={`p-2 rounded-lg flex-shrink-0 ${
                        isRevoked
                          ? "bg-slate-200 text-slate-500 dark:bg-gray-800"
                          : "bg-indigo-50 text-indigo-600 dark:bg-indigo-950/60 dark:text-indigo-300"
                      }`}
                    >
                      <UserCheck className="w-4 h-4" />
                    </div>
                    <div className="min-w-0 space-y-1">
                      <div className="flex items-center gap-2 flex-wrap">
                        <span className="font-bold text-sm text-slate-900 dark:text-white">
                          {session.staff_name}
                        </span>
                        <Badge
                          variant="outline"
                          className="capitalize text-[11px] font-semibold"
                        >
                          {session.role || "staff"}
                        </Badge>
                        {isCurrentDevice && !isRevoked && (
                          <Badge className="bg-blue-600 text-white text-[10px]">
                            This Device
                          </Badge>
                        )}
                        {isRevoked ? (
                          <Badge variant="secondary" className="text-[10px]">
                            Signed Out
                          </Badge>
                        ) : (
                          <Badge className="bg-emerald-100 text-emerald-800 hover:bg-emerald-100 text-[10px]">
                            <ShieldCheck className="w-3 h-3 mr-1" />
                            Active
                          </Badge>
                        )}
                      </div>

                      <div className="flex flex-wrap items-center gap-x-4 gap-y-1 text-xs text-slate-500 dark:text-slate-400">
                        <span className="inline-flex items-center gap-1 font-medium text-slate-700 dark:text-slate-300">
                          <Smartphone className="w-3.5 h-3.5" />
                          {session.device_label || "Unnamed Terminal"}
                        </span>
                        <span className="inline-flex items-center gap-1">
                          <Clock className="w-3 h-3" />
                          Signed in{" "}
                          {formatDistanceToNow(new Date(session.signed_in_at), {
                            addSuffix: true,
                          })}
                        </span>
                        <span>
                          Last seen{" "}
                          {formatDistanceToNow(new Date(session.last_seen_at), {
                            addSuffix: true,
                          })}
                        </span>
                      </div>
                    </div>
                  </div>

                  {!isRevoked && (
                    <Button
                      type="button"
                      variant="outline"
                      size="sm"
                      disabled={revokingId === session.id || revokingAll}
                      onClick={() => handleSignOutDevice(session)}
                      className="h-8 text-xs border-red-200 text-red-600 hover:bg-red-50 hover:text-red-700 gap-1.5 self-start sm:self-center flex-shrink-0"
                    >
                      {revokingId === session.id ? (
                        <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      ) : (
                        <LogOut className="w-3.5 h-3.5" />
                      )}
                      Sign Out
                    </Button>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </CardContent>
    </Card>
  );
};

export default SignedInDevicesPanel;
