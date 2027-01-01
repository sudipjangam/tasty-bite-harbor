import React from "react";
import { IndianRupee, ShoppingCart, Users, TrendingUp, TrendingDown } from "lucide-react";
import { CurrencyDisplay } from "@/components/ui/currency-display";
import { useCurrencyContext } from "@/contexts/CurrencyContext";

interface StatCardsProps {
  totalRevenue: number;
  totalOrders: number;
  averageOrderValue: number;
  ordersToday: number;
  uniqueCustomers: number;
  totalCustomersInDb: number;
  prevPeriod: {
    revenue: number;
    orders: number;
    customers: number;
    aov: number;
  } | null;
  sparklines: {
    revenue: number[];
    orders: number[];
    customers: number[];
    aov: number[];
  };
  restaurantRevenue?: number;
  hotelRevenue?: number;
}

const MiniSparkline = ({ id, data }: { id: string; data: number[] }) => {
  if (!data || data.length < 2) return null;
  const max = Math.max(...data);
  const min = Math.min(...data);
  const range = max - min || 1;
  const points = data
    .map((value, index) => {
      const x = (index / (data.length - 1)) * 100;
      const y = 92 - ((value - min) / range) * 74;
      return `${x},${y}`;
    })
    .join(" ");

  return (
    <svg className="w-full h-11" viewBox="0 0 100 100" preserveAspectRatio="none">
      <defs>
        <linearGradient id={`sw-spark-${id}`} x1="0%" y1="0%" x2="0%" y2="100%">
          <stop offset="0%" stopColor="#ffffff" stopOpacity="0.28" />
          <stop offset="100%" stopColor="#ffffff" stopOpacity="0.03" />
        </linearGradient>
      </defs>
      <polyline
        fill="none"
        stroke="#ffffff"
        strokeWidth="2.2"
        strokeLinecap="round"
        strokeLinejoin="round"
        points={points}
      />
      <polygon fill={`url(#sw-spark-${id})`} points={`0,100 ${points} 100,100`} />
    </svg>
  );
};

function formatDelta(current: number, previous: number | undefined | null) {
  if (previous == null || previous <= 0) {
    return { label: "No prior period", positive: true, hasData: false };
  }
  const pct = ((current - previous) / previous) * 100;
  const sign = pct >= 0 ? "+" : "";
  return {
    label: `${sign}${pct.toFixed(1)}% vs prev`,
    positive: pct >= 0,
    hasData: true,
  };
}

const StatCards = ({
  totalRevenue,
  totalOrders,
  averageOrderValue,
  ordersToday,
  uniqueCustomers,
  totalCustomersInDb,
  prevPeriod,
  sparklines,
  restaurantRevenue,
  hotelRevenue,
}: StatCardsProps) => {
  const { symbol: currencySymbol } = useCurrencyContext();
  const stats = [
    {
      id: "rev",
      title: "Total Revenue",
      value: totalRevenue,
      isCurrency: true,
      icon: IndianRupee,
      gradient: "from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8]",
      delta: formatDelta(totalRevenue, prevPeriod?.revenue),
      sub:
        hotelRevenue && hotelRevenue > 0 && restaurantRevenue != null
          ? `Rest. ${currencySymbol}${Math.round(restaurantRevenue).toLocaleString("en-IN")} + Hotel ${currencySymbol}${Math.round(hotelRevenue).toLocaleString("en-IN")}`
          : "Verified settled orders",
      sparklineData: sparklines.revenue,
    },
    {
      id: "ord",
      title: "Total Orders",
      value: totalOrders,
      isCurrency: false,
      icon: ShoppingCart,
      gradient: "from-[#1e3a8a] via-[#2563eb] to-[#0284c7]",
      delta: formatDelta(totalOrders, prevPeriod?.orders),
      sub: `${ordersToday.toLocaleString("en-IN")} orders today`,
      sparklineData: sparklines.orders,
    },
    {
      id: "cust",
      title: "Active Customers",
      value: uniqueCustomers,
      isCurrency: false,
      icon: Users,
      gradient: "from-[#065f46] via-[#059669] to-[#10b981]",
      delta: formatDelta(uniqueCustomers, prevPeriod?.customers),
      sub: `${totalCustomersInDb.toLocaleString("en-IN")} total in CRM`,
      sparklineData: sparklines.customers,
    },
    {
      id: "aov",
      title: "Avg Order Value",
      value: averageOrderValue,
      isCurrency: true,
      icon: TrendingUp,
      gradient: "from-[#c2410c] via-[#ea580c] to-[#f97316]",
      delta: formatDelta(averageOrderValue, prevPeriod?.aov),
      sub: "Revenue per completed order",
      sparklineData: sparklines.aov,
    },
  ];

  return (
    <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3.5">
      {stats.map((stat) => {
        const Icon = stat.icon;
        return (
          <div
            key={stat.id}
            className={`relative overflow-hidden rounded-2xl bg-gradient-to-br ${stat.gradient} p-4 sm:p-5 text-white shadow-md hover:shadow-lg transition-all duration-200`}
          >
            <div className="relative z-10">
              <div className="flex items-center gap-2 mb-2.5">
                <div className="p-1.5 bg-white/15 backdrop-blur-sm rounded-lg">
                  <Icon className="h-4 w-4 text-white" />
                </div>
                <span className="text-white/90 text-xs font-semibold tracking-wide">
                  {stat.title}
                </span>
              </div>

              <div className="flex flex-wrap items-end justify-between gap-2 mb-1">
                <span className="text-2xl sm:text-3xl font-extrabold tabular-nums leading-none">
                  {stat.isCurrency ? (
                    <CurrencyDisplay amount={stat.value} showTooltip={false} className="text-white" />
                  ) : (
                    stat.value.toLocaleString("en-IN")
                  )}
                </span>
                <span className="inline-flex items-center gap-1 px-2 py-0.5 bg-white/20 backdrop-blur-sm rounded-full text-[11px] font-semibold text-white whitespace-nowrap">
                  {stat.delta.hasData &&
                    (stat.delta.positive ? (
                      <TrendingUp className="h-3 w-3" />
                    ) : (
                      <TrendingDown className="h-3 w-3" />
                    ))}
                  {stat.delta.label}
                </span>
              </div>

              <p className="text-[11px] text-white/75 truncate">{stat.sub}</p>
            </div>

            <div className="absolute bottom-0 left-0 right-0 h-11 opacity-75 pointer-events-none">
              <MiniSparkline id={stat.id} data={stat.sparklineData} />
            </div>
          </div>
        );
      })}
    </div>
  );
};

export default StatCards;
