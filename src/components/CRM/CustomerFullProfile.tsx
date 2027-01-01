import React, { useState } from "react";
import { useQuery } from "@tanstack/react-query";
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Tabs, TabsContent, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Textarea } from "@/components/ui/textarea";
import { Input } from "@/components/ui/input";
import { CurrencyDisplay } from "@/components/ui/currency-display";
import { ScrollArea } from "@/components/ui/scroll-area";
import LoyaltyBadge from "@/components/Customers/LoyaltyBadge";
import { Customer, CustomerNote, CustomerActivity } from "@/types/customer";
import { useCustomerData } from "@/hooks/useCustomerData";
import { usePlanType } from "@/hooks/usePlanType";
import { cn } from "@/lib/utils";
import {
  User,
  Edit,
  Gift,
  Calendar,
  Phone,
  Mail,
  MapPin,
  ShoppingBag,
  Hotel,
  UtensilsCrossed,
  TrendingUp,
  Clock,
  Plus,
  Tag,
  X,
  MessageSquare,
  Star,
  CreditCard,
  Activity,
  Sparkles,
  Trash2,
  ChevronLeft,
} from "lucide-react";
import {
  AlertDialog,
  AlertDialogAction,
  AlertDialogCancel,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
  AlertDialogTrigger,
} from "@/components/ui/alert-dialog";

interface CustomerFullProfileProps {
  customer: Customer | null;
  notes: CustomerNote[];
  activities: CustomerActivity[];
  loading?: boolean;
  onBack?: () => void;
  onEditCustomer: (customer: Customer) => void;
  onDeleteCustomer: (customerId: string) => void;
  onAddNote: (customerId: string, content: string) => void;
  onAddTag: (customerId: string, tag: string) => void;
  onRemoveTag: (customerId: string, tag: string) => void;
  onUpdateCustomer: (customer: Customer, updates: Partial<Customer>) => void;
}

const CustomerFullProfile: React.FC<CustomerFullProfileProps> = ({
  customer,
  notes,
  activities,
  loading = false,
  onBack,
  onEditCustomer,
  onDeleteCustomer,
  onAddNote,
  onAddTag,
  onRemoveTag,
  onUpdateCustomer,
}) => {
  const [newNote, setNewNote] = useState("");
  const [newTag, setNewTag] = useState("");
  const [showAddTag, setShowAddTag] = useState(false);
  const [activeTab, setActiveTab] = useState("overview");
  const { hasHotelFeatures } = usePlanType();

const getOrderInsights = (orders: any[]) => {
  if (!orders || orders.length === 0) return null;
  
  const itemCounts: Record<string, number> = {};
  let totalItemsCount = 0;
  
  orders.forEach(order => {
    const items = order.items || [];
    items.forEach((itemObj: any) => {
      if (typeof itemObj === 'string') {
        const match = itemObj.match(/^(\d+)x\s+(.+)$/);
        if (match) {
           const qty = parseInt(match[1]);
           const name = match[2].trim();
           itemCounts[name] = (itemCounts[name] || 0) + qty;
           totalItemsCount += qty;
        } else {
           itemCounts[itemObj] = (itemCounts[itemObj] || 0) + 1;
           totalItemsCount += 1;
        }
      } else if (itemObj?.name) {
        const qty = Number(itemObj.quantity) || 1;
        itemCounts[itemObj.name] = (itemCounts[itemObj.name] || 0) + qty;
        totalItemsCount += qty;
      }
    });
  });

  const mostOrdered = Object.entries(itemCounts).sort((a, b) => b[1] - a[1])[0];
  
  const dates = orders.map(o => new Date(o.date).getTime()).sort((a,b) => a - b);
  const daysDiff = dates.length > 1 ? (dates[dates.length-1] - dates[0]) / (1000 * 60 * 60 * 24) : 0;
  const visitFrequency = dates.length > 1 ? (daysDiff / (dates.length - 1)).toFixed(1) : null;
  
  return {
    mostOrderedItem: mostOrdered ? mostOrdered[0] : null,
    mostOrderedCount: mostOrdered ? mostOrdered[1] : 0,
    visitFrequencyVal: visitFrequency ? parseFloat(visitFrequency) : null,
    totalItemsCount
  };
};

  const { getCustomerComprehensiveData } = useCustomerData();

  // Fetch comprehensive data
  const { data: comprehensiveData, isLoading: isLoadingData } = useQuery({
    queryKey: ["customer-comprehensive", customer?.name],
    queryFn: () =>
      customer ? getCustomerComprehensiveData(customer.name) : null,
    enabled: !!customer,
  });

  if (!customer) {
    return (
      <Card className="h-full flex items-center justify-center bg-white/80 backdrop-blur-xl border-white/20 shadow-xl">
        <CardContent className="text-center p-8">
          <div className="w-20 h-20 bg-gradient-to-br from-purple-500 to-pink-500 rounded-full flex items-center justify-center mx-auto mb-4">
            <User className="h-10 w-10 text-white" />
          </div>
          <h3 className="text-xl font-bold text-gray-900 dark:text-white mb-2">
            Select a Customer
          </h3>
          <p className="text-gray-500 dark:text-gray-400">
            Choose a customer from the list to view their complete profile and history.
          </p>
          {onBack && (
            <Button
              variant="outline"
              size="sm"
              onClick={onBack}
              className="mt-4 lg:hidden"
            >
              <ChevronLeft className="h-4 w-4 mr-1" />
              Back to Customers
            </Button>
          )}
        </CardContent>
      </Card>
    );
  }

  const stats = comprehensiveData?.stats || {
    totalPosSpend: 0,
    totalRoomSpend: 0,
    totalRoomFoodSpend: 0,
    totalLifetimeValue: 0,
    posOrderCount: 0,
    roomFoodOrderCount: 0,
    roomStayCount: 0,
    reservationCount: 0,
    avgOrderValue: 0,
    lastVisit: null,
  };

  const formatDate = (dateString: string | null) => {
    if (!dateString) return "Never";
    return new Date(dateString).toLocaleDateString("en-IN", {
      year: "numeric",
      month: "short",
      day: "numeric",
    });
  };

  const formatDateTime = (dateString: string) => {
    return new Date(dateString).toLocaleDateString("en-IN", {
      year: "numeric",
      month: "short",
      day: "numeric",
      hour: "2-digit",
      minute: "2-digit",
    });
  };

  const handleAddNote = () => {
    if (newNote.trim()) {
      onAddNote(customer.id, newNote.trim());
      setNewNote("");
    }
  };

  const handleAddTag = () => {
    if (newTag.trim()) {
      onAddTag(customer.id, newTag.trim());
      setNewTag("");
      setShowAddTag(false);
    }
  };

  const getTierGradient = (tier: string) => {
    switch (tier) {
      case "Diamond":
        return "from-violet-600 to-purple-600";
      case "Platinum":
        return "from-gray-500 to-slate-600";
      case "Gold":
        return "from-yellow-500 to-amber-600";
      case "Silver":
        return "from-gray-400 to-slate-400";
      case "Bronze":
        return "from-amber-600 to-orange-700";
      default:
        return "from-gray-300 to-gray-400";
    }
  };

  return (
    <div className="h-full flex flex-col space-y-2.5 overflow-y-auto lg:overflow-hidden pb-28 lg:pb-0">
      {/* Unified Swadeshi Navy Hero Header */}
      <Card className="border-0 shadow-md overflow-hidden flex-shrink-0 bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] text-white">
        <div className="h-1 bg-gradient-to-r from-[#f97316] to-[#ea580c]" />

        <div className="px-3.5 py-3 flex items-center justify-between gap-2.5">
          <div className="flex items-center gap-2.5 min-w-0">
            {onBack && (
              <button
                type="button"
                onClick={onBack}
                className="lg:hidden w-8 h-8 rounded-lg bg-white/15 hover:bg-white/25 text-white flex items-center justify-center shrink-0"
                aria-label="Back to Customers"
              >
                <ChevronLeft className="h-4 w-4" />
              </button>
            )}
            <div className={cn(
              "w-10 h-10 rounded-full flex items-center justify-center flex-shrink-0 bg-gradient-to-br border-2 border-white/40 font-bold text-xs shadow-sm",
              getTierGradient(customer.loyalty_tier)
            )}>
              {customer.name.split(" ").map((w) => w[0]).join("").slice(0, 2).toUpperCase()}
            </div>
            <div className="min-w-0">
              <div className="flex items-center gap-2 flex-wrap">
                <h1 className="text-sm sm:text-base font-bold text-white leading-tight truncate">
                  {customer.name}
                </h1>
                <LoyaltyBadge tier={customer.loyalty_tier} showIcon size="sm" />
              </div>
              <div className="flex items-center gap-1.5 mt-0.5 flex-wrap text-white/80 text-[11px]">
                <span className="flex items-center gap-1 font-semibold text-orange-200">
                  <Gift className="h-3 w-3" />
                  {customer.loyalty_points.toLocaleString()} pts
                </span>
                <span>·</span>
                <span>Since {formatDate(customer.created_at)}</span>
                {customer.phone && (
                  <>
                    <span className="hidden sm:inline">·</span>
                    <span className="hidden sm:flex items-center gap-1">
                      <Phone className="h-3 w-3" />
                      {customer.phone}
                    </span>
                  </>
                )}
              </div>
            </div>
          </div>

          {customer.id !== "walk-in-customer" && (
            <div className="flex items-center gap-1.5 flex-shrink-0">
              <Button
                onClick={() => onEditCustomer(customer)}
                size="sm"
                aria-label="Edit customer"
                className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white h-8 px-2.5 gap-1 shadow-sm"
              >
                <Edit className="h-3.5 w-3.5" />
                <span className="hidden sm:inline text-xs font-semibold">Edit</span>
              </Button>
              <AlertDialog>
                <AlertDialogTrigger asChild>
                  <Button
                    variant="ghost"
                    size="sm"
                    aria-label="Delete customer"
                    className="text-rose-200 hover:text-white hover:bg-rose-600/80 bg-rose-500/20 h-8 w-8 p-0"
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                  </Button>
                </AlertDialogTrigger>
                <AlertDialogContent>
                  <AlertDialogHeader>
                    <AlertDialogTitle>Delete Customer</AlertDialogTitle>
                    <AlertDialogDescription>
                      Are you sure you want to delete <strong>{customer.name}</strong>? This action cannot be undone.
                    </AlertDialogDescription>
                  </AlertDialogHeader>
                  <AlertDialogFooter>
                    <AlertDialogCancel>Cancel</AlertDialogCancel>
                    <AlertDialogAction
                      onClick={() => onDeleteCustomer(customer.id)}
                      className="bg-red-600 hover:bg-red-700"
                    >
                      Delete Customer
                    </AlertDialogAction>
                  </AlertDialogFooter>
                </AlertDialogContent>
              </AlertDialog>
            </div>
          )}
        </div>

        {/* Clean single-row summary metrics — no duplicate ₹ values */}
        <div className={cn("grid gap-2 px-3.5 pb-3 pt-2.5 border-t border-white/15", hasHotelFeatures ? "grid-cols-4" : "grid-cols-3")}>
          <div>
            <p className="text-[10px] text-white/70 font-medium">Lifetime Spend</p>
            <CurrencyDisplay amount={stats.totalLifetimeValue} className="text-sm font-bold text-white tabular-nums" />
          </div>
          <div>
            <p className="text-[10px] text-white/70 font-medium">Orders</p>
            <p className="text-sm font-bold text-orange-300 tabular-nums">{stats.posOrderCount + stats.roomFoodOrderCount}</p>
          </div>
          {hasHotelFeatures && (
            <div>
              <p className="text-[10px] text-white/70 font-medium">Room Spend</p>
              <CurrencyDisplay amount={stats.totalRoomSpend} className="text-sm font-bold text-blue-200 tabular-nums" />
            </div>
          )}
          <div>
            <p className="text-[10px] text-white/70 font-medium">Avg Order</p>
            <CurrencyDisplay amount={stats.avgOrderValue} className="text-sm font-bold text-emerald-300 tabular-nums" />
          </div>
        </div>
      </Card>

      {/* Tabs Section — flex-1 so it fills remaining space */}
      <Card className="flex-1 bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 shadow-sm overflow-hidden flex flex-col min-h-0">
        <Tabs
          value={activeTab}
          onValueChange={setActiveTab}
          className="flex-1 flex flex-col min-h-0"
        >
          <div className="overflow-x-auto flex-shrink-0 border-b border-slate-200 dark:border-slate-800 bg-slate-50 dark:bg-slate-800/50 scrollbar-none">
            <TabsList className="w-full justify-start bg-transparent p-1.5 gap-1 h-auto">
              <TabsTrigger
                value="overview"
                className="flex-1 text-[11px] sm:text-xs whitespace-nowrap data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg px-2 py-1.5 font-semibold"
              >
                Overview
              </TabsTrigger>
              <TabsTrigger
                value="pos-orders"
                className="flex-1 text-[11px] sm:text-xs whitespace-nowrap data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg px-2 py-1.5 font-semibold"
              >
                Orders ({stats.posOrderCount})
              </TabsTrigger>
              {hasHotelFeatures && (
                <TabsTrigger
                  value="room-stays"
                  className="flex-1 text-[11px] sm:text-xs whitespace-nowrap data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg px-2 py-1.5 font-semibold"
                >
                  Stays ({stats.roomStayCount})
                </TabsTrigger>
              )}
              <TabsTrigger
                value="notes"
                className="flex-1 text-[11px] sm:text-xs whitespace-nowrap data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg px-2 py-1.5 font-semibold"
              >
                Notes ({notes.length})
              </TabsTrigger>
              <TabsTrigger
                value="activity"
                className="flex-1 text-[11px] sm:text-xs whitespace-nowrap data-[state=active]:bg-[#1e3a8a] data-[state=active]:text-white rounded-lg px-2 py-1.5 font-semibold"
              >
                Activity
              </TabsTrigger>
            </TabsList>
          </div>

          <ScrollArea className="flex-1 min-h-0">
            {/* Overview Tab */}
            <TabsContent value="overview" className="p-4 m-0">
              <div className="grid grid-cols-1 md:grid-cols-2 gap-6">
                {/* Contact Information */}
                <div className="space-y-4">
                  <h3 className="font-semibold text-gray-900 dark:text-white flex items-center gap-2">
                    <User className="h-5 w-5 text-purple-500" />
                    Contact Information
                  </h3>
                  <div className="space-y-3 bg-gray-50 dark:bg-gray-800/50 rounded-xl p-4">
                    {customer.email && (
                      <div className="flex items-center gap-3">
                        <Mail className="h-4 w-4 text-gray-400" />
                        <span className="text-gray-700 dark:text-gray-300">
                          {customer.email}
                        </span>
                      </div>
                    )}
                    {customer.phone && (
                      <div className="flex items-center gap-3">
                        <Phone className="h-4 w-4 text-gray-400" />
                        <span className="text-gray-700 dark:text-gray-300">
                          {customer.phone}
                        </span>
                      </div>
                    )}
                    {customer.address && (
                      <div className="flex items-center gap-3">
                        <MapPin className="h-4 w-4 text-gray-400" />
                        <span className="text-gray-700 dark:text-gray-300">
                          {customer.address}
                        </span>
                      </div>
                    )}
                    <div className="flex items-center gap-3">
                      <Calendar className="h-4 w-4 text-gray-400" />
                      <span className="text-gray-700 dark:text-gray-300">
                        Joined {formatDate(customer.created_at)}
                      </span>
                    </div>
                  </div>
                </div>

                {/* Tags Section */}
                <div className="space-y-4">
                  <div className="flex items-center justify-between">
                    <h3 className="font-semibold text-gray-900 dark:text-white flex items-center gap-2">
                      <Tag className="h-5 w-5 text-pink-500" />
                      Tags
                    </h3>
                    <Button
                      variant="ghost"
                      size="sm"
                      onClick={() => setShowAddTag(!showAddTag)}
                      className="text-purple-600 hover:text-purple-700"
                    >
                      <Plus className="h-4 w-4 mr-1" />
                      Add Tag
                    </Button>
                  </div>
                  <div className="bg-gray-50 dark:bg-gray-800/50 rounded-xl p-4">
                    {showAddTag && (
                      <div className="flex gap-2 mb-3">
                        <Input
                          value={newTag}
                          onChange={(e) => setNewTag(e.target.value)}
                          placeholder="Enter tag..."
                          className="bg-white"
                          onKeyPress={(e) =>
                            e.key === "Enter" && handleAddTag()
                          }
                        />
                        <Button onClick={handleAddTag} size="sm">
                          Add
                        </Button>
                      </div>
                    )}
                    <div className="flex flex-wrap gap-2">
                      {customer.tags && customer.tags.length > 0 ? (
                        customer.tags.map((tag, index) => (
                          <Badge
                            key={index}
                            variant="secondary"
                            className="bg-gradient-to-r from-purple-100 to-pink-100 text-purple-700 dark:from-purple-900 dark:to-pink-900 dark:text-purple-300 group"
                          >
                            {tag}
                            <button
                              onClick={() => onRemoveTag(customer.id, tag)}
                              className="ml-1 opacity-0 group-hover:opacity-100 transition-opacity"
                            >
                              <X className="h-3 w-3" />
                            </button>
                          </Badge>
                        ))
                      ) : (
                        <span className="text-gray-400 text-sm">
                          No tags yet
                        </span>
                      )}
                    </div>
                  </div>
                </div>

                {/* Activity Breakdown */}
                <div className="md:col-span-2 space-y-4">
                  <h3 className="font-semibold text-gray-900 dark:text-white flex items-center gap-2">
                    <Activity className="h-5 w-5 text-orange-500" />
                    Activity Breakdown
                  </h3>
                  <div className="grid grid-cols-2 md:grid-cols-4 gap-3">
                    <div className="bg-gradient-to-br from-[#0f2547] to-[#1d4ed8] rounded-xl p-3.5 text-center text-white shadow-sm">
                      <ShoppingBag className="h-6 w-6 text-white/85 mx-auto mb-1" />
                      <p className="text-2xl font-bold tabular-nums">{stats.posOrderCount}</p>
                      <p className="text-[11px] text-white/80 font-medium">POS Orders</p>
                    </div>
                    <div className="bg-gradient-to-br from-[#f97316] to-[#ea580c] rounded-xl p-3.5 text-center text-white shadow-sm">
                      <Calendar className="h-6 w-6 text-white/85 mx-auto mb-1" />
                      <p className="text-2xl font-bold tabular-nums">{stats.reservationCount}</p>
                      <p className="text-[11px] text-white/85 font-medium">Reservations</p>
                    </div>
                    {hasHotelFeatures ? (
                      <>
                        <div className="bg-gradient-to-br from-emerald-600 to-emerald-700 rounded-xl p-3.5 text-center text-white shadow-sm">
                          <UtensilsCrossed className="h-6 w-6 text-white/85 mx-auto mb-1" />
                          <p className="text-2xl font-bold tabular-nums">{stats.roomFoodOrderCount}</p>
                          <p className="text-[11px] text-white/80 font-medium">Room Service</p>
                        </div>
                        <div className="bg-gradient-to-br from-amber-600 to-amber-700 rounded-xl p-3.5 text-center text-white shadow-sm">
                          <Hotel className="h-6 w-6 text-white/85 mx-auto mb-1" />
                          <p className="text-2xl font-bold tabular-nums">{stats.roomStayCount}</p>
                          <p className="text-[11px] text-white/80 font-medium">Room Stays</p>
                        </div>
                      </>
                    ) : (
                      <>
                        <div className="bg-gradient-to-br from-emerald-600 to-emerald-700 rounded-xl p-3.5 text-center text-white shadow-sm">
                          <Clock className="h-6 w-6 text-white/85 mx-auto mb-1" />
                          <p className="text-sm font-bold leading-tight truncate mt-1">{formatDate(stats.lastVisit)}</p>
                          <p className="text-[11px] text-white/80 font-medium mt-1">Last Visit</p>
                        </div>
                        <div className="bg-gradient-to-br from-amber-600 to-amber-700 rounded-xl p-3.5 text-center text-white shadow-sm">
                          <Gift className="h-6 w-6 text-white/85 mx-auto mb-1" />
                          <p className="text-2xl font-bold tabular-nums">{customer.loyalty_points.toLocaleString()}</p>
                          <p className="text-[11px] text-white/85 font-medium">Reward Pts</p>
                        </div>
                      </>
                    )}
                  </div>
                </div>
              </div>
            </TabsContent>

            {/* POS Orders Tab */}
            <TabsContent value="pos-orders" className="p-4 m-0 space-y-4">
              {isLoadingData ? (
                <div className="text-center py-8 text-gray-500">
                  Loading orders...
                </div>
              ) : comprehensiveData?.posOrders &&
                comprehensiveData.posOrders.length > 0 ? (
                <>
                  {/* Order Insights Panel */}
                  <div className="grid grid-cols-2 gap-4 mb-2 shrink-0">
                    {(() => {
                      const insights = getOrderInsights(comprehensiveData.posOrders);
                      return insights ? (
                        <>
                          <div className="bg-gradient-to-br from-indigo-50 to-purple-50 dark:from-indigo-900/20 dark:to-purple-900/20 p-4 rounded-xl border border-indigo-100 dark:border-indigo-800/30 shadow-sm">
                            <h4 className="text-xs font-semibold uppercase tracking-wider text-indigo-800/70 dark:text-indigo-300 mb-1 flex items-center gap-2">
                              <Star className="h-3 w-3" /> Most Ordered
                            </h4>
                            <p className="text-lg font-bold text-gray-900 dark:text-white truncate">
                              {insights.mostOrderedItem || "N/A"}
                            </p>
                            <p className="text-xs text-indigo-600/80 dark:text-indigo-400 font-medium">
                              {insights.mostOrderedCount > 0 ? `${insights.mostOrderedCount} ${insights.mostOrderedCount === 1 ? "time" : "times"} total` : "No specific favorites"}
                            </p>
                          </div>
                          <div className="bg-gradient-to-br from-emerald-50 to-teal-50 dark:from-emerald-900/20 dark:to-teal-900/20 p-4 rounded-xl border border-emerald-100 dark:border-emerald-800/30 shadow-sm">
                            <h4 className="text-xs font-semibold uppercase tracking-wider text-emerald-800/70 dark:text-emerald-300 mb-1 flex items-center gap-2">
                              <Activity className="h-3 w-3" /> Visit Frequency
                            </h4>
                            <p className="text-lg font-bold text-gray-900 dark:text-white">
                              {insights.visitFrequencyVal !== null ? `Every ${insights.visitFrequencyVal} days` : "Just 1 Visit"}
                            </p>
                            <p className="text-xs text-emerald-600/80 dark:text-emerald-400 font-medium">
                              Avg time between orders
                            </p>
                          </div>
                        </>
                      ) : null;
                    })()}
                  </div>
                  
                  <div className="space-y-3">
                    {comprehensiveData.posOrders.map((order: any) => (
                      <div
                        key={order.id}
                        className="bg-gray-50 dark:bg-gray-800/50 rounded-xl p-4 flex items-center justify-between"
                      >
                        <div className="flex items-center gap-4">
                          <div className="w-10 h-10 bg-gradient-to-br from-blue-500 to-cyan-500 rounded-lg flex items-center justify-center">
                            <ShoppingBag className="h-5 w-5 text-white" />
                          </div>
                          <div>
                            <p className="font-medium text-gray-900 dark:text-white flex items-center gap-2">
                              Order #{order.order_number || order.order_id?.slice(0, 8)?.toUpperCase()}
                            </p>
                            <p className="text-sm text-gray-500">
                              {formatDateTime(order.date)}
                            </p>
                            {order.items && order.items.length > 0 && (
                              <p className="text-xs text-gray-500 mt-1">
                                {order.items.length} items
                              </p>
                            )}
                          </div>
                        </div>
                        <div className="text-right">
                          <CurrencyDisplay
                            amount={order.amount}
                            className="font-bold text-gray-900 dark:text-white"
                          />
                          <Badge
                            variant="secondary"
                            className={cn(
                              "mt-1",
                              order.status === "completed"
                                ? "bg-green-100 text-green-700"
                                : "bg-yellow-100 text-yellow-700"
                            )}
                          >
                            {order.status}
                          </Badge>
                        </div>
                      </div>
                    ))}
                  </div>
                </>
              ) : (
                <div className="text-center py-8 text-gray-500">
                  <ShoppingBag className="h-12 w-12 mx-auto mb-3 text-gray-300" />
                  <p>No POS orders yet</p>
                </div>
              )}
            </TabsContent>

            {/* Room Stays Tab */}
            <TabsContent value="room-stays" className="p-4 m-0">
              {isLoadingData ? (
                <div className="text-center py-8 text-gray-500">
                  Loading room stays...
                </div>
              ) : comprehensiveData?.roomBillings &&
                comprehensiveData.roomBillings.length > 0 ? (
                <div className="space-y-3">
                  {comprehensiveData.roomBillings.map((billing: any) => (
                    <div
                      key={billing.id}
                      className="bg-gray-50 dark:bg-gray-800/50 rounded-xl p-4"
                    >
                      <div className="flex items-center justify-between mb-3">
                        <div className="flex items-center gap-4">
                          <div className="w-10 h-10 bg-gradient-to-br from-purple-500 to-pink-500 rounded-lg flex items-center justify-center">
                            <Hotel className="h-5 w-5 text-white" />
                          </div>
                          <div>
                            <p className="font-medium text-gray-900 dark:text-white">
                              {billing.roomName}
                            </p>
                            <p className="text-sm text-gray-500">
                              Checkout: {formatDate(billing.checkoutDate)}
                            </p>
                          </div>
                        </div>
                        <div className="text-right">
                          <CurrencyDisplay
                            amount={billing.totalAmount}
                            className="font-bold text-gray-900 dark:text-white"
                          />
                          <Badge
                            variant="secondary"
                            className="mt-1 bg-green-100 text-green-700"
                          >
                            {billing.paymentStatus}
                          </Badge>
                        </div>
                      </div>
                      <div className="grid grid-cols-3 gap-3 text-sm">
                        <div className="bg-white dark:bg-gray-700 rounded-lg p-2 text-center">
                          <p className="text-gray-500 dark:text-gray-400">
                            Days
                          </p>
                          <p className="font-semibold">{billing.daysStayed}</p>
                        </div>
                        <div className="bg-white dark:bg-gray-700 rounded-lg p-2 text-center">
                          <p className="text-gray-500 dark:text-gray-400">
                            Room Charges
                          </p>
                          <CurrencyDisplay
                            amount={billing.roomCharges}
                            className="font-semibold"
                          />
                        </div>
                        <div className="bg-white dark:bg-gray-700 rounded-lg p-2 text-center">
                          <p className="text-gray-500 dark:text-gray-400">
                            Food Orders
                          </p>
                          <CurrencyDisplay
                            amount={billing.foodOrdersTotal}
                            className="font-semibold"
                          />
                        </div>
                      </div>
                    </div>
                  ))}
                </div>
              ) : (
                <div className="text-center py-8 text-gray-500">
                  <Hotel className="h-12 w-12 mx-auto mb-3 text-gray-300" />
                  <p>No room stays yet</p>
                </div>
              )}
            </TabsContent>

            {/* Notes Tab */}
            <TabsContent value="notes" className="p-4 m-0">
              <div className="space-y-4">
                {/* Add Note */}
                <div className="bg-gray-50 dark:bg-gray-800/50 rounded-xl p-4">
                  <Textarea
                    value={newNote}
                    onChange={(e) => setNewNote(e.target.value)}
                    placeholder="Add a note about this customer..."
                    className="mb-3 bg-white"
                    rows={3}
                  />
                  <Button
                    onClick={handleAddNote}
                    disabled={!newNote.trim()}
                    className="bg-gradient-to-r from-green-500 to-emerald-500 hover:from-green-600 hover:to-emerald-600"
                  >
                    <Plus className="h-4 w-4 mr-2" />
                    Add Note
                  </Button>
                </div>

                {/* Notes List */}
                {notes.length > 0 ? (
                  <div className="space-y-3">
                    {notes.map((note) => (
                      <div
                        key={note.id}
                        className="bg-gray-50 dark:bg-gray-800/50 rounded-xl p-4"
                      >
                        <div className="flex items-start gap-3">
                          <div className="w-8 h-8 bg-gradient-to-br from-green-500 to-emerald-500 rounded-full flex items-center justify-center flex-shrink-0">
                            <MessageSquare className="h-4 w-4 text-white" />
                          </div>
                          <div className="flex-1">
                            <p className="text-gray-900 dark:text-white">
                              {note.content}
                            </p>
                            <div className="flex items-center gap-2 mt-2 text-xs text-gray-500">
                              <span>{note.created_by}</span>
                              <span>•</span>
                              <span>{formatDateTime(note.created_at)}</span>
                            </div>
                          </div>
                        </div>
                      </div>
                    ))}
                  </div>
                ) : (
                  <div className="text-center py-8 text-gray-500">
                    <MessageSquare className="h-12 w-12 mx-auto mb-3 text-gray-300" />
                    <p>No notes yet. Add your first note above!</p>
                  </div>
                )}
              </div>
            </TabsContent>

            {/* Activity Tab */}
            <TabsContent value="activity" className="p-4 m-0">
              {activities.length > 0 ? (
                <div className="space-y-3">
                  {activities.map((activity) => (
                    <div
                      key={activity.id}
                      className="bg-gray-50 dark:bg-gray-800/50 rounded-xl p-4 flex items-start gap-3"
                    >
                      <div className="w-8 h-8 bg-gradient-to-br from-orange-500 to-amber-500 rounded-full flex items-center justify-center flex-shrink-0">
                        <Activity className="h-4 w-4 text-white" />
                      </div>
                      <div className="flex-1">
                        <Badge variant="outline" className="mb-1">
                          {activity.activity_type}
                        </Badge>
                        <p className="text-gray-900 dark:text-white">
                          {activity.description}
                        </p>
                        <p className="text-xs text-gray-500 mt-1">
                          {formatDateTime(activity.created_at)}
                        </p>
                      </div>
                    </div>
                  ))}
                </div>
              ) : (
                <div className="text-center py-8 text-gray-500">
                  <Activity className="h-12 w-12 mx-auto mb-3 text-gray-300" />
                  <p>No activity recorded yet</p>
                </div>
              )}
            </TabsContent>
          </ScrollArea>
        </Tabs>
      </Card>
    </div>
  );
};

export default CustomerFullProfile;
