
import React, { useState, useEffect } from 'react';
import { useToast } from "@/hooks/use-toast";
import { supabase, OrderItem } from "@/integrations/supabase/client";
import { useRestaurantId } from "@/hooks/useRestaurantId";
import { formatOrderItemString } from "@/lib/order-utils";
import { 
  Card, 
  CardHeader, 
  CardTitle, 
  CardDescription, 
  CardContent, 
  CardFooter 
} from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import MenuFilter from './MenuFilter';
import MenuItemsList, { MenuItem } from './MenuItemsList';
import OrderSummary from './OrderSummary';

interface RoomOrderFormProps {
  roomId: string;
  reservationId?: string;
  customerName: string;
  onSuccess: () => void;
  onCancel: () => void;
}

const RoomOrderForm: React.FC<RoomOrderFormProps> = ({ 
  roomId, 
  reservationId,
  customerName, 
  onSuccess, 
  onCancel 
}) => {
  const { toast } = useToast();
  const [menuItems, setMenuItems] = useState<MenuItem[]>([]);
  const [searchQuery, setSearchQuery] = useState("");
  const [orderItems, setOrderItems] = useState<OrderItem[]>([]);
  const [categoryFilter, setCategoryFilter] = useState<string>("all");
  const { restaurantId } = useRestaurantId();
  const initialRestaurantRef = React.useRef<string | null>(null);
  const [isLoading, setIsLoading] = useState(false);
  const [isSubmitting, setIsSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  // Lock first non-null outlet ID permanently; never overwrite on switch so submit stays blocked
  useEffect(() => {
    if (!restaurantId) return;
    if (!initialRestaurantRef.current) {
      initialRestaurantRef.current = restaurantId;
    } else if (initialRestaurantRef.current !== restaurantId) {
      setOrderItems([]);
      setMenuItems([]);
      setError("Active outlet changed. Please reopen room food order.");
    }
  }, [restaurantId]);

  useEffect(() => {
    const fetchMenuItems = async () => {
      if (!restaurantId) return;
      
      setIsLoading(true);
      try {
        const { data, error } = await supabase
          .from('menu_items')
          .select('*')
          .eq('restaurant_id', restaurantId)
          .eq('is_available', true);

        if (error) throw error;
        setMenuItems(data || []);
      } catch (error) {
        console.error('Error fetching menu items:', error);
        setError("Failed to load menu items");
        toast({
          variant: "destructive",
          title: "Error",
          description: "Failed to load menu items."
        });
      } finally {
        setIsLoading(false);
      }
    };

    fetchMenuItems();
  }, [restaurantId, toast]);

  // Filter menu items based on category and search query
  const filteredMenuItems = menuItems.filter(item => {
    const matchesSearch = 
      item.name.toLowerCase().includes(searchQuery.toLowerCase()) ||
      (item.description && item.description.toLowerCase().includes(searchQuery.toLowerCase()));
    
    if (categoryFilter === 'all') return matchesSearch;
    return matchesSearch && item.category === categoryFilter;
  });

  const handleAddItem = (menuItem: MenuItem) => {
    setOrderItems(prevItems => {
      const existingItemIndex = prevItems.findIndex(item => item.menuItemId === menuItem.id);
      
      if (existingItemIndex !== -1) {
        const updatedItems = [...prevItems];
        updatedItems[existingItemIndex] = {
          ...updatedItems[existingItemIndex],
          quantity: updatedItems[existingItemIndex].quantity + 1
        };
        return updatedItems;
      } else {
        return [...prevItems, {
          id: Date.now().toString(),
          menuItemId: menuItem.id,
          name: menuItem.name,
          price: menuItem.price,
          quantity: 1
        }];
      }
    });
  };

  const handleUpdateQuantity = (id: string, newQuantity: number) => {
    if (newQuantity <= 0) {
      setOrderItems(prevItems => prevItems.filter(item => item.id !== id));
      return;
    }
    
    setOrderItems(prevItems =>
      prevItems.map(item =>
        item.id === id ? { ...item, quantity: newQuantity } : item
      )
    );
  };

  const handleRemoveItem = (id: string) => {
    setOrderItems(prevItems => prevItems.filter(item => item.id !== id));
  };

  const calculateTotal = () => {
    return orderItems.reduce((sum, item) => sum + (item.price * item.quantity), 0);
  };

  const handleSubmitOrder = async () => {
    if (orderItems.length === 0) {
      toast({
        title: "Error",
        description: "Please add at least one item to the order",
        variant: "destructive"
      });
      return;
    }

    if (!restaurantId) {
      toast({
        title: "Error",
        description: "Restaurant ID not available",
        variant: "destructive"
      });
      return;
    }

    setIsSubmitting(true);
    let createdKitchenId: string | null = null;
    let createdOrderId: string | null = null;
    try {
      if (!restaurantId || (initialRestaurantRef.current && initialRestaurantRef.current !== restaurantId)) {
        throw new Error("Active outlet changed. Please reopen the form.");
      }
      const total = calculateTotal();

      // 1. Create kitchen order so KDS receives room service ticket
      const { data: kitchenOrder, error: kitchenError } = await supabase
        .from('kitchen_orders')
        .insert({
          restaurant_id: restaurantId,
          source: 'Room Service',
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

      // 2. Create POS order linked to room service + reservation when available
      const { data: createdOrder, error: orderError } = await supabase
        .from('orders')
        .insert({
          restaurant_id: restaurantId,
          customer_name: customerName,
          items: orderItems.map(item => formatOrderItemString(item.quantity, item.name, item.price)),
          total,
          status: 'pending',
          source: 'room_service',
          order_type: 'room-service',
          ...(reservationId ? { reservation_id: reservationId } : {}),
          payment_status: 'Pending - Room Charge'
        })
        .select('id')
        .single();
      if (orderError) throw orderError;
      createdOrderId = createdOrder?.id || null;

      if (createdOrderId && createdKitchenId) {
        const { error: linkError } = await supabase
          .from('kitchen_orders')
          .update({ order_id: createdOrderId })
          .eq('id', createdKitchenId);
        if (linkError) throw linkError;
      }

      // 3. Create room_food_orders entry with NOT NULL customer_name + items + order_id
      const { error: rfoError } = await supabase
        .from('room_food_orders')
        .insert({
          room_id: roomId,
          restaurant_id: restaurantId,
          order_id: createdOrderId,
          customer_name: customerName || 'Room Guest',
          items: orderItems.map(item => ({
            id: item.id,
            menuItemId: item.menuItemId,
            name: item.name,
            price: item.price,
            quantity: item.quantity
          })),
          total,
          status: 'pending'
        });
      if (rfoError) throw rfoError;

      toast({
        title: "Order Sent to Kitchen",
        description: "Food order has been sent to Kitchen & added to room folio."
      });
      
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
      console.error('Error creating order:', error);
      toast({
        title: "Error",
        description: "Failed to place order. Please try again.",
        variant: "destructive"
      });
    } finally {
      setIsSubmitting(false);
    }
  };

  const categories = ['all', ...new Set(menuItems.map(item => item.category))];

  return (
    <Card className="w-full max-w-3xl mx-auto">
      <CardHeader>
        <CardTitle>Room Food Order</CardTitle>
        <CardDescription>
          Create a food order for {customerName}'s room
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-4">
        <div className="space-y-4">
          <MenuFilter 
            categories={categories}
            selectedCategory={categoryFilter}
            onCategoryChange={setCategoryFilter}
            searchQuery={searchQuery}
            onSearchChange={setSearchQuery}
          />

          <MenuItemsList 
            menuItems={filteredMenuItems}
            isLoading={isLoading}
            error={error}
            onAddToOrder={handleAddItem}
          />
          
          <div className="mt-6">
            <h3 className="text-lg font-medium mb-2">Order Summary</h3>
            <OrderSummary 
              orderItems={orderItems}
              onUpdateQuantity={handleUpdateQuantity}
              onRemoveItem={handleRemoveItem}
            />
          </div>
        </div>
      </CardContent>
      <CardFooter className="flex justify-between">
        <Button variant="outline" onClick={onCancel}>
          Cancel
        </Button>
        <Button 
          onClick={handleSubmitOrder} 
          disabled={orderItems.length === 0 || isSubmitting}
        >
          {isSubmitting ? "Processing..." : "Place Order"}
        </Button>
      </CardFooter>
    </Card>
  );
};

export default RoomOrderForm;
