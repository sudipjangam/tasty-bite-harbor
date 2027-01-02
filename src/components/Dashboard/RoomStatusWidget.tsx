import React from 'react';
import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useRestaurantId } from '@/hooks/useRestaurantId';
import { Card, CardHeader, CardTitle, CardContent } from '@/components/ui/card';
import { Badge } from '@/components/ui/badge';
import { Bed, Sparkles, Wrench, CheckCircle2, ArrowRight } from 'lucide-react';
import { useNavigate } from 'react-router-dom';

const RoomStatusWidget: React.FC = () => {
  const { restaurantId } = useRestaurantId();
  const navigate = useNavigate();

  const { data: rooms = [], isLoading } = useQuery({
    queryKey: ['rooms-overview', restaurantId],
    queryFn: async () => {
      if (!restaurantId) return [];
      const { data, error } = await supabase
        .from('rooms')
        .select('id, name, status, capacity, price')
        .eq('restaurant_id', restaurantId)
        .order('name');
      if (error) throw error;
      return data || [];
    },
    enabled: !!restaurantId,
  });

  if (isLoading) {
    return (
      <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 rounded-2xl">
        <CardHeader>
          <CardTitle className="flex items-center gap-2 text-[#0f2547] dark:text-white">
            <Bed className="h-5 w-5" />
            Room Status
          </CardTitle>
        </CardHeader>
        <CardContent>
          <div className="text-center py-4 text-slate-500 text-sm">Loading rooms...</div>
        </CardContent>
      </Card>
    );
  }

  const totalRooms = rooms.length;
  const occupiedCount = rooms.filter((r) => r.status === 'occupied').length;
  const occupancyPct = totalRooms > 0 ? Math.round((occupiedCount / totalRooms) * 100) : 0;

  const statusCounts = {
    available: rooms.filter((r) => (r.status || 'available') === 'available').length,
    occupied: occupiedCount,
    cleaning: rooms.filter((r) => r.status === 'cleaning').length,
    maintenance: rooms.filter((r) => r.status === 'maintenance').length,
  };

  const statusConfig = {
    occupied: {
      gradient: 'from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8]',
      badge: 'bg-blue-600 text-white',
      icon: Bed,
      label: 'Occupied',
    },
    available: {
      gradient: 'from-[#065f46] via-[#059669] to-[#10b981]',
      badge: 'bg-emerald-600 text-white',
      icon: CheckCircle2,
      label: 'Available',
    },
    cleaning: {
      gradient: 'from-[#c2410c] via-[#ea580c] to-[#f97316]',
      badge: 'bg-amber-500 text-white',
      icon: Sparkles,
      label: 'Cleaning',
    },
    maintenance: {
      gradient: 'from-rose-700 via-rose-600 to-rose-500',
      badge: 'bg-rose-600 text-white',
      icon: Wrench,
      label: 'Maintenance',
    },
  };

  return (
    <Card
      className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] rounded-2xl shadow-sm hover:shadow-md transition-all cursor-pointer"
      onClick={() => navigate('/rooms')}
    >
      <CardHeader className="pb-3 flex flex-row items-center justify-between space-y-0">
        <CardTitle className="flex items-center gap-2.5 text-base font-extrabold text-[#0f2547] dark:text-white">
          <div className="p-2 bg-gradient-to-br from-[#0f2547] to-[#1d4ed8] rounded-xl text-white">
            <Bed className="h-4 w-4" />
          </div>
          Room Status
        </CardTitle>
        <div className="flex items-center gap-2">
          <Badge className="bg-[#ea580c]/15 text-[#c2410c] dark:text-orange-300 border-none text-xs font-extrabold">
            {occupancyPct}% Occupied
          </Badge>
          <ArrowRight className="h-4 w-4 text-slate-400" />
        </div>
      </CardHeader>
      <CardContent className="space-y-3">
        <div className="grid grid-cols-2 gap-2.5">
          {(Object.keys(statusConfig) as Array<keyof typeof statusConfig>).map((status) => {
            const cfg = statusConfig[status];
            const Icon = cfg.icon;
            return (
              <div
                key={status}
                className={`bg-gradient-to-br ${cfg.gradient} rounded-xl p-3 text-white shadow-sm`}
              >
                <div className="flex items-center gap-2.5">
                  <div className="h-8 w-8 rounded-lg bg-white/15 flex items-center justify-center shrink-0">
                    <Icon className="h-4 w-4" />
                  </div>
                  <div className="min-w-0">
                    <p className="text-[11px] font-semibold uppercase tracking-wide text-white/85 truncate">
                      {cfg.label}
                    </p>
                    <p className="text-xl font-extrabold leading-tight tabular-nums">
                      {statusCounts[status]}
                    </p>
                  </div>
                </div>
              </div>
            );
          })}
        </div>

        <div className="space-y-1.5 max-h-[180px] overflow-y-auto">
          {rooms.map((room) => {
            const st = ((room.status || 'available') as keyof typeof statusConfig);
            return (
              <div
                key={room.id}
                className="flex items-center justify-between px-3 py-2 rounded-xl bg-slate-50 dark:bg-slate-800/70 border border-slate-200 dark:border-slate-700"
              >
                <div className="flex items-center gap-2 min-w-0">
                  <Bed className="h-3.5 w-3.5 text-slate-400 shrink-0" />
                  <span className="font-semibold text-xs text-slate-800 dark:text-slate-100 truncate">
                    {room.name}
                  </span>
                </div>
                <Badge
                  className={`${statusConfig[st]?.badge || 'bg-slate-500 text-white'} text-[10px] font-bold uppercase border-none`}
                >
                  {room.status || 'available'}
                </Badge>
              </div>
            );
          })}
        </div>
      </CardContent>
    </Card>
  );
};

export default RoomStatusWidget;
