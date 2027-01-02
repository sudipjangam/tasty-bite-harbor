import React, { useState, useEffect } from "react";
import { Card, CardContent } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import {
  QrCode,
  Smartphone,
  Copy,
  Check,
  ShieldCheck,
  Clock,
  ArrowRight,
} from "lucide-react";
import { generateQRCodeImage } from "@/utils/qrCodeUtils";
import { useToast } from "@/hooks/use-toast";
import { formatEntityLabel } from "./entityLabel";

interface DynamicUPIQRCodeProps {
  amount: number;
  upiId: string;
  payeeName: string;
  orderNumber?: string;
  tableName?: string;
  entityType?: "table" | "room";
  onPaymentSuccess?: () => void;
}

export const DynamicUPIQRCode: React.FC<DynamicUPIQRCodeProps> = ({
  amount,
  upiId,
  payeeName,
  orderNumber,
  tableName,
  entityType = "table",
}) => {
  const { toast } = useToast();
  const [qrDataUrl, setQrDataUrl] = useState<string>("");
  const [copied, setCopied] = useState(false);
  const [timeLeft, setTimeLeft] = useState(300);

  const entityLabel = formatEntityLabel(entityType, tableName);
  const note = `Order ${orderNumber || ""} ${entityLabel}`.trim();
  const upiUrl = `upi://pay?pa=${encodeURIComponent(upiId)}&pn=${encodeURIComponent(
    payeeName,
  )}&am=${amount.toFixed(2)}&cu=INR&tn=${encodeURIComponent(note)}`;

  useEffect(() => {
    let mounted = true;
    generateQRCodeImage(upiUrl, { width: 320, margin: 2 })
      .then((url) => {
        if (mounted) setQrDataUrl(url);
      })
      .catch((err) => console.error("Error generating UPI QR:", err));

    return () => {
      mounted = false;
    };
  }, [upiUrl]);

  useEffect(() => {
    if (timeLeft <= 0) return;
    const interval = setInterval(() => {
      setTimeLeft((t) => Math.max(0, t - 1));
    }, 1000);
    return () => clearInterval(interval);
  }, [timeLeft]);

  const copyUpiId = () => {
    navigator.clipboard.writeText(upiId);
    setCopied(true);
    toast({ title: "UPI ID Copied", description: upiId });
    setTimeout(() => setCopied(false), 2000);
  };

  const minutes = Math.floor(timeLeft / 60);
  const seconds = timeLeft % 60;

  return (
    <Card className="rounded-3xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 shadow-lg overflow-hidden">
      {/* High-Contrast Swadeshi Navy Header (fixes unreadable dark text on purple/pink!) */}
      <div
        className="p-4 text-center"
        style={{
          background: "linear-gradient(135deg, #0f2547 0%, #1e3a8a 65%, #1d4ed8 100%)",
          color: "#ffffff",
        }}
      >
        <span className="inline-block px-2.5 py-0.5 rounded-full bg-white/15 text-white font-extrabold text-[10px] uppercase tracking-wider mb-1">
          Instant UPI Payment
        </span>
        <h3 className="text-xl font-black text-white" style={{ color: "#ffffff" }}>
          Scan &amp; Pay ₹{amount.toFixed(2)}
        </h3>
        <p className="text-xs text-blue-100 mt-0.5">
          {entityLabel} • GPay, PhonePe, Paytm
        </p>
      </div>

      <CardContent className="p-5 flex flex-col items-center space-y-4">
        <div className="relative p-3.5 rounded-3xl bg-white border border-slate-200 shadow-sm flex flex-col items-center">
          {qrDataUrl ? (
            <img
              src={qrDataUrl}
              alt="Dynamic UPI QR Code"
              className="w-52 h-52 rounded-2xl object-contain"
            />
          ) : (
            <div className="w-52 h-52 flex items-center justify-center">
              <QrCode className="w-12 h-12 text-slate-400 animate-pulse" />
            </div>
          )}

          <div className="mt-3 flex items-center justify-between w-full text-xs font-extrabold px-1 gap-2">
            <span className="text-[#0f2547] bg-blue-50 px-2.5 py-1 rounded-xl">
              {entityLabel}
            </span>
            <span className="flex items-center gap-1 text-[#c2410c] bg-orange-50 px-2.5 py-1 rounded-xl font-mono">
              <Clock className="w-3.5 h-3.5" />
              {String(minutes).padStart(2, "0")}:{String(seconds).padStart(2, "0")}
            </span>
          </div>
        </div>

        <div className="w-full space-y-2">
          <a
            href={upiUrl}
            className="w-full flex items-center justify-center gap-2 py-3 px-4 rounded-2xl bg-[#059669] hover:bg-[#047857] text-white font-black text-sm shadow-md transition-all text-center"
          >
            <Smartphone className="w-4 h-4" />
            Open UPI App (GPay / PhonePe / Paytm)
            <ArrowRight className="w-4 h-4" />
          </a>

          <div className="flex items-center justify-between p-2.5 rounded-2xl bg-slate-50 dark:bg-slate-800 border border-slate-200 dark:border-slate-700 text-xs">
            <div className="flex flex-col text-left pl-2 min-w-0">
              <span className="text-[10px] font-bold text-slate-400">PAYEE VPA / UPI ID</span>
              <span className="font-mono font-black text-slate-800 dark:text-slate-100 truncate">
                {upiId}
              </span>
            </div>

            <Button
              size="sm"
              variant="outline"
              onClick={copyUpiId}
              className="rounded-xl h-8 text-xs font-bold gap-1 shrink-0"
            >
              {copied ? <Check className="w-3.5 h-3.5 text-emerald-500" /> : <Copy className="w-3.5 h-3.5" />}
              {copied ? "Copied" : "Copy"}
            </Button>
          </div>
        </div>

        <div className="flex items-center gap-1.5 text-[11px] text-slate-400 font-semibold">
          <ShieldCheck className="w-4 h-4 text-emerald-500" />
          <span>Direct UPI Settlement • Verified by Staff</span>
        </div>
      </CardContent>
    </Card>
  );
};
