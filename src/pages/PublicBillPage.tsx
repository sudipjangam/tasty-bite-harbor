import { useParams } from "react-router-dom";
import { useState, useEffect, useRef } from "react";
import { decodeBillData, type BillFormatParams } from "@/utils/billFormatter";
import {
  COMPOSITION_DECLARATION,
  type GstRegistrationType,
  getDocumentTitle,
  isMeaningfulGstin,
} from "@/utils/gstConfig";
import { supabase } from "@/integrations/supabase/client";

function getBillGstMeta(data: BillFormatParams) {
  const cgst = Number(data.cgst) || 0;
  const sgst = Number(data.sgst) || 0;
  const hasRestaurantGstin = isMeaningfulGstin(data.gstin);
  const mode: GstRegistrationType =
    data.gstRegistrationType ??
    (hasRestaurantGstin && cgst + sgst > 0 ? "regular" : "none");
  const docTitle = data.documentTitle || getDocumentTitle(mode);
  const showGstin = mode !== "none" && hasRestaurantGstin;
  const showBuyerGstin =
    mode === "regular" && isMeaningfulGstin(data.buyerGstin);
  const showTax =
    mode === "regular" && !data.isNonChargeable && (cgst > 0 || sgst > 0);
  const halfRate =
    data.gstRate !== undefined &&
    Number.isFinite(data.gstRate) &&
    data.gstRate > 0
      ? Number((data.gstRate / 2).toFixed(2))
      : null;
  const cgstLabel = halfRate !== null ? `CGST (${halfRate}%)` : "CGST";
  const sgstLabel = halfRate !== null ? `SGST (${halfRate}%)` : "SGST";
  return {
    mode,
    docTitle,
    showGstin,
    showBuyerGstin,
    showTax,
    cgst,
    sgst,
    cgstLabel,
    sgstLabel,
    restaurantGstin: showGstin ? data.gstin!.trim().toUpperCase() : undefined,
    buyerGstin: showBuyerGstin
      ? data.buyerGstin!.trim().toUpperCase()
      : undefined,
  };
}
import { Button } from "@/components/ui/button";
import {
  Download,
  Share2,
  Copy,
  CheckCircle2,
  AlertTriangle,
  Phone,
  User,
  Calendar,
  Hash,
  ShoppingBag,
  Sun,
  Moon,
  Sparkles,
} from "lucide-react";

import SwadeshiLogoImage from "@/assets/swadeshi-logo.png";

/**
 * PublicBillPage — Crisp, shareable digital receipt for WhatsApp bill links.
 * Accessible at /bill/:encodedData — no login required.
 * Supports both short IDs (Supabase fetch) and legacy base64 URLs.
 * Defaults to clean light paper receipt with optional Dark Mode toggle.
 */
const PublicBillPage = () => {
  const { encodedData } = useParams<{ encodedData: string }>();
  const [billData, setBillData] = useState<BillFormatParams | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);
  const [shareSuccess, setShareSuccess] = useState(false);
  const [logoFailed, setLogoFailed] = useState(false);
  const [footerLogoFailed, setFooterLogoFailed] = useState(false);
  const [isDark, setIsDark] = useState<boolean>(() => {
    if (typeof window === "undefined") return false;
    try {
      return localStorage.getItem("public_bill_theme") === "dark";
    } catch {
      return false;
    }
  });
  const billRef = useRef<HTMLDivElement>(null);

  const toggleTheme = () => {
    setIsDark((prev) => {
      const next = !prev;
      try {
        localStorage.setItem("public_bill_theme", next ? "dark" : "light");
      } catch {
        // ignore storage errors
      }
      return next;
    });
  };

  useEffect(() => {
    setLogoFailed(false);
  }, [billData?.logoUrl]);

  useEffect(() => {
    const loadBillData = async () => {
      try {
        if (!encodedData) throw new Error("No bill data provided");

        // Short IDs are 8 hex chars — fetch from Supabase
        // Legacy base64 URLs are much longer
        if (encodedData.length <= 12) {
          const { data, error: fetchError } = await (supabase as any)
            .from("shared_bills")
            .select("bill_data")
            .eq("short_id", encodedData)
            .single();

          if (fetchError || !data) {
            throw new Error("Bill not found");
          }

          setBillData(data.bill_data as BillFormatParams);
        } else {
          // Legacy: decode base64 from URL
          const data = decodeBillData(encodedData);
          setBillData(data);
        }
      } catch (err) {
        console.error("Error loading bill data:", err);
        setError("This bill link is invalid or has expired.");
      }
    };

    loadBillData();
  }, [encodedData]);

  const currencySymbol = billData?.currencySymbol || "₹";

  const handleCopyBill = async () => {
    if (!billData) return;
    const gstMeta = getBillGstMeta(billData);
    const lines: string[] = [];
    lines.push(gstMeta.docTitle);
    lines.push(`Bill from ${billData.restaurantName}`);
    if (gstMeta.restaurantGstin) lines.push(`GSTIN: ${gstMeta.restaurantGstin}`);
    if (gstMeta.mode === "composition") lines.push(COMPOSITION_DECLARATION);
    if (billData.orderDate) lines.push(`Date: ${billData.orderDate}`);
    if (gstMeta.buyerGstin) lines.push(`Buyer GSTIN: ${gstMeta.buyerGstin}`);
    lines.push("---");
    billData.items.forEach((item) => {
      lines.push(
        `${item.quantity}x ${item.name} — ${currencySymbol}${(item.price * item.quantity).toFixed(2)}`,
      );
    });
    lines.push("---");
    lines.push(`Subtotal: ${currencySymbol}${billData.subtotal.toFixed(2)}`);
    if (billData.discount && billData.discount > 0) {
      if (billData.discountNotes) {
        billData.discountNotes.split(' + ').forEach(note => {
          lines.push(`  ${note}`);
        });
        lines.push(`Total Discount: -${currencySymbol}${billData.discount.toFixed(2)}`);
      } else {
        lines.push(`Discount: -${currencySymbol}${billData.discount.toFixed(2)}`);
      }
    }
    if (gstMeta.showTax && gstMeta.cgst > 0) {
      lines.push(`${gstMeta.cgstLabel}: ${currencySymbol}${gstMeta.cgst.toFixed(2)}`);
    }
    if (gstMeta.showTax && gstMeta.sgst > 0) {
      lines.push(`${gstMeta.sgstLabel}: ${currencySymbol}${gstMeta.sgst.toFixed(2)}`);
    }
    lines.push(
      `Total: ${currencySymbol}${billData.total.toFixed(2)}${billData.isNonChargeable ? " (Non-Chargeable)" : ""}`,
    );
    if (billData.paymentMethod) {
      lines.push(`Paid via: ${billData.paymentMethod}`);
    }
    lines.push("");
    lines.push("Thank you for dining with us! 🙏");
    lines.push(`— ${billData.restaurantName}`);
    lines.push("");
    lines.push("Billed by Swadeshi Solutions");
    try {
      await navigator.clipboard.writeText(lines.join("\n"));
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch {
      // fallback
    }
  };

  const handleShare = async () => {
    if (!billData) return;
    if (navigator.share) {
      try {
        await navigator.share({
          title: `Bill from ${billData.restaurantName}`,
          text: `View your bill from ${billData.restaurantName}`,
          url: window.location.href,
        });
        setShareSuccess(true);
        setTimeout(() => setShareSuccess(false), 2000);
      } catch {
        // user cancelled
      }
    } else {
      try {
        await navigator.clipboard.writeText(window.location.href);
        setCopied(true);
        setTimeout(() => setCopied(false), 2000);
      } catch {
        // ignore clipboard denial
      }
    }
  };

  const handleDownloadPdf = async () => {
    if (!billRef.current || !billData) return;
    // Dynamic import jsPDF for smaller initial bundle
    const { default: jsPDF } = await import("jspdf");

    const doc = new jsPDF({
      orientation: "portrait",
      unit: "mm",
      format: "a5",
    });

    // Use Rs. for PDF since jsPDF cannot render Unicode ₹
    const pdfCurrency = currencySymbol === "₹" ? "Rs." : currencySymbol;

    const pageWidth = doc.internal.pageSize.getWidth();
    const margin = 14;
    let y = 18;

    // Header
    doc.setFontSize(18);
    doc.setFont("helvetica", "bold");
    doc.text(billData.restaurantName, pageWidth / 2, y, { align: "center" });
    y += 7;

    if (billData.restaurantAddress) {
      doc.setFontSize(9);
      doc.setFont("helvetica", "normal");
      doc.text(billData.restaurantAddress, pageWidth / 2, y, {
        align: "center",
      });
      y += 5;
    }
    if (billData.restaurantPhone) {
      doc.setFontSize(9);
      doc.text(billData.restaurantPhone, pageWidth / 2, y, {
        align: "center",
      });
      y += 5;
    }
    const gstMeta = getBillGstMeta(billData);
    if (gstMeta.restaurantGstin) {
      doc.setFontSize(8);
      doc.text(`GSTIN: ${gstMeta.restaurantGstin}`, pageWidth / 2, y, {
        align: "center",
      });
      y += 5;
    }
    doc.setFontSize(9);
    doc.setFont("helvetica", "bold");
    doc.text(gstMeta.docTitle, pageWidth / 2, y, { align: "center" });
    doc.setFont("helvetica", "normal");
    y += 5;
    if (gstMeta.mode === "composition") {
      doc.setFontSize(7);
      const declLines = doc.splitTextToSize(
        COMPOSITION_DECLARATION,
        pageWidth - margin * 2,
      );
      doc.text(declLines, pageWidth / 2, y, { align: "center" });
      y += declLines.length * 4;
    }

    // Divider
    doc.setDrawColor(200, 200, 200);
    doc.line(margin, y, pageWidth - margin, y);
    y += 6;

    // Order details
    doc.setFontSize(9);
    doc.setFont("helvetica", "normal");
    if (billData.orderNumber) {
      doc.text(`Order #${billData.orderNumber}`, margin, y);
      y += 5;
    }
    if (billData.orderType) {
      doc.text(`Type: ${billData.orderType}`, margin, y);
      y += 5;
    }
    if (billData.orderDate) {
      doc.text(`Date: ${billData.orderDate}`, margin, y);
      y += 5;
    }
    if (billData.tableNumber) {
      if (billData.orderType?.toLowerCase() === "room checkout") {
        doc.text(`Room: ${billData.tableNumber}`, margin, y);
      } else {
        doc.text(`Table: ${billData.tableNumber}`, margin, y);
      }
      y += 5;
    }
    if (billData.customerName) {
      doc.text(`Customer: ${billData.customerName}`, margin, y);
      y += 5;
    }
    if (billData.customerPhone) {
      doc.text(`Phone: ${billData.customerPhone}`, margin, y);
      y += 5;
    }
    if (gstMeta.buyerGstin) {
      doc.text(`Buyer GSTIN: ${gstMeta.buyerGstin}`, margin, y);
      y += 5;
    }

    // Divider
    doc.line(margin, y, pageWidth - margin, y);
    y += 6;

    // Items header
    doc.setFont("helvetica", "bold");
    doc.setFontSize(9);
    doc.text("Item", margin, y);
    doc.text("Qty", pageWidth - margin - 30, y, { align: "right" });
    doc.text("Amount", pageWidth - margin, y, { align: "right" });
    y += 2;
    doc.line(margin, y, pageWidth - margin, y);
    y += 5;

    // Items
    doc.setFont("helvetica", "normal");
    doc.setFontSize(9);
    billData.items.forEach((item) => {
      const itemTotal = item.price * item.quantity;
      doc.text(item.name, margin, y);
      doc.text(`${item.quantity}`, pageWidth - margin - 30, y, {
        align: "right",
      });
      doc.text(`${pdfCurrency}${itemTotal.toFixed(2)}`, pageWidth - margin, y, {
        align: "right",
      });
      y += 5;
    });

    // Divider
    doc.line(margin, y, pageWidth - margin, y);
    y += 6;

    // Subtotal
    doc.setFontSize(9);
    doc.text(
      `Subtotal: ${pdfCurrency}${billData.subtotal.toFixed(2)}`,
      pageWidth - margin,
      y,
      { align: "right" },
    );
    y += 5;

    // Discount
    if (billData.discount && billData.discount > 0) {
      if (billData.discountNotes) {
        // Show detailed breakdown
        billData.discountNotes.split(' + ').forEach(note => {
          const amountMatch = note.match(/₹([\d.]+)/);
          const amount = amountMatch ? parseFloat(amountMatch[1]).toFixed(2) : billData.discount!.toFixed(2);
          const label = note.replace(/\(₹[\d.]+\)/, '').trim();
          doc.text(
            `${label}: -${pdfCurrency}${amount}`,
            pageWidth - margin,
            y,
            { align: "right" },
          );
          y += 5;
        });
      } else {
        const label = billData.promotionName
          ? `Promo (${billData.promotionName})`
          : billData.manualDiscountPercent
            ? `Discount (${billData.manualDiscountPercent}%)`
            : "Discount";
        doc.text(
          `${label}: -${pdfCurrency}${billData.discount.toFixed(2)}`,
          pageWidth - margin,
          y,
          { align: "right" },
        );
        y += 5;
      }
    }

    // Tax breakdown
    if (gstMeta.showTax && gstMeta.cgst > 0) {
      doc.text(
        `${gstMeta.cgstLabel}: ${pdfCurrency}${gstMeta.cgst.toFixed(2)}`,
        pageWidth - margin,
        y,
        { align: "right" },
      );
      y += 5;
    }
    if (gstMeta.showTax && gstMeta.sgst > 0) {
      doc.text(
        `${gstMeta.sgstLabel}: ${pdfCurrency}${gstMeta.sgst.toFixed(2)}`,
        pageWidth - margin,
        y,
        { align: "right" },
      );
      y += 5;
    }

    // Total
    doc.setFont("helvetica", "bold");
    doc.setFontSize(13);
    const totalText = billData.isNonChargeable
      ? `Total: ${pdfCurrency}0.00 (NC)`
      : `Total: ${pdfCurrency}${billData.total.toFixed(2)}`;
    doc.text(totalText, pageWidth - margin, y, { align: "right" });
    y += 8;

    // Payment method
    if (billData.paymentMethod) {
      doc.setFont("helvetica", "normal");
      doc.setFontSize(9);
      doc.text(
        `Paid via: ${billData.paymentMethod.toUpperCase()}`,
        pageWidth - margin,
        y,
        { align: "right" },
      );
      y += 8;
    }

    // Thank you line
    doc.setFont("helvetica", "italic");
    doc.setFontSize(9);
    doc.text("Thank you for dining with us!", pageWidth / 2, y, {
      align: "center",
    });
    y += 10;

    // Billed by footer
    doc.setFont("helvetica", "normal");
    doc.setFontSize(7);
    doc.setTextColor(150, 150, 150);
    doc.text("Billed by Swadeshi Solutions", pageWidth / 2, y, {
      align: "center",
    });

    doc.save(
      `bill-${billData.restaurantName.replace(/\s+/g, "-").toLowerCase()}.pdf`,
    );
  };

  // Error state
  if (error) {
    return (
      <div
        className={`min-h-screen flex items-center justify-center p-4 transition-colors duration-300 ${
          isDark ? "bg-[#0B1220] text-slate-100" : "bg-[#EEF2F7] text-slate-900"
        }`}
      >
        <div
          className={`text-center max-w-md w-full rounded-3xl p-8 border shadow-xl ${
            isDark
              ? "bg-[#111A2E] border-[#233252]"
              : "bg-white border-slate-200"
          }`}
        >
          <div className="w-16 h-16 mx-auto mb-5 rounded-2xl bg-rose-500/15 flex items-center justify-center">
            <AlertTriangle className="w-8 h-8 text-rose-500" />
          </div>
          <h1 className="text-xl font-extrabold mb-2">Invalid Bill Link</h1>
          <p
            className={`text-sm mb-6 ${
              isDark ? "text-slate-400" : "text-slate-600"
            }`}
          >
            {error}
          </p>
          <Button
            onClick={() => (window.location.href = "/")}
            className="bg-[#0F2547] hover:bg-[#1E3A8A] text-white rounded-xl px-6"
            style={{ color: "#ffffff" }}
          >
            Go to Homepage
          </Button>
        </div>
      </div>
    );
  }

  // Loading state
  if (!billData) {
    return (
      <div
        className={`min-h-screen flex items-center justify-center transition-colors duration-300 ${
          isDark ? "bg-[#0B1220]" : "bg-[#EEF2F7]"
        }`}
      >
        <div className="flex flex-col items-center gap-4">
          <div className="w-11 h-11 border-4 border-[#1E3A8A]/20 border-t-[#EA580C] rounded-full animate-spin" />
          <p
            className={`text-sm font-semibold ${
              isDark ? "text-slate-300" : "text-slate-600"
            }`}
          >
            Loading your bill...
          </p>
        </div>
      </div>
    );
  }

  const paymentMethodLabel = billData.paymentMethod
    ? {
        cash: "Cash",
        upi: "UPI",
        card: "Card",
        credit_card: "Credit Card",
        debit_card: "Debit Card",
        net_banking: "Net Banking",
        wallet: "Wallet",
        room_charge: "Room Charge",
        room_bill: "Room Folio",
        nc: "Non-Chargeable",
      }[billData.paymentMethod.toLowerCase()] || billData.paymentMethod
    : null;

  const orderTypeLabel = billData.orderType
    ? {
        quickserve: "Quick Serve",
        dine_in: "Dine In",
        "dine-in": "Dine In",
        delivery: "Delivery",
        takeaway: "Takeaway",
        room_service: "Room Service",
        "room checkout": "Room Checkout",
      }[billData.orderType.toLowerCase()] || billData.orderType
    : null;

  const isRoomOrder =
    billData.orderType?.toLowerCase() === "room checkout" ||
    billData.orderType?.toLowerCase() === "room_service";

  const formatLocationTag = (raw: string) => {
    const trimmed = raw.trim();
    if (!trimmed) return "";
    if (isRoomOrder) {
      return /^room(?:\s|$|\d)/i.test(trimmed) ? trimmed : `Room ${trimmed}`;
    }
    return /^\d+$/.test(trimmed) ? `T${trimmed}` : trimmed;
  };

  const gstMeta = getBillGstMeta(billData);
  const hasOrderInfo = Boolean(
    billData.orderNumber || orderTypeLabel || billData.orderDate,
  );
  const hasCustomerInfo = Boolean(
    billData.customerName || billData.customerPhone || gstMeta.buyerGstin,
  );
  const totalItems = billData.items.reduce(
    (sum, item) => sum + item.quantity,
    0,
  );
  const hasLoyalty =
    (typeof billData.pointsEarned === "number" && billData.pointsEarned > 0) ||
    typeof billData.totalLoyaltyPoints === "number";
  const pageBg = isDark ? "#0B1220" : "#EEF2F7";
  const cardBg = isDark ? "#111A2E" : "#FFFFFF";
  const cardBorder = isDark ? "#233252" : "#E2E8F0";
  const subBg = isDark ? "#17233B" : "#F8FAFC";
  const subBorder = isDark ? "#263759" : "#E2E8F0";
  const dashColor = isDark ? "#2A3B5E" : "#CBD5E1";
  const textPrimary = isDark ? "text-slate-100" : "text-slate-900";
  const textSecondary = isDark ? "text-slate-300" : "text-slate-600";
  const textMuted = isDark ? "text-slate-400" : "text-slate-500";
  const restaurantInitial =
    billData.restaurantName?.trim().charAt(0).toUpperCase() || "R";

  return (
    <div
      className="min-h-screen transition-colors duration-300 flex flex-col items-center justify-center px-3 py-5 sm:p-6"
      style={{ backgroundColor: pageBg }}
    >
      {/* Top Compact Theme Switcher */}
      <div className="w-full max-w-md flex justify-end mb-3">
        <button
          type="button"
          onClick={toggleTheme}
          aria-label={isDark ? "Switch to light mode" : "Switch to dark mode"}
          className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-xs font-bold border shadow-sm transition-all active:scale-95"
          style={{
            backgroundColor: cardBg,
            borderColor: cardBorder,
            color: isDark ? "#E2E8F0" : "#0F2547",
          }}
        >
          {isDark ? (
            <>
              <Sun className="w-3.5 h-3.5 text-amber-400" />
              Light Mode
            </>
          ) : (
            <>
              <Moon className="w-3.5 h-3.5 text-[#1E3A8A]" />
              Dark Mode
            </>
          )}
        </button>
      </div>

      {/* Receipt Card */}
      <div ref={billRef} className="w-full max-w-md">
        <div
          className="rounded-3xl overflow-hidden shadow-2xl border transition-colors duration-300"
          style={{ backgroundColor: cardBg, borderColor: cardBorder }}
        >
          {/* Swadeshi Navy Header Band */}
          <div
            className="relative px-6 pt-6 pb-5 text-center overflow-hidden"
            style={{
              background:
                "linear-gradient(135deg, #0F2547 0%, #1E3A8A 60%, #1D4ED8 100%)",
            }}
          >
            {/* Subtle decorative shapes */}
            <div
              className="absolute -top-10 -right-10 w-28 h-28 rounded-full pointer-events-none"
              style={{ background: "rgba(255,255,255,0.08)" }}
            />
            <div
              className="absolute -bottom-8 -left-8 w-24 h-24 rounded-full pointer-events-none"
              style={{ background: "rgba(234,88,12,0.22)" }}
            />

            <div className="relative z-10 flex flex-col items-center">
              {/* Status Pill (only shows PAID when paymentMethod exists or NC when non-chargeable) */}
              {billData.isNonChargeable ? (
                <div
                  className="mb-3 inline-flex items-center gap-1.5 px-3 py-1 rounded-full text-xs font-bold"
                  style={{
                    background: "rgba(168,85,247,0.22)",
                    color: "#E9D5FF",
                    border: "1px solid rgba(192,132,252,0.45)",
                  }}
                >
                  <span>●</span>
                  <span>NON-CHARGEABLE</span>
                </div>
              ) : paymentMethodLabel ? (
                <div
                  className="mb-3 inline-flex items-center gap-1.5 px-3 py-1 rounded-full text-xs font-bold"
                  style={{
                    background: "rgba(5,150,105,0.24)",
                    color: "#A7F3D0",
                    border: "1px solid rgba(52,211,153,0.45)",
                  }}
                >
                  <span>●</span>
                  <span>PAID VIA {paymentMethodLabel.toUpperCase()}</span>
                </div>
              ) : null}

              {/* Logo with clean Swadeshi Orange initials fallback */}
              {billData.logoUrl && !logoFailed ? (
                <div
                  className="w-20 h-20 rounded-2xl bg-white p-1.5 shadow-lg mb-3 overflow-hidden border-2"
                  style={{ borderColor: "rgba(255,255,255,0.3)" }}
                >
                  <img
                    src={billData.logoUrl}
                    alt={`${billData.restaurantName} logo`}
                    className="w-full h-full object-contain rounded-xl"
                    onError={() => setLogoFailed(true)}
                  />
                </div>
              ) : (
                <div
                  className="w-16 h-16 rounded-2xl bg-[#EA580C] flex items-center justify-center shadow-lg mb-3 border-2"
                  style={{
                    borderColor: "rgba(255,255,255,0.28)",
                    color: "#FFFFFF",
                  }}
                >
                  <span className="text-3xl font-black">{restaurantInitial}</span>
                </div>
              )}

              <h1
                className="text-2xl font-black tracking-tight leading-tight break-words"
                style={{ color: "#FFFFFF" }}
              >
                {billData.restaurantName}
              </h1>

              {billData.restaurantAddress && (
                <p
                  className="text-xs mt-1.5 max-w-xs leading-relaxed"
                  style={{ color: "rgba(255,255,255,0.82)" }}
                >
                  {billData.restaurantAddress}
                </p>
              )}

              {billData.restaurantPhone && (
                <p
                  className="text-xs mt-1 font-medium tabular-nums"
                  style={{ color: "rgba(255,255,255,0.75)" }}
                >
                  {billData.restaurantPhone}
                </p>
              )}

              {gstMeta.restaurantGstin && (
                <p
                  className="text-xs font-mono mt-2 px-3 py-0.5 rounded-full"
                  style={{
                    background: "rgba(255,255,255,0.14)",
                    color: "#FFFFFF",
                  }}
                >
                  GSTIN: {gstMeta.restaurantGstin}
                </p>
              )}

              <p
                className="text-xs font-extrabold uppercase tracking-widest mt-2.5"
                style={{ color: "#FDBA74" }}
              >
                {gstMeta.docTitle}
              </p>

              {gstMeta.mode === "composition" && (
                <p
                  className="text-xs mt-1 max-w-xs leading-snug"
                  style={{ color: "rgba(255,255,255,0.78)" }}
                >
                  {COMPOSITION_DECLARATION}
                </p>
              )}
            </div>
          </div>

          {/* Compact Metadata Grid */}
          {(hasOrderInfo || hasCustomerInfo) && (
            <div className="px-5 pt-4 pb-2 space-y-2">
              {hasOrderInfo && (
                <div className="grid grid-cols-2 gap-2 text-xs">
                  {billData.orderNumber && (
                    <div
                      className="rounded-xl p-2.5 border"
                      style={{ backgroundColor: subBg, borderColor: subBorder }}
                    >
                      <div className={`flex items-center gap-1 font-semibold uppercase tracking-wide ${textMuted}`}>
                        <Hash className="w-3 h-3 text-[#EA580C]" />
                        Bill No.
                      </div>
                      <p className={`text-sm font-bold mt-0.5 tabular-nums truncate ${textPrimary}`}>
                        {billData.orderNumber}
                      </p>
                    </div>
                  )}

                  {orderTypeLabel && (
                    <div
                      className="rounded-xl p-2.5 border"
                      style={{ backgroundColor: subBg, borderColor: subBorder }}
                    >
                      <div className={`flex items-center gap-1 font-semibold uppercase tracking-wide ${textMuted}`}>
                        <ShoppingBag className="w-3 h-3 text-[#1D4ED8]" />
                        Order Type
                      </div>
                      <p className={`text-sm font-bold mt-0.5 truncate ${textPrimary}`}>
                        {orderTypeLabel}
                        {billData.tableNumber
                          ? ` · ${formatLocationTag(billData.tableNumber)}`
                          : ""}
                      </p>
                    </div>
                  )}

                  {(billData.orderDate || billData.customerName) && (
                    <div
                      className="col-span-2 rounded-xl p-2.5 border flex flex-wrap items-start justify-between gap-2"
                      style={{ backgroundColor: subBg, borderColor: subBorder }}
                    >
                      {billData.orderDate && (
                        <div className="min-w-0">
                          <div className={`flex items-center gap-1 font-semibold uppercase tracking-wide ${textMuted}`}>
                            <Calendar className="w-3 h-3 text-[#059669]" />
                            Date &amp; Time
                          </div>
                          <p className={`text-xs sm:text-sm font-bold mt-0.5 tabular-nums ${textPrimary}`}>
                            {billData.orderDate}
                          </p>
                        </div>
                      )}
                      {billData.customerName && (
                        <div className={billData.orderDate ? "text-right min-w-0" : "min-w-0"}>
                          <div className={`flex items-center gap-1 font-semibold uppercase tracking-wide ${billData.orderDate ? "justify-end" : ""} ${textMuted}`}>
                            <User className="w-3 h-3 text-[#1D4ED8]" />
                            Guest
                          </div>
                          <p className={`text-xs sm:text-sm font-bold mt-0.5 truncate ${textPrimary}`}>
                            {billData.customerName}
                          </p>
                        </div>
                      )}
                    </div>
                  )}
                </div>
              )}

              {/* Extra customer row for phone / buyer GSTIN / name when no orderInfo grid */}
              {((!hasOrderInfo && billData.customerName) ||
                billData.customerPhone ||
                gstMeta.buyerGstin) && (
                <div
                  className="rounded-xl px-3 py-2 border flex flex-wrap items-center justify-between gap-x-4 gap-y-1 text-xs"
                  style={{ backgroundColor: subBg, borderColor: subBorder }}
                >
                  {!hasOrderInfo && billData.customerName && (
                    <span className={`flex items-center gap-1.5 font-semibold ${textPrimary}`}>
                      <User className="w-3.5 h-3.5 text-[#1D4ED8]" />
                      {billData.customerName}
                    </span>
                  )}
                  {billData.customerPhone && (
                    <span className={`flex items-center gap-1.5 tabular-nums ${textSecondary}`}>
                      <Phone className="w-3.5 h-3.5 text-[#059669]" />
                      {billData.customerPhone}
                    </span>
                  )}
                  {gstMeta.buyerGstin && (
                    <span
                      className={`font-mono font-semibold ${
                        isDark ? "text-amber-300" : "text-[#0F2547]"
                      }`}
                    >
                      Buyer GSTIN: {gstMeta.buyerGstin}
                    </span>
                  )}
                </div>
              )}
            </div>
          )}

          {/* Perforated Ticket Notch Divider */}
          <div className="relative py-2.5 flex items-center">
            <div
              className="w-5 h-5 rounded-full -ml-2.5 shrink-0 transition-colors duration-300"
              style={{ backgroundColor: pageBg }}
            />
            <div
              className="flex-1 border-t-2 border-dashed mx-1.5"
              style={{ borderColor: dashColor }}
            />
            <div
              className="w-5 h-5 rounded-full -mr-2.5 shrink-0 transition-colors duration-300"
              style={{ backgroundColor: pageBg }}
            />
          </div>

          {/* Line Items */}
          <div className="px-5 py-1.5">
            <div className="flex items-center justify-between mb-3">
              <h2 className="text-xs font-extrabold text-[#EA580C] uppercase tracking-wider">
                Order Items
              </h2>
              <span className={`text-xs font-semibold ${textMuted}`}>
                {totalItems} {totalItems === 1 ? "item" : "items"}
              </span>
            </div>

            <div className="space-y-2.5">
              {billData.items.map((item, idx) => {
                const itemTotal = item.price * item.quantity;
                return (
                  <div
                    key={idx}
                    className="flex items-center justify-between gap-3"
                  >
                    <div className="flex items-center gap-2.5 flex-1 min-w-0">
                      <span
                        className="flex-shrink-0 w-7 h-7 rounded-lg flex items-center justify-center text-xs font-extrabold border tabular-nums"
                        style={{
                          backgroundColor: isDark
                            ? "rgba(234,88,12,0.18)"
                            : "#FFF7ED",
                          borderColor: isDark
                            ? "rgba(234,88,12,0.38)"
                            : "#FED7AA",
                          color: "#EA580C",
                        }}
                      >
                        {item.quantity}
                      </span>
                      <span className={`text-sm font-medium truncate ${textPrimary}`}>
                        {item.name}
                      </span>
                    </div>
                    <span className={`text-sm font-semibold tabular-nums shrink-0 ${textPrimary}`}>
                      {currencySymbol}
                      {itemTotal.toFixed(2)}
                    </span>
                  </div>
                );
              })}
            </div>
          </div>

          {/* Inner Divider */}
          <div className="px-5 py-3">
            <div
              className="border-t border-dashed"
              style={{ borderColor: dashColor }}
            />
          </div>

          {/* Totals & Tax Breakdown */}
          <div className="px-5 pb-3 space-y-2">
            <div className="flex justify-between text-sm">
              <span className={textSecondary}>Subtotal</span>
              <span className={`font-semibold tabular-nums ${textPrimary}`}>
                {currencySymbol}
                {billData.subtotal.toFixed(2)}
              </span>
            </div>

            {billData.discount !== undefined && billData.discount > 0 && (
              <div className="space-y-1">
                {billData.discountNotes ? (
                  billData.discountNotes.split(" + ").map((note, idx) => (
                    <div key={idx} className="flex justify-between text-xs gap-2">
                      <span className="text-[#059669] font-semibold">
                        {note.replace(/\(₹[\d.]+\)/, "").trim()}
                      </span>
                      <span className="text-[#059669] font-semibold tabular-nums shrink-0">
                        {(() => {
                          const amountMatch = note.match(/₹([\d.]+)/);
                          return amountMatch
                            ? `-${currencySymbol}${parseFloat(amountMatch[1]).toFixed(2)}`
                            : "";
                        })()}
                      </span>
                    </div>
                  ))
                ) : (
                  <div className="flex justify-between text-xs gap-2">
                    <span className="text-[#059669] font-semibold">
                      {billData.promotionName
                        ? `Promo (${billData.promotionName})`
                        : billData.manualDiscountPercent
                          ? `Discount (${billData.manualDiscountPercent}%)`
                          : "Discount"}
                    </span>
                    <span className="text-[#059669] font-semibold tabular-nums shrink-0">
                      -{currencySymbol}
                      {billData.discount.toFixed(2)}
                    </span>
                  </div>
                )}
                {billData.discountNotes && billData.discountNotes.includes("+") && (
                  <div
                    className="flex justify-between text-xs pt-1 border-t"
                    style={{ borderColor: subBorder }}
                  >
                    <span className="text-[#059669] font-bold">Total Savings</span>
                    <span className="text-[#059669] font-bold tabular-nums">
                      -{currencySymbol}
                      {billData.discount.toFixed(2)}
                    </span>
                  </div>
                )}
              </div>
            )}

            {gstMeta.showTax && gstMeta.cgst > 0 && (
              <div className="flex justify-between text-xs">
                <span className={textSecondary}>{gstMeta.cgstLabel}</span>
                <span className={`tabular-nums font-medium ${textPrimary}`}>
                  {currencySymbol}
                  {gstMeta.cgst.toFixed(2)}
                </span>
              </div>
            )}
            {gstMeta.showTax && gstMeta.sgst > 0 && (
              <div className="flex justify-between text-xs">
                <span className={textSecondary}>{gstMeta.sgstLabel}</span>
                <span className={`tabular-nums font-medium ${textPrimary}`}>
                  {currencySymbol}
                  {gstMeta.sgst.toFixed(2)}
                </span>
              </div>
            )}

            {/* Grand Total */}
            <div
              className="pt-3 mt-2 border-t flex items-center justify-between gap-2"
              style={{ borderColor: subBorder }}
            >
              <div>
                <p className={`text-xs uppercase tracking-wider font-extrabold ${textMuted}`}>
                  Grand Total
                </p>
                {billData.isNonChargeable ? (
                  <p className="text-xs font-semibold text-purple-500">
                    Non-Chargeable
                  </p>
                ) : paymentMethodLabel ? (
                  <p className="text-xs font-semibold text-[#059669] flex items-center gap-1">
                    <CheckCircle2 className="w-3.5 h-3.5" />
                    Paid via {paymentMethodLabel}
                  </p>
                ) : null}
              </div>

              <span className="text-2xl font-black text-[#EA580C] tabular-nums">
                {billData.isNonChargeable
                  ? `${currencySymbol}0.00`
                  : `${currencySymbol}${billData.total.toFixed(2)}`}
              </span>
            </div>
          </div>

          {/* Loyalty Rewards Card */}
          {hasLoyalty && (
            <div className="px-5 pt-1 pb-2">
              <div
                className="rounded-2xl p-3.5 border flex items-center justify-between gap-3"
                style={{
                  backgroundColor: isDark ? "rgba(5,150,105,0.14)" : "#ECFDF5",
                  borderColor: isDark ? "rgba(16,185,129,0.35)" : "#A7F3D0",
                }}
              >
                <div className="min-w-0">
                  <div className="flex items-center gap-1.5 text-xs font-extrabold uppercase tracking-wider text-[#059669]">
                    <Sparkles className="w-3.5 h-3.5" />
                    Loyalty Rewards
                  </div>
                  {typeof billData.totalLoyaltyPoints === "number" && (
                    <p className={`text-xs mt-0.5 ${textSecondary}`}>
                      Total balance:{" "}
                      <strong className={`tabular-nums ${textPrimary}`}>
                        {billData.totalLoyaltyPoints} pts
                      </strong>
                    </p>
                  )}
                </div>
                {typeof billData.pointsEarned === "number" &&
                  billData.pointsEarned > 0 && (
                    <span
                      className="shrink-0 px-3 py-1.5 rounded-xl text-xs font-black tabular-nums shadow-sm"
                      style={{
                        background: "linear-gradient(135deg, #059669, #047857)",
                        color: "#FFFFFF",
                      }}
                    >
                      +{billData.pointsEarned} pts
                    </span>
                  )}
              </div>
            </div>
          )}

          {/* Footer + Action Buttons */}
          <div className="px-5 pt-3 pb-5 space-y-4">
            <div className="text-center">
              <p className={`text-xs font-semibold ${textSecondary}`}>
                {isRoomOrder
                  ? "Thank you for staying with us!"
                  : "Thank you for dining with us!"}
              </p>
              <p className={`text-xs mt-0.5 ${textMuted}`}>
                — {billData.restaurantName}
              </p>
            </div>

            <div className="grid grid-cols-3 gap-2">
              <button
                type="button"
                onClick={handleDownloadPdf}
                className="flex flex-col items-center gap-1 py-2.5 px-2 rounded-xl border text-xs font-bold transition-transform active:scale-95"
                style={{
                  backgroundColor: subBg,
                  borderColor: subBorder,
                  color: isDark ? "#E2E8F0" : "#0F2547",
                }}
              >
                <Download className="w-4 h-4 text-[#EA580C]" />
                <span>PDF</span>
              </button>

              <button
                type="button"
                onClick={handleShare}
                className="flex flex-col items-center gap-1 py-2.5 px-2 rounded-xl border text-xs font-bold transition-transform active:scale-95"
                style={{
                  backgroundColor: subBg,
                  borderColor: subBorder,
                  color: isDark ? "#E2E8F0" : "#0F2547",
                }}
              >
                {shareSuccess ? (
                  <CheckCircle2 className="w-4 h-4 text-[#059669]" />
                ) : (
                  <Share2 className="w-4 h-4 text-[#1D4ED8]" />
                )}
                <span>{shareSuccess ? "Shared!" : "Share"}</span>
              </button>

              <button
                type="button"
                onClick={handleCopyBill}
                className="flex flex-col items-center gap-1 py-2.5 px-2 rounded-xl border text-xs font-bold transition-transform active:scale-95"
                style={{
                  backgroundColor: subBg,
                  borderColor: subBorder,
                  color: isDark ? "#E2E8F0" : "#0F2547",
                }}
              >
                {copied ? (
                  <CheckCircle2 className="w-4 h-4 text-[#059669]" />
                ) : (
                  <Copy className="w-4 h-4 text-[#059669]" />
                )}
                <span>{copied ? "Copied!" : "Copy"}</span>
              </button>
            </div>
          </div>
        </div>
      </div>

      {/* High-contrast Billed By Footer Pill */}
      <div
        className="mt-5 inline-flex items-center gap-2 px-4 py-1.5 rounded-full border shadow-sm text-xs font-semibold transition-colors duration-300"
        style={{ backgroundColor: cardBg, borderColor: cardBorder }}
      >
        <span className={`uppercase tracking-wider ${textMuted}`}>Billed by</span>
        {!footerLogoFailed ? (
          <img
            src={SwadeshiLogoImage}
            alt="Swadeshi Solutions"
            onError={() => setFooterLogoFailed(true)}
            className="h-5 object-contain"
          />
        ) : null}
        <span className="font-extrabold">
          <span style={{ color: isDark ? "#60A5FA" : "#1D4ED8" }}>Swadeshi</span>{" "}
          <span style={{ color: "#EA580C" }}>Solutions</span>
        </span>
      </div>
    </div>
  );
};

export default PublicBillPage;
