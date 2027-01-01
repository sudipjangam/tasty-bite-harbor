import React, { useEffect, useRef, useState } from "react";
import { Camera, Keyboard, ScanLine, X, AlertCircle } from "lucide-react";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
} from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { normalizeBarcode } from "@/utils/inventoryBarcode";

interface BarcodeScannerDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onScan: (code: string) => void;
  title?: string;
  description?: string;
}

type DetectedBarcode = { rawValue?: string };
type BarcodeDetectorInstance = {
  detect: (source: HTMLVideoElement) => Promise<DetectedBarcode[]>;
};
type BarcodeDetectorCtor = new (opts?: { formats?: string[] }) => BarcodeDetectorInstance;

export const BarcodeScannerDialog: React.FC<BarcodeScannerDialogProps> = ({
  open,
  onOpenChange,
  onScan,
  title = "Scan Barcode",
  description = "Point camera at barcode, use a USB/Bluetooth scanner, or enter the code manually.",
}) => {
  const [manualCode, setManualCode] = useState("");
  const [cameraError, setCameraError] = useState<string | null>(null);
  const [cameraActive, setCameraActive] = useState(false);
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const rafRef = useRef<number | null>(null);
  const detectedRef = useRef(false);
  const inputRef = useRef<HTMLInputElement | null>(null);

  const stopCamera = () => {
    if (rafRef.current !== null) {
      cancelAnimationFrame(rafRef.current);
      rafRef.current = null;
    }
    if (streamRef.current) {
      streamRef.current.getTracks().forEach((track) => track.stop());
      streamRef.current = null;
    }
    if (videoRef.current) {
      videoRef.current.srcObject = null;
    }
    setCameraActive(false);
  };

  useEffect(() => {
    if (!open) {
      stopCamera();
      setManualCode("");
      setCameraError(null);
      detectedRef.current = false;
      return;
    }

    detectedRef.current = false;
    setCameraError(null);
    const focusTimer = window.setTimeout(() => {
      inputRef.current?.focus();
    }, 120);

    const detectorCtor = (
      window as unknown as { BarcodeDetector?: BarcodeDetectorCtor }
    ).BarcodeDetector;

    if (!detectorCtor || !navigator.mediaDevices?.getUserMedia) {
      setCameraError(
        "Live camera barcode detection is unavailable on this browser. Use a USB/Bluetooth scanner or type the code below.",
      );
      return () => window.clearTimeout(focusTimer);
    }

    let cancelled = false;
    const startCamera = async () => {
      try {
        const stream = await navigator.mediaDevices.getUserMedia({
          video: { facingMode: { ideal: "environment" } },
          audio: false,
        });
        if (cancelled) {
          stream.getTracks().forEach((t) => t.stop());
          return;
        }
        streamRef.current = stream;
        const video = videoRef.current;
        if (!video) {
          stopCamera();
          return;
        }
        video.srcObject = stream;
        await video.play();
        if (cancelled) {
          stopCamera();
          return;
        }
        setCameraActive(true);

        const detector = new detectorCtor({
          formats: [
            "ean_13",
            "ean_8",
            "upc_a",
            "upc_e",
            "code_128",
            "code_39",
            "qr_code",
            "itf",
          ],
        });

        let lastTick = 0;
        const scanLoop = async (ts: number) => {
          if (cancelled || detectedRef.current) return;
          if (video.readyState >= 2 && ts - lastTick > 220) {
            lastTick = ts;
            try {
              const results = await detector.detect(video);
              const hit = results.find((r) => r.rawValue && r.rawValue.trim().length > 0);
              if (hit?.rawValue && !detectedRef.current && !cancelled) {
                detectedRef.current = true;
                const clean = hit.rawValue.trim();
                stopCamera();
                onOpenChange(false);
                onScan(clean);
                return;
              }
            } catch {
              // ignore transient frame errors
            }
          }
          rafRef.current = requestAnimationFrame(scanLoop);
        };
        rafRef.current = requestAnimationFrame(scanLoop);
      } catch (err) {
        if (!cancelled) {
          stopCamera();
          setCameraError(
            err instanceof Error && err.name === "NotAllowedError"
              ? "Camera permission denied. Type or scan with a hardware scanner below."
              : "Could not start camera scanner. Type or scan with a hardware scanner below.",
          );
        }
      }
    };

    void startCamera();

    return () => {
      cancelled = true;
      window.clearTimeout(focusTimer);
      stopCamera();
    };
  }, [open, onOpenChange, onScan]);

  const handleManualSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const clean = normalizeBarcode(manualCode);
    if (!clean) return;
    detectedRef.current = true;
    stopCamera();
    onOpenChange(false);
    onScan(clean);
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-[440px] rounded-2xl p-0 overflow-hidden">
        <div className="bg-gradient-to-r from-emerald-600 to-teal-600 px-5 py-4 text-white">
          <DialogHeader>
            <DialogTitle className="flex items-center gap-2 text-lg font-bold text-white">
              <ScanLine className="h-5 w-5" />
              {title}
            </DialogTitle>
            <DialogDescription className="text-white/85 text-xs">
              {description}
            </DialogDescription>
          </DialogHeader>
        </div>

        <div className="p-4 space-y-4">
          <div className="relative rounded-xl overflow-hidden bg-slate-950 aspect-[4/3] flex items-center justify-center border border-slate-800">
            <video
              ref={videoRef}
              playsInline
              muted
              className={`w-full h-full object-cover ${cameraActive ? "opacity-100" : "opacity-0"}`}
            />
            {cameraActive ? (
              <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
                <div className="w-56 h-36 rounded-xl border-2 border-emerald-400 shadow-[0_0_0_9999px_rgba(0,0,0,0.35)] relative">
                  <div className="absolute left-2 right-2 top-1/2 -translate-y-1/2 h-0.5 bg-emerald-400/90 animate-pulse" />
                </div>
              </div>
            ) : (
              <div className="absolute inset-0 flex flex-col items-center justify-center p-5 text-center text-slate-300 gap-2">
                {cameraError ? (
                  <AlertCircle className="h-7 w-7 text-amber-400" />
                ) : (
                  <Camera className="h-7 w-7 text-emerald-400 animate-pulse" />
                )}
                <p className="text-xs leading-relaxed">
                  {cameraError || "Starting camera scanner..."}
                </p>
              </div>
            )}
          </div>

          <form onSubmit={handleManualSubmit} className="space-y-2">
            <label
              htmlFor="manual-barcode-input"
              className="text-xs font-semibold text-gray-600 dark:text-gray-300 flex items-center gap-1.5"
            >
              <Keyboard className="h-3.5 w-3.5 text-emerald-600" />
              Enter / Hardware Scan Barcode
            </label>
            <div className="flex gap-2">
              <Input
                id="manual-barcode-input"
                ref={inputRef}
                value={manualCode}
                onChange={(e) => setManualCode(e.target.value)}
                placeholder="e.g. 8904482800948"
                className="font-mono"
                autoComplete="off"
              />
              <Button
                type="submit"
                disabled={!normalizeBarcode(manualCode)}
                className="bg-emerald-600 hover:bg-emerald-700 text-white shrink-0"
              >
                Use
              </Button>
            </div>
          </form>

          <div className="flex justify-end">
            <Button
              type="button"
              variant="outline"
              size="sm"
              onClick={() => onOpenChange(false)}
              className="gap-1.5"
            >
              <X className="h-3.5 w-3.5" />
              Close
            </Button>
          </div>
        </div>
      </DialogContent>
    </Dialog>
  );
};
