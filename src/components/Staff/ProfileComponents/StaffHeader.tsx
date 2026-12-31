
import React from "react";
import { Button } from "@/components/ui/button";
import { Avatar, AvatarFallback, AvatarImage } from "@/components/ui/avatar";
import { Badge } from "@/components/ui/badge";
import { Edit, ArrowLeft, User } from "lucide-react";
import type { StaffMember } from "@/types/staff";

interface StaffHeaderProps {
  staff: StaffMember;
  onBack: () => void;
  onEdit: (staff: StaffMember) => void;
  onActivateDeactivate: () => void;
}

export const StaffHeader: React.FC<StaffHeaderProps> = ({
  staff,
  onBack,
  onEdit,
  onActivateDeactivate,
}) => {
  const getStatusBadge = (status: string | null | undefined) => {
    switch ((status || '').toLowerCase().trim()) {
      case 'working':
        return <Badge className="bg-emerald-500/15 text-emerald-700 dark:text-emerald-300 border border-emerald-500/30 px-2.5 py-0.5 text-xs font-semibold">Working</Badge>;
      case 'active':
        return <Badge className="bg-indigo-500/15 text-indigo-700 dark:text-indigo-300 border border-indigo-500/30 px-2.5 py-0.5 text-xs font-semibold">Active</Badge>;
      case 'on_leave':
        return <Badge className="bg-amber-500/15 text-amber-700 dark:text-amber-300 border border-amber-500/30 px-2.5 py-0.5 text-xs font-semibold">On Leave</Badge>;
      case 'inactive':
        return <Badge className="bg-slate-500/15 text-slate-600 dark:text-slate-300 border border-slate-500/30 px-2.5 py-0.5 text-xs font-semibold">Inactive</Badge>;
      default:
        return <Badge className="bg-indigo-500/15 text-indigo-700 dark:text-indigo-300 border border-indigo-500/30 px-2.5 py-0.5 text-xs font-semibold">Active</Badge>;
    }
  };

  const getInitials = (firstName: string, lastName: string) => {
    return `${firstName[0] || ''}${lastName[0] || ''}`.toUpperCase();
  };

  return (
    <div className="space-y-4">
      <div className="flex flex-col lg:flex-row lg:items-center justify-between gap-4">
        <div className="space-y-3 min-w-0">
          <Button
            variant="outline"
            size="sm"
            onClick={onBack}
            className="w-fit bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-700 hover:border-indigo-400 text-slate-700 dark:text-slate-200 font-semibold px-3 py-1.5 rounded-xl"
          >
            <ArrowLeft className="h-4 w-4 mr-1.5" />
            Back to List
          </Button>

          <div className="flex items-center gap-3.5 min-w-0">
            <Avatar className="h-14 w-14 md:h-16 md:w-16 border-2 border-indigo-200 dark:border-indigo-500/40 shrink-0 shadow-sm">
              <AvatarImage src={staff.photo_url || ''} alt={`${staff.first_name} ${staff.last_name}`} />
              <AvatarFallback className="text-lg bg-gradient-to-br from-indigo-600 to-purple-600 text-white font-bold">
                {getInitials(staff.first_name, staff.last_name)}
              </AvatarFallback>
            </Avatar>

            <div className="space-y-1 min-w-0">
              <h2 className="text-xl md:text-2xl font-bold text-slate-900 dark:text-white truncate">
                {staff.first_name} {staff.last_name}
              </h2>
              <div className="flex flex-wrap items-center gap-2">
                <span className="text-slate-500 dark:text-slate-400 text-sm font-medium">
                  {staff.position || "No position assigned"}
                </span>
                {getStatusBadge(staff.status)}
              </div>
            </div>
          </div>
        </div>

        <div className="flex gap-2.5">
          <Button
            variant="outline"
            onClick={() => onEdit(staff)}
            className="flex-1 lg:flex-none bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-700 text-slate-700 dark:text-slate-100 font-semibold px-4 py-2.5 rounded-xl"
          >
            <Edit className="h-4 w-4 mr-1.5" />
            Edit Profile
          </Button>

          <Button
            onClick={onActivateDeactivate}
            className={staff.status === "inactive"
              ? "flex-1 lg:flex-none bg-emerald-600 hover:bg-emerald-700 text-white font-semibold px-4 py-2.5 rounded-xl"
              : "flex-1 lg:flex-none bg-rose-600 hover:bg-rose-700 text-white font-semibold px-4 py-2.5 rounded-xl"
            }
          >
            <User className="h-4 w-4 mr-1.5" />
            {staff.status === "inactive" ? "Activate" : "Deactivate"}
          </Button>
        </div>
      </div>
    </div>
  );
};
