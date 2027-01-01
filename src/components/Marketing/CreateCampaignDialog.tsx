import React, { useState } from "react";
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from "@/components/ui/select";
import { useToast } from "@/hooks/use-toast";
import { supabase } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { useQueryClient } from "@tanstack/react-query";
import { CampaignRecord } from "@/hooks/useMarketingData";

interface CreateCampaignDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  existingCampaigns?: CampaignRecord[];
}

const getDefaultEndDate = () => {
  const d = new Date();
  d.setDate(d.getDate() + 30);
  return d.toISOString().split("T")[0];
};

const CreateCampaignDialog: React.FC<CreateCampaignDialogProps> = ({
  open,
  onOpenChange,
  existingCampaigns = [],
}) => {
  const { toast } = useToast();
  const { restaurantId } = useRestaurantId();
  const queryClient = useQueryClient();
  const [isSubmitting, setIsSubmitting] = useState(false);

  const [formData, setFormData] = useState({
    name: "",
    description: "",
    discount_type: "percentage" as "percentage" | "fixed" | "none",
    discount_percentage: "10",
    discount_amount: "0",
    start_date: new Date().toISOString().split("T")[0],
    end_date: getDefaultEndDate(),
    promotion_code: "",
  });

  const normalizedCode = formData.promotion_code.trim().toUpperCase();
  const duplicateCode =
    normalizedCode.length > 0 &&
    existingCampaigns.some(
      (c) => (c.promotion_code || "").trim().toUpperCase() === normalizedCode,
    );

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!restaurantId) return;
    if (!formData.name.trim()) {
      toast({ title: "Enter campaign name", variant: "destructive" });
      return;
    }
    if (duplicateCode) {
      toast({
        title: "Duplicate Promo Code",
        description: `Code "${normalizedCode}" is already used by another campaign.`,
        variant: "destructive",
      });
      return;
    }

    let pct = 0;
    let amt = 0;
    if (formData.discount_type === "percentage") {
      pct = parseFloat(formData.discount_percentage);
      if (!Number.isFinite(pct) || pct <= 0 || pct > 100) {
        toast({
          title: "Invalid Discount %",
          description: "Enter a percentage between 1 and 100.",
          variant: "destructive",
        });
        return;
      }
    } else if (formData.discount_type === "fixed") {
      amt = parseFloat(formData.discount_amount);
      if (!Number.isFinite(amt) || amt <= 0) {
        toast({
          title: "Invalid Discount Amount",
          description: "Enter a positive flat discount amount.",
          variant: "destructive",
        });
        return;
      }
    }

    if (formData.end_date < formData.start_date) {
      toast({
        title: "Invalid Dates",
        description: "End date must be on or after start date.",
        variant: "destructive",
      });
      return;
    }

    setIsSubmitting(true);
    try {
      const { error } = await supabase.from("promotion_campaigns").insert([
        {
          name: formData.name.trim(),
          description: formData.description.trim() || null,
          discount_percentage: Math.round(pct * 100) / 100,
          discount_amount: Math.round(amt * 100) / 100,
          start_date: formData.start_date,
          end_date: formData.end_date,
          promotion_code: normalizedCode || null,
          restaurant_id: restaurantId,
          status: "active",
          is_active: true,
        },
      ]);
      if (error) throw error;

      toast({ title: "Campaign created successfully" });
      queryClient.invalidateQueries({ queryKey: ["promotion-campaigns"] });
      queryClient.invalidateQueries({ queryKey: ["marketing-analytics"] });

      setFormData({
        name: "",
        description: "",
        discount_type: "percentage",
        discount_percentage: "10",
        discount_amount: "0",
        start_date: new Date().toISOString().split("T")[0],
        end_date: getDefaultEndDate(),
        promotion_code: "",
      });
      onOpenChange(false);
    } catch (error) {
      console.error("Error creating campaign:", error);
      toast({ title: "Failed to create campaign", variant: "destructive" });
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-lg max-h-[90vh] overflow-y-auto rounded-2xl">
        <DialogHeader>
          <DialogTitle className="text-lg font-extrabold text-[#0f2547] dark:text-white">
            Create Marketing Campaign
          </DialogTitle>
        </DialogHeader>
        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="space-y-1.5">
            <Label htmlFor="mc-name">Campaign Name *</Label>
            <Input
              id="mc-name"
              placeholder="e.g., Weekend Paneer Combo"
              value={formData.name}
              onChange={(e) => setFormData({ ...formData, name: e.target.value })}
              required
            />
          </div>

          <div className="space-y-1.5">
            <Label htmlFor="mc-desc">Description</Label>
            <Textarea
              id="mc-desc"
              placeholder="Short details for staff & customers"
              value={formData.description}
              onChange={(e) => setFormData({ ...formData, description: e.target.value })}
              rows={2}
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div className="space-y-1.5">
              <Label htmlFor="mc-type">Offer Type</Label>
              <Select
                value={formData.discount_type}
                onValueChange={(v) =>
                  setFormData({ ...formData, discount_type: v as "percentage" | "fixed" | "none" })
                }
              >
                <SelectTrigger id="mc-type">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="percentage">Percentage (%)</SelectItem>
                  <SelectItem value="fixed">Flat Amount</SelectItem>
                  <SelectItem value="none">Announcement Only</SelectItem>
                </SelectContent>
              </Select>
            </div>

            {formData.discount_type === "percentage" && (
              <div className="space-y-1.5">
                <Label htmlFor="mc-pct">Discount % *</Label>
                <Input
                  id="mc-pct"
                  type="number"
                  step="0.5"
                  min="1"
                  max="100"
                  value={formData.discount_percentage}
                  onChange={(e) =>
                    setFormData({ ...formData, discount_percentage: e.target.value })
                  }
                />
              </div>
            )}

            {formData.discount_type === "fixed" && (
              <div className="space-y-1.5">
                <Label htmlFor="mc-amt">Flat Off *</Label>
                <Input
                  id="mc-amt"
                  type="number"
                  step="0.01"
                  min="1"
                  value={formData.discount_amount}
                  onChange={(e) =>
                    setFormData({ ...formData, discount_amount: e.target.value })
                  }
                />
              </div>
            )}

            <div className="space-y-1.5">
              <Label htmlFor="mc-code">Promo Code</Label>
              <Input
                id="mc-code"
                value={formData.promotion_code}
                onChange={(e) =>
                  setFormData({ ...formData, promotion_code: e.target.value.toUpperCase() })
                }
                placeholder="WEEKEND15"
                className="uppercase"
              />
              {duplicateCode && (
                <p className="text-[11px] font-semibold text-rose-600">
                  Already used by another campaign!
                </p>
              )}
            </div>
          </div>

          <div className="grid grid-cols-2 gap-3">
            <div className="space-y-1.5">
              <Label htmlFor="mc-start">Start Date *</Label>
              <Input
                id="mc-start"
                type="date"
                value={formData.start_date}
                onChange={(e) => setFormData({ ...formData, start_date: e.target.value })}
                required
              />
            </div>
            <div className="space-y-1.5">
              <Label htmlFor="mc-end">End Date *</Label>
              <Input
                id="mc-end"
                type="date"
                value={formData.end_date}
                onChange={(e) => setFormData({ ...formData, end_date: e.target.value })}
                min={formData.start_date}
                required
              />
            </div>
          </div>

          <div className="flex gap-2.5 pt-2">
            <Button
              type="button"
              variant="outline"
              onClick={() => onOpenChange(false)}
              className="flex-1"
            >
              Cancel
            </Button>
            <Button
              type="submit"
              disabled={isSubmitting || duplicateCode}
              className="flex-1 bg-[#0f2547] hover:bg-[#1e3a8a] text-white font-bold"
            >
              {isSubmitting ? "Creating..." : "Create Campaign"}
            </Button>
          </div>
        </form>
      </DialogContent>
    </Dialog>
  );
};

export default CreateCampaignDialog;
