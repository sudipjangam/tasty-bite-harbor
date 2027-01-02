import React, { useState, useEffect } from "react";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Textarea } from "@/components/ui/textarea";
import { Switch } from "@/components/ui/switch";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useCurrencyContext } from "@/contexts/CurrencyContext";

interface MaintenanceRequestDialogProps {
  open: boolean;
  onClose: () => void;
  request?: any;
  defaultRoomId?: string;
}

const MaintenanceRequestDialog: React.FC<MaintenanceRequestDialogProps> = ({
  open,
  onClose,
  request,
  defaultRoomId = "",
}) => {
  const { toast } = useToast();
  const queryClient = useQueryClient();
  const { restaurantId } = useRestaurantId();
  const { symbol: currencySymbol } = useCurrencyContext();

  const [pendingLock, setPendingLock] = useState<{ ticketId: string; roomId: string } | null>(null);
  const [formData, setFormData] = useState({
    room_id: "",
    title: "",
    description: "",
    request_type: "",
    priority: "medium",
    assigned_to: "unassigned",
    estimated_cost: "",
    actual_cost: "",
    scheduled_date: "",
    notes: "",
    markRoomOutOfService: false,
  });

  // Scoped strictly to active outlet (fixes multi-tenant leak)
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
    enabled: !!restaurantId && open,
  });

  const { data: staff = [] } = useQuery({
    queryKey: ["hk-dialog-staff", restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from("staff")
        .select("id, first_name, last_name")
        .eq("restaurant_id", restaurantId)
        .eq("status", "active")
        .order("first_name");
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId && open,
  });

  useEffect(() => {
    if (!open) return;
    setPendingLock(null);
    if (request) {
      setFormData({
        room_id: request.room_id || "",
        title: request.title || "",
        description: request.description || "",
        request_type: request.request_type || "",
        priority: request.priority || "medium",
        assigned_to: request.assigned_to || "unassigned",
        estimated_cost: request.estimated_cost?.toString() || "",
        actual_cost: request.actual_cost?.toString() || "",
        scheduled_date: request.scheduled_date || "",
        notes: request.notes || "",
        markRoomOutOfService: false,
      });
    } else {
      setFormData({
        room_id: defaultRoomId || "",
        title: "",
        description: "",
        request_type: "",
        priority: "medium",
        assigned_to: "unassigned",
        estimated_cost: "",
        actual_cost: "",
        scheduled_date: "",
        notes: "",
        markRoomOutOfService: false,
      });
    }
  }, [request, open, defaultRoomId]);

  const selectedRoom = rooms.find((r) => r.id === formData.room_id);
  const canLockRoom =
    !request &&
    !!selectedRoom &&
    (selectedRoom.status || "").toLowerCase() !== "occupied" &&
    (selectedRoom.status || "").toLowerCase() !== "maintenance";

  const saveMutation = useMutation({
    mutationFn: async (data: typeof formData) => {
      if (!restaurantId) throw new Error("Restaurant ID is required");
      if (!data.room_id || !data.title.trim() || !data.description.trim() || !data.request_type) {
        throw new Error("Please fill in room, title, description, and issue type.");
      }

      const {
        data: { user },
      } = await supabase.auth.getUser();
      if (!user) throw new Error("User not authenticated");

      // maybeSingle avoids noisy 406 when owner account has no staff row
      const { data: staffRecord } = await supabase
        .from("staff")
        .select("id")
        .eq("email", user.email || "")
        .eq("restaurant_id", restaurantId)
        .maybeSingle();

      const payload: any = {
        restaurant_id: restaurantId,
        room_id: data.room_id,
        title: data.title.trim(),
        description: data.description.trim(),
        request_type: data.request_type,
        priority: data.priority,
        assigned_to:
          !data.assigned_to || data.assigned_to === "unassigned" ? null : data.assigned_to,
        estimated_cost: data.estimated_cost ? parseFloat(data.estimated_cost) : null,
        actual_cost: data.actual_cost ? parseFloat(data.actual_cost) : null,
        scheduled_date: data.scheduled_date || null,
        notes: data.notes.trim() || null,
      };

      const lockRoomSafely = async (roomId: string) => {
        const { data: locked, error: roomErr } = await supabase
          .from("rooms")
          .update({ status: "maintenance" })
          .eq("id", roomId)
          .neq("status", "occupied")
          .neq("status", "maintenance")
          .select("id");
        if (roomErr) throw roomErr;
        if (!locked || locked.length === 0) {
          // Re-read current status so a lost response from an already-committed lock counts as success
          const { data: current, error: readErr } = await supabase
            .from("rooms")
            .select("status")
            .eq("id", roomId)
            .maybeSingle();
          if (readErr) throw readErr;
          if ((current?.status || "").toLowerCase() === "maintenance") return;
          throw new Error("Ticket saved, but room is occupied or unavailable to lock.");
        }
      };

      if (pendingLock) {
        await lockRoomSafely(pendingLock.roomId);
        return;
      }

      if (request) {
        // Preserve existing status when editing (never reset to 'pending'!)
        const { error } = await supabase
          .from("room_maintenance_requests")
          .update(payload)
          .eq("id", request.id);
        if (error) throw error;
      } else {
        // Always create as 'open' matching dashboard & action buttons
        const { data: inserted, error } = await supabase
          .from("room_maintenance_requests")
          .insert({
            ...payload,
            reported_by: staffRecord?.id || null,
            status: "open",
          })
          .select("id")
          .single();
        if (error) throw error;

        if (data.markRoomOutOfService && canLockRoom) {
          try {
            await lockRoomSafely(data.room_id);
          } catch (lockErr) {
            setPendingLock({ ticketId: inserted.id, roomId: data.room_id });
            throw lockErr;
          }
        }
      }
    },
    onSuccess: () => {
      const wasRetry = !!pendingLock;
      setPendingLock(null);
      queryClient.invalidateQueries({ queryKey: ["maintenance-requests"] });
      queryClient.invalidateQueries({ queryKey: ["maintenance-requests-open"] });
      queryClient.invalidateQueries({ queryKey: ["hk-summary-maint"] });
      queryClient.invalidateQueries({ queryKey: ["hk-summary-rooms"] });
      queryClient.invalidateQueries({ queryKey: ["rooms-status"] });
      queryClient.invalidateQueries({ queryKey: ["rooms"] });
      toast({
        title: wasRetry ? "Room Locked" : request ? "Ticket Updated" : "Ticket Created",
        description: request
          ? "Maintenance request saved."
          : formData.markRoomOutOfService && canLockRoom
            ? "Ticket logged & room marked Out of Service."
            : "Maintenance request logged as Open.",
      });
      onClose();
    },
    onError: (error: any) => {
      console.error("Maintenance request save error:", error);
      toast({
        variant: "destructive",
        title: "Error",
        description: error.message || "Failed to save request",
      });
    },
  });

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    saveMutation.mutate(formData);
  };

  return (
    <Dialog open={open} onOpenChange={(isOpen) => !isOpen && onClose()}>
      <DialogContent className="max-w-md max-h-[90vh] overflow-y-auto rounded-2xl">
        <DialogHeader>
          <DialogTitle className="text-[#0f2547] dark:text-white font-extrabold">
            {request ? "Edit Maintenance Ticket" : "Log Maintenance Ticket"}
          </DialogTitle>
        </DialogHeader>

        <form onSubmit={handleSubmit} className="space-y-3.5">
          {pendingLock && (
            <div className="rounded-xl bg-amber-50 dark:bg-amber-950/40 border border-amber-300 dark:border-amber-800 px-3 py-2 text-xs text-amber-900 dark:text-amber-200 font-medium">
              Ticket already saved. Retry below only locks the room.
            </div>
          )}
          <fieldset disabled={!!pendingLock} className="space-y-3.5">
          <div>
            <Label htmlFor="room_id">Room *</Label>
            <Select
              value={formData.room_id}
              disabled={!!pendingLock}
              onValueChange={(value) => setFormData((prev) => ({ ...prev, room_id: value }))}
            >
              <SelectTrigger className="rounded-xl mt-1">
                <SelectValue placeholder="Select room" />
              </SelectTrigger>
              <SelectContent>
                {rooms.map((room) => (
                  <SelectItem key={room.id} value={room.id}>
                    {room.name} ({room.status})
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>

          <div>
            <Label htmlFor="title">Issue Title *</Label>
            <Input
              className="rounded-xl mt-1"
              value={formData.title}
              onChange={(e) => setFormData((prev) => ({ ...prev, title: e.target.value }))}
              placeholder="e.g., AC cooling slow"
              required
            />
          </div>

          <div>
            <Label htmlFor="description">Description *</Label>
            <Textarea
              className="rounded-xl mt-1"
              value={formData.description}
              onChange={(e) => setFormData((prev) => ({ ...prev, description: e.target.value }))}
              placeholder="Details to help technician resolve fast"
              rows={2}
              required
            />
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <Label htmlFor="request_type">Category *</Label>
              <Select
                value={formData.request_type}
                onValueChange={(value) => setFormData((prev) => ({ ...prev, request_type: value }))}
              >
                <SelectTrigger className="rounded-xl mt-1">
                  <SelectValue placeholder="Select type" />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="plumbing">Plumbing</SelectItem>
                  <SelectItem value="electrical">Electrical</SelectItem>
                  <SelectItem value="hvac">AC / HVAC</SelectItem>
                  <SelectItem value="furniture">Furniture</SelectItem>
                  <SelectItem value="appliance">Appliance</SelectItem>
                  <SelectItem value="cleaning">Deep Clean</SelectItem>
                  <SelectItem value="other">Other</SelectItem>
                </SelectContent>
              </Select>
            </div>
            <div>
              <Label htmlFor="priority">Priority</Label>
              <Select
                value={formData.priority}
                onValueChange={(value) =>
                  setFormData((prev) => ({
                    ...prev,
                    priority: value,
                    markRoomOutOfService:
                      !request && value === "high" ? prev.markRoomOutOfService : prev.markRoomOutOfService,
                  }))
                }
              >
                <SelectTrigger className="rounded-xl mt-1">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="low">Low</SelectItem>
                  <SelectItem value="medium">Medium</SelectItem>
                  <SelectItem value="high">High</SelectItem>
                </SelectContent>
              </Select>
            </div>
          </div>

          <div>
            <Label htmlFor="assigned_to">Assign Technician (optional)</Label>
            <Select
              value={formData.assigned_to}
              onValueChange={(value) => setFormData((prev) => ({ ...prev, assigned_to: value }))}
            >
              <SelectTrigger className="rounded-xl mt-1">
                <SelectValue placeholder="Unassigned" />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="unassigned">Unassigned</SelectItem>
                {staff.map((member) => (
                  <SelectItem key={member.id} value={member.id}>
                    {member.first_name} {member.last_name}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div>
              <Label htmlFor="estimated_cost">Est. Cost ({currencySymbol})</Label>
              <Input
                id="estimated_cost"
                type="number"
                step="0.01"
                min="0"
                className="rounded-xl mt-1"
                value={formData.estimated_cost}
                onChange={(e) => setFormData((prev) => ({ ...prev, estimated_cost: e.target.value }))}
                placeholder="0"
              />
            </div>
            <div>
              <Label htmlFor="scheduled_date">Target Date</Label>
              <Input
                id="scheduled_date"
                type="date"
                className="rounded-xl mt-1"
                value={formData.scheduled_date}
                onChange={(e) => setFormData((prev) => ({ ...prev, scheduled_date: e.target.value }))}
              />
            </div>
          </div>

          {request && (
            <div>
              <Label htmlFor="actual_cost">Actual Cost ({currencySymbol})</Label>
              <Input
                id="actual_cost"
                type="number"
                step="0.01"
                min="0"
                className="rounded-xl mt-1"
                value={formData.actual_cost}
                onChange={(e) => setFormData((prev) => ({ ...prev, actual_cost: e.target.value }))}
                placeholder="0"
              />
            </div>
          )}

          {canLockRoom && (
            <div className="flex items-center justify-between gap-3 rounded-xl border border-rose-200 dark:border-rose-900 bg-rose-50/70 dark:bg-rose-950/30 p-3">
              <div>
                <Label htmlFor="mark_out_of_service" className="text-xs font-bold text-rose-800 dark:text-rose-200 cursor-pointer">
                  Mark room Out of Service
                </Label>
                <p className="text-[11px] text-rose-700/80 dark:text-rose-300/80">
                  Blocks Front Desk check-ins until restored.
                </p>
              </div>
              <Switch
                id="mark_out_of_service"
                checked={formData.markRoomOutOfService}
                onCheckedChange={(checked) =>
                  setFormData((prev) => ({ ...prev, markRoomOutOfService: checked }))
                }
              />
            </div>
          )}

          <div>
            <Label htmlFor="notes">Notes</Label>
            <Textarea
              className="rounded-xl mt-1"
              value={formData.notes}
              onChange={(e) => setFormData((prev) => ({ ...prev, notes: e.target.value }))}
              placeholder="Parts needed, vendor contact..."
              rows={2}
            />
          </div>
          </fieldset>

          <div className="flex justify-end gap-2 pt-1">
            <Button type="button" variant="outline" className="rounded-xl" onClick={onClose}>
              Cancel
            </Button>
            <Button
              type="submit"
              disabled={saveMutation.isPending}
              className="rounded-xl font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
            >
              {saveMutation.isPending
                ? "Saving..."
                : pendingLock
                  ? "Retry Room Lock"
                  : request
                    ? "Save Ticket"
                    : "Create Ticket"}
            </Button>
          </div>
        </form>
      </DialogContent>
    </Dialog>
  );
};

export default MaintenanceRequestDialog;
