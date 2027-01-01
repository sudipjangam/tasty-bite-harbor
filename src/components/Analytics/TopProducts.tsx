import {
  Card,
  CardContent,
  CardHeader,
  CardTitle,
  CardDescription,
} from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import {
  CheckCircle2,
  AlertCircle,
  ShoppingCart,
  TrendingUp,
  TrendingDown,
  Minus,
} from "lucide-react";
import { useCurrencyContext } from "@/contexts/CurrencyContext";

export interface ProductData {
  name: string;
  category?: string;
  orders: number;
  revenue: number;
  profit_margin: number | null;
  in_stock: boolean;
  trend: "up" | "down" | "stable";
}

interface TopProductsProps {
  data: ProductData[];
}

const RANK_BG = [
  "bg-[#ea580c]",
  "bg-[#1e3a8a]",
  "bg-[#059669]",
];

const TopProducts = ({ data }: TopProductsProps) => {
  const { symbol: currencySymbol } = useCurrencyContext();
  const maxRevenue = Math.max(...data.map((d) => d.revenue), 1);

  const getTrendBadge = (trend: "up" | "down" | "stable") => {
    switch (trend) {
      case "up":
        return (
          <Badge className="bg-emerald-500/15 text-emerald-700 dark:text-emerald-400 border-0 text-[10px] px-1.5 py-0 gap-0.5">
            <TrendingUp className="h-2.5 w-2.5" /> Rising
          </Badge>
        );
      case "down":
        return (
          <Badge className="bg-rose-500/15 text-rose-700 dark:text-rose-400 border-0 text-[10px] px-1.5 py-0 gap-0.5">
            <TrendingDown className="h-2.5 w-2.5" /> Soft
          </Badge>
        );
      default:
        return (
          <Badge className="bg-slate-500/15 text-slate-600 dark:text-slate-300 border-0 text-[10px] px-1.5 py-0 gap-0.5">
            <Minus className="h-2.5 w-2.5" /> Steady
          </Badge>
        );
    }
  };

  return (
    <Card className="shadow-sm border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 rounded-2xl h-full flex flex-col">
      <CardHeader className="pb-2 flex-shrink-0">
        <div className="flex items-center justify-between gap-2">
          <div>
            <CardTitle className="text-base font-extrabold text-[#0f2547] dark:text-white">
              Top Selling Items
            </CardTitle>
            <CardDescription className="text-xs">
              Ranked by actual completed revenue
            </CardDescription>
          </div>
          <div className="p-2 bg-gradient-to-br from-[#0f2547] to-[#1e3a8a] rounded-xl shadow-sm">
            <ShoppingCart className="h-4 w-4 text-white" />
          </div>
        </div>
      </CardHeader>
      <CardContent className="flex-1 overflow-hidden">
        {data.length === 0 ? (
          <div className="h-48 flex items-center justify-center rounded-xl border border-dashed border-slate-200 dark:border-slate-700 text-xs text-slate-500">
            No completed item sales in this period yet.
          </div>
        ) : (
          <div className="h-full max-h-[340px] overflow-y-auto space-y-2 pr-1">
            {data.slice(0, 10).map((item, index) => (
              <div
                key={`${item.name}-${index}`}
                className="p-3 rounded-xl bg-slate-50 dark:bg-slate-800/60 border border-slate-200/80 dark:border-slate-700/70 transition-colors"
              >
                <div className="flex items-center justify-between gap-2">
                  <div className="flex items-center gap-2.5 min-w-0 flex-1">
                    <div
                      className={`w-6 h-6 rounded-lg flex items-center justify-center text-white font-extrabold text-xs shrink-0 ${
                        index < 3 ? RANK_BG[index] : "bg-slate-400 dark:bg-slate-600"
                      }`}
                    >
                      {index + 1}
                    </div>
                    <div className="min-w-0 flex-1">
                      <p className="font-bold text-xs sm:text-sm text-slate-900 dark:text-white truncate">
                        {item.name}
                      </p>
                      <div className="flex items-center gap-1.5 text-[11px] text-slate-500 dark:text-slate-400">
                        <span>{item.orders} sold</span>
                        {item.category && (
                          <>
                            <span>&bull;</span>
                            <span className="truncate">{item.category}</span>
                          </>
                        )}
                        {item.profit_margin != null && (
                          <>
                            <span>&bull;</span>
                            <span>{item.profit_margin}% margin</span>
                          </>
                        )}
                        {item.in_stock ? (
                          <CheckCircle2 className="h-3 w-3 text-emerald-500 shrink-0" />
                        ) : (
                          <AlertCircle className="h-3 w-3 text-amber-500 shrink-0" />
                        )}
                      </div>
                    </div>
                  </div>
                  <div className="text-right shrink-0">
                    <p className="font-extrabold text-xs sm:text-sm text-[#0f2547] dark:text-white tabular-nums">
                      {currencySymbol}
                      {Math.round(item.revenue).toLocaleString("en-IN")}
                    </p>
                    <div className="mt-0.5 flex justify-end">
                      {getTrendBadge(item.trend)}
                    </div>
                  </div>
                </div>
                <div className="mt-2 h-1.5 bg-slate-200 dark:bg-slate-700 rounded-full overflow-hidden">
                  <div
                    className={`h-full rounded-full ${
                      index === 0 ? "bg-[#ea580c]" : index === 1 ? "bg-[#1e3a8a]" : "bg-[#059669]"
                    }`}
                    style={{ width: `${Math.min(100, (item.revenue / maxRevenue) * 100)}%` }}
                  />
                </div>
              </div>
            ))}
          </div>
        )}
      </CardContent>
    </Card>
  );
};

export default TopProducts;
