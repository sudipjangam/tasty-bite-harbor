import React, { useState, useEffect, useCallback, useMemo } from "react";
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription } from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Label } from "@/components/ui/label";
import { Printer, PrinterCheck, RefreshCw, Bluetooth, FileText, Receipt, Check, AlertCircle, Usb, Download, Signal, Settings } from "lucide-react";
import { useToast } from "@/hooks/use-toast";
import { thermalPrinterService } from "@/services/thermalPrinterService";
import { getPaperSize, setPaperSize, nativePrinterBridge, BluetoothDevice } from "@/services/nativePrinterBridge";
import { Capacitor } from "@capacitor/core";
import { App as CapacitorApp } from "@capacitor/app";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useNetworkStatus } from "@/contexts/NetworkStatusContext";
import { getCachedRestaurant } from "@/utils/offlineDB";
import {
  calculateBillTax,
  deriveGstConfigFromRestaurant,
  getDocumentTitle,
  isMeaningfulGstin,
} from "@/utils/gstConfig";
import { downloadKioskShortcut } from "@/utils/kioskShortcut";

interface QSRPrinterDialogProps {
  isOpen: boolean;
  onClose: () => void;
  onPrinterStateChange?: () => void;
}

export const QSRPrinterDialog: React.FC<QSRPrinterDialogProps> = ({
  isOpen,
  onClose,
  onPrinterStateChange,
}) => {
  const { toast } = useToast();
  const { restaurantId } = useRestaurantId();
  const { isOnline } = useNetworkStatus();
  const { data: restaurantInfo } = useQuery({
    queryKey: ["restaurant-info-pos", restaurantId],
    networkMode: "always",
    enabled: isOpen,
    staleTime: 1000 * 60 * 10,
    queryFn: async () => {
      const offline = !isOnline || (typeof navigator !== "undefined" && !navigator.onLine);
      if (offline && restaurantId) {
        return (await getCachedRestaurant(restaurantId)) || null;
      }
      const fullSelect =
        "id, name, address, phone, gstin, gst_registration_type, default_gst_rate, prices_include_tax, state_code, show_buyer_gstin_on_pos";
      const legacySelect = "id, name, address, phone, gstin";
      const isMissingColErr = (err: any) =>
        err?.code === "42703" ||
        err?.code === "PGRST204" ||
        /column|schema cache/i.test(String(err?.message || ""));
      try {
        let targetId = restaurantId;
        if (!targetId) {
          const { data: sessionData } = await supabase.auth.getSession();
          const uid = sessionData?.session?.user?.id;
          if (!uid) return null;
          const { data: profile } = await supabase
            .from("profiles")
            .select("restaurant_id")
            .eq("id", uid)
            .maybeSingle();
          targetId = profile?.restaurant_id || undefined;
        }
        if (!targetId) return null;
        const { data, error } = await supabase
          .from("restaurants")
          .select(fullSelect)
          .eq("id", targetId)
          .maybeSingle();
        if (!error) return data || (await getCachedRestaurant(targetId)) || null;
        if (!isMissingColErr(error)) throw error;
        const { data: legacyData, error: legacyErr } = await supabase
          .from("restaurants")
          .select(legacySelect)
          .eq("id", targetId)
          .maybeSingle();
        if (legacyErr) throw legacyErr;
        return legacyData || (await getCachedRestaurant(targetId)) || null;
      } catch {
        return restaurantId ? (await getCachedRestaurant(restaurantId)) || null : null;
      }
    },
  });
  const [paperSize, setPaperSizeState] = useState<"58" | "80">(getPaperSize);
  const [isConnected, setIsConnected] = useState(thermalPrinterService.isConnected());
  const [deviceName, setDeviceName] = useState<string | null>(thermalPrinterService.getDeviceName());
  const [isConnecting, setIsConnecting] = useState(false);
  const [isTestPrinting, setIsTestPrinting] = useState(false);
  const isNative = Capacitor.isNativePlatform() || typeof (window as any)?.bluetoothSerial !== "undefined";
  const [pairedDevices, setPairedDevices] = useState<BluetoothDevice[]>([]);
  const [nearbyDevices, setNearbyDevices] = useState<BluetoothDevice[]>([]);
  const [selectedDeviceAddress, setSelectedDeviceAddress] = useState<string>("");
  const [isLoadingDevices, setIsLoadingDevices] = useState(false);
  const [isScanningNearby, setIsScanningNearby] = useState(false);
  const [deviceError, setDeviceError] = useState<string | null>(null);

  const availableDevices = useMemo(() => {
    const seen = new Set<string>();
    const combined: Array<BluetoothDevice & { _paired: boolean }> = [];
    for (const d of pairedDevices) {
      if (!d.address || seen.has(d.address)) continue;
      seen.add(d.address);
      combined.push({ ...d, _paired: true });
    }
    for (const d of nearbyDevices) {
      if (!d.address || seen.has(d.address)) continue;
      seen.add(d.address);
      combined.push({ ...d, _paired: false });
    }
    return combined;
  }, [pairedDevices, nearbyDevices]);

  const pickPreferredAddress = useCallback((devices: BluetoothDevice[]) => {
    if (devices.length === 0) return;
    const savedAddr = localStorage.getItem("native_printer_bt_address");
    setSelectedDeviceAddress((prev) => {
      if (prev && devices.some((d) => d.address === prev)) return prev;
      if (savedAddr && devices.some((d) => d.address === savedAddr)) return savedAddr;
      const preferred =
        devices.find((d) => {
          const n = (d.name || "").toLowerCase();
          return (
            n.startsWith("kpc") ||
            n.startsWith("cn8") ||
            n.startsWith("pos") ||
            n.startsWith("mpt") ||
            n.startsWith("rpp") ||
            n.includes("print") ||
            n.includes("thermal")
          );
        }) || devices[0];
      return preferred.address;
    });
  }, []);

  const loadPairedDevices = useCallback(async (showErrorToast = false) => {
    if (!Capacitor.isNativePlatform() && typeof (window as any)?.bluetoothSerial === "undefined") return;
    setIsLoadingDevices(true);
    setDeviceError(null);
    try {
      const devices = await nativePrinterBridge.discoverBluetooth();
      setPairedDevices(devices);
      pickPreferredAddress(devices);
    } catch (e: any) {
      const msg = e?.message || "Could not load paired Bluetooth devices";
      console.warn("Failed to discover Bluetooth devices:", e);
      setDeviceError(msg);
      if (showErrorToast) {
        toast({
          variant: "destructive",
          title: "Bluetooth Devices Unavailable",
          description: msg,
        });
      }
    } finally {
      setIsLoadingDevices(false);
    }
  }, [pickPreferredAddress, toast]);

  const scanNearbyDevices = async () => {
    if (!Capacitor.isNativePlatform() && typeof (window as any)?.bluetoothSerial === "undefined") return;
    setIsScanningNearby(true);
    setDeviceError(null);
    setNearbyDevices([]);
    try {
      const discovered = await nativePrinterBridge.discoverUnpairedBluetooth((device) => {
        setNearbyDevices((prev) => {
          if (!device.address || prev.some((d) => d.address === device.address)) return prev;
          return [...prev, device];
        });
        pickPreferredAddress([device]);
      });
      if (discovered.length > 0) {
        setNearbyDevices(discovered);
        pickPreferredAddress(discovered);
      }
    } catch (e: any) {
      const msg = e?.message || "Failed to scan nearby Bluetooth devices";
      setDeviceError(msg);
      toast({
        variant: "destructive",
        title: "Bluetooth Scan Failed",
        description: msg,
      });
    } finally {
      setIsScanningNearby(false);
    }
  };

  useEffect(() => {
    if (!isOpen) return;
    setPaperSizeState(getPaperSize());
    setIsConnected(thermalPrinterService.isConnected());
    setDeviceName(thermalPrinterService.getDeviceName());

    if (!Capacitor.isNativePlatform() && typeof (window as any)?.bluetoothSerial === "undefined") {
      return;
    }

    void loadPairedDevices(false);
    if (!thermalPrinterService.isConnected() && localStorage.getItem("native_printer_bt_address")) {
      thermalPrinterService.tryAutoReconnect().then((ok) => {
        if (ok) {
          setIsConnected(true);
          setDeviceName(thermalPrinterService.getDeviceName());
        }
      });
    }

    let appStateHandle: { remove?: () => void } | null = null;
    if (Capacitor.isNativePlatform()) {
      CapacitorApp.addListener("appStateChange", ({ isActive }) => {
        if (isActive) {
          void loadPairedDevices(false);
        }
      })
        .then((handle) => {
          appStateHandle = handle;
        })
        .catch(() => {});
    }

    return () => {
      if (appStateHandle && typeof appStateHandle.remove === "function") {
        appStateHandle.remove();
      }
    };
  }, [isOpen, loadPairedDevices]);

  const handleSizeChange = (newSize: "58" | "80") => {
    setPaperSize(newSize);
    setPaperSizeState(newSize);
    toast({
      title: `Paper Size: ${newSize}mm`,
      description: `Format adjusted for ${newSize === "58" ? "32-column (58mm)" : "48-column (80mm)"} receipts`,
    });
    onPrinterStateChange?.();
  };

  const handleConnect = async () => {
    setIsConnecting(true);
    try {
      if (isConnected) {
        await thermalPrinterService.disconnect();
        setIsConnected(false);
        setDeviceName(null);
        toast({ title: "Printer Disconnected" });
      } else {
        const chosenDev = availableDevices.find(d => d.address === selectedDeviceAddress);
        await thermalPrinterService.connect(chosenDev?.address, chosenDev?.name);
        setIsConnected(thermalPrinterService.isConnected());
        setDeviceName(thermalPrinterService.getDeviceName());
        toast({
          title: "Printer Connected ✓",
          description: `Ready for ${paperSize}mm printing`,
        });
      }
      onPrinterStateChange?.();
    } catch (err: any) {
      toast({
        variant: "destructive",
        title: "Connection Failed",
        description: err.message || "Failed to connect to printer",
      });
    } finally {
      setIsConnecting(false);
    }
  };

  const handleTestKOT = async () => {
    setIsTestPrinting(true);
    try {
      await thermalPrinterService.printKOT({
        tableName: "Table 1",
        serverName: "Staff",
        items: [
          { name: "Paneer Butter Masala", quantity: 1, price: 240 },
          { name: "Garlic Naan", quantity: 2, price: 60, notes: "Crispy" },
        ],
        orderType: "dine_in",
        roundNumber: 1,
      });
      toast({ title: "Test KOT Sent ✓", description: `Printed in ${paperSize}mm format` });
    } catch (err: any) {
      toast({ variant: "destructive", title: "Test Print Failed", description: err.message });
    } finally {
      setIsTestPrinting(false);
    }
  };

  const handleTestBill = async () => {
    setIsTestPrinting(true);
    try {
      const scope = restaurantId || restaurantInfo?.id || "";
      const readCache = (key: string) => {
        try {
          return scope ? localStorage.getItem(key) : null;
        } catch {
          return null;
        }
      };
      const gstSource = restaurantInfo || {
        gstin: readCache(`cached_restaurant_gstin_${scope}`),
        gst_registration_type: readCache(`cached_restaurant_gst_registration_type_${scope}`),
        default_gst_rate: readCache(`cached_restaurant_default_gst_rate_${scope}`),
        prices_include_tax: (() => {
          const v = readCache(`cached_restaurant_prices_include_tax_${scope}`);
          return v === "true" ? true : v === "false" ? false : null;
        })(),
        state_code: readCache(`cached_restaurant_state_code_${scope}`),
        show_buyer_gstin_on_pos:
          readCache(`cached_restaurant_show_buyer_gstin_on_pos_${scope}`) === "true",
      };
      const gstConfig = deriveGstConfigFromRestaurant(gstSource as any);
      const isRegularGst = gstConfig.registrationType === "regular";
      const hasVisibleGstin =
        gstConfig.registrationType !== "none" && isMeaningfulGstin(gstConfig.gstin);
      const testSubtotal = 360;
      const testTax = calculateBillTax({
        amount: testSubtotal,
        rate: isRegularGst ? gstConfig.defaultGstRate : 0,
        inclusive: gstConfig.pricesIncludeTax,
        registrationType: gstConfig.registrationType,
      });

      await thermalPrinterService.printReceipt({
        restaurantName:
          restaurantInfo?.name ||
          readCache(`cached_restaurant_name_${scope}`) ||
          "Tasty Bite Restaurant",
        address:
          restaurantInfo?.address ||
          readCache(`cached_restaurant_address_${scope}`) ||
          "Main Street, City",
        phone:
          restaurantInfo?.phone ||
          readCache(`cached_restaurant_phone_${scope}`) ||
          "9876543210",
        gstin: hasVisibleGstin ? gstConfig.gstin : undefined,
        documentTitle: getDocumentTitle(gstConfig.registrationType),
        gstRegistrationType: gstConfig.registrationType,
        gstRate: isRegularGst ? gstConfig.defaultGstRate : 0,
        billNumber: "#999999",
        date: new Date().toLocaleDateString("en-IN", { day: "2-digit", month: "short", year: "numeric" }),
        time: new Date().toLocaleTimeString("en-IN", { hour: "2-digit", minute: "2-digit" }),
        tableName: "Table 1",
        customerName: "Guest",
        serverName: "Staff",
        items: [
          { name: "Paneer Butter Masala", quantity: 1, price: 240 },
          { name: "Garlic Naan", quantity: 2, price: 60 },
        ],
        subtotal: testTax.taxable,
        cgst: testTax.cgst,
        sgst: testTax.sgst,
        discount: 0,
        netAmount: testTax.total,
        currencySymbol: "₹",
      });
      toast({ title: "Test Bill Sent ✓", description: `Printed in ${paperSize}mm format` });
    } catch (err: any) {
      toast({ variant: "destructive", title: "Test Print Failed", description: err.message });
    } finally {
      setIsTestPrinting(false);
    }
  };

  return (
    <Dialog open={isOpen} onOpenChange={(open) => !open && onClose()}>
      <DialogContent className="sm:max-w-md p-6 rounded-3xl bg-white dark:bg-gray-900 border border-gray-200 dark:border-gray-800 shadow-2xl">
        <DialogHeader className="space-y-1">
          <div className="flex items-center gap-2.5">
            <div className="p-2 rounded-2xl bg-indigo-500/10 text-indigo-600 dark:text-indigo-400">
              <Printer className="w-5 h-5" />
            </div>
            <div>
              <DialogTitle className="text-lg font-bold text-gray-900 dark:text-white">
                Thermal Printer Setup
              </DialogTitle>
              <DialogDescription className="text-xs text-gray-500 dark:text-gray-400">
                Configure printer paper size & test KOT / bill output
              </DialogDescription>
            </div>
          </div>
        </DialogHeader>

        <div className="space-y-5 pt-3">
          {/* Paper Size Selection */}
          <div className="space-y-2">
            <Label className="text-xs font-semibold text-gray-700 dark:text-gray-300 uppercase tracking-wider">
              Paper Width Size
            </Label>
            <div className="grid grid-cols-2 gap-3">
              <button
                type="button"
                onClick={() => handleSizeChange("58")}
                className={`flex flex-col items-start p-3.5 rounded-2xl border-2 transition-all text-left ${
                  paperSize === "58"
                    ? "border-indigo-600 bg-indigo-50/60 dark:bg-indigo-950/40 text-indigo-900 dark:text-indigo-200 shadow-sm"
                    : "border-gray-200 dark:border-gray-800 hover:border-gray-300 dark:hover:border-gray-700 text-gray-600 dark:text-gray-400"
                }`}
              >
                <div className="flex items-center justify-between w-full mb-1">
                  <span className="font-bold text-sm">58 mm</span>
                  {paperSize === "58" && <Check className="w-4 h-4 text-indigo-600 dark:text-indigo-400" />}
                </div>
                <span className="text-[11px] opacity-80">2-inch (Standard Mobile POS)</span>
                <span className="text-[10px] font-mono mt-1 opacity-60">32 chars / line</span>
              </button>

              <button
                type="button"
                onClick={() => handleSizeChange("80")}
                className={`flex flex-col items-start p-3.5 rounded-2xl border-2 transition-all text-left ${
                  paperSize === "80"
                    ? "border-indigo-600 bg-indigo-50/60 dark:bg-indigo-950/40 text-indigo-900 dark:text-indigo-200 shadow-sm"
                    : "border-gray-200 dark:border-gray-800 hover:border-gray-300 dark:hover:border-gray-700 text-gray-600 dark:text-gray-400"
                }`}
              >
                <div className="flex items-center justify-between w-full mb-1">
                  <span className="font-bold text-sm">80 mm</span>
                  {paperSize === "80" && <Check className="w-4 h-4 text-indigo-600 dark:text-indigo-400" />}
                </div>
                <span className="text-[11px] opacity-80">3-inch (Desktop Receipt)</span>
                <span className="text-[10px] font-mono mt-1 opacity-60">48 chars / line</span>
              </button>
            </div>
          </div>

          {/* Native Paired Device Picker */}
          {isNative && !isConnected && (
            <div className="space-y-2 p-3 rounded-2xl bg-indigo-50/50 dark:bg-indigo-950/20 border border-indigo-100 dark:border-indigo-900/40">
              <div className="flex items-center justify-between gap-2">
                <Label className="text-[11px] font-semibold text-indigo-950 dark:text-indigo-200 flex items-center gap-1.5">
                  <Bluetooth className="w-3.5 h-3.5 text-indigo-600" />
                  Select Bluetooth Printer
                </Label>
                <div className="flex items-center gap-2.5">
                  <button
                    type="button"
                    onClick={() => void loadPairedDevices(true)}
                    disabled={isLoadingDevices || isScanningNearby}
                    className="text-[10px] text-indigo-600 dark:text-indigo-400 hover:underline flex items-center gap-1 disabled:opacity-50"
                  >
                    <RefreshCw className={`w-3 h-3 ${isLoadingDevices ? "animate-spin" : ""}`} />
                    Refresh
                  </button>
                  <button
                    type="button"
                    onClick={() => void scanNearbyDevices()}
                    disabled={isScanningNearby || isLoadingDevices}
                    className="text-[10px] text-purple-600 dark:text-purple-400 hover:underline flex items-center gap-1 disabled:opacity-50"
                  >
                    <Signal className={`w-3 h-3 ${isScanningNearby ? "animate-pulse" : ""}`} />
                    {isScanningNearby ? "Scanning..." : "Scan Nearby"}
                  </button>
                </div>
              </div>
              {deviceError && (
                <div className="flex items-start gap-1.5 rounded-xl bg-red-500/10 border border-red-500/25 px-2.5 py-2 text-[11px] text-red-600 dark:text-red-400">
                  <AlertCircle className="w-3.5 h-3.5 shrink-0 mt-0.5" />
                  <span>{deviceError}</span>
                </div>
              )}
              {availableDevices.length > 0 ? (
                <select
                  value={selectedDeviceAddress}
                  onChange={(e) => setSelectedDeviceAddress(e.target.value)}
                  className="w-full text-xs rounded-xl bg-white dark:bg-gray-800 border border-gray-200 dark:border-gray-700 py-2 px-2.5 text-gray-800 dark:text-gray-200 focus:outline-none focus:ring-1 focus:ring-indigo-500 font-medium"
                >
                  {availableDevices.map((d) => (
                    <option key={d.address} value={d.address}>
                      {d.name || "Unknown"} ({d.address}){d._paired ? "" : " [Nearby]"}
                    </option>
                  ))}
                </select>
              ) : !deviceError && (
                <div className="space-y-1.5">
                  <p className="text-[11px] text-amber-600 dark:text-amber-400">
                    No paired printers found. Pair in Android Bluetooth Settings or tap Scan Nearby.
                  </p>
                  <button
                    type="button"
                    onClick={() => void nativePrinterBridge.openBluetoothSettings()}
                    className="inline-flex items-center gap-1 text-[11px] font-medium text-indigo-600 dark:text-indigo-400 hover:underline"
                  >
                    <Settings className="w-3 h-3" />
                    Open Bluetooth Settings
                  </button>
                </div>
              )}
            </div>
          )}

          {/* Connection Status & Toggle */}
          <div className="p-3.5 rounded-2xl bg-gray-50 dark:bg-gray-800/50 border border-gray-100 dark:border-gray-700/60 flex items-center justify-between">
            <div className="flex items-center gap-3">
              <div className={`w-3 h-3 rounded-full ${isConnected ? "bg-emerald-500 animate-pulse" : "bg-gray-400"}`} />
              <div>
                <p className="text-xs font-bold text-gray-900 dark:text-white">
                  {isConnected ? (deviceName || "Connected") : "Disconnected"}
                </p>
                <p className="text-[11px] text-gray-500 dark:text-gray-400">
                  {isConnected ? `Ready (${paperSize}mm)` : "Bluetooth / LAN Printer"}
                </p>
              </div>
            </div>
            <Button
              size="sm"
              variant={isConnected ? "destructive" : "default"}
              onClick={handleConnect}
              disabled={isConnecting}
              className="rounded-xl text-xs h-8 px-3"
            >
              {isConnecting ? (
                <RefreshCw className="w-3.5 h-3.5 animate-spin mr-1" />
              ) : isConnected ? (
                "Disconnect"
              ) : (
                "Connect"
              )}
            </Button>
          </div>

          {/* Test Printing Actions */}
          <div className="space-y-2">
            <Label className="text-xs font-semibold text-gray-700 dark:text-gray-300 uppercase tracking-wider">
              Verify Output
            </Label>
            <div className="grid grid-cols-2 gap-2">
              <Button
                variant="outline"
                size="sm"
                onClick={handleTestKOT}
                disabled={!isConnected || isTestPrinting}
                className="gap-1.5 rounded-xl text-xs h-10 border-gray-200 dark:border-gray-700"
              >
                <FileText className="w-3.5 h-3.5 text-orange-500" />
                Test Print KOT
              </Button>
              <Button
                variant="outline"
                size="sm"
                onClick={handleTestBill}
                disabled={!isConnected || isTestPrinting}
                className="gap-1.5 rounded-xl text-xs h-10 border-gray-200 dark:border-gray-700"
              >
                <Receipt className="w-3.5 h-3.5 text-emerald-500" />
                Test Print Bill
              </Button>
            </div>
          </div>

          {/* USB Cable Silent Printing Shortcut */}
          {!Capacitor.isNativePlatform() && (
            <div className="p-3.5 rounded-2xl bg-amber-500/10 border border-amber-500/25 space-y-2">
              <div className="flex items-center gap-2">
                <Usb className="w-4 h-4 text-amber-600 dark:text-amber-400 shrink-0" />
                <p className="text-xs font-bold text-gray-900 dark:text-white">
                  USB Cable Printer (Direct Silent Print)
                </p>
              </div>
              <p className="text-[11px] text-gray-600 dark:text-gray-400 leading-relaxed">
                Using a USB cable printer? Download this 1-click Windows desktop shortcut to bypass Chrome's print popup and print directly to your thermal printer.
              </p>
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => {
                  downloadKioskShortcut();
                  toast({
                    title: "Shortcut Installer Downloaded ✓",
                    description: "Double-click the downloaded .bat file to place the Direct Print shortcut on your Desktop.",
                  });
                }}
                className="w-full gap-2 rounded-xl text-xs h-9 font-semibold bg-amber-500/15 border-amber-500/30 text-amber-700 dark:text-amber-300 hover:bg-amber-500/25"
              >
                <Download className="w-3.5 h-3.5" />
                Create Windows Desktop Shortcut (.bat)
              </Button>
            </div>
          )}
        </div>
      </DialogContent>
    </Dialog>
  );
};
