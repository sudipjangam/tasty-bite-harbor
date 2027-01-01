import React from 'react';
import { Card, CardContent, CardHeader, CardTitle } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { CurrencyDisplay } from "@/components/ui/currency-display";
import { 
  TrendingUp, 
  TrendingDown, 
  Calculator, 
  FileText, 
  Calendar, 
  ArrowRight,
  CheckCircle2,
  Clock,
  AlertCircle
} from "lucide-react";
import { useGSTData, getFilingDueDates, GSTReportPeriod } from '@/hooks/useGSTData';
import { format } from 'date-fns';

interface GSTDashboardProps {
  period: GSTReportPeriod;
}

export const GSTDashboard: React.FC<GSTDashboardProps> = ({ period }) => {
  const { data: gstData, isLoading } = useGSTData(period);
  const filingDates = getFilingDueDates();

  if (isLoading) {
    return (
      <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4 animate-pulse">
        {[...Array(4)].map((_, i) => (
          <div key={i} className="h-32 bg-gray-200 dark:bg-gray-700 rounded-2xl" />
        ))}
      </div>
    );
  }

  const totals = gstData?.totals || {
    totalTaxable: 0,
    totalTax: 0,
    totalCGST: 0,
    totalSGST: 0,
    effectiveRate: 0
  };

  return (
    <div className="space-y-6">
      {/* Main Metrics — compact 2x2 grid on mobile */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
        {/* Total Taxable Value */}
        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3.5 pt-3.5">
            <CardTitle className="text-xs font-semibold text-[#1e3a8a] dark:text-blue-300 truncate">
              Taxable Value
            </CardTitle>
            <Calculator className="h-4 w-4 text-[#1e3a8a] dark:text-blue-400 shrink-0" />
          </CardHeader>
          <CardContent className="px-3.5 pb-3.5">
            <div className="text-lg sm:text-2xl font-bold tabular-nums text-slate-900 dark:text-white truncate">
              <CurrencyDisplay amount={totals.totalTaxable} />
            </div>
            <p className="text-xs text-muted-foreground mt-0.5 truncate">
              {gstData?.periodLabel || 'This Period'}
            </p>
          </CardContent>
        </Card>

        {/* Output Tax (GST Collected) */}
        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-emerald-600 shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3.5 pt-3.5">
            <CardTitle className="text-xs font-semibold text-emerald-700 dark:text-emerald-300 truncate">
              Output Tax
            </CardTitle>
            <TrendingUp className="h-4 w-4 text-emerald-600 dark:text-emerald-400 shrink-0" />
          </CardHeader>
          <CardContent className="px-3.5 pb-3.5">
            <div className="text-lg sm:text-2xl font-bold tabular-nums text-slate-900 dark:text-white truncate">
              <CurrencyDisplay amount={totals.totalTax} />
            </div>
            <div className="flex flex-wrap items-center gap-x-2 mt-0.5 text-[11px] text-muted-foreground tabular-nums">
              <span>C: <CurrencyDisplay amount={totals.totalCGST} /></span>
              <span>S: <CurrencyDisplay amount={totals.totalSGST} /></span>
            </div>
          </CardContent>
        </Card>

        {/* Effective Tax Rate */}
        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-blue-600 shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3.5 pt-3.5">
            <CardTitle className="text-xs font-semibold text-blue-700 dark:text-blue-300 truncate">
              Effective Rate
            </CardTitle>
            <FileText className="h-4 w-4 text-blue-600 dark:text-blue-400 shrink-0" />
          </CardHeader>
          <CardContent className="px-3.5 pb-3.5">
            <div className="text-lg sm:text-2xl font-bold tabular-nums text-slate-900 dark:text-white">
              {totals.effectiveRate.toFixed(2)}%
            </div>
            <p className="text-xs text-muted-foreground mt-0.5">
              Weighted avg
            </p>
          </CardContent>
        </Card>

        {/* Net Liability */}
        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-orange-500 shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3.5 pt-3.5">
            <CardTitle className="text-xs font-semibold text-orange-600 dark:text-orange-300 truncate">
              Net Liability
            </CardTitle>
            <TrendingDown className="h-4 w-4 text-orange-600 dark:text-orange-400 shrink-0" />
          </CardHeader>
          <CardContent className="px-3.5 pb-3.5">
            <div className="text-lg sm:text-2xl font-bold tabular-nums text-orange-600 dark:text-orange-400 truncate">
              <CurrencyDisplay amount={totals.totalTax} />
            </div>
            <p className="text-xs text-muted-foreground mt-0.5 truncate">
              Before ITC offset
            </p>
          </CardContent>
        </Card>
      </div>

      {/* Quick Filing Status */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-4">
        {/* GSTR-1 Status */}
        <Card className={`border-l-4 ${filingDates.gstr1.isOverdue ? 'border-l-red-500 bg-red-50 dark:bg-red-900/20' : filingDates.gstr1.daysRemaining <= 5 ? 'border-l-yellow-500 bg-yellow-50 dark:bg-yellow-900/20' : 'border-l-green-500 bg-green-50 dark:bg-green-900/20'}`}>
          <CardContent className="pt-4">
            <div className="flex items-center justify-between">
              <div>
                <div className="flex items-center gap-2">
                  <h3 className="font-semibold">GSTR-1</h3>
                  <Badge variant={filingDates.gstr1.isOverdue ? 'destructive' : 'secondary'}>
                    {filingDates.gstr1.isOverdue ? 'Overdue' : `${filingDates.gstr1.daysRemaining} days left`}
                  </Badge>
                </div>
                <p className="text-sm text-muted-foreground mt-1">
                  Due: {format(filingDates.gstr1.date, 'MMM dd, yyyy')}
                </p>
                <p className="text-xs text-muted-foreground">
                  Period: {filingDates.gstr1.period}
                </p>
              </div>
              {filingDates.gstr1.isOverdue ? (
                <AlertCircle className="h-8 w-8 text-red-500" />
              ) : filingDates.gstr1.daysRemaining <= 5 ? (
                <Clock className="h-8 w-8 text-yellow-500" />
              ) : (
                <CheckCircle2 className="h-8 w-8 text-green-500" />
              )}
            </div>
          </CardContent>
        </Card>

        {/* GSTR-3B Status */}
        <Card className={`border-l-4 ${filingDates.gstr3b.isOverdue ? 'border-l-red-500 bg-red-50 dark:bg-red-900/20' : filingDates.gstr3b.daysRemaining <= 5 ? 'border-l-yellow-500 bg-yellow-50 dark:bg-yellow-900/20' : 'border-l-green-500 bg-green-50 dark:bg-green-900/20'}`}>
          <CardContent className="pt-4">
            <div className="flex items-center justify-between">
              <div>
                <div className="flex items-center gap-2">
                  <h3 className="font-semibold">GSTR-3B</h3>
                  <Badge variant={filingDates.gstr3b.isOverdue ? 'destructive' : 'secondary'}>
                    {filingDates.gstr3b.isOverdue ? 'Overdue' : `${filingDates.gstr3b.daysRemaining} days left`}
                  </Badge>
                </div>
                <p className="text-sm text-muted-foreground mt-1">
                  Due: {format(filingDates.gstr3b.date, 'MMM dd, yyyy')}
                </p>
                <p className="text-xs text-muted-foreground">
                  Period: {filingDates.gstr3b.period}
                </p>
              </div>
              {filingDates.gstr3b.isOverdue ? (
                <AlertCircle className="h-8 w-8 text-red-500" />
              ) : filingDates.gstr3b.daysRemaining <= 5 ? (
                <Clock className="h-8 w-8 text-yellow-500" />
              ) : (
                <CheckCircle2 className="h-8 w-8 text-green-500" />
              )}
            </div>
          </CardContent>
        </Card>

        {/* GSTR-9 Status */}
        <Card className="border-l-4 border-l-blue-500 bg-blue-50 dark:bg-blue-900/20">
          <CardContent className="pt-4">
            <div className="flex items-center justify-between">
              <div>
                <div className="flex items-center gap-2">
                  <h3 className="font-semibold">GSTR-9 (Annual)</h3>
                  <Badge variant="outline">
                    {filingDates.gstr9.daysRemaining} days
                  </Badge>
                </div>
                <p className="text-sm text-muted-foreground mt-1">
                  Due: {format(filingDates.gstr9.date, 'MMM dd, yyyy')}
                </p>
                <p className="text-xs text-muted-foreground">
                  Period: {filingDates.gstr9.period}
                </p>
              </div>
              <Calendar className="h-8 w-8 text-blue-500" />
            </div>
          </CardContent>
        </Card>
      </div>

      {/* GST Breakdown by Rate */}
      <Card className="bg-white/50 dark:bg-gray-800/50 backdrop-blur-sm">
        <CardHeader>
          <CardTitle className="flex items-center gap-2">
            <Calculator className="h-5 w-5" />
            Tax Collection by Rate
          </CardTitle>
        </CardHeader>
        <CardContent>
          <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-5 gap-3">
            {Object.entries(gstData?.summary || {}).map(([key, data]) => {
              const SLAB_META: Record<
                string,
                { label: string; cardCls: string; titleCls: string; taxCls: string }
              > = {
                exempt: {
                  label: '0% Exempt',
                  cardCls: 'border-slate-200 dark:border-slate-700 bg-slate-50/70 dark:bg-slate-800/40',
                  titleCls: 'text-slate-700 dark:text-slate-200',
                  taxCls: 'text-slate-700 dark:text-slate-200',
                },
                gst5: {
                  label: '5%',
                  cardCls: 'border-emerald-200 dark:border-emerald-800 bg-emerald-50/70 dark:bg-emerald-950/30',
                  titleCls: 'text-emerald-700 dark:text-emerald-300',
                  taxCls: 'text-emerald-700 dark:text-emerald-300',
                },
                gst12: {
                  label: '12%',
                  cardCls: 'border-blue-200 dark:border-blue-800 bg-blue-50/70 dark:bg-blue-950/30',
                  titleCls: 'text-blue-700 dark:text-blue-300',
                  taxCls: 'text-blue-700 dark:text-blue-300',
                },
                gst18: {
                  label: '18%',
                  cardCls: 'border-indigo-200 dark:border-indigo-800 bg-indigo-50/70 dark:bg-indigo-950/30',
                  titleCls: 'text-[#1e3a8a] dark:text-indigo-300',
                  taxCls: 'text-[#1e3a8a] dark:text-indigo-300',
                },
                gst28: {
                  label: '28%',
                  cardCls: 'border-orange-200 dark:border-orange-800 bg-orange-50/70 dark:bg-orange-950/30',
                  titleCls: 'text-orange-700 dark:text-orange-300',
                  taxCls: 'text-orange-700 dark:text-orange-300',
                },
              };
              const meta = SLAB_META[key] || {
                label: key.toUpperCase(),
                cardCls: 'border-slate-200 dark:border-slate-700 bg-slate-50/70 dark:bg-slate-800/40',
                titleCls: 'text-slate-700 dark:text-slate-300',
                taxCls: 'text-slate-700 dark:text-slate-300',
              };

              return (
                <div key={key} className={`p-3.5 rounded-xl border ${meta.cardCls}`}>
                  <div className="flex items-center justify-between gap-2 mb-2">
                    <span className={`text-sm font-bold ${meta.titleCls}`}>
                      GST @ {meta.label}
                    </span>
                    <Badge variant="outline" className="text-[11px] shrink-0">
                      {data.transactions} txns
                    </Badge>
                  </div>
                  <div className="space-y-1 text-xs">
                    <div className="flex justify-between gap-2">
                      <span className="text-muted-foreground">Taxable</span>
                      <span className="font-medium tabular-nums">
                        <CurrencyDisplay amount={data.taxableAmount} />
                      </span>
                    </div>
                    <div className="flex justify-between gap-2">
                      <span className="text-muted-foreground">Tax</span>
                      <span className={`font-bold tabular-nums ${meta.taxCls}`}>
                        <CurrencyDisplay amount={data.taxAmount} />
                      </span>
                    </div>
                  </div>
                </div>
              );
            })}
          </div>
        </CardContent>
      </Card>
    </div>
  );
};

export default GSTDashboard;
