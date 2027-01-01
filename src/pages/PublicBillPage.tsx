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
} from "lucide-react";

import SwadeshiLogoImage from "@/assets/swadeshi-logo.png";

/**
 * PublicBillPage — Premium, luxury-styled public bill page.
 * Accessible at /bill/:encodedData — no login required.
 * Supports both short IDs (Supabase fetch) and legacy base64 URLs.
 */
const PublicBillPage = () => {
  const { encodedData } = useParams<{ encodedData: string }>();
  const [billData, setBillData] = useState<BillFormatParams | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [copied, setCopied] = useState(false);
  const [shareSuccess, setShareSuccess] = useState(false);
  const billRef = useRef<HTMLDivElement>(null);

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
      await navigator.clipboard.writeText(window.location.href);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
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
      <div className="min-h-screen flex items-center justify-center bg-gradient-to-br from-slate-900 via-gray-900 to-zinc-900 p-4">
        <div className="text-center max-w-md">
          <div className="w-20 h-20 mx-auto mb-6 rounded-full bg-red-500/20 flex items-center justify-center">
            <AlertTriangle className="w-10 h-10 text-red-400" />
          </div>
          <h1 className="text-2xl font-bold text-white mb-3">
            Invalid Bill Link
          </h1>
          <p className="text-gray-400 mb-6">{error}</p>
          <Button
            variant="outline"
            onClick={() => (window.location.href = "/")}
            className="border-gray-600 text-gray-300 hover:bg-gray-800"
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
      <div className="min-h-screen flex items-center justify-center bg-gradient-to-br from-slate-900 via-gray-900 to-zinc-900">
        <div className="flex flex-col items-center gap-4">
          <div className="w-12 h-12 border-4 border-amber-400/30 border-t-amber-400 rounded-full animate-spin" />
          <p className="text-gray-400 text-sm">Loading your bill...</p>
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

  // Check if we have any order info data to show the grid
  const gstMeta = getBillGstMeta(billData);
  const hasOrderInfo =
    billData.orderNumber ||
    orderTypeLabel ||
    billData.orderDate ||
    billData.total;
  const hasCustomerInfo =
    billData.customerName || billData.customerPhone || gstMeta.buyerGstin;
  const totalItems = billData.items.reduce(
    (sum, item) => sum + item.quantity,
    0,
  );

  return (
    <div className="min-h-screen bg-gradient-to-br from-slate-900 via-gray-900 to-zinc-900 relative overflow-hidden">
      {/* Decorative background elements */}
      <div className="absolute inset-0 overflow-hidden pointer-events-none">
        <div className="absolute -top-40 -right-40 w-80 h-80 bg-amber-500/5 rounded-full blur-3xl" />
        <div className="absolute -bottom-40 -left-40 w-96 h-96 bg-blue-500/5 rounded-full blur-3xl" />
        <div className="absolute top-1/2 left-1/2 -translate-x-1/2 -translate-y-1/2 w-[600px] h-[600px] bg-amber-500/3 rounded-full blur-3xl" />
      </div>

      <div className="relative z-10 flex flex-col items-center justify-center min-h-screen p-4 sm:p-6">
        {/* Bill Card */}
        <div
          ref={billRef}
          className="w-full max-w-md animate-in fade-in slide-in-from-bottom-6 duration-700"
        >
          {/* Glass card */}
          <div className="bg-white/[0.06] backdrop-blur-xl border border-white/[0.08] rounded-3xl shadow-2xl overflow-hidden">
            {/* Gradient header */}
            <div className="relative bg-gradient-to-br from-amber-500 via-orange-500 to-red-500 px-6 py-8 text-center overflow-hidden">
              {/* Header decorative shapes */}
              <div className="absolute top-0 right-0 w-32 h-32 bg-white/10 rounded-full -translate-y-1/2 translate-x-1/2" />
              <div className="absolute bottom-0 left-0 w-24 h-24 bg-white/10 rounded-full translate-y-1/2 -translate-x-1/2" />
              <div className="absolute top-1/2 right-0 w-16 h-16 bg-white/5 rounded-full translate-x-1/3 -translate-y-1/2" />

              <div className="relative z-10">
                <div className="mx-auto mb-4 flex items-center justify-center">
                  {billData.logoUrl ? (
                    <div className="w-24 h-24 sm:w-28 sm:h-28 bg-white rounded-3xl p-1.5 shadow-2xl overflow-hidden ring-4 ring-white/20">
                      <img
                        src={billData.logoUrl}
                        alt="Restaurant Logo"
                        className="w-full h-full object-contain rounded-2xl"
                        onError={(e) => {
                          (e.currentTarget as HTMLImageElement).style.display = "none";
                          const placeholder = e.currentTarget.closest("div")?.parentElement?.querySelector(".logo-placeholder") as HTMLElement | null;
                          if (placeholder) placeholder.style.display = "flex";
                        }}
                      />
                    </div>
                  ) : (
                    <div className="w-24 h-24 sm:w-28 sm:h-28 bg-white/20 backdrop-blur-sm rounded-3xl flex items-center justify-center rotate-3 shadow-2xl ring-4 ring-white/10">
                      <span className="text-4xl text-white font-semibold flex flex-col items-center">
                        <span className="opacity-80">Owner</span>
                        <span className="opacity-80">Logo</span>
                      </span>
                    </div>
                  )}
                </div>
                <h1 className="text-2xl sm:text-3xl font-bold text-white tracking-tight drop-shadow-sm">
                  {billData.restaurantName}
                </h1>
                {billData.restaurantAddress && (
                  <p className="text-white/80 text-sm mt-2 max-w-xs mx-auto leading-relaxed">
                    📍 {billData.restaurantAddress}
                  </p>
                )}
                {gstMeta.restaurantGstin && (
                  <p className="text-white/70 text-[10px] mt-1.5 font-mono bg-white/10 px-3 py-0.5 rounded-full inline-block">
                    GSTIN: {gstMeta.restaurantGstin}
                  </p>
                )}
                <p className="text-white/95 text-[11px] font-semibold tracking-widest uppercase mt-2">
                  {gstMeta.docTitle}
                </p>
                {gstMeta.mode === "composition" && (
                  <p className="text-white/80 text-[10px] mt-1 max-w-xs mx-auto leading-snug">
                    {COMPOSITION_DECLARATION}
                  </p>
                )}
              </div>
            </div>

            {/* Order Info Grid — like Petpooja */}
            {hasOrderInfo && (
              <div className="px-5 pt-5 pb-3">
                <div className="grid grid-cols-2 gap-2.5">
                  {/* Order Number */}
                  {billData.orderNumber && (
                    <div className="bg-white/[0.04] border border-white/[0.06] rounded-xl px-3.5 py-2.5">
                      <div className="flex items-center gap-1.5 mb-0.5">
                        <Hash className="w-3 h-3 text-amber-400/70" />
                        <span className="text-[10px] uppercase tracking-wider text-gray-500 font-medium">
                          Order Number
                        </span>
                      </div>
                      <p className="text-sm font-semibold text-gray-200">
                        {billData.orderNumber}
                      </p>
                    </div>
                  )}

                  {/* Order Type */}
                  {orderTypeLabel && (
                    <div className="bg-white/[0.04] border border-white/[0.06] rounded-xl px-3.5 py-2.5">
                      <div className="flex items-center gap-1.5 mb-0.5">
                        <ShoppingBag className="w-3 h-3 text-blue-400/70" />
                        <span className="text-[10px] uppercase tracking-wider text-gray-500 font-medium">
                          Order Type
                        </span>
                      </div>
                      <p className="text-sm font-semibold text-gray-200">
                        {orderTypeLabel}
                        {billData.tableNumber && (
                          billData.orderType?.toLowerCase() === "room checkout"
                            ? ` · Room ${billData.tableNumber}`
                            : ` · T${billData.tableNumber}`
                        )}
                      </p>
                    </div>
                  )}

                  {/* Order Amount */}
                  <div className="bg-white/[0.04] border border-white/[0.06] rounded-xl px-3.5 py-2.5">
                    <div className="flex items-center gap-1.5 mb-0.5">
                      <span className="text-[10px] text-amber-400/70">💰</span>
                      <span className="text-[10px] uppercase tracking-wider text-gray-500 font-medium">
                        Order Amount
                      </span>
                    </div>
                    <p className="text-sm font-bold text-amber-400">
                      {billData.isNonChargeable
                        ? `${currencySymbol}0.00`
                        : `${currencySymbol} ${billData.total.toFixed(2)}`}
                    </p>
                  </div>

                  {/* Date & Time */}
                  {billData.orderDate && (
                    <div className="bg-white/[0.04] border border-white/[0.06] rounded-xl px-3.5 py-2.5">
                      <div className="flex items-center gap-1.5 mb-0.5">
                        <Calendar className="w-3 h-3 text-green-400/70" />
                        <span className="text-[10px] uppercase tracking-wider text-gray-500 font-medium">
                          Date
                        </span>
                      </div>
                      <p className="text-sm font-semibold text-gray-200">
                        {billData.orderDate}
                      </p>
                    </div>
                  )}
                </div>
              </div>
            )}

            {/* Customer Details */}
            {hasCustomerInfo && (
              <div className="px-5 pb-3">
                <div className="bg-gradient-to-r from-blue-500/[0.06] to-purple-500/[0.06] border border-white/[0.06] rounded-xl px-4 py-3">
                  <p className="text-[10px] uppercase tracking-wider text-gray-500 font-medium mb-1.5">
                    Customer Details
                  </p>
                  <div className="flex flex-wrap items-center gap-x-4 gap-y-1">
                    {billData.customerName && (
                      <div className="flex items-center gap-2">
                        <User className="w-3.5 h-3.5 text-blue-400/70" />
                        <span className="text-sm font-medium text-gray-200">
                          {billData.customerName}
                        </span>
                      </div>
                    )}
                    {billData.customerPhone && (
                      <div className="flex items-center gap-2">
                        <Phone className="w-3.5 h-3.5 text-green-400/70" />
                        <span className="text-sm text-gray-300">
                          {billData.customerPhone}
                        </span>
                      </div>
                    )}
                    {gstMeta.buyerGstin && (
                      <span className="text-xs font-mono text-amber-300/90">
                        Buyer GSTIN: {gstMeta.buyerGstin}
                      </span>
                    )}
                  </div>
                </div>
              </div>
            )}

            {/* Divider */}
            <div className="px-5">
              <div className="border-t border-dashed border-white/10" />
            </div>

            {/* Items */}
            <div className="px-5 py-4">
              <div className="flex items-center justify-between mb-3">
                <h2 className="text-xs font-semibold text-amber-400/80 uppercase tracking-widest">
                  Order Details
                </h2>
                <span className="text-[10px] text-gray-500 font-medium">
                  {totalItems} {totalItems === 1 ? "item" : "items"}
                </span>
              </div>
              <div className="space-y-1">
                {billData.items.map((item, idx) => {
                  const itemTotal = item.price * item.quantity;
                  return (
                    <div
                      key={idx}
                      className="flex items-center justify-between py-1.5 group"
                    >
                      <div className="flex items-center gap-3 flex-1 min-w-0">
                        <span className="flex-shrink-0 w-7 h-7 rounded-lg bg-amber-500/10 border border-amber-500/20 flex items-center justify-center text-xs font-bold text-amber-400">
                          {item.quantity}
                        </span>
                        <span className="text-sm text-gray-200 truncate">
                          {item.name}
                        </span>
                      </div>
                      <span className="text-sm font-medium text-gray-300 ml-3 tabular-nums">
                        {currencySymbol}
                        {itemTotal.toFixed(2)}
                      </span>
                    </div>
                  );
                })}
              </div>
            </div>

            {/* Divider */}
            <div className="px-5">
              <div className="border-t border-dashed border-white/10" />
            </div>

            {/* Totals */}
            <div className="px-5 py-4 space-y-2">
              {/* Subtotal */}
              <div className="flex justify-between text-sm">
                <span className="text-gray-400">Subtotal</span>
                <span className="text-gray-300 tabular-nums">
                  {currencySymbol}
                  {billData.subtotal.toFixed(2)}
                </span>
              </div>

              {/* Discount */}
              {billData.discount && billData.discount > 0 && (
                <div className="space-y-1">
                  {billData.discountNotes ? (
                    /* Detailed discount breakdown from discountNotes */
                    billData.discountNotes.split(' + ').map((note, idx) => (
                      <div key={idx} className="flex justify-between text-sm">
                        <span className="text-emerald-400 flex items-center gap-1.5">
                          {note.toLowerCase().includes('coupon') ? '🎟️' :
                           note.toLowerCase().includes('pts') || note.toLowerCase().includes('redeemed') ? '⭐' :
                           note.toLowerCase().includes('manual') ? '✏️' :
                           note.toLowerCase().includes('%') ? '🏷️' : '🏷️'}{' '}
                          {note.replace(/\(₹[\d.]+\)/, '').trim()}
                        </span>
                        <span className="text-emerald-400 tabular-nums">
                          {(() => {
                            const amountMatch = note.match(/₹([\d.]+)/);
                            return amountMatch ? `-${currencySymbol}${parseFloat(amountMatch[1]).toFixed(2)}` : '';
                          })()}
                        </span>
                      </div>
                    ))
                  ) : (
                    /* Fallback: generic discount display */
                    <div className="flex justify-between text-sm">
                      <span className="text-emerald-400 flex items-center gap-1.5">
                        🏷️{" "}
                        {billData.promotionName
                          ? `Promo (${billData.promotionName})`
                          : billData.manualDiscountPercent
                            ? `Discount (${billData.manualDiscountPercent}%)`
                            : "Discount"}
                      </span>
                      <span className="text-emerald-400 tabular-nums">
                        -{currencySymbol}
                        {billData.discount.toFixed(2)}
                      </span>
                    </div>
                  )}
                  {/* Total discount summary line */}
                  {billData.discountNotes && billData.discountNotes.includes('+') && (
                    <div className="flex justify-between text-xs pt-0.5 border-t border-white/5">
                      <span className="text-emerald-400/70">Total Savings</span>
                      <span className="text-emerald-400/70 tabular-nums font-medium">
                        -{currencySymbol}
                        {billData.discount.toFixed(2)}
                      </span>
                    </div>
                  )}
                </div>
              )}

              {/* Tax breakdown */}
              {gstMeta.showTax && gstMeta.cgst > 0 && (
                <div className="flex justify-between text-sm">
                  <span className="text-gray-400">{gstMeta.cgstLabel}</span>
                  <span className="text-gray-300 tabular-nums">
                    {currencySymbol}
                    {gstMeta.cgst.toFixed(2)}
                  </span>
                </div>
              )}
              {gstMeta.showTax && gstMeta.sgst > 0 && (
                <div className="flex justify-between text-sm">
                  <span className="text-gray-400">{gstMeta.sgstLabel}</span>
                  <span className="text-gray-300 tabular-nums">
                    {currencySymbol}
                    {gstMeta.sgst.toFixed(2)}
                  </span>
                </div>
              )}

              {/* Grand total */}
              <div className="pt-2 border-t border-white/10">
                <div className="flex justify-between items-center">
                  <span className="text-lg font-bold text-white">Total</span>
                  <div className="text-right">
                    {billData.isNonChargeable ? (
                      <div className="flex items-center gap-2">
                        <span className="text-xs font-medium px-2 py-0.5 bg-purple-500/20 text-purple-300 rounded-full border border-purple-500/30">
                          Non-Chargeable
                        </span>
                        <span className="text-2xl font-bold text-white tabular-nums">
                          {currencySymbol}0.00
                        </span>
                      </div>
                    ) : (
                      <span className="text-2xl font-bold bg-gradient-to-r from-amber-400 to-orange-400 bg-clip-text text-transparent tabular-nums">
                        {currencySymbol}
                        {billData.total.toFixed(2)}
                      </span>
                    )}
                  </div>
                </div>
              </div>

              {/* Payment method badge */}
              {paymentMethodLabel && (
                <div className="flex justify-end pt-1">
                  <span className="inline-flex items-center gap-1.5 px-3 py-1 bg-emerald-500/10 border border-emerald-500/20 rounded-full text-xs text-emerald-400">
                    <CheckCircle2 className="w-3.5 h-3.5" />
                    Paid via {paymentMethodLabel}
                  </span>
                </div>
              )}

              {/* Points Earned */}
              {(billData.pointsEarned && billData.pointsEarned > 0) || (billData.totalLoyaltyPoints !== undefined) ? (
                <div className="flex flex-col items-center gap-1.5 pt-2">
                  {billData.pointsEarned && billData.pointsEarned > 0 && (
                    <span className="inline-flex items-center gap-1.5 px-3 py-1 bg-amber-500/10 border border-amber-500/20 rounded-full text-xs text-amber-400">
                      ⭐ You earned <strong>{billData.pointsEarned}</strong> loyalty points from this order!
                    </span>
                  )}
                  {billData.totalLoyaltyPoints !== undefined && (
                    <span className="inline-flex items-center gap-1.5 px-3 py-1 bg-blue-500/10 border border-blue-500/20 rounded-full text-xs text-blue-400">
                      🎁 Total Loyalty Balance: <strong>{billData.totalLoyaltyPoints}</strong> points
                    </span>
                  )}
                </div>
              ) : null}
            </div>

            {/* Footer */}
            <div className="px-5 py-5 bg-gradient-to-b from-transparent to-white/[0.03]">
              <div className="text-center mb-5">
                <p className="text-sm text-gray-400">
                  Thank you for dining with us! 🙏
                </p>
                <p className="text-xs text-gray-500 mt-1">
                  — {billData.restaurantName}
                </p>
              </div>

              {/* Action buttons */}
              <div className="grid grid-cols-3 gap-2">
                <button
                  onClick={handleDownloadPdf}
                  className="flex flex-col items-center gap-1.5 py-3 px-2 rounded-xl bg-white/[0.05] hover:bg-white/[0.1] border border-white/[0.06] hover:border-amber-500/30 transition-all duration-300 group active:scale-95"
                >
                  <Download className="w-4 h-4 text-gray-400 group-hover:text-amber-400 transition-colors" />
                  <span className="text-[10px] font-medium text-gray-400 group-hover:text-gray-300 transition-colors">
                    Download
                  </span>
                </button>
                <button
                  onClick={handleShare}
                  className="flex flex-col items-center gap-1.5 py-3 px-2 rounded-xl bg-white/[0.05] hover:bg-white/[0.1] border border-white/[0.06] hover:border-blue-500/30 transition-all duration-300 group active:scale-95"
                >
                  {shareSuccess ? (
                    <CheckCircle2 className="w-4 h-4 text-green-400" />
                  ) : (
                    <Share2 className="w-4 h-4 text-gray-400 group-hover:text-blue-400 transition-colors" />
                  )}
                  <span className="text-[10px] font-medium text-gray-400 group-hover:text-gray-300 transition-colors">
                    {shareSuccess ? "Shared!" : "Share"}
                  </span>
                </button>
                <button
                  onClick={handleCopyBill}
                  className="flex flex-col items-center gap-1.5 py-3 px-2 rounded-xl bg-white/[0.05] hover:bg-white/[0.1] border border-white/[0.06] hover:border-purple-500/30 transition-all duration-300 group active:scale-95"
                >
                  {copied ? (
                    <CheckCircle2 className="w-4 h-4 text-green-400" />
                  ) : (
                    <Copy className="w-4 h-4 text-gray-400 group-hover:text-purple-400 transition-colors" />
                  )}
                  <span className="text-[10px] font-medium text-gray-400 group-hover:text-gray-300 transition-colors">
                    {copied ? "Copied!" : "Copy"}
                  </span>
                </button>
              </div>
            </div>
          </div>

          {/* Powered by footer */}
          <div className="flex flex-col items-center justify-center mt-6 mb-4">
            <p className="text-[10px] uppercase tracking-widest text-gray-500 font-medium mb-1.5">
              Billed by
            </p>
            <img 
              src={SwadeshiLogoImage} 
              alt="Swadeshi Solutions" 
              className="h-6 sm:h-7 object-contain opacity-80 hover:opacity-100 transition-opacity drop-shadow-sm"
            />
          </div>
        </div>
      </div>
    </div>
  );
};

export default PublicBillPage;
