import React from "react";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogDescription,
} from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Separator } from "@/components/ui/separator";
import {
  Receipt,
  Utensils,
  Clock,
  CheckCircle2,
  Plus,
} from "lucide-react";
import { DynamicUPIQRCode } from "./DynamicUPIQRCode";
import { VenueThemeTokens, resolveVenueTheme } from "./venueTheme";
import { GuestLang, getGuestTranslations } from "./venueI18n";
import { formatEntityLabel } from "./entityLabel";

export interface ActiveTableOrder {
  id: string;
  status: string;
  total: number;
  items: string[] | any[];
  created_at: string;
}

interface RunningBillModalProps {
  isOpen: boolean;
  onClose: () => void;
  tableName: string;
  entityType?: "table" | "room";
  restaurantName: string;
  activeOrders: ActiveTableOrder[];
  runningTotal: number;
  upiPaymentData?: {
    upiId: string;
    payeeName: string;
  } | null;
  theme?: VenueThemeTokens;
  lang?: GuestLang;
  onAddMoreItems: () => void;
  onRequestBill: () => void;
}

export const RunningBillModal: React.FC<RunningBillModalProps> = ({
  isOpen,
  onClose,
  tableName,
  entityType = "table",
  restaurantName,
  activeOrders,
  runningTotal,
  upiPaymentData,
  theme: providedTheme,
  lang = "en",
  onAddMoreItems,
  onRequestBill,
}) => {
  const theme = providedTheme || resolveVenueTheme("classic_amber");
  const t = getGuestTranslations(lang);

  const getStatusBadge = (status: string) => {
    switch (status?.toLowerCase()) {
      case "pending_approval":
        return (
          <Badge className="bg-amber-500/15 text-amber-500 border border-amber-500/30 text-[10px]">
            <Clock className="w-3 h-3 mr-1" /> {t.stepPendingApproval}
          </Badge>
        );
      case "pending":
      case "new":
        return (
          <Badge className="bg-amber-500/15 text-amber-500 border border-amber-500/30 text-[10px]">
            <Clock className="w-3 h-3 mr-1" /> In Queue
          </Badge>
        );
      case "preparing":
      case "confirmed":
        return (
          <Badge className="bg-blue-500/15 text-blue-500 border border-blue-500/30 text-[10px]">
            <Utensils className="w-3 h-3 mr-1" /> {t.stepPreparing}
          </Badge>
        );
      case "ready":
        return (
          <Badge className="bg-emerald-500/15 text-emerald-500 border border-emerald-500/30 text-[10px]">
            <CheckCircle2 className="w-3 h-3 mr-1" /> {t.stepReady}
          </Badge>
        );
      case "served":
      case "completed":
        return (
          <Badge className="bg-emerald-500/15 text-emerald-500 border border-emerald-500/30 text-[10px]">
            <CheckCircle2 className="w-3 h-3 mr-1" /> {t.stepServed}
          </Badge>
        );
      default:
        return (
          <Badge variant="outline" className="text-[10px]">
            {status}
          </Badge>
        );
    }
  };

  return (
    <Dialog open={isOpen} onOpenChange={onClose}>
      <DialogContent
        className={`max-w-md max-h-[90vh] overflow-y-auto rounded-3xl p-5 sm:p-6 ${theme.surface} border ${theme.border} shadow-2xl`}
      >
        <DialogHeader>
          <div className="flex items-center justify-between gap-2">
            <div className="flex items-center gap-2.5 min-w-0">
              <div className={`w-9 h-9 rounded-xl ${theme.accentSoftBg} flex items-center justify-center ${theme.accentText} shrink-0`}>
                <Receipt className="w-4 h-4" />
              </div>
              <div className="min-w-0">
                <DialogTitle className={`text-base font-bold ${theme.textPrimary} truncate`}>
                  {formatEntityLabel(entityType, tableName, t.room, t.table)} {entityType === "room" ? "Folio" : t.bill}
                </DialogTitle>
                <DialogDescription className={`text-xs ${theme.textMuted} truncate`}>
                  {restaurantName}
                </DialogDescription>
              </div>
            </div>
            <Badge className="bg-emerald-500/15 text-emerald-500 border border-emerald-500/30 text-[11px] font-bold shrink-0">
              Active Tab
            </Badge>
          </div>
        </DialogHeader>

        {activeOrders.length === 0 ? (
          <div className="py-10 text-center space-y-3">
            <div className="text-5xl">🍽️</div>
            <h4 className={`font-bold ${theme.textPrimary}`}>
              No Active Orders Yet
            </h4>
            <p className={`text-xs ${theme.textMuted} max-w-xs mx-auto`}>
              {entityType === "room"
                ? "No in-room food orders yet. Browse our menu to start ordering!"
                : "Your table currently has no orders in progress. Browse our menu to start ordering!"}
            </p>
            <Button
              onClick={() => {
                onClose();
                onAddMoreItems();
              }}
              className={`${theme.ctaGradient} rounded-2xl text-xs font-bold py-5 px-6`}
            >
              <Plus className="w-3.5 h-3.5 mr-1" />
              {t.browseMenu}
            </Button>
          </div>
        ) : (
          <div className="space-y-4 pt-2">
            <div className="space-y-3">
              {activeOrders.map((order, idx) => (
                <div
                  key={order.id || idx}
                  className={`rounded-2xl border ${theme.border} p-3.5 ${theme.surfaceElevated} space-y-2.5`}
                >
                  <div className="flex items-center justify-between gap-2 text-xs">
                    <span className={`font-bold ${theme.textPrimary}`}>
                      Order #{order.id.slice(-5).toUpperCase()}
                    </span>
                    {getStatusBadge(order.status)}
                  </div>

                  <div className="space-y-1.5 text-xs">
                    {Array.isArray(order.items) &&
                      order.items.map((it: any, i: number) => {
                        const itemStr =
                          typeof it === "string"
                            ? it
                            : `${it.quantity || 1}x ${it.name || "Item"}`;
                        return (
                          <div
                            key={i}
                            className={`flex items-center justify-between gap-2 ${theme.textSecondary}`}
                          >
                            <span className="truncate">{itemStr}</span>
                            {it.price && (
                              <span className="font-semibold shrink-0">
                                ₹{(it.price * (it.quantity || 1)).toFixed(2)}
                              </span>
                            )}
                          </div>
                        );
                      })}
                  </div>

                  <div className={`pt-2 border-t border-dashed ${theme.border} flex justify-between items-center text-xs`}>
                    <span className={theme.textMuted}>{t.subtotal}</span>
                    <span className={`font-bold ${theme.textPrimary}`}>
                      ₹{Number(order.total || 0).toFixed(2)}
                    </span>
                  </div>
                </div>
              ))}
            </div>

            <div className={`rounded-2xl ${theme.accentSoftBg} border ${theme.accentBorder} p-4 space-y-2`}>
              <div className={`flex justify-between items-center text-xs ${theme.textSecondary}`}>
                <span>{t.totalAmount}</span>
                <span className="font-bold">₹{runningTotal.toFixed(2)}</span>
              </div>
              <Separator className={theme.border} />
              <div className="flex justify-between items-center">
                <span className={`font-black text-sm ${theme.textPrimary}`}>
                  {t.total}
                </span>
                <span className={`text-xl font-black ${theme.accentText}`}>
                  ₹{runningTotal.toFixed(2)}
                </span>
              </div>
            </div>

            <div className="grid grid-cols-2 gap-2 pt-1">
              <Button
                variant="outline"
                onClick={() => {
                  onClose();
                  onAddMoreItems();
                }}
                className={`rounded-2xl py-5 text-xs font-bold border ${theme.border} ${theme.surfaceElevated}`}
              >
                <Plus className={`w-3.5 h-3.5 mr-1 ${theme.accentText}`} />
                {t.addMoreItems}
              </Button>

              <Button
                variant="outline"
                onClick={() => {
                  onClose();
                  onRequestBill();
                }}
                className={`rounded-2xl py-5 text-xs font-bold border ${theme.border} ${theme.surfaceElevated}`}
              >
                <Receipt className="w-3.5 h-3.5 mr-1 text-emerald-500" />
                {t.checkBill}
              </Button>
            </div>

            {runningTotal > 0 && upiPaymentData?.upiId && (
              <div className="pt-2">
                <DynamicUPIQRCode
                  amount={runningTotal}
                  upiId={upiPaymentData.upiId}
                  payeeName={upiPaymentData.payeeName || restaurantName}
                  orderNumber={`TAB-${tableName}`}
                  tableName={tableName}
                  entityType={entityType}
                />
              </div>
            )}
          </div>
        )}
      </DialogContent>
    </Dialog>
  );
};
