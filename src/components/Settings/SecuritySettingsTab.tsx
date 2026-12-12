import React, { useEffect, useState } from "react";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import { Switch } from "@/components/ui/switch";
import { Label } from "@/components/ui/label";
import { Input } from "@/components/ui/input";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import {
  ShieldCheck,
  Fingerprint,
  Loader2,
  Lock,
  BellRing,
  Phone,
  CheckCircle2,
  KeyRound,
} from "lucide-react";
import { useBiometricAuth } from "@/hooks/useBiometricAuth";
import { isNativeApp } from "@/utils/platform";
import { useToast } from "@/components/ui/use-toast";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useAuth } from "@/hooks/useAuth";
import { supabase } from "@/integrations/supabase/client";
import { cacheManagerPinHash } from "@/utils/billCancelSecurity";

export const SecuritySettingsTab = () => {
  const { isAvailable, getBiometricEnabled, setBiometricEnabled, authenticate } =
    useBiometricAuth();
  const { restaurantId } = useRestaurantId();
  const { user, isRole } = useAuth();
  const [supported, setSupported] = useState(false);
  const [loading, setLoading] = useState(true);
  const [enabled, setEnabled] = useState(getBiometricEnabled());
  const { toast } = useToast();

  // Bill Cancel Prevention settings
  const [pinConfigured, setPinConfigured] = useState(false);
  const [requirePin, setRequirePin] = useState(true);
  const [alertOwner, setAlertOwner] = useState(true);
  const [ownerPhone, setOwnerPhone] = useState("");
  const [newPin, setNewPin] = useState("");
  const [loadingAntiTheft, setLoadingAntiTheft] = useState(true);
  const [savingPin, setSavingPin] = useState(false);
  const [savingPhone, setSavingPhone] = useState(false);

  const isOwnerOrAdmin = Boolean(
    user?.role_has_full_access ||
      (typeof isRole === "function" && (isRole("owner") || isRole("admin"))),
  );

  useEffect(() => {
    isAvailable().then((avail) => {
      setSupported(avail);
      setLoading(false);
    });
  }, [isAvailable]);

  useEffect(() => {
    if (!restaurantId) return;
    setLoadingAntiTheft(true);
    Promise.all([
      supabase.rpc("check_manager_pin_exists" as any, {
        p_restaurant_id: restaurantId,
      }),
      supabase
        .from("restaurant_settings")
        .select("require_manager_pin_for_cancel, alert_owner_on_cancel")
        .eq("restaurant_id", restaurantId)
        .maybeSingle(),
      supabase
        .from("restaurants")
        .select("owner_phone")
        .eq("id", restaurantId)
        .maybeSingle(),
    ])
      .then(([pinRes, settingsRes, restRes]) => {
        setPinConfigured(Boolean(pinRes.data));
        const s = settingsRes.data as {
          require_manager_pin_for_cancel?: boolean | null;
          alert_owner_on_cancel?: boolean | null;
        } | null;
        if (s) {
          setRequirePin(s.require_manager_pin_for_cancel ?? true);
          setAlertOwner(s.alert_owner_on_cancel ?? true);
        }
        if (restRes.data?.owner_phone) {
          setOwnerPhone(restRes.data.owner_phone);
        }
      })
      .finally(() => setLoadingAntiTheft(false));
  }, [restaurantId]);

  const handleToggle = async (checked: boolean) => {
    if (checked) {
      const success = await authenticate({
        reason: "Verify to enable App Lock",
      });
      if (success) {
        setBiometricEnabled(true);
        setEnabled(true);
        toast({
          title: "App Lock Enabled",
          description: "Biometric lock is now active.",
        });
      } else {
        toast({
          title: "Verification Failed",
          description: "Could not enable app lock.",
          variant: "destructive",
        });
      }
    } else {
      setBiometricEnabled(false);
      setEnabled(false);
      toast({
        title: "App Lock Disabled",
        description: "Biometric lock has been removed.",
      });
    }
  };

  const handleSaveManagerPin = async () => {
    if (!restaurantId) return;
    if (!/^\d{4,6}$/.test(newPin.trim())) {
      toast({
        title: "Invalid PIN",
        description: "Manager PIN must be 4 to 6 digits.",
        variant: "destructive",
      });
      return;
    }

    setSavingPin(true);
    try {
      const { error } = await supabase.rpc("set_manager_pin_by_owner" as any, {
        p_restaurant_id: restaurantId,
        p_pin: newPin.trim(),
      });
      if (error) throw error;
      await cacheManagerPinHash(restaurantId, newPin.trim());
      setPinConfigured(true);
      setNewPin("");
      toast({
        title: "Manager Cancel PIN Saved",
        description: "Cashiers now require this PIN to cancel any bill.",
      });
    } catch (err: any) {
      toast({
        title: "Failed to Update PIN",
        description: err?.message || "Only owner or admin can update PIN.",
        variant: "destructive",
      });
    } finally {
      setSavingPin(false);
    }
  };

  const handleToggleSetting = async (
    field: "require_manager_pin_for_cancel" | "alert_owner_on_cancel",
    value: boolean,
  ) => {
    if (!restaurantId) return;
    if (field === "require_manager_pin_for_cancel") setRequirePin(value);
    else setAlertOwner(value);

    const { error } = await supabase
      .from("restaurant_settings")
      .upsert(
        {
          restaurant_id: restaurantId,
          [field]: value,
          updated_at: new Date().toISOString(),
        } as any,
        { onConflict: "restaurant_id" },
      );

    if (error) {
      if (field === "require_manager_pin_for_cancel") setRequirePin(!value);
      else setAlertOwner(!value);
      toast({
        title: "Update Failed",
        description: error.message,
        variant: "destructive",
      });
    } else {
      toast({ title: "Security preference updated" });
    }
  };

  const handleSaveOwnerPhone = async () => {
    if (!restaurantId) return;
    setSavingPhone(true);
    try {
      const { error } = await supabase
        .from("restaurants")
        .update({ owner_phone: ownerPhone.trim() || null })
        .eq("id", restaurantId);
      if (error) throw error;
      toast({
        title: "Owner Alert Phone Saved",
        description: "WhatsApp cancel & cash variance alerts will be sent here.",
      });
    } catch (err: any) {
      toast({
        title: "Failed to Save Phone",
        description: err?.message || "Could not update owner phone.",
        variant: "destructive",
      });
    } finally {
      setSavingPhone(false);
    }
  };

  return (
    <div className="space-y-6">
      {/* Bill Cancel Theft Prevention Card */}
      <Card className="bg-white/90 dark:bg-gray-800/90 backdrop-blur-lg border border-white/30 dark:border-gray-700/30 rounded-3xl">
        <CardHeader>
          <div className="flex items-center justify-between flex-wrap gap-2">
            <CardTitle className="text-xl font-bold flex items-center gap-3">
              <Lock className="h-6 w-6 text-red-500" />
              Bill Cancel Theft Prevention
            </CardTitle>
            {pinConfigured ? (
              <Badge className="bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 border-emerald-500/30">
                <CheckCircle2 className="h-3.5 w-3.5 mr-1" />
                Manager PIN Active
              </Badge>
            ) : (
              <Badge variant="destructive">PIN Not Set</Badge>
            )}
          </div>
          <CardDescription>
            Block unauthorized bill cancellations with a Manager PIN, alert the
            owner instantly, and reconcile cash at shift end.
          </CardDescription>
        </CardHeader>

        <CardContent className="space-y-5">
          {loadingAntiTheft ? (
            <div className="py-6 flex justify-center">
              <Loader2 className="h-6 w-6 animate-spin text-muted-foreground" />
            </div>
          ) : (
            <>
              {/* Manager PIN setup */}
              <div className="p-4 bg-muted/50 rounded-2xl border border-muted space-y-3">
                <div>
                  <Label className="text-base font-semibold flex items-center gap-2">
                    <KeyRound className="h-4 w-4 text-primary" />
                    Manager Authorization PIN (4–6 digits)
                  </Label>
                  <p className="text-sm text-muted-foreground mt-0.5">
                    Required whenever any staff attempts to cancel or void a
                    bill. Wrong entries trigger ACCESS DENIED and alert the
                    owner.
                  </p>
                </div>
                {isOwnerOrAdmin ? (
                  <div className="flex flex-col sm:flex-row gap-2 max-w-md">
                    <Input
                      type="password"
                      inputMode="numeric"
                      maxLength={6}
                      placeholder={
                        pinConfigured
                          ? "Enter new 4–6 digit PIN to change"
                          : "Set 4–6 digit Manager PIN"
                      }
                      value={newPin}
                      onChange={(e) =>
                        setNewPin(e.target.value.replace(/\D/g, ""))
                      }
                      className="tracking-widest"
                    />
                    <Button
                      onClick={handleSaveManagerPin}
                      disabled={savingPin || newPin.length < 4}
                    >
                      {savingPin ? (
                        <Loader2 className="h-4 w-4 animate-spin mr-1" />
                      ) : null}
                      {pinConfigured ? "Update PIN" : "Set Manager PIN"}
                    </Button>
                  </div>
                ) : (
                  <p className="text-xs text-muted-foreground">
                    Only Owner or Admin can configure the Manager Cancel PIN.
                  </p>
                )}
              </div>

              {/* Require PIN Toggle */}
              <div className="flex items-center justify-between p-4 bg-muted/50 rounded-2xl border border-muted">
                <div className="space-y-1 pr-4">
                  <Label className="text-base font-semibold flex items-center gap-2">
                    <Lock className="h-4 w-4" /> Require Manager PIN for Bill
                    Cancels
                  </Label>
                  <p className="text-sm text-muted-foreground">
                    Prevent cashiers from cancelling or voiding bills on their
                    own.
                  </p>
                </div>
                <Switch
                  checked={requirePin}
                  disabled={!isOwnerOrAdmin}
                  onCheckedChange={(v) =>
                    handleToggleSetting("require_manager_pin_for_cancel", v)
                  }
                />
              </div>

              {/* Instant Owner Alert Toggle */}
              <div className="flex items-center justify-between p-4 bg-muted/50 rounded-2xl border border-muted">
                <div className="space-y-1 pr-4">
                  <Label className="text-base font-semibold flex items-center gap-2">
                    <BellRing className="h-4 w-4" /> Real-Time Owner Cancel
                    Alerts
                  </Label>
                  <p className="text-sm text-muted-foreground">
                    Notify owner phone (push + WhatsApp) whenever a cancel is
                    attempted or approved.
                  </p>
                </div>
                <Switch
                  checked={alertOwner}
                  disabled={!isOwnerOrAdmin}
                  onCheckedChange={(v) =>
                    handleToggleSetting("alert_owner_on_cancel", v)
                  }
                />
              </div>

              {/* Owner Alert Phone */}
              <div className="p-4 bg-muted/50 rounded-2xl border border-muted space-y-3">
                <div>
                  <Label className="text-base font-semibold flex items-center gap-2">
                    <Phone className="h-4 w-4 text-emerald-600" />
                    Owner Phone for WhatsApp Alerts
                  </Label>
                  <p className="text-sm text-muted-foreground mt-0.5">
                    Receives instant bill cancellation &amp; shift-end cash
                    mismatch alerts.
                  </p>
                </div>
                <div className="flex flex-col sm:flex-row gap-2 max-w-md">
                  <Input
                    type="tel"
                    placeholder="e.g. +919876543210"
                    value={ownerPhone}
                    disabled={!isOwnerOrAdmin}
                    onChange={(e) => setOwnerPhone(e.target.value)}
                  />
                  {isOwnerOrAdmin && (
                    <Button
                      variant="outline"
                      onClick={handleSaveOwnerPhone}
                      disabled={savingPhone}
                    >
                      {savingPhone ? (
                        <Loader2 className="h-4 w-4 animate-spin mr-1" />
                      ) : null}
                      Save Phone
                    </Button>
                  )}
                </div>
              </div>
            </>
          )}
        </CardContent>
      </Card>

      {/* Biometric App Lock Card */}
      <Card className="bg-white/90 dark:bg-gray-800/90 backdrop-blur-lg border border-white/30 dark:border-gray-700/30 rounded-3xl">
        <CardHeader>
          <CardTitle className="text-xl font-bold flex items-center gap-3">
            <ShieldCheck className="h-6 w-6 text-primary" /> Mobile App Lock
          </CardTitle>
          <CardDescription>
            {isNativeApp()
              ? "Manage your app's biometric security."
              : "App Lock is available on the native mobile app."}
          </CardDescription>
        </CardHeader>
        {isNativeApp() && (
          <CardContent className="space-y-6">
            <div className="flex items-center justify-between p-4 bg-muted/50 rounded-2xl border border-muted">
              <div className="space-y-1">
                <Label className="text-base font-semibold flex items-center gap-2">
                  <Fingerprint className="h-4 w-4" /> App Lock
                </Label>
                <p className="text-sm text-muted-foreground">
                  Require fingerprint, face, or PIN to open the app.
                </p>
              </div>
              {loading ? (
                <Loader2 className="h-5 w-5 animate-spin text-muted-foreground" />
              ) : (
                <Switch
                  checked={enabled}
                  onCheckedChange={handleToggle}
                  disabled={!supported}
                />
              )}
            </div>
            {!supported && !loading && (
              <p className="text-sm text-destructive px-2">
                * Your device does not support biometric authentication or it is
                not set up.
              </p>
            )}
          </CardContent>
        )}
      </Card>
    </div>
  );
};
