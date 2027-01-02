import React, { useState, useMemo, useCallback } from 'react';
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
} from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { useToast } from "@/hooks/use-toast";
import { supabase } from "@/integrations/supabase/client";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { v4 as uuidv4 } from 'uuid';
import { OrderItem } from "@/integrations/supabase/client";
import { 
  ShoppingCart, 
  History, 
  Plus, 
  Minus,
  Clock, 
  CheckCircle2, 
  ChefHat,
  Utensils,
  Store,
  BedDouble,
  Trash2,
  X,
  Search,
  Package,
  ArrowLeft
} from 'lucide-react';
import { useCurrencyContext } from '@/contexts/CurrencyContext';
import { sanitizeOrderItemDisplay, formatOrderItemString, formatItemsSummary } from '@/lib/order-utils';
import { useAuth } from '@/hooks/useAuth';
import { ManagerPinCancelModal, type ApprovedByRole } from '@/components/Orders/ManagerPinCancelModal';

interface RoomOrdersDialogProps {
  roomId: string;
  roomName: string;
  reservationId: string;
  open: boolean;
  onClose: () => void;
  onSuccess: () => void;
  restaurantId: string;
  customerName: string;
}

const RoomOrdersDialog: React.FC<RoomOrdersDialogProps> = ({
  roomId,
  roomName,
  reservationId,
  open,
  onClose,
  onSuccess,
  restaurantId,
  customerName
}) => {
  const [orderItems, setOrderItems] = useState<OrderItem[]>([]);
  const [categoryFilter, setCategoryFilter] = useState<string>("all");
  const [searchQuery, setSearchQuery] = useState<string>("");
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [activeTab, setActiveTab] = useState<'history' | 'newOrder'>('history');
  const { toast } = useToast();
  const { symbol: currencySymbol } = useCurrencyContext();
  const { user } = useAuth();
  const [orderToCancel, setOrderToCancel] = useState<any | null>(null);
  const queryClient = useQueryClient();

  // Fetch existing orders for this reservation
  const { data: existingOrders = [], isLoading: ordersLoading } = useQuery({
    queryKey: ['room-orders', reservationId],
    queryFn: async () => {
      if (!reservationId) return [];
      
      const { data, error } = await supabase
        .from('orders')
        .select('id, total, status, source, items, created_at, payment_status')
        .eq('reservation_id', reservationId)
        .order('created_at', { ascending: false });

      if (error) {
        console.error('Error fetching room orders:', error);
        return [];
      }
      
      return data || [];
    },
    enabled: open && !!reservationId,
    refetchOnWindowFocus: true, // Only refresh on window focus instead of interval
    staleTime: 10000, // Consider data stale after 10 seconds
  });

  // Fetch menu items (use is_veg matching Supabase schema — NOT is_vegetarian)
  const {
    data: menuItems = [],
    isLoading: menuLoading,
    error: menuError,
    refetch: refetchMenu,
  } = useQuery({
    queryKey: ['menu-items', restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from('menu_items')
        .select('id, name, price, description, category, is_veg, is_available')
        .eq('restaurant_id', restaurantId)
        .eq('is_available', true)
        .order('name');

      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
    staleTime: 5 * 60 * 1000,
  });

  // Calculate total pending amount
  const pendingTotal = useMemo(() => {
    return existingOrders
      .filter(o => o.payment_status === 'Pending - Room Charge')
      .reduce((sum, o) => sum + (o.total || 0), 0);
  }, [existingOrders]);

  const handleAddToOrder = useCallback((menuItem: any) => {
    const existingItemIndex = orderItems.findIndex(item => item.menuItemId === menuItem.id);

    if (existingItemIndex !== -1) {
      const updatedItems = [...orderItems];
      updatedItems[existingItemIndex].quantity += 1;
      setOrderItems(updatedItems);
    } else {
      setOrderItems([
        ...orderItems,
        {
          id: uuidv4(),
          menuItemId: menuItem.id,
          name: menuItem.name,
          price: menuItem.price,
          quantity: 1
        }
      ]);
    }
    
    toast({
      title: "Item Added",
      description: `${menuItem.name} added to order`,
    });
  }, [orderItems, toast]);

  const handleUpdateQuantity = useCallback((itemId: string, newQuantity: number) => {
    if (newQuantity <= 0) {
      setOrderItems(prev => prev.filter(item => item.id !== itemId));
      return;
    }
    setOrderItems(prev => prev.map(item => 
      item.id === itemId ? { ...item, quantity: newQuantity } : item
    ));
  }, []);

  const handleRemoveItem = useCallback((itemId: string) => {
    setOrderItems(prev => prev.filter(item => item.id !== itemId));
  }, []);

  const calculateTotal = useMemo(() => {
    return orderItems.reduce((sum, item) => sum + (item.price * item.quantity), 0);
  }, [orderItems]);

  // Submit order to kitchen
  const handleSubmitOrder = useCallback(async () => {
    if (orderItems.length === 0) {
      toast({
        variant: "destructive",
        title: "Empty Order",
        description: "Please add items to your order.",
      });
      return;
    }

    setIsSubmitting(true);
    let createdKitchenId: string | null = null;
    let createdOrderId: string | null = null;
    try {
      const orderSource = `Room Service - ${roomName}`;
      const total = calculateTotal;

      // 1. Create kitchen order
      const { data: kitchenOrder, error: kitchenError } = await supabase
        .from('kitchen_orders')
        .insert({
          restaurant_id: restaurantId,
          source: orderSource,
          items: orderItems.map(item => ({
            name: item.name,
            quantity: item.quantity,
            price: item.price
          })),
          status: 'new',
          customer_name: customerName
        })
        .select('id')
        .single();

      if (kitchenError) throw kitchenError;
      createdKitchenId = kitchenOrder?.id || null;

      // 2. Create order record
      const { data: createdOrder, error: orderError } = await supabase
        .from('orders')
        .insert({
          restaurant_id: restaurantId,
          customer_name: customerName,
          items: orderItems.map(item => formatOrderItemString(item.quantity, item.name, item.price)),
          total: total,
          status: 'pending',
          source: 'room_service',
          order_type: 'room-service',
          reservation_id: reservationId,
          payment_status: 'Pending - Room Charge'
        })
        .select('id')
        .single();

      if (orderError) throw orderError;
      createdOrderId = createdOrder?.id || null;

      // 3. Link kitchen order to order record
      if (createdOrderId && createdKitchenId) {
        const { error: linkError } = await supabase
          .from('kitchen_orders')
          .update({ order_id: createdOrderId })
          .eq('id', createdKitchenId);
        if (linkError) throw linkError;
      }

      // 4. Create room_food_orders entry with required NOT NULL customer_name + items JSON
      const { error: rfoError } = await supabase.from('room_food_orders').insert({
        room_id: roomId,
        order_id: createdOrderId,
        customer_name: customerName || 'Room Guest',
        items: orderItems.map(item => ({
          id: item.id,
          menuItemId: item.menuItemId,
          name: item.name,
          price: item.price,
          quantity: item.quantity,
        })),
        total: total,
        status: 'pending',
        restaurant_id: restaurantId,
      });
      if (rfoError) throw rfoError;

      toast({
        title: "Order Sent to Kitchen",
        description: `Order for ${roomName} has been sent to the kitchen.`,
      });

      setOrderItems([]);
      setActiveTab('history');
      queryClient.invalidateQueries({ queryKey: ['room-orders', reservationId] });
      queryClient.invalidateQueries({ queryKey: ['kitchen-orders'] });
      onSuccess();

    } catch (error) {
      // Best-effort compensating rollback: delete child kitchen_order before parent order
      if (createdKitchenId) {
        try {
          await supabase.from('kitchen_orders').delete().eq('id', createdKitchenId);
        } catch (rollbackErr) {
          console.error('Rollback kitchen_order failed:', rollbackErr);
        }
      }
      if (createdOrderId) {
        try {
          await supabase.from('orders').delete().eq('id', createdOrderId);
        } catch (rollbackErr) {
          console.error('Rollback order failed:', rollbackErr);
        }
      }
      console.error('Error creating room order:', error);
      toast({
        variant: "destructive",
        title: "Order Failed",
        description: "Failed to place your order. Please try again.",
      });
    } finally {
      setIsSubmitting(false);
    }
  }, [orderItems, roomId, roomName, restaurantId, customerName, reservationId, calculateTotal, toast, queryClient, onSuccess]);

  // Cancel an order (triggered after Manager PIN authorization)
  const handleCancelOrder = (order: any) => {
    setOrderToCancel(order);
  };

  const executeRoomOrderCancel = async (
    reason: string,
    approvedByRole: ApprovedByRole,
  ) => {
    if (!orderToCancel) return;
    const orderId = orderToCancel.id;
    const nowIso = new Date().toISOString();
    const staffName =
      [user?.first_name, user?.last_name].filter(Boolean).join(" ") ||
      user?.email ||
      "Staff";

    try {
      const { error: orderError } = await supabase
        .from('orders')
        .update({
          status: 'cancelled',
          payment_status: 'Cancelled',
          cancellation_reason: reason,
          cancelled_at: nowIso,
          cancelled_by: user?.id || null,
          cancelled_by_name: staffName,
          cancel_approved_by: approvedByRole,
          updated_at: nowIso,
        } as any)
        .eq('id', orderId);

      if (orderError) throw orderError;

      const { error: kitchenError } = await supabase
        .from('kitchen_orders')
        .update({ status: 'cancelled', bumped_at: nowIso, updated_at: nowIso })
        .eq('order_id', orderId);

      if (kitchenError) throw kitchenError;

      const { error: txnError } = await supabase
        .from('pos_transactions')
        .update({ status: 'cancelled' })
        .eq('order_id', orderId);

      if (txnError) throw txnError;

      // Also cancel linked room_food_orders row so room folio stays accurate; fail loudly on error
      const { error: rfoError } = await supabase
        .from('room_food_orders')
        .update({ status: 'cancelled', updated_at: nowIso })
        .eq('order_id', orderId);
      if (rfoError) throw rfoError;

      toast({
        title: "Order Cancelled",
        description: "The order has been cancelled and logged.",
      });

      queryClient.invalidateQueries({ queryKey: ['room-orders', reservationId] });
      queryClient.invalidateQueries({ queryKey: ['kitchen-orders'] });
    } catch (error) {
      console.error('Error cancelling order:', error);
      toast({
        variant: "destructive",
        title: "Error",
        description: "Failed to cancel order.",
      });
      throw error;
    }
  };

  // Get status badge
  const getStatusBadge = (status: string) => {
    const baseClass = "text-xs px-3 py-1 rounded-full font-semibold shadow-sm";
    switch (status?.toLowerCase()) {
      case 'new':
      case 'pending':
        return <span className={`${baseClass} bg-gradient-to-r from-amber-400 to-orange-400 text-white`}><Clock className="w-3 h-3 inline mr-1" />New</span>;
      case 'preparing':
        return <span className={`${baseClass} bg-gradient-to-r from-blue-400 to-cyan-400 text-white`}><ChefHat className="w-3 h-3 inline mr-1" />Preparing</span>;
      case 'ready':
        return <span className={`${baseClass} bg-gradient-to-r from-green-400 to-emerald-400 text-white`}><Utensils className="w-3 h-3 inline mr-1" />Ready</span>;
      case 'completed':
        return <span className={`${baseClass} bg-gradient-to-r from-emerald-500 to-teal-500 text-white`}><CheckCircle2 className="w-3 h-3 inline mr-1" />Completed</span>;
      case 'cancelled':
        return <span className={`${baseClass} bg-gradient-to-r from-red-400 to-rose-400 text-white`}><X className="w-3 h-3 inline mr-1" />Cancelled</span>;
      default:
        return <Badge variant="outline">{status}</Badge>;
    }
  };

  // Get source badge
  const getSourceBadge = (source: string) => {
    const baseClass = "text-xs px-3 py-1 rounded-full font-semibold shadow-sm";
    if (source === 'room_service' || source?.includes('Room')) {
      return <span className={`${baseClass} bg-gradient-to-r from-pink-500 to-rose-500 text-white`}><BedDouble className="w-3 h-3 inline mr-1" />Room</span>;
    }
    return <span className={`${baseClass} bg-gradient-to-r from-blue-500 to-cyan-500 text-white`}><Store className="w-3 h-3 inline mr-1" />POS</span>;
  };

  // Filter menu items
  const filteredMenuItems = useMemo(() => {
    return menuItems.filter(item => {
      const matchesCategory = categoryFilter === "all" || item.category === categoryFilter;
      const matchesSearch = searchQuery === "" || 
        item.name.toLowerCase().includes(searchQuery.toLowerCase());
      return matchesCategory && matchesSearch;
    });
  }, [menuItems, categoryFilter, searchQuery]);

  const categories = useMemo(() => {
    return ["all", ...new Set(menuItems.map(item => item.category).filter(Boolean))];
  }, [menuItems]);

  const formatTime = (dateString: string) => {
    return new Date(dateString).toLocaleTimeString('en-IN', { 
      hour: '2-digit', 
      minute: '2-digit',
      hour12: true
    });
  };

  const formatDate = (dateString: string) => {
    const date = new Date(dateString);
    const today = new Date();
    if (date.toDateString() === today.toDateString()) {
      return 'Today';
    }
    return date.toLocaleDateString('en-IN', { day: 'numeric', month: 'short' });
  };

  return (
    <Dialog open={open} onOpenChange={onClose}>
      <DialogContent className="max-w-[95vw] lg:max-w-7xl max-h-[95vh] p-0 gap-0 overflow-hidden bg-slate-50 dark:bg-slate-950 [&>button]:hidden">
        {/* Swadeshi Navy → Orange Header */}
        <div
          className="px-4 md:px-6 py-4"
          style={{
            background: "linear-gradient(135deg, #0f2547 0%, #1e3a8a 65%, #ea580c 100%)",
            color: "#ffffff",
          }}
        >
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-3">
              <div className="p-2 rounded-xl bg-white/15">
                <BedDouble className="h-6 w-6 text-white" />
              </div>
              <div>
                <h1 className="text-lg md:text-xl font-extrabold text-white">Room Orders — {roomName}</h1>
                <p className="text-blue-100 text-xs">Guest: <span className="font-bold text-white">{customerName}</span></p>
              </div>
            </div>
            <Button variant="ghost" size="icon" onClick={onClose} className="text-white hover:bg-white/20 rounded-xl" aria-label="Close">
              <X className="h-5 w-5" />
            </Button>
          </div>
        </div>

        {/* Mobile Tab Switcher */}
        <div className="lg:hidden flex border-b bg-white dark:bg-slate-900">
          <button
            onClick={() => setActiveTab('history')}
            className={`flex-1 py-3 px-4 text-sm font-bold transition-all ${
              activeTab === 'history' 
                ? 'text-[#0f2547] dark:text-blue-300 border-b-2 border-[#ea580c] bg-orange-50/50 dark:bg-slate-800' 
                : 'text-slate-500 hover:text-slate-700'
            }`}
          >
            <History className="w-4 h-4 inline mr-2" />
            Order History ({existingOrders.length})
          </button>
          <button
            onClick={() => setActiveTab('newOrder')}
            className={`flex-1 py-3 px-4 text-sm font-bold transition-all ${
              activeTab === 'newOrder' 
                ? 'text-[#0f2547] dark:text-blue-300 border-b-2 border-[#ea580c] bg-orange-50/50 dark:bg-slate-800' 
                : 'text-slate-500 hover:text-slate-700'
            }`}
          >
            <Plus className="w-4 h-4 inline mr-2" />
            New Order {orderItems.length > 0 && `(${orderItems.length})`}
          </button>
        </div>

        {/* Main Content - 3 Column Layout */}
        <div className="flex-1 overflow-hidden pb-4">
          <div className="grid grid-cols-1 lg:grid-cols-3 h-[calc(95vh-140px)] lg:h-[calc(95vh-100px)]">
            
            {/* Left Panel - Order History */}
            <div className={`${activeTab === 'history' ? 'flex' : 'hidden'} lg:flex flex-col bg-white dark:bg-slate-900 border-r border-slate-200 dark:border-slate-800 overflow-hidden`}>
              {/* History Header */}
              <div className="p-4 border-b border-slate-200 dark:border-slate-800">
                <div className="flex items-center justify-between">
                  <div className="flex items-center gap-2">
                    <History className="w-5 h-5 text-[#1e3a8a]" />
                    <h2 className="text-base font-extrabold text-[#0f2547] dark:text-white">Order History</h2>
                    <span className="bg-[#0f2547] text-white text-xs px-2.5 py-0.5 rounded-full font-bold">
                      {existingOrders.length}
                    </span>
                  </div>
                </div>
                <div className="mt-2 text-right">
                  <p className="text-[11px] font-semibold text-slate-500">Pending Total</p>
                  <p className="text-xl font-extrabold text-[#c2410c] dark:text-orange-300 tabular-nums">{currencySymbol}{pendingTotal.toFixed(2)}</p>
                </div>
              </div>

              {/* Orders List */}
              <div className="flex-1 overflow-y-auto p-4">
                {ordersLoading ? (
                  <div className="flex items-center justify-center py-12">
                    <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-[#ea580c]"></div>
                  </div>
                ) : existingOrders.length === 0 ? (
                  <div className="flex flex-col items-center justify-center py-12 text-center">
                    <div className="w-16 h-16 bg-slate-100 dark:bg-slate-800 rounded-2xl flex items-center justify-center mb-3">
                      <ShoppingCart className="h-8 w-8 text-slate-400" />
                    </div>
                    <p className="font-bold text-slate-700 dark:text-slate-200">No orders yet</p>
                    <p className="text-xs text-slate-400 mt-1">Place an order to get started</p>
                  </div>
                ) : (
                  <div className="space-y-3">
                    {existingOrders.map(order => (
                      <Card key={order.id} className="p-3.5 bg-white dark:bg-slate-800/70 border border-slate-200 dark:border-slate-700 shadow-sm hover:shadow-md transition-all rounded-xl">
                        <div className="flex items-start justify-between mb-2">
                          <div className="flex items-center gap-2 flex-wrap">
                            {getSourceBadge(order.source)}
                            {getStatusBadge(order.status)}
                          </div>
                          <span className="text-[11px] text-slate-500">{formatDate(order.created_at)} {formatTime(order.created_at)}</span>
                        </div>
                        <p className="text-xs text-slate-600 dark:text-slate-300 mb-2 line-clamp-2">
                          {Array.isArray(order.items) 
                            ? (order.items as string[]).map(i => sanitizeOrderItemDisplay(i)).join(', ') 
                            : sanitizeOrderItemDisplay(String(order.items))}
                        </p>
                        <div className="flex items-center justify-between">
                          <span className="text-lg font-extrabold text-[#0f2547] dark:text-white tabular-nums">{currencySymbol}{(order.total || 0).toFixed(2)}</span>
                          {order.status !== 'completed' && order.status !== 'cancelled' && (
                            <button 
                              onClick={() => handleCancelOrder(order)}
                              className="text-rose-600 hover:text-rose-700 flex items-center gap-1 text-xs font-bold"
                            >
                              <Trash2 className="w-3.5 h-3.5" /> Cancel
                            </button>
                          )}
                        </div>
                      </Card>
                    ))}
                  </div>
                )}
              </div>
            </div>

            {/* Middle Panel - Menu */}
            <div className={`${activeTab === 'newOrder' ? 'flex' : 'hidden'} lg:flex flex-col bg-slate-50 dark:bg-slate-950 overflow-hidden`}>
              {/* Menu Header */}
              <div className="p-4 border-b border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900">
                <h2 className="text-base font-extrabold text-[#0f2547] dark:text-white mb-3 flex items-center gap-2">
                  <Plus className="w-4 h-4 text-[#ea580c]" /> New Order
                </h2>
                
                {/* Search */}
                <div className="relative mb-2.5">
                  <Search className="absolute left-3.5 top-1/2 transform -translate-y-1/2 w-4 h-4 text-slate-400" />
                  <Input
                    type="text"
                    placeholder="Search menu items..."
                    value={searchQuery}
                    onChange={(e) => setSearchQuery(e.target.value)}
                    className="pl-10 rounded-xl border-slate-200 dark:border-slate-700"
                  />
                </div>

                {/* Category Filter */}
                <Select value={categoryFilter} onValueChange={setCategoryFilter}>
                  <SelectTrigger className="rounded-xl border-slate-200 dark:border-slate-700">
                    <SelectValue placeholder="All Categories" />
                  </SelectTrigger>
                  <SelectContent>
                    {categories.map(cat => (
                      <SelectItem key={cat} value={cat}>
                        {cat === 'all' ? 'All Categories' : cat}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </div>

              {/* Menu Items Grid */}
              <div className="flex-1 overflow-y-auto p-4">
                {menuLoading ? (
                  <div className="flex items-center justify-center py-12">
                    <div className="animate-spin rounded-full h-8 w-8 border-b-2 border-[#1e3a8a]"></div>
                  </div>
                ) : menuError ? (
                  <div className="flex flex-col items-center justify-center py-12 text-center gap-3">
                    <p className="text-sm font-semibold text-red-600">
                      Could not load menu items.
                    </p>
                    <Button size="sm" variant="outline" onClick={() => refetchMenu()}>
                      Retry
                    </Button>
                  </div>
                ) : filteredMenuItems.length === 0 ? (
                  <div className="flex flex-col items-center justify-center py-12 text-center">
                    <Utensils className="h-8 w-8 text-slate-300 mb-2" />
                    <p className="text-sm font-medium text-slate-500">
                      No available menu items match your filter.
                    </p>
                  </div>
                ) : (
                  <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                    {filteredMenuItems.map((item: any) => (
                      <Card 
                        key={item.id} 
                        className="p-3 bg-white dark:bg-slate-700/50 border border-slate-200 dark:border-slate-700 hover:shadow-md transition-all duration-200 rounded-xl"
                      >
                        <div className="flex justify-between items-start mb-2">
                          <h3 className="font-semibold text-slate-800 dark:text-white truncate flex-1">{item.name}</h3>
                          <span className="font-bold text-[#0f2547] dark:text-blue-300 ml-2">{currencySymbol}{Number(item.price || 0).toFixed(2)}</span>
                        </div>
                        {item.description && (
                          <p className="text-xs text-slate-500 dark:text-slate-400 mb-2 line-clamp-1">{item.description}</p>
                        )}
                        <div className="flex items-center gap-2 flex-wrap">
                          <span className="bg-slate-100 dark:bg-slate-800 text-slate-700 dark:text-slate-300 text-xs px-2 py-0.5 rounded-full">
                            {item.category}
                          </span>
                          {item.is_veg !== null && item.is_veg !== undefined && (
                            <span className={`text-white text-xs px-2 py-0.5 rounded-full font-semibold ${item.is_veg ? 'bg-emerald-600' : 'bg-rose-600'}`}>
                              {item.is_veg ? 'Veg' : 'Non-Veg'}
                            </span>
                          )}
                          <Button 
                            size="sm" 
                            className="ml-auto h-7 px-3 bg-[#ea580c] hover:bg-[#c2410c] text-white rounded-lg"
                            onClick={(e) => {
                              e.stopPropagation();
                              handleAddToOrder(item);
                            }}
                          >
                            <Plus className="w-3 h-3 mr-1" /> Add
                          </Button>
                        </div>
                      </Card>
                    ))}
                  </div>
                )}
              </div>
            </div>

            {/* Right Panel - Order Summary */}
            <div className={`${activeTab === 'newOrder' ? 'flex' : 'hidden'} lg:flex flex-col bg-white dark:bg-slate-900 border-l border-slate-200 dark:border-slate-800 overflow-hidden`}>
              {/* Summary Header */}
              <div className="p-4 border-b border-slate-200 dark:border-slate-800">
                <h2 className="text-base font-extrabold text-[#0f2547] dark:text-white flex items-center gap-2">
                  <ShoppingCart className="w-4 h-4 text-[#ea580c]" /> Order Summary
                </h2>
              </div>

              {/* Order Items - Scrollable */}
              <div className="flex-1 overflow-y-auto p-4">
                {orderItems.length === 0 ? (
                  <div className="flex flex-col items-center justify-center h-full text-center py-12">
                    <div className="w-16 h-16 bg-slate-100 dark:bg-slate-800 rounded-2xl flex items-center justify-center mb-3">
                      <Package className="h-8 w-8 text-slate-400" />
                    </div>
                    <h3 className="text-sm font-bold text-slate-700 dark:text-slate-200 mb-1">No items in order</h3>
                    <p className="text-xs text-slate-400">Add items from the menu to start</p>
                  </div>
                ) : (
                  <div className="space-y-2.5">
                    {orderItems.map(item => (
                      <Card key={item.id} className="p-3 bg-slate-50 dark:bg-slate-800/60 border border-slate-200 dark:border-slate-700 rounded-xl">
                        <div className="flex items-center justify-between mb-2">
                          <span className="font-semibold text-sm text-slate-800 dark:text-white flex-1 truncate">{item.name}</span>
                          <button 
                            onClick={() => handleRemoveItem(item.id)}
                            className="text-rose-500 hover:text-rose-600 p-1"
                          >
                            <Trash2 className="w-4 h-4" />
                          </button>
                        </div>
                        <div className="flex items-center justify-between">
                          <div className="flex items-center gap-2">
                            <Button 
                              size="icon" 
                              variant="outline" 
                              className="h-8 w-8 rounded-lg"
                              onClick={() => handleUpdateQuantity(item.id, item.quantity - 1)}
                            >
                              <Minus className="h-3 w-3" />
                            </Button>
                            <span className="w-8 text-center font-bold">{item.quantity}</span>
                            <Button 
                              size="icon" 
                              variant="outline" 
                              className="h-8 w-8 rounded-lg"
                              onClick={() => handleUpdateQuantity(item.id, item.quantity + 1)}
                            >
                              <Plus className="h-3 w-3" />
                            </Button>
                          </div>
                          <span className="font-extrabold text-[#0f2547] dark:text-blue-200 tabular-nums">
                            {currencySymbol}{(item.price * item.quantity).toFixed(2)}
                          </span>
                        </div>
                      </Card>
                    ))}
                  </div>
                )}
              </div>

              {/* Total and Submit Button */}
              <div className="p-4 border-t border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900">
                <div className="flex items-center justify-between mb-3">
                  <span className="text-sm font-bold text-slate-600 dark:text-slate-300">Total Payable</span>
                  <span className="text-2xl font-extrabold text-[#0f2547] dark:text-white tabular-nums">
                    {currencySymbol}{calculateTotal.toFixed(2)}
                  </span>
                </div>
                <Button 
                  onClick={handleSubmitOrder}
                  disabled={orderItems.length === 0 || isSubmitting}
                  className="w-full h-11 bg-[#059669] hover:bg-[#047857] text-white font-bold text-sm rounded-xl shadow-md transition-all"
                >
                  {isSubmitting ? 'Sending...' : 'Send to Kitchen'}
                </Button>
              </div>
            </div>
          </div>
        </div>
      </DialogContent>
      <ManagerPinCancelModal
        open={orderToCancel !== null}
        onOpenChange={(open) => {
          if (!open) setOrderToCancel(null);
        }}
        restaurantId={restaurantId}
        target={
          orderToCancel
            ? {
                orderId: orderToCancel.id,
                billNumber: `${roomName} Order`,
                tableName: roomName,
                customerName: customerName || roomName,
                itemsSummary: formatItemsSummary(orderToCancel.items),
                amount: Number(orderToCancel.total) || 0,
                paymentMethod: orderToCancel.payment_method || "room",
                orderStatus: orderToCancel.status,
                source: "rooms",
              }
            : null
        }
        onAuthorizedCancel={executeRoomOrderCancel}
      />
    </Dialog>
  );
};

export default RoomOrdersDialog;
