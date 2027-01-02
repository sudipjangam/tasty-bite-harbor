import React, { useState } from "react";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Plus, Edit, Package, CheckCircle2 } from "lucide-react";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { useRealtimeSubscription } from "@/hooks/useRealtimeSubscription";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useCurrencyContext } from "@/contexts/CurrencyContext";
import AmenityDialog from "./AmenityDialog";
import { cn } from "@/lib/utils";

const AmenityManagement = () => {
  const [openDialog, setOpenDialog] = useState(false);
  const [selectedAmenity, setSelectedAmenity] = useState<any>(null);
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const { restaurantId } = useRestaurantId();
  const { symbol: currencySymbol } = useCurrencyContext();

  useRealtimeSubscription({
    table: "room_amenities",
    queryKey: ["room-amenities", restaurantId],
    filter: restaurantId ? { column: "restaurant_id", value: restaurantId } : null,
  });

  useRealtimeSubscription({
    table: "room_amenity_inventory",
    queryKey: ["amenity-inventory", restaurantId],
    filter: restaurantId ? { column: "restaurant_id", value: restaurantId } : null,
  });

  const { data: amenities = [], isLoading } = useQuery({
    queryKey: ["room-amenities", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("room_amenities")
        .select("*")
        .eq("restaurant_id", restaurantId)
        .order("category")
        .order("name");
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const { data: rooms = [] } = useQuery({
    queryKey: ["hk-dialog-rooms", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("rooms")
        .select("id, name, status")
        .eq("restaurant_id", restaurantId)
        .order("name");
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const {
    data: amenityInventory = [],
    isLoading: invLoading,
    isError: invError,
    isSuccess: invReady,
  } = useQuery({
    queryKey: ["amenity-inventory", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("room_amenity_inventory")
        .select("*")
        .eq("restaurant_id", restaurantId);
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  const toggleActiveMutation = useMutation({
    mutationFn: async ({ id, isActive }: { id: string; isActive: boolean }) => {
      const { error } = await supabase
        .from("room_amenities")
        .update({ is_active: isActive })
        .eq("id", id);
      if (error) throw error;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["room-amenities"] });
      toast({ title: "Updated", description: "Amenity availability updated." });
    },
    onError: () => {
      toast({ variant: "destructive", title: "Error", description: "Failed to update amenity." });
    },
  });

  // Atomic CAS increment with single retry on concurrent update/insert
  const restockMutation = useMutation({
    mutationFn: async ({
      amenityId,
      roomId,
      currentRecord,
    }: {
      amenityId: string;
      roomId: string;
      currentRecord?: any;
    }) => {
      if (!restaurantId) throw new Error("No restaurant");
      const nowIso = new Date().toISOString();

      const incrementExisting = async (rec: any, attempt = 0): Promise<void> => {
        const expected = Number(rec.quantity || 0);
        const { data: updated, error } = await supabase
          .from("room_amenity_inventory")
          .update({
            quantity: expected + 1,
            condition: "good",
            last_checked: nowIso,
          })
          .eq("id", rec.id)
          .eq("quantity", expected)
          .select("id");
        if (error) throw error;
        if (!updated || updated.length === 0) {
          if (attempt >= 1) throw new Error("Concurrent stock update detected. Please retry.");
          const { data: fresh, error: fetchErr } = await supabase
            .from("room_amenity_inventory")
            .select("*")
            .eq("id", rec.id)
            .single();
          if (fetchErr) throw fetchErr;
          return incrementExisting(fresh, attempt + 1);
        }
      };

      if (currentRecord) {
        await incrementExisting(currentRecord);
      } else {
        const { error } = await supabase.from("room_amenity_inventory").insert({
          restaurant_id: restaurantId,
          room_id: roomId,
          amenity_id: amenityId,
          quantity: 1,
          condition: "good",
          last_checked: nowIso,
        });
        if (error) {
          if ((error as any).code === "23505") {
            const { data: existing, error: fetchErr } = await supabase
              .from("room_amenity_inventory")
              .select("*")
              .eq("restaurant_id", restaurantId)
              .eq("room_id", roomId)
              .eq("amenity_id", amenityId)
              .single();
            if (fetchErr) throw fetchErr;
            await incrementExisting(existing);
            return;
          }
          throw error;
        }
      }
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["amenity-inventory"] });
    },
    onError: (err: any) => {
      toast({
        variant: "destructive",
        title: "Error",
        description: err.message || "Could not update stock.",
      });
    },
  });

  if (isLoading) {
    return <div className="h-40 rounded-2xl bg-slate-100 dark:bg-slate-800 animate-pulse" />;
  }

  const invMap: Record<string, any> = {};
  for (const item of amenityInventory as any[]) {
    invMap[`${item.amenity_id}__${item.room_id}`] = item;
  }

  const activeAmenities = amenities.filter((a: any) => a.is_active !== false);

  return (
    <div className="space-y-5">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-lg font-extrabold text-[#0f2547] dark:text-white">
            Amenity Management
          </h2>
          <p className="text-xs text-slate-500">
            Track toiletries, towels &amp; minibar stock per room ({currencySymbol})
          </p>
        </div>
        <Button
          size="sm"
          onClick={() => {
            setSelectedAmenity(null);
            setOpenDialog(true);
          }}
          className="rounded-xl font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
        >
          <Plus className="h-4 w-4 mr-1.5" />
          Add Amenity
        </Button>
      </div>

      {/* Room × Amenity Stock Matrix */}
      {activeAmenities.length > 0 && rooms.length > 0 && (
        <div className="rounded-2xl border border-slate-200 dark:border-slate-800 overflow-hidden bg-white dark:bg-slate-900">
          <div className="px-4 py-2.5 bg-slate-50 dark:bg-slate-800/70 border-b border-slate-200 dark:border-slate-700 flex items-center justify-between">
            <span className="text-xs font-extrabold uppercase tracking-wider text-[#0f2547] dark:text-white flex items-center gap-1.5">
              <Package className="h-4 w-4 text-[#1e3a8a]" />
              Room × Amenity Quick Restock
            </span>
            <span className="text-[11px] text-slate-500">
              {invError
                ? "Inventory failed to load"
                : invLoading
                  ? "Loading stock..."
                  : "Click any cell to +1 stock"}
            </span>
          </div>
          <div className="overflow-x-auto">
            <table className="w-full text-xs text-left min-w-[540px]">
              <thead className="border-b border-slate-200 dark:border-slate-700 text-[11px] font-bold text-slate-500">
                <tr>
                  <th className="px-4 py-2">Amenity</th>
                  {rooms.map((r: any) => (
                    <th key={r.id} className="px-3 py-2 text-center">
                      {r.name}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody className="divide-y divide-slate-100 dark:divide-slate-800">
                {activeAmenities.map((a: any) => (
                  <tr key={a.id}>
                    <td className="px-4 py-2.5 font-bold text-[#0f2547] dark:text-white">
                      {a.name}
                    </td>
                    {rooms.map((r: any) => {
                      const rec = invMap[`${a.id}__${r.id}`];
                      const qty = Number(rec?.quantity || 0);
                      return (
                        <td key={r.id} className="px-3 py-2 text-center">
                          <button
                            type="button"
                            disabled={restockMutation.isPending || !invReady}
                            onClick={() =>
                              restockMutation.mutate({
                                amenityId: a.id,
                                roomId: r.id,
                                currentRecord: rec,
                              })
                            }
                            className={cn(
                              "px-2.5 py-1 rounded-lg font-extrabold tabular-nums border text-[11px] transition-all",
                              qty === 0
                                ? "bg-orange-50 text-[#c2410c] border-orange-200 hover:bg-orange-100 dark:bg-orange-950/30 dark:text-orange-300"
                                : "bg-emerald-50 text-emerald-700 border-emerald-200 hover:bg-emerald-100 dark:bg-emerald-950/30 dark:text-emerald-300",
                            )}
                          >
                            {qty === 0 ? "0 +" : `${qty} ✓`}
                          </button>
                        </td>
                      );
                    })}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        </div>
      )}

      {/* Amenity Catalog */}
      {amenities.length === 0 ? (
        <div className="rounded-2xl border border-dashed border-slate-300 dark:border-slate-700 p-10 text-center">
          <Package className="h-8 w-8 mx-auto mb-2 text-slate-400" />
          <p className="text-sm font-bold text-slate-600 dark:text-slate-300">
            No amenities configured yet
          </p>
          <p className="text-xs text-slate-400 mt-1">
            Add towels, mineral water, bath kits, or paid minibar items.
          </p>
        </div>
      ) : (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
          {amenities.map((amenity: any) => (
            <div
              key={amenity.id}
              className="rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 p-4 flex items-center justify-between gap-3"
            >
              <div className="min-w-0">
                <h3 className="text-sm font-extrabold text-[#0f2547] dark:text-white truncate">
                  {amenity.name}
                </h3>
                {amenity.description && (
                  <p className="text-xs text-slate-500 truncate mt-0.5">{amenity.description}</p>
                )}
                <div className="flex flex-wrap items-center gap-1.5 mt-2">
                  <Badge variant="outline" className="text-[10px] capitalize">
                    {amenity.category}
                  </Badge>
                  {amenity.is_complimentary ? (
                    <Badge className="bg-emerald-600 text-white text-[10px]">
                      <CheckCircle2 className="h-2.5 w-2.5 mr-1" />
                      Free
                    </Badge>
                  ) : (
                    <Badge className="bg-[#0f2547] text-white text-[10px] tabular-nums">
                      {currencySymbol}
                      {Number(amenity.cost_per_unit || 0).toLocaleString("en-IN")}
                    </Badge>
                  )}
                </div>
              </div>

              <div className="flex items-center gap-1.5 shrink-0">
                <Button
                  variant="outline"
                  size="sm"
                  onClick={() =>
                    toggleActiveMutation.mutate({
                      id: amenity.id,
                      isActive: !amenity.is_active,
                    })
                  }
                  disabled={toggleActiveMutation.isPending}
                  className="h-8 text-xs font-bold rounded-xl"
                >
                  {amenity.is_active ? "Active" : "Paused"}
                </Button>
                <Button
                  variant="outline"
                  size="icon"
                  onClick={() => {
                    setSelectedAmenity(amenity);
                    setOpenDialog(true);
                  }}
                  className="h-8 w-8 rounded-xl"
                  aria-label="Edit amenity"
                >
                  <Edit className="h-3.5 w-3.5" />
                </Button>
              </div>
            </div>
          ))}
        </div>
      )}

      <AmenityDialog
        open={openDialog}
        onClose={() => setOpenDialog(false)}
        amenity={selectedAmenity}
      />
    </div>
  );
};

export default AmenityManagement;
