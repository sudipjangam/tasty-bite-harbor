import React, { useState, useEffect } from "react";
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
import { CampaignRecord } from "@/hooks/useMarketingData";

interface EditCampaignDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  campaign: CampaignRecord | null;
  existingCampaigns?: CampaignRecord[];
  onSaved?: () => void;
}

const EditCampaignDialog: React.FC<EditCampaignDialogProps> = ({
  open,
  onOpenChange,
  campaign,
  existingCampaigns = [],
  onSaved,
}) => {
  const { toast } = useToast();
  const [isSubmitting, setIsSubmitting] = useState(false);

  const [formData, setFormData] = useState({
    name: "",
    description: "",
    discount_type: "none" as "percentage" | "fixed" | "none",
    discount_percentage: "0",
    discount_amount: "0",
    start_date: "",
    end_date: "",
    promotion_code: "",
    status: "active",
    is_active: true,
  });

  // Reset whenever dialog opens OR target campaign changes (fixes stale/blank dialog bug).
  useEffect(() => {
    if (open && campaign) {
      const pct = Number(campaign.discount_percentage || 0);
      const amt = Number(campaign.discount_amount || 0);
      setFormData({
        name: campaign.name || "",
        description: campaign.description || "",
        discount_type: pct > 0 ? "percentage" : amt > 0 ? "fixed" : "none",
        discount_percentage: String(pct),
        discount_amount: String(amt),
        start_date: (campaign.start_date || "").slice(0, 10),
        end_date: (campaign.end_date || "").slice(0, 10),
        promotion_code: campaign.promotion_code || "",
        status: campaign.status || (campaign.is_active ? "active" : "paused"),
        is_active: campaign.is_active !== false,
      });
    }
  }, [campaign, open]);

  const normalizedCode = formData.promotion_code.trim().toUpperCase();
  const duplicateCode =
    !!campaign &&
    normalizedCode.length > 0 &&
    existingCampaigns.some(
      (c) =>
        c.id !== campaign.id &&
        (c.promotion_code || "").trim().toUpperCase() === normalizedCode,
    );

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!campaign) return;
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
          description: "Enter a positive flat amount.",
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
      const { error } = await supabase
        .from("promotion_campaigns")
        .update({
          name: formData.name.trim(),
          description: formData.description.trim() || null,
          discount_percentage: Math.round(pct * 100) / 100,
          discount_amount: Math.round(amt * 100) / 100,
          start_date: formData.start_date,
          end_date: formData.end_date,
          promotion_code: normalizedCode || null,
          status: formData.status as any,
          is_active: formData.status === "active" || formData.status === "scheduled",
        })
        .eq("id", campaign.id);
      if (error) throw error;
      toast({ title: "Campaign updated successfully" });
      onSaved?.();
      onOpenChange(false);
    } catch (error) {
      console.error("Error updating campaign:", error);
      toast({ title: "Failed to update campaign", variant: "destructive" });
    } finally {
      setIsSubmitting(false);
    }
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-lg max-h-[90vh] overflow-y-auto rounded-2xl">
        <DialogHeader>
          <DialogTitle className="text-lg font-extrabold text-[#0f2547] dark:text-white">
            Edit Campaign
          </DialogTitle>
        </DialogHeader>
        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div className="space-y-1.5">
              <Label htmlFor="edit-name">Campaign Name *</Label>
              <Input
                id="edit-name"
                value={formData.name}
                onChange={(e) => setFormData({ ...formData, name: e.target.value })}
                required
              />
            </div>
            <div className="space-y-1.5">
              <Label htmlFor="edit-status">Status</Label>
              <Select
                value={formData.status}
                onValueChange={(value) =>
                  setFormData({ ...formData, status: value, is_active: value === "active" })
                }
              >
                <SelectTrigger id="edit-status">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="active">Active</SelectItem>
                  <SelectItem value="paused">Paused</SelectItem>
                  <SelectItem value="scheduled">Scheduled</SelectItem>
                  <SelectItem value="draft">Draft</SelectItem>
                </SelectContent>
              </Select>
            </div>
          </div>

          <div className="space-y-1.5">
            <Label htmlFor="edit-description">Description</Label>
            <Textarea
              id="edit-description"
              rows={2}
              value={formData.description}
              onChange={(e) => setFormData({ ...formData, description: e.target.value })}
            />
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
            <div className="space-y-1.5">
              <Label htmlFor="edit-discount-type">Offer Type</Label>
              <Select
                value={formData.discount_type}
                onValueChange={(v) =>
                  setFormData({ ...formData, discount_type: v as "percentage" | "fixed" | "none" })
                }
              >
                <SelectTrigger id="edit-discount-type">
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
                <Label htmlFor="edit-discount-pct">Discount % *</Label>
                <Input
                  id="edit-discount-pct"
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
                <Label htmlFor="edit-discount-amt">Flat Off *</Label>
                <Input
                  id="edit-discount-amt"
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
              <Label htmlFor="edit-promo-code">Promo Code</Label>
              <Input
                id="edit-promo-code"
                value={formData.promotion_code}
                onChange={(e) =>
                  setFormData({ ...formData, promotion_code: e.target.value.toUpperCase() })
                }
                placeholder="Optional"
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
              <Label htmlFor="edit-start-date">Start Date *</Label>
              <Input
                id="edit-start-date"
                type="date"
                value={formData.start_date}
                onChange={(e) => setFormData({ ...formData, start_date: e.target.value })}
                required
              />
            </div>
            <div className="space-y-1.5">
              <Label htmlFor="edit-end-date">End Date *</Label>
              <Input
                id="edit-end-date"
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
              {isSubmitting ? "Saving..." : "Save Changes"}
            </Button>
          </div>
        </form>
      </DialogContent>
    </Dialog>
  );
};

export default EditCampaignDialog;
