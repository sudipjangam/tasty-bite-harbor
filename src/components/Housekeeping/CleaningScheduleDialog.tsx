import React, { useState, useEffect } from "react";
import { Dialog, DialogContent, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { Textarea } from "@/components/ui/textarea";
import { useQuery, useMutation, useQueryClient } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { useToast } from "@/hooks/use-toast";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { normalizeCleaningTypeValue, toLocalYmd } from "@/utils/housekeepingUtils";

interface CleaningScheduleDialogProps {
  open: boolean;
  onClose: () => void;
  schedule?: any;
  defaultRoomId?: string;
}

const getNowTimeHm = () => {
  const now = new Date();
  return `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}`;
};

const CleaningScheduleDialog: React.FC<CleaningScheduleDialogProps> = ({
  open,
  onClose,
  schedule,
  defaultRoomId = "",
}) => {
  const [formData, setFormData] = useState({
    room_id: "",
    assigned_staff_id: "unassigned",
    scheduled_date: toLocalYmd(),
    scheduled_time: getNowTimeHm(),
    cleaning_type: "standard",
    priority: "normal",
    estimated_duration: 30,
    notes: "",
  });

  const { toast } = useToast();
  const queryClient = useQueryClient();
  const { restaurantId } = useRestaurantId();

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
        .select("id, first_name, last_name, position")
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
    if (schedule) {
      setFormData({
        room_id: schedule.room_id || "",
        assigned_staff_id: schedule.assigned_staff_id || "unassigned",
        scheduled_date: schedule.scheduled_date || toLocalYmd(),
        scheduled_time: (schedule.scheduled_time || getNowTimeHm()).slice(0, 5),
        cleaning_type: normalizeCleaningTypeValue(schedule.cleaning_type),
        priority: schedule.priority || "normal",
        estimated_duration: Number(schedule.estimated_duration) || 30,
        notes: schedule.notes || "",
      });
    } else {
      setFormData({
        room_id: defaultRoomId || "",
        assigned_staff_id: "unassigned",
        scheduled_date: toLocalYmd(),
        scheduled_time: getNowTimeHm(),
        cleaning_type: "standard",
        priority: "normal",
        estimated_duration: 30,
        notes: "",
      });
    }
  }, [schedule, open, defaultRoomId]);

  const saveMutation = useMutation({
    mutationFn: async (data: typeof formData) => {
      if (!restaurantId) throw new Error("Restaurant ID is required");
      if (!data.room_id || !data.scheduled_date || !data.scheduled_time) {
        throw new Error("Please select room, date, and time.");
      }

      const payload: any = {
        restaurant_id: restaurantId,
        room_id: data.room_id,
        assigned_staff_id:
          !data.assigned_staff_id || data.assigned_staff_id === "unassigned"
            ? null
            : data.assigned_staff_id,
        scheduled_date: data.scheduled_date,
        scheduled_time: data.scheduled_time,
        cleaning_type: data.cleaning_type,
        priority: data.priority,
        estimated_duration: Math.min(180, Math.max(10, Number(data.estimated_duration) || 30)),
        notes: data.notes.trim() || null,
      };

      if (schedule) {
        const { error } = await supabase
          .from("room_cleaning_schedules")
          .update(payload)
          .eq("id", schedule.id);
        if (error) throw error;
      } else {
        const { error } = await supabase
          .from("room_cleaning_schedules")
          .insert({ ...payload, status: "pending" });
        if (error) throw error;
      }
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ["cleaning-schedules"] });
      queryClient.invalidateQueries({ queryKey: ["cleaning-board"] });
      queryClient.invalidateQueries({ queryKey: ["cleaning-schedules-today"] });
      queryClient.invalidateQueries({ queryKey: ["hk-summary-schedules"] });
      queryClient.invalidateQueries({ queryKey: ["housekeeping_tasks"] });
      toast({
        title: schedule ? "Schedule Updated" : "Schedule Created",
        description: schedule
          ? "Cleaning task updated successfully."
          : "Room cleaning task added to the queue.",
      });
      onClose();
    },
    onError: (error: any) => {
      console.error("Cleaning schedule save error:", error);
      toast({
        variant: "destructive",
        title: "Error",
        description: error.message || "Failed to save schedule",
      });
    },
  });

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!formData.room_id) {
      toast({ variant: "destructive", title: "Room required", description: "Please select a room." });
      return;
    }
    saveMutation.mutate(formData);
  };

  return (
    <Dialog open={open} onOpenChange={(isOpen) => !isOpen && onClose()}>
      <DialogContent className="max-w-md rounded-2xl">
        <DialogHeader>
          <DialogTitle className="text-[#0f2547] dark:text-white font-extrabold">
            {schedule ? "Edit Cleaning Schedule" : "Add Cleaning Schedule"}
          </DialogTitle>
        </DialogHeader>

        <form onSubmit={handleSubmit} className="space-y-3.5">
          <div>
            <Label htmlFor="room_id">Room *</Label>
            <Select
              value={formData.room_id}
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

          <div className="grid grid-cols-2 gap-3">
            <div>
              <Label htmlFor="cleaning_type">Cleaning Type</Label>
              <Select
                value={formData.cleaning_type}
                onValueChange={(value) => setFormData((prev) => ({ ...prev, cleaning_type: value }))}
              >
                <SelectTrigger className="rounded-xl mt-1">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="standard">Standard</SelectItem>
                  <SelectItem value="post_checkout">Post-Checkout</SelectItem>
                  <SelectItem value="deep">Deep Clean</SelectItem>
                  <SelectItem value="maintenance">Maintenance Clean</SelectItem>
                </SelectContent>
              </Select>
            </div>
            <div>
              <Label htmlFor="priority">Priority</Label>
              <Select
                value={formData.priority}
                onValueChange={(value) => setFormData((prev) => ({ ...prev, priority: value }))}
              >
                <SelectTrigger className="rounded-xl mt-1">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="urgent">Urgent</SelectItem>
                  <SelectItem value="high">High</SelectItem>
                  <SelectItem value="normal">Normal</SelectItem>
                  <SelectItem value="low">Low</SelectItem>
                </SelectContent>
              </Select>
            </div>
          </div>

          <div>
            <Label htmlFor="assigned_staff_id">Assign Staff (optional)</Label>
            <Select
              value={formData.assigned_staff_id}
              onValueChange={(value) => setFormData((prev) => ({ ...prev, assigned_staff_id: value }))}
            >
              <SelectTrigger className="rounded-xl mt-1">
                <SelectValue placeholder="Leave unassigned for pool" />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="unassigned">Unassigned (assign later)</SelectItem>
                {staff.map((member) => (
                  <SelectItem key={member.id} value={member.id}>
                    {member.first_name} {member.last_name}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>

          <div className="grid grid-cols-3 gap-2.5">
            <div className="col-span-1">
              <Label htmlFor="scheduled_date">Date *</Label>
              <Input
                type="date"
                className="rounded-xl mt-1"
                value={formData.scheduled_date}
                onChange={(e) => setFormData((prev) => ({ ...prev, scheduled_date: e.target.value }))}
                required
              />
            </div>
            <div>
              <Label htmlFor="scheduled_time">Time *</Label>
              <Input
                type="time"
                className="rounded-xl mt-1"
                value={formData.scheduled_time}
                onChange={(e) => setFormData((prev) => ({ ...prev, scheduled_time: e.target.value }))}
                required
              />
            </div>
            <div>
              <Label htmlFor="estimated_duration">Mins</Label>
              <Input
                type="number"
                className="rounded-xl mt-1"
                value={formData.estimated_duration}
                onChange={(e) =>
                  setFormData((prev) => ({
                    ...prev,
                    estimated_duration: parseInt(e.target.value, 10) || 30,
                  }))
                }
                min="10"
                max="180"
              />
            </div>
          </div>

          <div>
            <Label htmlFor="notes">Notes</Label>
            <Textarea
              className="rounded-xl mt-1"
              value={formData.notes}
              onChange={(e) => setFormData((prev) => ({ ...prev, notes: e.target.value }))}
              placeholder="Special instructions or guest requests..."
              rows={2}
            />
          </div>

          <div className="flex justify-end gap-2 pt-1">
            <Button type="button" variant="outline" className="rounded-xl" onClick={onClose}>
              Cancel
            </Button>
            <Button
              type="submit"
              disabled={saveMutation.isPending}
              className="rounded-xl font-bold bg-[#ea580c] hover:bg-[#c2410c] text-white"
            >
              {saveMutation.isPending ? "Saving..." : schedule ? "Update" : "Add Task"}
            </Button>
          </div>
        </form>
      </DialogContent>
    </Dialog>
  );
};

export default CleaningScheduleDialog;
