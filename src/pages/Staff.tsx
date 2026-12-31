import { useState, useEffect } from "react";
import { useQuery } from "@tanstack/react-query";
import { supabase } from "@/integrations/supabase/client";
import { Card } from "@/components/ui/card";
import { useToast } from "@/hooks/use-toast";
import { useLocation, useNavigate } from "react-router-dom";
import { useRealtimeSubscription } from "@/hooks/useRealtimeSubscription";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import StaffList from "@/components/Staff/StaffList";
import StaffDetail from "@/components/Staff/StaffDetail";
import StaffDialog from "@/components/Staff/StaffDialog";
import StaffLeaveManager from "@/components/Staff/StaffLeaveManager";
import ShiftManagementContent from "@/components/Staff/ShiftManagementContent";
import TimeClockDialog from "@/components/Staff/TimeClockDialog";
import StaffPinPortal from "@/components/Staff/StaffPinPortal";
import SignedInDevicesPanel from "@/components/Staff/SignedInDevicesPanel";
import type { StaffMember, StaffRole } from "@/types/staff";
import { Button } from "@/components/ui/button";
import {
  UserPlus,
  ClockIcon,
  Users,
  FileText,
  Sparkles,
  UserCheck,
  UserX,
  Calendar,
  CalendarClock,
  KeyRound,
  Laptop,
} from "lucide-react";
import { buttonStyles } from "@/config/buttonStyles";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { FeatureLock } from "@/components/Auth/FeatureLock";

const Staff = () => {
  const [selectedStaff, setSelectedStaff] = useState<StaffMember | null>(null);
  const [isStaffDialogOpen, setIsStaffDialogOpen] = useState(false);
  const [isTimeClockDialogOpen, setIsTimeClockDialogOpen] = useState(false);
  const [editingStaff, setEditingStaff] = useState<StaffMember | null>(null);
  const { toast } = useToast();
  const location = useLocation();
  const navigate = useNavigate();
  const { restaurantId, restaurantName, isLoading: loadingRestaurantId } = useRestaurantId();

  // Get active tab from URL query parameter
  const searchParams = new URLSearchParams(location.search);
  const tabFromUrl = searchParams.get("tab");
  const [activeTab, setActiveTab] = useState(
    tabFromUrl === "leaves"
      ? "leaves"
      : tabFromUrl === "shifts"
      ? "shifts"
      : tabFromUrl === "pin-login"
      ? "pin-login"
      : tabFromUrl === "devices"
      ? "devices"
      : "staff"
  );

  // Update URL when tab changes
  useEffect(() => {
    if (activeTab === "staff") {
      navigate("/staff", { replace: true });
    } else if (activeTab === "leaves") {
      navigate("/staff?tab=leaves", { replace: true });
    } else if (activeTab === "shifts") {
      navigate("/staff?tab=shifts", { replace: true });
    } else if (activeTab === "pin-login") {
      navigate("/staff?tab=pin-login", { replace: true });
    } else if (activeTab === "devices") {
      navigate("/staff?tab=devices", { replace: true });
    }
  }, [activeTab, navigate]);

  // Fetch staff for stats
  const { data: staffMembers = [] } = useQuery({
    queryKey: ["staff-stats", restaurantId],
    enabled: !!restaurantId,
    queryFn: async () => {
      const { data, error } = await supabase
        .from("staff")
        .select("id, status")
        .eq("restaurant_id", restaurantId);
      if (error) throw error;
      return data;
    },
  });

  // Fetch staff roles
  const { data: roles = [] } = useQuery<StaffRole[]>({
    queryKey: ["staff-roles", restaurantId],
    enabled: !!restaurantId,
    queryFn: async () => {
      const { data, error } = await supabase
        .from("staff_roles")
        .select("*")
        .eq("restaurant_id", restaurantId);

      if (error) throw error;
      return data as StaffRole[];
    },
  });

  useRealtimeSubscription({
    table: 'staff',
    queryKey: ['staff'],
    filter: restaurantId ? { column: 'restaurant_id', value: restaurantId } : null,
    enabled: !!restaurantId,
  });

  useRealtimeSubscription({
    table: 'staff',
    queryKey: ['staff-stats'],
    filter: restaurantId ? { column: 'restaurant_id', value: restaurantId } : null,
    enabled: !!restaurantId,
  });

  useRealtimeSubscription({
    table: 'staff_roles',
    queryKey: ['staff-roles'],
    filter: restaurantId ? { column: 'restaurant_id', value: restaurantId } : null,
    enabled: !!restaurantId,
  });

  const handleAddStaff = () => {
    setEditingStaff(null);
    setIsStaffDialogOpen(true);
  };

  const handleEditStaff = (staff: StaffMember) => {
    setEditingStaff(staff);
    setIsStaffDialogOpen(true);
  };

  const handleStaffDialogSuccess = () => {
    toast({
      title: editingStaff ? "Staff Updated" : "Staff Added",
      description: editingStaff
        ? `${editingStaff.first_name} ${editingStaff.last_name}'s profile has been updated.`
        : "New staff member has been added successfully.",
    });
  };

  // Stats calculations (treat both 'active' and 'working' as active)
  const totalStaff = staffMembers.length;
  const activeStaff = staffMembers.filter((s) => {
    const st = (s.status || "active").toLowerCase().trim();
    return st === "active" || st === "working";
  }).length;
  const onLeaveStaff = staffMembers.filter(
    (s) => (s.status || "").toLowerCase().trim() === "on_leave"
  ).length;
  const inactiveStaff = staffMembers.filter(
    (s) => (s.status || "").toLowerCase().trim() === "inactive"
  ).length;

  return (
    <div className="min-h-screen bg-gradient-to-br from-slate-50 via-purple-50 to-indigo-100 dark:from-gray-950 dark:via-purple-950/50 dark:to-indigo-950 p-3 md:p-6">
      {/* Modern Header with Glass Effect */}
      <div className="mb-4 md:mb-8 bg-white/80 dark:bg-gray-900/80 backdrop-blur-xl border border-white/20 dark:border-purple-500/20 rounded-2xl md:rounded-3xl shadow-xl dark:shadow-purple-500/10 p-4 md:p-8">
        <div className="flex flex-col md:flex-row md:items-center md:justify-between gap-4 md:gap-6">
          <div className="flex items-center gap-3 md:gap-4">
            <div className="p-3 md:p-4 bg-gradient-to-br from-purple-500 via-indigo-500 to-pink-500 rounded-xl md:rounded-2xl shadow-lg shadow-purple-500/30 dark:shadow-purple-500/50 flex-shrink-0">
              <Users className="h-6 w-6 md:h-8 md:w-8 text-white drop-shadow-lg" />
            </div>
            <div>
              {restaurantName && (
                <p className="text-[10px] font-semibold tracking-widest uppercase text-gray-400 dark:text-purple-300 mb-0.5">
                  {restaurantName}
                </p>
              )}
              <h1 className="text-2xl md:text-4xl font-bold bg-gradient-to-r from-purple-600 via-indigo-600 to-pink-600 bg-clip-text text-transparent">
                Staff Management
              </h1>
              <p className="text-gray-600 dark:text-gray-300 text-sm md:text-lg mt-1 md:mt-2 flex items-center gap-1.5">
                <Sparkles className="h-4 w-4 md:h-5 md:w-5 text-purple-500" />
                Manage your restaurant's staff and leave requests
              </p>
            </div>
          </div>

          <div className="flex gap-2 md:gap-3">
            <Button
              onClick={() => setIsTimeClockDialogOpen(true)}
              className="flex-1 md:flex-none bg-white/90 dark:bg-gray-800/90 backdrop-blur-sm border-2 border-indigo-200 dark:border-indigo-500/50 hover:border-indigo-400 dark:hover:border-indigo-400 hover:bg-gradient-to-r hover:from-indigo-50 hover:to-purple-50 dark:hover:from-indigo-900/50 dark:hover:to-purple-900/50 text-indigo-700 dark:text-indigo-300 hover:text-indigo-800 dark:hover:text-indigo-200 font-semibold px-3 md:px-6 py-2.5 md:py-3 rounded-xl shadow-md hover:shadow-lg transform hover:-translate-y-0.5 transition-all duration-300 text-sm md:text-base"
            >
              <ClockIcon className="h-4 w-4 mr-1.5 md:mr-2" />
              Clock In/Out
            </Button>
            <Button
              onClick={handleAddStaff}
              className="flex-1 md:flex-none bg-gradient-to-r from-purple-600 via-indigo-600 to-purple-700 hover:from-purple-700 hover:via-indigo-700 hover:to-purple-800 text-white font-semibold px-3 md:px-6 py-2.5 md:py-3 rounded-xl shadow-lg shadow-purple-500/30 hover:shadow-xl hover:shadow-purple-500/40 transform hover:-translate-y-0.5 transition-all duration-300 text-sm md:text-base"
            >
              <UserPlus className="h-4 w-4 mr-1.5 md:mr-2" />
              Add Staff
            </Button>
          </div>
        </div>

        {/* High-contrast 2x2 / 4-col Stats Cards */}
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-2.5 md:gap-4 mt-4 md:mt-6">
          <div className="rounded-2xl p-3.5 md:p-4 bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-700 shadow-sm">
            <div className="flex items-center justify-between gap-2">
              <p className="text-slate-500 dark:text-slate-400 text-xs md:text-sm font-medium">
                Total Staff
              </p>
              <span className="h-2.5 w-2.5 rounded-full bg-indigo-600 shrink-0" />
            </div>
            <p className="text-2xl md:text-3xl font-bold mt-1 text-slate-900 dark:text-white">{totalStaff}</p>
            <p className="text-xs text-slate-400 dark:text-slate-500 mt-0.5">Full roster</p>
          </div>

          <div className="rounded-2xl p-3.5 md:p-4 bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-700 shadow-sm">
            <div className="flex items-center justify-between gap-2">
              <p className="text-slate-500 dark:text-slate-400 text-xs md:text-sm font-medium">Active / In</p>
              <span className="h-2.5 w-2.5 rounded-full bg-emerald-500 shrink-0" />
            </div>
            <p className="text-2xl md:text-3xl font-bold mt-1 text-emerald-600 dark:text-emerald-400">{activeStaff}</p>
            <p className="text-xs text-slate-400 dark:text-slate-500 mt-0.5">Active &amp; working</p>
          </div>

          <div className="rounded-2xl p-3.5 md:p-4 bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-700 shadow-sm">
            <div className="flex items-center justify-between gap-2">
              <p className="text-slate-500 dark:text-slate-400 text-xs md:text-sm font-medium">On Leave</p>
              <span className="h-2.5 w-2.5 rounded-full bg-amber-500 shrink-0" />
            </div>
            <p className="text-2xl md:text-3xl font-bold mt-1 text-amber-600 dark:text-amber-400">{onLeaveStaff}</p>
            <p className="text-xs text-slate-400 dark:text-slate-500 mt-0.5">Staff marked on leave</p>
          </div>

          <div className="rounded-2xl p-3.5 md:p-4 bg-white dark:bg-slate-800 border border-slate-200 dark:border-slate-700 shadow-sm">
            <div className="flex items-center justify-between gap-2">
              <p className="text-slate-500 dark:text-slate-400 text-xs md:text-sm font-medium">Inactive</p>
              <span className="h-2.5 w-2.5 rounded-full bg-slate-400 shrink-0" />
            </div>
            <p className="text-2xl md:text-3xl font-bold mt-1 text-slate-700 dark:text-slate-300">{inactiveStaff}</p>
            <p className="text-xs text-slate-400 dark:text-slate-500 mt-0.5">Off roster</p>
          </div>
        </div>
      </div>

      <Tabs value={activeTab} onValueChange={setActiveTab} className="w-full">
        <div className="overflow-x-auto pb-1 md:pb-2 mb-3 md:mb-6">
          <div className="bg-white/80 dark:bg-gray-900/80 backdrop-blur-xl border border-white/20 dark:border-purple-500/20 rounded-2xl md:rounded-3xl shadow-xl dark:shadow-purple-500/10 p-1.5 md:p-2">
            <TabsList className="inline-flex w-auto min-w-full md:w-auto space-x-0.5 md:space-x-1 p-0.5 md:p-1 bg-transparent rounded-2xl">
              <FeatureLock feature="staff.roster" interceptClicks={true}>
                <TabsTrigger
                  value="staff"
                  className="whitespace-nowrap data-[state=active]:bg-gradient-to-r data-[state=active]:from-purple-500 data-[state=active]:to-indigo-600 data-[state=active]:text-white data-[state=active]:shadow-lg data-[state=active]:shadow-purple-500/30 px-3 md:px-6 py-2 md:py-3 rounded-xl font-semibold transition-all duration-300 flex items-center gap-1.5 md:gap-2 text-gray-600 dark:text-gray-300 hover:text-purple-600 dark:hover:text-purple-400 text-sm md:text-base"
                >
                  <Users className="h-4 w-4" />
                  <span className="hidden xs:inline">Staff</span>
                  <span className="xs:hidden">Staff</span>
                </TabsTrigger>
              </FeatureLock>
              <FeatureLock feature="staff.shifts" interceptClicks={true}>
                <TabsTrigger
                  value="shifts"
                  className="whitespace-nowrap data-[state=active]:bg-gradient-to-r data-[state=active]:from-amber-500 data-[state=active]:to-orange-600 data-[state=active]:text-white data-[state=active]:shadow-lg data-[state=active]:shadow-amber-500/30 px-3 md:px-6 py-2 md:py-3 rounded-xl font-semibold transition-all duration-300 flex items-center gap-1.5 md:gap-2 text-gray-600 dark:text-gray-300 hover:text-amber-600 dark:hover:text-amber-400 text-sm md:text-base"
                >
                  <CalendarClock className="h-4 w-4" />
                  <span>Shifts</span>
                </TabsTrigger>
              </FeatureLock>
              <FeatureLock feature="staff.attendance" interceptClicks={true}>
                <TabsTrigger
                  value="leaves"
                  className="whitespace-nowrap data-[state=active]:bg-gradient-to-r data-[state=active]:from-emerald-500 data-[state=active]:to-teal-600 data-[state=active]:text-white data-[state=active]:shadow-lg data-[state=active]:shadow-emerald-500/30 px-3 md:px-6 py-2 md:py-3 rounded-xl font-semibold transition-all duration-300 flex items-center gap-1.5 md:gap-2 text-gray-600 dark:text-gray-300 hover:text-emerald-600 dark:hover:text-emerald-400 text-sm md:text-base"
                >
                  <FileText className="h-4 w-4" />
                  <span>Leaves</span>
                </TabsTrigger>
              </FeatureLock>
              <TabsTrigger
                value="pin-login"
                className="whitespace-nowrap data-[state=active]:bg-gradient-to-r data-[state=active]:from-blue-600 data-[state=active]:to-indigo-600 data-[state=active]:text-white data-[state=active]:shadow-lg data-[state=active]:shadow-blue-500/30 px-3 md:px-6 py-2 md:py-3 rounded-xl font-semibold transition-all duration-300 flex items-center gap-1.5 md:gap-2 text-gray-600 dark:text-gray-300 hover:text-blue-600 dark:hover:text-blue-400 text-sm md:text-base"
              >
                <KeyRound className="h-4 w-4" />
                <span>PIN Login</span>
              </TabsTrigger>
              <TabsTrigger
                value="devices"
                className="whitespace-nowrap data-[state=active]:bg-gradient-to-r data-[state=active]:from-rose-500 data-[state=active]:to-pink-600 data-[state=active]:text-white data-[state=active]:shadow-lg data-[state=active]:shadow-rose-500/30 px-3 md:px-6 py-2 md:py-3 rounded-xl font-semibold transition-all duration-300 flex items-center gap-1.5 md:gap-2 text-gray-600 dark:text-gray-300 hover:text-rose-600 dark:hover:text-rose-400 text-sm md:text-base"
              >
                <Laptop className="h-4 w-4" />
                <span>Devices</span>
              </TabsTrigger>
            </TabsList>
          </div>
        </div>

        <TabsContent value="staff" className="animate-in fade-in">
          <ErrorBoundary>
            {selectedStaff ? (
              <div className="bg-white/80 dark:bg-gray-900/80 backdrop-blur-xl border border-white/20 dark:border-purple-500/20 rounded-2xl md:rounded-3xl shadow-xl dark:shadow-purple-500/10 p-4 md:p-8">
                <StaffDetail
                  staffId={selectedStaff.id}
                  restaurantId={restaurantId}
                  onEdit={handleEditStaff}
                  onBack={() => setSelectedStaff(null)}
                />
              </div>
            ) : (
              <div className="bg-white/80 dark:bg-gray-900/80 backdrop-blur-xl border border-white/20 dark:border-purple-500/20 rounded-2xl md:rounded-3xl shadow-xl dark:shadow-purple-500/10 p-4 md:p-8">
                <StaffList
                  selectedStaffId={selectedStaff?.id || null}
                  onSelectStaff={setSelectedStaff}
                  restaurantId={restaurantId}
                  onAddStaff={handleAddStaff}
                />
              </div>
            )}
          </ErrorBoundary>
        </TabsContent>

        <TabsContent value="leaves" className="animate-in fade-in">
          <ErrorBoundary>
            <div className="bg-white/80 dark:bg-gray-900/80 backdrop-blur-xl border border-white/20 dark:border-purple-500/20 rounded-2xl md:rounded-3xl shadow-xl dark:shadow-purple-500/10 p-4 md:p-8">
              <StaffLeaveManager />
            </div>
          </ErrorBoundary>
        </TabsContent>

        <TabsContent value="shifts" className="animate-in fade-in">
          <ErrorBoundary>
            <div className="bg-white/80 dark:bg-gray-900/80 backdrop-blur-xl border border-white/20 dark:border-purple-500/20 rounded-2xl md:rounded-3xl shadow-xl dark:shadow-purple-500/10 p-4 md:p-8">
              <ShiftManagementContent restaurantId={restaurantId} />
            </div>
          </ErrorBoundary>
        </TabsContent>

        <TabsContent value="pin-login" className="animate-in fade-in">
          <ErrorBoundary>
            <div className="bg-white/80 dark:bg-gray-900/80 backdrop-blur-xl border border-white/20 dark:border-purple-500/20 rounded-2xl md:rounded-3xl shadow-xl dark:shadow-purple-500/10 p-4 md:p-8">
              <StaffPinPortal restaurantId={restaurantId} />
            </div>
          </ErrorBoundary>
        </TabsContent>

        <TabsContent value="devices" className="animate-in fade-in">
          <ErrorBoundary>
            <SignedInDevicesPanel restaurantId={restaurantId} />
          </ErrorBoundary>
        </TabsContent>
      </Tabs>

      <StaffDialog
        isOpen={isStaffDialogOpen}
        onClose={() => setIsStaffDialogOpen(false)}
        staff={editingStaff || undefined}
        restaurantId={restaurantId}
        onSuccess={handleStaffDialogSuccess}
        roles={roles}
      />

      <TimeClockDialog
        isOpen={isTimeClockDialogOpen}
        onClose={() => setIsTimeClockDialogOpen(false)}
        restaurantId={restaurantId}
        onSuccess={() => {
          toast({
            title: "Time clock entry saved",
            description:
              "Your time clock entry has been recorded successfully.",
          });
        }}
      />
    </div>
  );
};

export default Staff;
