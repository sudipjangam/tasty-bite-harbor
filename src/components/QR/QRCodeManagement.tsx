import React, { useState } from "react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { Button } from "@/components/ui/button";
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from "@/components/ui/card";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { useToast } from "@/hooks/use-toast";
import {
  QrCode,
  Download,
  RefreshCw,
  Loader2,
  Eye,
  Copy,
  Check,
  Smartphone,
  Nfc,
  ScanLine,
  ChevronDown,
  ChevronUp,
} from "lucide-react";
import { QRCode as QRCodeType, QREntityType } from "@/types/qrOrdering";
import { downloadQRCode, generateQRCodeImage } from "@/utils/qrCodeUtils";
import { generateBrandedQRCard } from "@/utils/qrTemplateGenerator";
import { useRestaurantId } from "@/hooks/useRestaurantId";

type QRCodeWithMetrics = QRCodeType & {
  qr_scan_count?: number | null;
  nfc_tap_count?: number | null;
};

interface QRCodeManagementProps {
  entityType?: QREntityType;
}

const QRCodeManagement: React.FC<QRCodeManagementProps> = ({ entityType = "table" }) => {
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const [selectedQR, setSelectedQR] = useState<QRCodeWithMetrics | null>(null);
  const [previewOpen, setPreviewOpen] = useState(false);
  const [copiedKey, setCopiedKey] = useState<string | null>(null);
  const [showNfcGuide, setShowNfcGuide] = useState(false);

  const {
    restaurantId,
    restaurantName,
    isLoading: restaurantLoading,
  } = useRestaurantId();

  // Fetch restaurant slug for constructing clean ?src=qr and ?src=nfc URLs
  const { data: restaurantSlug } = useQuery({
    queryKey: ["restaurant-slug", restaurantId],
    queryFn: async () => {
      const { data, error } = await supabase
        .from("restaurants")
        .select("slug")
        .eq("id", restaurantId)
        .maybeSingle();
      if (error) throw error;
      return data?.slug || null;
    },
    enabled: !!restaurantId,
  });

  // Fetch entities (tables or rooms)
  const tableName =
    entityType === "table" ? "restaurant_tables" : "rooms";
  const { data: entities = [], isLoading: entitiesLoading } = useQuery({
    queryKey: [tableName, restaurantId],
    queryFn: async () => {
      const { data, error } = await supabase
        .from(tableName)
        .select("*")
        .eq("restaurant_id", restaurantId)
        .order("name");

      if (error) throw error;
      return data;
    },
    enabled: !!restaurantId,
  });

  // Fetch QR codes
  const { data: qrCodes = [], isLoading: qrCodesLoading } = useQuery({
    queryKey: ["qr_codes", entityType, restaurantId],
    queryFn: async () => {
      const { data, error } = await supabase
        .from("qr_codes")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .eq("entity_type", entityType);

      if (error) throw error;
      return data as QRCodeWithMetrics[];
    },
    enabled: !!restaurantId,
  });

  // Generate QR code mutation
  const generateQRMutation = useMutation({
    mutationFn: async (entityId: string) => {
      const {
        data: { session },
      } = await supabase.auth.getSession();

      const response = await fetch(
        `${import.meta.env.VITE_SUPABASE_URL}/functions/v1/generate-qr-code`,
        {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            Authorization: `Bearer ${session?.access_token}`,
          },
          body: JSON.stringify({ entityType, entityId }),
        },
      );

      if (!response.ok) {
        const error = await response.json();
        throw new Error(error.error || "Failed to generate QR code");
      }

      const result = await response.json();

      // Ensure printed QR code carries ?src=qr so guest analytics separates QR scans from NFC taps
      const rawUrl: string = result.qrCode.scanUrl || result.qrCode.qrCodeUrl || "";
      const baseUrl = rawUrl.split("?")[0];
      const printableQrUrl = baseUrl ? `${baseUrl}?src=qr` : rawUrl;

      // Generate QR code image on frontend from the ?src=qr URL
      const qrCodeImage = await generateQRCodeImage(printableQrUrl, {
        width: 400,
        errorCorrectionLevel: "H",
      });

      // Update database with generated image
      const { error: updateError } = await supabase
        .from("qr_codes")
        .update({ qr_code_url: qrCodeImage })
        .eq("id", result.qrCode.id);

      if (updateError) {
        console.error("Error updating QR image:", updateError);
        throw updateError;
      }

      return result;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["qr_codes"] });
      toast({
        title: "Success",
        description: "QR code generated successfully",
      });
    },
    onError: (error: Error) => {
      toast({
        title: "Error",
        description: error.message,
        variant: "destructive",
      });
    },
  });

  // Generate all QR codes
  const generateAllMutation = useMutation({
    mutationFn: async () => {
      const results = await Promise.allSettled(
        entities.map((entity) => generateQRMutation.mutateAsync(entity.id)),
      );
      return results;
    },
    onSuccess: (results) => {
      const successful = results.filter((r) => r.status === "fulfilled").length;
      const failed = results.filter((r) => r.status === "rejected").length;

      toast({
        title: "Batch Generation Complete",
        description: `${successful} QR codes generated successfully${failed > 0 ? `, ${failed} failed` : ""}`,
      });
    },
  });

  const handleDownload = async (qr: QRCodeType, entity: any) => {
    if (qr.qr_code_url) {
      try {
        // Ensure restaurant data is loaded
        if (!restaurantName) {
          toast({
            title: "Loading...",
            description: "Please wait while restaurant data loads",
          });
          return;
        }

        // Generate branded QR card
        const brandedCard = await generateBrandedQRCard({
          qrCodeDataUrl: qr.qr_code_url,
          tableName: entity.name || entity.table_number || entity.room_number,
          restaurantName: restaurantName,
          // TODO: Add primary_color and secondary_color to useRestaurantId
          primaryColor: undefined,
          secondaryColor: undefined,
        });

        const filename = `${entityType}-${entity.name}-qr-card.png`;
        downloadQRCode(brandedCard, filename);
        toast({
          title: "Downloaded",
          description: `Branded QR code card for ${entity.name} downloaded`,
        });
      } catch (error) {
        console.error("Error generating branded QR:", error);
        toast({
          title: "Download Failed",
          description: "Could not generate branded QR code",
          variant: "destructive",
        });
      }
    }
  };

  const handlePreview = async (qr: QRCodeType, entity: any) => {
    if (qr.qr_code_url && restaurantName) {
      try {
        // Generate branded QR card for preview
        const brandedCard = await generateBrandedQRCard({
          qrCodeDataUrl: qr.qr_code_url,
          tableName: entity.name || entity.table_number || entity.room_number,
          restaurantName: restaurantName,
          primaryColor: undefined,
          secondaryColor: undefined,
        });

        // Create a temporary QR object with the branded card
        setSelectedQR({ ...qr, qr_code_url: brandedCard });
        setPreviewOpen(true);
      } catch (error) {
        console.error("Error generating preview:", error);
        // Fallback to plain QR code if branded generation fails
        setSelectedQR(qr);
        setPreviewOpen(true);
      }
    } else {
      setSelectedQR(qr);
      setPreviewOpen(true);
    }
  };

  const getEntityById = (entityId: string) => {
    return entities.find((e) => e.id === entityId);
  };

  const getQRForEntity = (entityId: string): QRCodeWithMetrics | undefined => {
    return qrCodes.find((qr) => qr.entity_id === entityId);
  };

  const getStandUrls = (qr: QRCodeWithMetrics, entity: any) => {
    let entityName = entity?.name || entity?.table_number || entity?.room_number || "";
    try {
      const parsed = qr.qr_code_data ? JSON.parse(qr.qr_code_data) : null;
      if (parsed?.entityName) entityName = parsed.entityName;
    } catch {
      // Fallback to entity name
    }

    let baseUrl = "";
    if (qr.qr_code_url && qr.qr_code_url.startsWith("http")) {
      baseUrl = qr.qr_code_url.split("?")[0];
    } else {
      const origin = typeof window !== "undefined" ? window.location.origin : "";
      const restSlugOrId = restaurantSlug || restaurantId || "";
      baseUrl = `${origin}/qr/${encodeURIComponent(restSlugOrId)}/${encodeURIComponent(entityName)}`;
    }

    return {
      qrUrl: `${baseUrl}?src=qr`,
      nfcUrl: `${baseUrl}?src=nfc`,
    };
  };

  const handleCopyUrl = async (url: string, key: string, label: string) => {
    try {
      await navigator.clipboard.writeText(url);
      setCopiedKey(key);
      toast({
        title: "Copied",
        description: `${label} copied to clipboard`,
      });
      setTimeout(() => {
        setCopiedKey((prev) => (prev === key ? null : prev));
      }, 2000);
    } catch {
      toast({
        title: "Copy Failed",
        description: "Please copy the URL manually",
        variant: "destructive",
      });
    }
  };

  if (entitiesLoading || qrCodesLoading) {
    return (
      <div className="flex items-center justify-center p-8">
        <Loader2 className="w-8 h-8 animate-spin text-purple-600" />
      </div>
    );
  }

  const entitiesWithoutQR = entities.filter(
    (entity) => !getQRForEntity(entity.id),
  );
  const totalQrScans = qrCodes.reduce(
    (sum, qr) => sum + (Number(qr.qr_scan_count) || 0),
    0,
  );
  const totalNfcTaps = qrCodes.reduce(
    (sum, qr) => sum + (Number(qr.nfc_tap_count) || 0),
    0,
  );

  return (
    <div className="space-y-6">
      {/* Header Actions */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div>
          <h3 className="text-lg font-semibold">QR & NFC Stand Management</h3>
          <p className="text-sm text-gray-600 dark:text-gray-400">
            Generate printable QR cards and NFC tap links for{" "}
            {entityType === "table" ? "tables" : "rooms"}
          </p>
        </div>
        <div className="flex flex-wrap gap-2">
          <Button
            type="button"
            variant="outline"
            onClick={() => setShowNfcGuide((prev) => !prev)}
            className="border-indigo-200 dark:border-indigo-800"
          >
            <Smartphone className="w-4 h-4 mr-2 text-indigo-600" />
            NFC Setup Guide
            {showNfcGuide ? (
              <ChevronUp className="w-4 h-4 ml-1" />
            ) : (
              <ChevronDown className="w-4 h-4 ml-1" />
            )}
          </Button>
          <Button
            onClick={() => generateAllMutation.mutate()}
            disabled={generateAllMutation.isPending || entities.length === 0}
            className="bg-gradient-to-r from-purple-500 to-pink-600 hover:from-purple-600 hover:to-pink-700"
          >
            {generateAllMutation.isPending ? (
              <Loader2 className="w-4 h-4 mr-2 animate-spin" />
            ) : (
              <QrCode className="w-4 h-4 mr-2" />
            )}
            Generate All QR & NFC Links
          </Button>
        </div>
      </div>

      {/* Mobile NFC Tag Writing Guide */}
      {showNfcGuide && (
        <Card className="border-indigo-200 dark:border-indigo-800 bg-indigo-50/70 dark:bg-indigo-950/30">
          <CardHeader className="pb-2">
            <CardTitle className="text-base flex items-center gap-2 text-indigo-900 dark:text-indigo-200">
              <Nfc className="w-5 h-5 text-indigo-600 dark:text-indigo-400" />
              How to Write NFC Table/Room Stands from Your Phone
            </CardTitle>
            <CardDescription className="text-indigo-700/80 dark:text-indigo-300/80">
              Works with NTAG213 / NTAG215 stickers and acrylic table stands on Android & iPhone (iOS 13+).
            </CardDescription>
          </CardHeader>
          <CardContent className="grid grid-cols-1 md:grid-cols-4 gap-3 text-xs text-indigo-950 dark:text-indigo-100">
            <div className="p-3 rounded-xl bg-white/80 dark:bg-gray-900/60 border border-indigo-100 dark:border-indigo-900">
              <p className="font-bold mb-1">1. Copy NFC Tag URL</p>
              <p className="text-gray-600 dark:text-gray-400">
                Click <strong>Copy NFC URL</strong> on any table/room card below (ends with <code>?src=nfc</code>).
              </p>
            </div>
            <div className="p-3 rounded-xl bg-white/80 dark:bg-gray-900/60 border border-indigo-100 dark:border-indigo-900">
              <p className="font-bold mb-1">2. Open NFC Tools App</p>
              <p className="text-gray-600 dark:text-gray-400">
                Install free <strong>NFC Tools</strong> (Android / iOS). Tap <strong>Write</strong> → <strong>Add a record</strong> → <strong>URL / URI</strong>.
              </p>
            </div>
            <div className="p-3 rounded-xl bg-white/80 dark:bg-gray-900/60 border border-indigo-100 dark:border-indigo-900">
              <p className="font-bold mb-1">3. Tap Stand to Write</p>
              <p className="text-gray-600 dark:text-gray-400">
                Paste the copied <code>?src=nfc</code> URL, tap <strong>Write</strong>, and hold the top/back of your phone to the NFC stand.
              </p>
            </div>
            <div className="p-3 rounded-xl bg-white/80 dark:bg-gray-900/60 border border-indigo-100 dark:border-indigo-900">
              <p className="font-bold mb-1">4. Separate Analytics</p>
              <p className="text-gray-600 dark:text-gray-400">
                NFC taps (<code>?src=nfc</code>) and camera QR scans (<code>?src=qr</code>) are tracked separately on each card and in Analytics.
              </p>
            </div>
          </CardContent>
        </Card>
      )}

      {/* Stats */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4">
        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-sm font-medium text-gray-600 dark:text-gray-400">
              Total {entityType === "table" ? "Tables" : "Rooms"}
            </CardTitle>
          </CardHeader>
          <CardContent>
            <div className="text-2xl font-bold">{entities.length}</div>
            <p className="text-xs text-muted-foreground mt-0.5">
              {entitiesWithoutQR.length} pending setup
            </p>
          </CardContent>
        </Card>
        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-sm font-medium text-gray-600 dark:text-gray-400">
              Active QR & NFC Stands
            </CardTitle>
          </CardHeader>
          <CardContent>
            <div className="text-2xl font-bold text-green-600">
              {qrCodes.length}
            </div>
            <p className="text-xs text-muted-foreground mt-0.5">
              Ready for print & NFC
            </p>
          </CardContent>
        </Card>
        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-sm font-medium text-gray-600 dark:text-gray-400 flex items-center gap-1.5">
              <ScanLine className="w-4 h-4 text-blue-500" />
              Total QR Scans
            </CardTitle>
          </CardHeader>
          <CardContent>
            <div className="text-2xl font-bold text-blue-600">
              {totalQrScans}
            </div>
            <p className="text-xs text-muted-foreground mt-0.5">
              From ?src=qr scans
            </p>
          </CardContent>
        </Card>
        <Card>
          <CardHeader className="pb-2">
            <CardTitle className="text-sm font-medium text-gray-600 dark:text-gray-400 flex items-center gap-1.5">
              <Nfc className="w-4 h-4 text-purple-500" />
              Total NFC Taps
            </CardTitle>
          </CardHeader>
          <CardContent>
            <div className="text-2xl font-bold text-purple-600">
              {totalNfcTaps}
            </div>
            <p className="text-xs text-muted-foreground mt-0.5">
              From ?src=nfc taps
            </p>
          </CardContent>
        </Card>
      </div>

      {/* QR Code Grid */}
      <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4 gap-4">
        {entities.map((entity) => {
          const qr = getQRForEntity(entity.id);
          const standUrls = qr ? getStandUrls(qr, entity) : null;
          const qrCopyKey = `qr-${entity.id}`;
          const nfcCopyKey = `nfc-${entity.id}`;

          return (
            <Card key={entity.id} className="hover:shadow-lg transition-shadow">
              <CardHeader className="pb-3">
                <CardTitle className="text-base flex items-center justify-between">
                  <span>{entity.name}</span>
                  {qr?.is_active && (
                    <span className="text-xs bg-green-100 text-green-700 dark:bg-green-900/40 dark:text-green-300 px-2 py-1 rounded-full">
                      Active
                    </span>
                  )}
                </CardTitle>
                <CardDescription className="text-sm">
                  {entityType === "table" ? "Table" : "Room"} • Capacity:{" "}
                  {entity.capacity || "N/A"}
                </CardDescription>
              </CardHeader>
              <CardContent className="space-y-3">
                {qr && standUrls ? (
                  <>
                    <div className="aspect-square bg-white p-4 rounded-lg border">
                      {qr.qr_code_url?.startsWith("data:") ? (
                        <img
                          src={qr.qr_code_url}
                          alt={`QR code for ${entity.name}`}
                          className="w-full h-full object-contain"
                        />
                      ) : (
                        <div className="w-full h-full flex flex-col items-center justify-center text-center text-xs text-gray-500 gap-2">
                          <QrCode className="w-10 h-10 text-gray-400" />
                          <span>Click Regenerate to render printable card</span>
                        </div>
                      )}
                    </div>

                    {/* Scan & Tap Counters */}
                    <div className="grid grid-cols-2 gap-2 text-xs">
                      <div className="flex items-center justify-between px-2.5 py-1.5 rounded-lg bg-blue-50 dark:bg-blue-950/30 border border-blue-100 dark:border-blue-900">
                        <span className="text-blue-700 dark:text-blue-300 font-medium flex items-center gap-1">
                          <ScanLine className="w-3 h-3" /> QR
                        </span>
                        <span className="font-bold text-blue-900 dark:text-blue-100">
                          {Number(qr.qr_scan_count) || 0}
                        </span>
                      </div>
                      <div className="flex items-center justify-between px-2.5 py-1.5 rounded-lg bg-purple-50 dark:bg-purple-950/30 border border-purple-100 dark:border-purple-900">
                        <span className="text-purple-700 dark:text-purple-300 font-medium flex items-center gap-1">
                          <Nfc className="w-3 h-3" /> NFC
                        </span>
                        <span className="font-bold text-purple-900 dark:text-purple-100">
                          {Number(qr.nfc_tap_count) || 0}
                        </span>
                      </div>
                    </div>

                    {/* Printable QR URL & NFC Tag URL */}
                    <div className="space-y-1.5 pt-1">
                      <div className="flex items-center gap-1.5 bg-gray-50 dark:bg-gray-800/70 rounded-lg px-2 py-1.5 border border-gray-200 dark:border-gray-700">
                        <div className="min-w-0 flex-1">
                          <p className="text-[10px] font-semibold uppercase tracking-wider text-blue-600 dark:text-blue-400">
                            Printable QR URL (?src=qr)
                          </p>
                          <p className="text-[11px] text-gray-600 dark:text-gray-300 truncate font-mono">
                            {standUrls.qrUrl}
                          </p>
                        </div>
                        <Button
                          type="button"
                          size="sm"
                          variant="ghost"
                          onClick={() =>
                            handleCopyUrl(standUrls.qrUrl, qrCopyKey, "Printable QR URL")
                          }
                          className="h-7 px-2 shrink-0"
                          title="Copy Printable QR URL"
                        >
                          {copiedKey === qrCopyKey ? (
                            <Check className="w-3.5 h-3.5 text-green-600" />
                          ) : (
                            <Copy className="w-3.5 h-3.5" />
                          )}
                        </Button>
                      </div>

                      <div className="flex items-center gap-1.5 bg-purple-50/60 dark:bg-purple-950/20 rounded-lg px-2 py-1.5 border border-purple-200 dark:border-purple-800">
                        <div className="min-w-0 flex-1">
                          <p className="text-[10px] font-semibold uppercase tracking-wider text-purple-600 dark:text-purple-400">
                            NFC Tag URL (?src=nfc)
                          </p>
                          <p className="text-[11px] text-gray-600 dark:text-gray-300 truncate font-mono">
                            {standUrls.nfcUrl}
                          </p>
                        </div>
                        <Button
                          type="button"
                          size="sm"
                          variant="secondary"
                          onClick={() =>
                            handleCopyUrl(standUrls.nfcUrl, nfcCopyKey, "NFC Tag URL")
                          }
                          className="h-7 px-2 text-[11px] shrink-0 bg-purple-100 hover:bg-purple-200 text-purple-800 dark:bg-purple-900 dark:text-purple-100"
                        >
                          {copiedKey === nfcCopyKey ? (
                            <>
                              <Check className="w-3 h-3 mr-1 text-green-600" />
                              Copied
                            </>
                          ) : (
                            <>
                              <Copy className="w-3 h-3 mr-1" />
                              Copy NFC
                            </>
                          )}
                        </Button>
                      </div>
                    </div>

                    <div className="flex gap-2">
                      <Button
                        size="sm"
                        variant="outline"
                        onClick={() => handlePreview(qr, entity)}
                        className="flex-1"
                      >
                        <Eye className="w-3 h-3 mr-1" />
                        Preview
                      </Button>
                      <Button
                        size="sm"
                        variant="outline"
                        onClick={() => handleDownload(qr, entity)}
                        className="flex-1"
                      >
                        <Download className="w-3 h-3 mr-1" />
                        Download
                      </Button>
                    </div>
                    <Button
                      size="sm"
                      variant="ghost"
                      onClick={() => generateQRMutation.mutate(entity.id)}
                      disabled={generateQRMutation.isPending}
                      className="w-full"
                    >
                      <RefreshCw className="w-3 h-3 mr-1" />
                      Regenerate
                    </Button>
                  </>
                ) : (
                  <div className="space-y-3">
                    <div className="aspect-square bg-gray-100 dark:bg-gray-800 rounded-lg flex items-center justify-center border-2 border-dashed">
                      <QrCode className="w-12 h-12 text-gray-400" />
                    </div>
                    <Button
                      size="sm"
                      onClick={() => generateQRMutation.mutate(entity.id)}
                      disabled={generateQRMutation.isPending}
                      className="w-full bg-gradient-to-r from-purple-500 to-pink-600"
                    >
                      {generateQRMutation.isPending ? (
                        <Loader2 className="w-3 h-3 mr-1 animate-spin" />
                      ) : (
                        <QrCode className="w-3 h-3 mr-1" />
                      )}
                      Generate QR & NFC
                    </Button>
                  </div>
                )}
              </CardContent>
            </Card>
          );
        })}
      </div>

      {/* Preview Dialog */}
      <Dialog open={previewOpen} onOpenChange={setPreviewOpen}>
        <DialogContent className="max-w-md">
          <DialogHeader>
            <DialogTitle>QR & NFC Stand Preview</DialogTitle>
            <DialogDescription>
              {selectedQR && getEntityById(selectedQR.entity_id)?.name}
            </DialogDescription>
          </DialogHeader>
          {selectedQR && (() => {
            const entity = getEntityById(selectedQR.entity_id);
            const rawQR = getQRForEntity(selectedQR.entity_id) || selectedQR;
            const urls = entity ? getStandUrls(rawQR, entity) : null;
            return (
              <div className="space-y-4">
                <div className="bg-white p-6 rounded-lg border">
                  {selectedQR.qr_code_url?.startsWith("data:") ? (
                    <img
                      src={selectedQR.qr_code_url}
                      alt="QR code preview"
                      className="w-full"
                    />
                  ) : (
                    <div className="aspect-square flex flex-col items-center justify-center text-center text-xs text-gray-500 gap-2">
                      <QrCode className="w-12 h-12 text-gray-400" />
                      <span>Click Regenerate to render printable card</span>
                    </div>
                  )}
                </div>
                {urls && (
                  <div className="space-y-2 text-xs">
                    <div className="flex items-center justify-between gap-2 p-2 rounded-lg bg-gray-50 dark:bg-gray-800 border">
                      <div className="min-w-0">
                        <p className="font-semibold text-blue-600">Printable QR URL</p>
                        <p className="truncate font-mono text-gray-600 dark:text-gray-300">{urls.qrUrl}</p>
                      </div>
                      <Button
                        type="button"
                        size="sm"
                        variant="outline"
                        onClick={() => handleCopyUrl(urls.qrUrl, "preview-qr", "Printable QR URL")}
                      >
                        {copiedKey === "preview-qr" ? <Check className="w-3.5 h-3.5 text-green-600" /> : <Copy className="w-3.5 h-3.5" />}
                      </Button>
                    </div>
                    <div className="flex items-center justify-between gap-2 p-2 rounded-lg bg-purple-50 dark:bg-purple-950/30 border border-purple-200 dark:border-purple-800">
                      <div className="min-w-0">
                        <p className="font-semibold text-purple-600">NFC Tag URL</p>
                        <p className="truncate font-mono text-gray-600 dark:text-gray-300">{urls.nfcUrl}</p>
                      </div>
                      <Button
                        type="button"
                        size="sm"
                        variant="outline"
                        onClick={() => handleCopyUrl(urls.nfcUrl, "preview-nfc", "NFC Tag URL")}
                      >
                        {copiedKey === "preview-nfc" ? <Check className="w-3.5 h-3.5 text-green-600" /> : <Copy className="w-3.5 h-3.5" />}
                      </Button>
                    </div>
                  </div>
                )}
                <div className="flex gap-2">
                  <Button
                    onClick={() => {
                      if (entity) handleDownload(rawQR, entity);
                    }}
                    className="flex-1"
                  >
                    <Download className="w-4 h-4 mr-2" />
                    Download
                  </Button>
                </div>
                <div className="text-xs text-gray-600 dark:text-gray-400 space-y-1 flex justify-between">
                  <span>
                    QR Scans: <strong>{Number(rawQR.qr_scan_count) || 0}</strong> • NFC Taps: <strong>{Number(rawQR.nfc_tap_count) || 0}</strong>
                  </span>
                  <span>
                    Updated: {new Date(selectedQR.updated_at).toLocaleDateString()}
                  </span>
                </div>
              </div>
            );
          })()}
        </DialogContent>
      </Dialog>
    </div>
  );
};

export default QRCodeManagement;
