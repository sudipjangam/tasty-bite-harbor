import React, { useEffect, useState } from 'react';
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { CurrencyDisplay } from '@/components/ui/currency-display';
import { useToast } from '@/components/ui/use-toast';
import {
  TrendingUp,
  TrendingDown,
  Calculator,
  FileText,
  Calendar,
  CheckCircle2,
  Clock,
  AlertCircle,
  Copy,
  Download,
  ArrowRight,
  Info,
  ShieldCheck,
  Check,
} from 'lucide-react';
import {
  useGSTData,
  getFilingDueDates,
  generateGSTR1JSON,
  isSingleFilingMonth,
  GSTReportPeriod,
} from '@/hooks/useGSTData';
import { format } from 'date-fns';

interface GSTDashboardProps {
  period: GSTReportPeriod;
  mode?: 'overview' | 'helper';
  onOpenSetup?: () => void;
  onNavigateTab?: (tab: string) => void;
}

const SLAB_META: Record<
  string,
  { label: string; cardCls: string; titleCls: string; taxCls: string }
> = {
  exempt: {
    label: '0% Exempt',
    cardCls:
      'border-slate-200 dark:border-slate-700 bg-slate-50/80 dark:bg-slate-800/50',
    titleCls: 'text-slate-700 dark:text-slate-200',
    taxCls: 'text-slate-700 dark:text-slate-200',
  },
  gst5: {
    label: '5%',
    cardCls:
      'border-emerald-200 dark:border-emerald-800 bg-emerald-50/70 dark:bg-emerald-950/30',
    titleCls: 'text-emerald-700 dark:text-emerald-300',
    taxCls: 'text-emerald-700 dark:text-emerald-300',
  },
  gst12: {
    label: '12%',
    cardCls:
      'border-blue-200 dark:border-blue-800 bg-blue-50/70 dark:bg-blue-950/30',
    titleCls: 'text-blue-700 dark:text-blue-300',
    taxCls: 'text-blue-700 dark:text-blue-300',
  },
  gst18: {
    label: '18%',
    cardCls:
      'border-indigo-200 dark:border-indigo-800 bg-indigo-50/70 dark:bg-indigo-950/30',
    titleCls: 'text-[#1e3a8a] dark:text-indigo-300',
    taxCls: 'text-[#1e3a8a] dark:text-indigo-300',
  },
  gst28: {
    label: '28%',
    cardCls:
      'border-orange-200 dark:border-orange-800 bg-orange-50/70 dark:bg-orange-950/30',
    titleCls: 'text-orange-700 dark:text-orange-300',
    taxCls: 'text-orange-700 dark:text-orange-300',
  },
};

const fmtINR = (val: number) => '₹' + Math.round(val).toLocaleString('en-IN');

export const GSTDashboard: React.FC<GSTDashboardProps> = ({
  period,
  mode = 'overview',
  onOpenSetup,
  onNavigateTab,
}) => {
  const { data: gstData, isLoading, refetch } = useGSTData(period);
  const { toast } = useToast();
  const filingDates = getFilingDueDates();

  const [showEmptySlabs, setShowEmptySlabs] = useState(false);
  const [thresholdOverride, setThresholdOverride] = useState<number | null>(null);
  const [checklist, setChecklist] = useState({
    sales: true,
    purchases: false,
    review: false,
    export: false,
  });
  const [compChecklist, setCompChecklist] = useState({
    sales: true,
    copy: false,
    pay: false,
  });

  useEffect(() => {
    setThresholdOverride(null);
  }, [gstData?.thresholdLimit]);

  const copyText = async (text: string, label: string) => {
    try {
      if (!navigator.clipboard?.writeText) {
        throw new Error('Clipboard API unavailable');
      }
      await navigator.clipboard.writeText(text);
      toast({ title: `Copied ${label}`, description: 'Ready to paste on gst.gov.in' });
    } catch {
      toast({
        title: `Could not copy ${label}`,
        description: 'Clipboard access failed. Please copy the value manually.',
        variant: 'destructive',
      });
    }
  };

  const handleExportGSTR1Json = () => {
    if (!gstData) return;
    if (!isSingleFilingMonth(gstData.dateRange.start, gstData.dateRange.end)) {
      toast({
        title: 'Select a single month for GSTR-1 JSON',
        description: `GSTN portal JSON requires one filing month (fp). Switch from "${gstData.periodLabel}" to Current Month or Last Month.`,
        variant: 'destructive',
      });
      return;
    }
    const gstin = gstData.gstConfig.gstin || '';
    const periodStr = format(gstData.dateRange.start, 'MMyyyy');
    let json;
    try {
      json = generateGSTR1JSON(gstData, gstin, periodStr);
    } catch (err: any) {
      toast({
        title: 'Cannot export GSTR-1 JSON',
        description: err?.message || 'Selected period cannot be exported as a single GSTR-1 filing.',
        variant: 'destructive',
      });
      return;
    }
    const blob = new Blob([JSON.stringify(json, null, 2)], {
      type: 'application/json',
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = `GSTR1_${gstin || 'DRAFT'}_${periodStr}.json`;
    a.click();
    URL.revokeObjectURL(url);
    toast({
      title: 'GSTR-1 JSON downloaded',
      description: gstin
        ? `Ready to upload for ${gstin}`
        : 'Saved as draft — add your GSTIN in GST Setup before portal upload.',
    });
  };

  if (isLoading) {
    return (
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3 animate-pulse">
        {[...Array(4)].map((_, i) => (
          <div
            key={i}
            className="h-28 bg-slate-200 dark:bg-slate-800 rounded-2xl"
          />
        ))}
      </div>
    );
  }

  if (!gstData) {
    return null;
  }

  const regType = gstData.gstConfig.registrationType;

  // =========================================================
  // 1. NON-GST CAFE VIEW
  // =========================================================
  if (regType === 'none') {
    const activeThreshold = thresholdOverride ?? gstData.thresholdLimit;
    const fySales = gstData.fyTurnover;
    const pct = Math.min(100, activeThreshold > 0 ? (fySales / activeThreshold) * 100 : 0);
    const remaining = Math.max(0, activeThreshold - fySales);
    const nearLimit = pct >= 85;

    return (
      <div className="space-y-4 sm:space-y-5">
        {/* Friendly Hero Banner */}
        <div className="relative overflow-hidden rounded-2xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] p-4 sm:p-6 text-white shadow-sm">
          <div className="h-1 absolute top-0 left-0 right-0 bg-[#f97316]" />
          <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
            <div className="space-y-1.5 min-w-0">
              <div className="flex items-center gap-2 flex-wrap">
                <span className="inline-flex items-center gap-1 px-2.5 py-0.5 rounded-full text-xs font-semibold whitespace-nowrap bg-emerald-400/20 text-emerald-100 border border-emerald-300/40">
                  <ShieldCheck className="h-3.5 w-3.5" />
                  Non-GST Cafe Mode
                </span>
                <span className="text-xs text-blue-100">
                  No GST returns required
                </span>
              </div>
              <h3 className="text-lg sm:text-xl font-bold">
                You do not need to file GST yet
              </h3>
              <p className="text-xs sm:text-sm text-blue-100 max-w-2xl">
                POS, QuickServe &amp; Mobile bills print cleanly as a{' '}
                <strong className="text-white">Bill of Supply</strong> with{' '}
                <strong className="text-white">₹0 tax</strong>. We track your yearly
                sales so you know early if you approach the registration threshold.
              </p>
            </div>
            <Button
              type="button"
              onClick={onOpenSetup}
              className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold whitespace-nowrap shrink-0 self-start sm:self-center shadow"
            >
              Got a GSTIN? Set up GST
              <ArrowRight className="h-4 w-4 ml-1.5" />
            </Button>
          </div>
        </div>

        {/* FY Threshold Meter */}
        {gstData.fyDataIncomplete && (
          <div className="rounded-xl border border-amber-300 dark:border-amber-800 bg-amber-50 dark:bg-amber-950/30 p-3 flex flex-col sm:flex-row sm:items-center justify-between gap-2.5 text-xs text-amber-900 dark:text-amber-200">
            <div className="flex items-start gap-2">
              <AlertCircle className="h-4 w-4 text-amber-600 shrink-0 mt-0.5" />
              <span>
                <strong>Incomplete FY data:</strong> Some financial year orders or invoices failed
                to load ({gstData.fyDataErrors.join('; ') || 'query error'}). Turnover and limit
                percentage may be understated.
              </span>
            </div>
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() => refetch()}
              className="shrink-0 whitespace-nowrap border-amber-300 dark:border-amber-700"
            >
              Retry
            </Button>
          </div>
        )}
        <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 shadow-sm">
          <CardContent className="p-4 sm:p-5 space-y-3">
            <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-2">
              <div>
                <h4 className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                  {gstData.fyLabel} Registration Threshold Tracker
                </h4>
                <p className="text-xs text-slate-500 dark:text-slate-400">
                  Based on completed POS, QuickServe &amp; unlinked invoices ({gstData.gstConfig.stateCode})
                </p>
              </div>
              <div className="inline-flex rounded-xl border border-slate-200 dark:border-slate-700 p-0.5 bg-slate-50 dark:bg-slate-800 self-start shrink-0">
                <button
                  type="button"
                  onClick={() => setThresholdOverride(2000000)}
                  className={`px-2.5 py-1 rounded-lg text-xs font-semibold whitespace-nowrap transition ${
                    activeThreshold === 2000000
                      ? 'bg-[#1e3a8a] text-white'
                      : 'text-slate-600 dark:text-slate-400'
                  }`}
                >
                  ₹20L (Standard)
                </button>
                <button
                  type="button"
                  onClick={() => setThresholdOverride(1000000)}
                  className={`px-2.5 py-1 rounded-lg text-xs font-semibold whitespace-nowrap transition ${
                    activeThreshold === 1000000
                      ? 'bg-[#1e3a8a] text-white'
                      : 'text-slate-600 dark:text-slate-400'
                  }`}
                >
                  ₹10L (Special States)
                </button>
              </div>
            </div>

            <div className="flex items-end justify-between gap-2 flex-wrap">
              <div className="text-xl sm:text-2xl font-extrabold tabular-nums text-slate-900 dark:text-white">
                <CurrencyDisplay amount={fySales} />{' '}
                <span className="text-xs font-medium text-slate-500 dark:text-slate-400">
                  of <CurrencyDisplay amount={activeThreshold} />
                </span>
              </div>
              <Badge
                variant="outline"
                className={`whitespace-nowrap shrink-0 font-bold ${
                  nearLimit
                    ? 'bg-orange-50 dark:bg-orange-950/40 text-orange-700 dark:text-orange-300 border-orange-200 dark:border-orange-800'
                    : 'bg-emerald-50 dark:bg-emerald-950/40 text-emerald-700 dark:text-emerald-300 border-emerald-200 dark:border-emerald-800'
                }`}
              >
                {gstData.fyDataIncomplete ? 'Incomplete data' : `${pct.toFixed(1)}% used`}
              </Badge>
            </div>

            <div className="w-full h-3 rounded-full overflow-hidden bg-slate-100 dark:bg-slate-800 border border-slate-200 dark:border-slate-700">
              <div
                className={`h-full rounded-full transition-all duration-500 ${
                  nearLimit
                    ? 'bg-gradient-to-r from-[#f97316] to-[#ea580c]'
                    : 'bg-gradient-to-r from-[#1e3a8a] to-emerald-500'
                }`}
                style={{ width: `${pct}%` }}
              />
            </div>

            <p className="text-xs text-slate-600 dark:text-slate-400">
              {gstData.fyDataIncomplete ? (
                <>
                  <strong className="text-amber-700 dark:text-amber-300">
                    Threshold estimate incomplete
                  </strong>{' '}
                  — retry loading financial year records above before relying on remaining limit.
                </>
              ) : remaining > 0 ? (
                <>
                  <strong className="text-slate-900 dark:text-white tabular-nums">
                    {fmtINR(remaining)} left
                  </strong>{' '}
                  before reaching the annual GST registration limit. Note: Zomato/Swiggy
                  sales have separate rules — check with your CA if selling online.
                </>
              ) : (
                <>
                  <strong className="text-orange-600 dark:text-orange-400">
                    Limit crossed!
                  </strong>{' '}
                  Register for GST within 30 days to avoid penalties.
                </>
              )}
            </p>
          </CardContent>
        </Card>

        {/* 3 Clean KPI Cards */}
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] shadow-sm">
            <CardContent className="p-4">
              <p className="text-xs font-semibold text-[#1e3a8a] dark:text-blue-300">
                FY Sales (Non-GST)
              </p>
              <div className="text-xl font-extrabold tabular-nums text-slate-900 dark:text-white mt-1">
                <CurrencyDisplay amount={fySales} />
              </div>
              <p className="text-xs text-slate-500 dark:text-slate-400 mt-1">
                {gstData.fyLabel}
              </p>
            </CardContent>
          </Card>

          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-emerald-600 shadow-sm">
            <CardContent className="p-4">
              <p className="text-xs font-semibold text-emerald-700 dark:text-emerald-300">
                {gstData.periodLabel} Sales
              </p>
              <div className="text-xl font-extrabold tabular-nums text-slate-900 dark:text-white mt-1">
                <CurrencyDisplay amount={gstData.totals.totalTaxable} />
              </div>
              <p className="text-xs text-slate-500 dark:text-slate-400 mt-1">
                {gstData.totals.posCount} POS + {gstData.totals.invoiceCount} invoices
              </p>
            </CardContent>
          </Card>

          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#ea580c] shadow-sm">
            <CardContent className="p-4">
              <p className="text-xs font-semibold text-[#ea580c] dark:text-orange-400">
                Tax Charged to Customers
              </p>
              <div className="text-xl font-extrabold tabular-nums text-slate-900 dark:text-white mt-1">
                ₹0
              </div>
              <p className="text-xs text-slate-500 dark:text-slate-400 mt-1">
                Zero fake 5% default added
              </p>
            </CardContent>
          </Card>
        </div>

        {/* Plain English info */}
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 shadow-sm">
            <CardContent className="p-4 space-y-2.5">
              <h4 className="text-sm font-bold text-slate-900 dark:text-white">
                What&apos;s Active on Your Bills Right Now
              </h4>
              <ul className="space-y-2 text-xs text-slate-600 dark:text-slate-300">
                <li className="flex items-start gap-2">
                  <CheckCircle2 className="h-4 w-4 text-emerald-600 shrink-0 mt-0.5" />
                  <span>
                    POS, QuickServe &amp; Mobile bills charge <strong>₹0 GST</strong>
                  </span>
                </li>
                <li className="flex items-start gap-2">
                  <CheckCircle2 className="h-4 w-4 text-emerald-600 shrink-0 mt-0.5" />
                  <span>
                    Bills label clearly as <strong>&quot;Bill of Supply&quot;</strong>
                  </span>
                </li>
                <li className="flex items-start gap-2">
                  <CheckCircle2 className="h-4 w-4 text-emerald-600 shrink-0 mt-0.5" />
                  <span>
                    GSTR-1, GSTR-3B &amp; HSN screens stay hidden to prevent confusion
                  </span>
                </li>
              </ul>
            </CardContent>
          </Card>

          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 shadow-sm">
            <CardContent className="p-4 space-y-2.5">
              <h4 className="text-sm font-bold text-slate-900 dark:text-white">
                When You&apos;re Ready to Register for GST
              </h4>
              <ol className="space-y-2 text-xs text-slate-600 dark:text-slate-300 list-decimal list-inside">
                <li>
                  Keep ready: <strong>PAN, Aadhaar, FSSAI &amp; shop rent/electricity bill</strong>
                </li>
                <li>
                  Apply free on <strong>gst.gov.in</strong> (or via a local CA)
                </li>
                <li>
                  Open <strong>Setup</strong> above and switch to Composition 5% or Regular GST
                </li>
              </ol>
            </CardContent>
          </Card>
        </div>
      </div>
    );
  }

  // =========================================================
  // 2. COMPOSITION 5% (CMP-08) VIEW
  // =========================================================
  if (regType === 'composition') {
    const cmp = gstData.cmp08;
    const compDone = Object.values(compChecklist).filter(Boolean).length;
    const capLabel = cmp.fyCap === 7500000 ? '₹75L' : '₹1.5 Cr';
    const fmt2 = (n: number) => `₹${(Number.isFinite(n) ? n : 0).toFixed(2)}`;
    const cmpCopyText = `CMP-08 ${cmp.quarterLabel} | Turnover: ${fmt2(cmp.turnover)} | CGST (2.5%): ${fmt2(cmp.cgst)} | SGST (2.5%): ${fmt2(cmp.sgst)} | Total Payable: ${fmt2(cmp.total)}`;

    return (
      <div className="space-y-4 sm:space-y-5">
        {gstData.fyDataIncomplete && (
          <div className="rounded-xl border border-amber-300 dark:border-amber-800 bg-amber-50 dark:bg-amber-950/30 p-3 flex flex-col sm:flex-row sm:items-center justify-between gap-2.5 text-xs text-amber-900 dark:text-amber-200">
            <div className="flex items-start gap-2">
              <AlertCircle className="h-4 w-4 text-amber-600 shrink-0 mt-0.5" />
              <span>
                <strong>Incomplete FY / CMP-08 data:</strong> Some orders or invoices failed to
                load ({gstData.fyDataErrors.join('; ') || 'query error'}). Turnover, cap usage,
                and CMP-08 tax payable may be understated.
              </span>
            </div>
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() => refetch()}
              className="shrink-0 whitespace-nowrap border-amber-300 dark:border-amber-700"
            >
              Retry
            </Button>
          </div>
        )}
        {/* Hero */}
        <div className="relative overflow-hidden rounded-2xl bg-gradient-to-br from-[#0f2547] via-[#1e3a8a] to-[#1d4ed8] p-4 sm:p-6 text-white shadow-sm">
          <div className="h-1 absolute top-0 left-0 right-0 bg-amber-400" />
          <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4">
            <div className="space-y-1.5 min-w-0">
              <div className="flex items-center gap-2 flex-wrap">
                <span className="px-2.5 py-0.5 rounded-full text-xs font-semibold whitespace-nowrap bg-amber-400/20 text-amber-100 border border-amber-300/40">
                  Composition Scheme · 5% Flat
                </span>
                <span className="text-xs text-blue-100">Quarterly CMP-08</span>
              </div>
              <h3 className="text-lg sm:text-xl font-bold">
                Simple 5% Turnover Tax — No GSTR-1 or 3B
              </h3>
              <p className="text-xs sm:text-sm text-blue-100 max-w-2xl">
                Bills do <strong className="text-white">not</strong> charge GST to customers.
                Pay <strong className="text-white">5%</strong> of quarterly turnover
                (2.5% CGST + 2.5% SGST). Input Tax Credit is not allowed.
              </p>
            </div>
            <Button
              type="button"
              onClick={() => copyText(cmpCopyText, 'CMP-08 summary')}
              className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold whitespace-nowrap shrink-0 self-start sm:self-center shadow"
            >
              <Copy className="h-4 w-4 mr-1.5" />
              Copy CMP-08
            </Button>
          </div>
        </div>

        {/* 4 KPI Cards */}
        <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] shadow-sm">
            <CardContent className="p-3.5 sm:p-4">
              <p className="text-xs font-semibold text-[#1e3a8a] dark:text-blue-300 truncate">
                Quarter Turnover
              </p>
              <div className="text-lg sm:text-xl font-extrabold tabular-nums text-slate-900 dark:text-white mt-1 truncate">
                <CurrencyDisplay amount={cmp.turnover} />
              </div>
              <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5 truncate">
                {cmp.quarterLabel}
              </p>
            </CardContent>
          </Card>

          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#ea580c] shadow-sm">
            <CardContent className="p-3.5 sm:p-4">
              <p className="text-xs font-semibold text-[#ea580c] dark:text-orange-400 truncate">
                CMP-08 Due (5%)
              </p>
              <div className="text-lg sm:text-xl font-extrabold tabular-nums text-slate-900 dark:text-white mt-1 truncate">
                <CurrencyDisplay amount={cmp.total} />
              </div>
              <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5 tabular-nums truncate">
                C: {fmtINR(cmp.cgst)} · S: {fmtINR(cmp.sgst)}
              </p>
            </CardContent>
          </Card>

          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-emerald-600 shadow-sm">
            <CardContent className="p-3.5 sm:p-4">
              <p className="text-xs font-semibold text-emerald-700 dark:text-emerald-300 truncate">
                Next Due Date
              </p>
              <div className="text-lg sm:text-xl font-extrabold text-slate-900 dark:text-white mt-1 whitespace-nowrap">
                {format(cmp.dueDate, 'MMM dd, yyyy')}
              </div>
              <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5 whitespace-nowrap">
                {cmp.isOverdue ? 'Overdue' : `${cmp.daysRemaining} days left`}
              </p>
            </CardContent>
          </Card>

          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-amber-600 shadow-sm">
            <CardContent className="p-3.5 sm:p-4">
              <p className="text-xs font-semibold text-amber-700 dark:text-amber-300 truncate">
                FY vs {capLabel} Cap
              </p>
              <div className="text-lg sm:text-xl font-extrabold tabular-nums text-slate-900 dark:text-white mt-1">
                {gstData.fyDataIncomplete ? '—' : `${cmp.fyPercent.toFixed(1)}%`}
              </div>
              <p className="text-[11px] text-slate-500 dark:text-slate-400 mt-0.5 tabular-nums truncate">
                {fmtINR(gstData.fyTurnover)} used
              </p>
            </CardContent>
          </Card>
        </div>

        {/* 3-Step CMP-08 Helper */}
        <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 shadow-sm">
          <CardContent className="p-4 sm:p-5 space-y-3">
            <div className="flex items-center justify-between gap-2 flex-wrap">
              <div>
                <h4 className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                  CMP-08 Quarterly Filing Helper
                </h4>
                <p className="text-xs text-slate-500 dark:text-slate-400">
                  Follow 3 steps on gst.gov.in — takes under 5 minutes
                </p>
              </div>
              <Badge
                variant="outline"
                className="whitespace-nowrap shrink-0 bg-amber-50 dark:bg-amber-950/40 text-amber-700 dark:text-amber-300 border-amber-200 dark:border-amber-800 font-bold"
              >
                {compDone}/3 done
              </Badge>
            </div>

            <div className="space-y-2.5">
              {[
                {
                  key: 'sales' as const,
                  title: '1. Verify quarterly sales total',
                  desc: `Includes ${cmp.billCount} completed POS bills & unlinked invoices (${fmtINR(cmp.turnover)}).`,
                },
                {
                  key: 'copy' as const,
                  title: '2. Copy numbers into CMP-08 Table 3(1)',
                  desc: `Outward supplies: ${fmtINR(cmp.turnover)} · CGST (2.5%): ${fmtINR(cmp.cgst)} · SGST (2.5%): ${fmtINR(cmp.sgst)}.`,
                },
                {
                  key: 'pay' as const,
                  title: '3. Pay via UPI/NetBanking & submit annual GSTR-4',
                  desc: 'Annual GSTR-4 is due June 30 following the financial year (FY 2024–25 onward, Notification 12/2024). Separate from quarterly CMP-08 due dates.',
                },
              ].map((step) => {
                const checked = compChecklist[step.key];
                return (
                  <button
                    key={step.key}
                    type="button"
                    onClick={() =>
                      setCompChecklist((prev) => ({
                        ...prev,
                        [step.key]: !prev[step.key],
                      }))
                    }
                    className={`w-full text-left p-3 rounded-xl border flex items-start gap-3 transition ${
                      checked
                        ? 'bg-emerald-50/70 dark:bg-emerald-950/30 border-emerald-200 dark:border-emerald-800'
                        : 'bg-slate-50 dark:bg-slate-800/60 border-slate-200 dark:border-slate-700'
                    }`}
                  >
                    <span
                      className={`w-5 h-5 rounded-md flex items-center justify-center shrink-0 mt-0.5 border-2 ${
                        checked
                          ? 'bg-emerald-600 border-emerald-600 text-white'
                          : 'border-slate-400 dark:border-slate-500'
                      }`}
                    >
                      {checked && <Check className="h-3.5 w-3.5" />}
                    </span>
                    <div className="min-w-0">
                      <div className="text-xs sm:text-sm font-bold text-slate-900 dark:text-white">
                        {step.title}
                      </div>
                      <p className="text-xs text-slate-600 dark:text-slate-400 mt-0.5">
                        {step.desc}
                      </p>
                    </div>
                  </button>
                );
              })}
            </div>
          </CardContent>
        </Card>
      </div>
    );
  }

  // =========================================================
  // 3. REGULAR GST VIEW (Helper Tab OR Overview Tab)
  // =========================================================
  const totals = gstData.totals;
  const doneSteps = Object.values(checklist).filter(Boolean).length;
  const exemptTaxable = gstData.summary.exempt.taxableAmount || 0;
  const taxable31a = Math.max(
    0,
    Math.round((totals.totalTaxable - exemptTaxable + Number.EPSILON) * 100) / 100
  );
  const fmtNum2 = (n: number) => (Number.isFinite(n) ? n : 0).toFixed(2);
  const gstr3bCopy = `3.1(a) Taxable=${fmtNum2(taxable31a)}, CGST=${fmtNum2(totals.totalCGST)}, SGST=${fmtNum2(totals.totalSGST)}, IGST=${fmtNum2(totals.totalIGST)}, 3.1(c) Exempt=${fmtNum2(exemptTaxable)}, 4(A)(5) ITC=${fmtNum2(totals.eligibleItc)}, 6.1 Payable=${fmtNum2(totals.netPayable)}`;
  const isSingleMonth = isSingleFilingMonth(gstData.dateRange.start, gstData.dateRange.end);

  if (mode === 'helper') {
    return (
      <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 shadow-sm">
        <CardContent className="p-4 sm:p-6 space-y-4">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <h3 className="text-base sm:text-lg font-bold text-slate-900 dark:text-white">
                4-Step Guided GST Filing Helper · {gstData.periodLabel}
              </h3>
              <p className="text-xs text-slate-500 dark:text-slate-400">
                Check off each step and export directly for gst.gov.in or your CA.
              </p>
            </div>
            <Badge className="whitespace-nowrap shrink-0 bg-[#1e3a8a] text-white">
              {doneSteps}/4 Completed
            </Badge>
          </div>

          {!gstData.itcAllowed && (
            <div className="p-3 rounded-xl border border-amber-300 dark:border-amber-800 bg-amber-50 dark:bg-amber-950/30 text-xs flex items-start gap-2 text-amber-900 dark:text-amber-200">
              <Info className="h-4 w-4 text-amber-600 shrink-0 mt-0.5" />
              <span>
                <strong>5% Restaurant Rule:</strong> Charging{' '}
                <strong>{gstData.gstConfig.defaultGstRate}% GST</strong> does not allow
                claiming Input Tax Credit (ITC) on purchases under Notification 11/2017.
                Switch to 18% in Setup only if applicable (e.g. outdoor catering / specified premises).
              </span>
            </div>
          )}

          <div className="space-y-2.5">
            {[
              {
                key: 'sales' as const,
                title: 'Step 1 · Verify Sales & B2B Invoices',
                sub: `${totals.posCount} POS orders (${fmtINR(totals.posTaxable)} taxable) + ${totals.invoiceCount} manual invoices synced automatically.`,
                action: (
                  <button
                    type="button"
                    onClick={() => onNavigateTab?.('gstr1')}
                    className="text-xs font-semibold text-[#1e3a8a] dark:text-blue-300 underline whitespace-nowrap shrink-0"
                  >
                    View GSTR-1
                  </button>
                ),
              },
              {
                key: 'purchases' as const,
                title: 'Step 2 · Review Input Tax Credit (ITC)',
                sub: gstData.itcAllowed
                  ? 'Eligible under 18% slab — purchase GST tracking will reduce net cash payable.'
                  : 'ITC set to ₹0 under the 5% restaurant slab (purchases remain P&L expense).',
                action: (
                  <button
                    type="button"
                    onClick={() => onNavigateTab?.('itc')}
                    className="text-xs font-semibold text-[#1e3a8a] dark:text-blue-300 underline whitespace-nowrap shrink-0"
                  >
                    Check ITC
                  </button>
                ),
              },
              {
                key: 'review' as const,
                title: 'Step 3 · Copy GSTR-3B Portal Boxes',
                sub: `3.1(a) Taxable: ${fmtINR(taxable31a)}${exemptTaxable > 0 ? ` · 3.1(c) Exempt: ${fmtINR(exemptTaxable)}` : ''} · 6.1 Cash Payable: ${fmtINR(totals.netPayable)} (C: ${fmtINR(totals.totalCGST)} / S: ${fmtINR(totals.totalSGST)}).`,
                action: (
                  <button
                    type="button"
                    onClick={() => copyText(gstr3bCopy, 'GSTR-3B boxes')}
                    className="text-xs font-semibold text-[#ea580c] dark:text-orange-400 underline whitespace-nowrap shrink-0"
                  >
                    Copy Boxes
                  </button>
                ),
              },
              {
                key: 'export' as const,
                title: 'Step 4 · Download GSTR-1 Portal JSON',
                sub: isSingleMonth
                  ? 'GSTN v3.0.4 JSON containing B2B Table 4A, B2CS Table 7 & HSN Table 12.'
                  : `Switch period from "${gstData.periodLabel}" to Current Month or Last Month to export single-month GSTR-1 JSON.`,
                action: (
                  <Button
                    type="button"
                    size="sm"
                    onClick={handleExportGSTR1Json}
                    className="bg-gradient-to-r from-[#f97316] to-[#ea580c] text-white font-bold whitespace-nowrap shrink-0"
                  >
                    <Download className="h-3.5 w-3.5 mr-1" />
                    JSON
                  </Button>
                ),
              },
            ].map((step) => {
              const checked = checklist[step.key];
              return (
                <div
                  key={step.key}
                  className={`p-3.5 rounded-xl border flex flex-col sm:flex-row sm:items-center justify-between gap-3 ${
                    checked
                      ? 'bg-emerald-50/70 dark:bg-emerald-950/30 border-emerald-200 dark:border-emerald-800'
                      : 'bg-slate-50 dark:bg-slate-800/60 border-slate-200 dark:border-slate-700'
                  }`}
                >
                  <button
                    type="button"
                    onClick={() =>
                      setChecklist((prev) => ({
                        ...prev,
                        [step.key]: !prev[step.key],
                      }))
                    }
                    className="flex items-start gap-3 text-left flex-1 min-w-0"
                  >
                    <span
                      className={`w-5 h-5 rounded-md flex items-center justify-center shrink-0 mt-0.5 border-2 ${
                        checked
                          ? 'bg-emerald-600 border-emerald-600 text-white'
                          : 'border-slate-400 dark:border-slate-500'
                      }`}
                    >
                      {checked && <Check className="h-3.5 w-3.5" />}
                    </span>
                    <div className="min-w-0">
                      <div className="text-xs sm:text-sm font-bold text-slate-900 dark:text-white">
                        {step.title}
                      </div>
                      <p className="text-xs text-slate-600 dark:text-slate-400 mt-0.5">
                        {step.sub}
                      </p>
                    </div>
                  </button>
                  {step.action}
                </div>
              );
            })}
          </div>

          <div className="flex flex-wrap gap-2 pt-3 border-t border-slate-200 dark:border-slate-800">
            <Button
              type="button"
              onClick={handleExportGSTR1Json}
              className="bg-[#1e3a8a] hover:bg-[#1d4ed8] text-white font-semibold"
            >
              <Download className="h-4 w-4 mr-1.5" />
              Export GSTR-1 JSON
            </Button>
            <Button
              type="button"
              variant="outline"
              onClick={() => copyText(gstr3bCopy, 'GSTR-3B summary')}
            >
              <Copy className="h-4 w-4 mr-1.5" />
              Copy GSTR-3B Boxes
            </Button>
          </div>
        </CardContent>
      </Card>
    );
  }

  // Regular GST Overview
  const slabEntries = Object.entries(gstData.summary);
  const activeSlabs = slabEntries.filter(([, data]) => data.transactions > 0);
  const hiddenCount = slabEntries.length - activeSlabs.length;
  const visibleSlabs =
    showEmptySlabs || activeSlabs.length === 0 ? slabEntries : activeSlabs;

  return (
    <div className="space-y-4 sm:space-y-5">
      {/* Note if any regular orders had null tax_amount */}
      {totals.estimatedOrdersCount > 0 && (
        <div className="rounded-xl border border-blue-200 dark:border-blue-800 bg-blue-50/70 dark:bg-blue-950/30 p-3 flex items-start gap-2 text-xs text-[#1e3a8a] dark:text-blue-200">
          <Info className="h-4 w-4 shrink-0 mt-0.5" />
          <span>
            <strong>{totals.estimatedOrdersCount} POS orders</strong> had no stored{' '}
            <code className="font-mono">tax_amount</code> — calculated using your default{' '}
            <strong>
              {gstData.gstConfig.defaultGstRate}% (
              {gstData.gstConfig.pricesIncludeTax ? 'Inclusive' : 'Exclusive'})
            </strong>{' '}
            rate. Explicit <code className="font-mono">₹0</code> tax orders were kept exempt.
          </span>
        </div>
      )}

      {/* 4 KPI Cards — crisp 2x2 mobile, 4-col desktop */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-3">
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
            <p className="text-[11px] sm:text-xs text-slate-500 dark:text-slate-400 mt-0.5 truncate">
              {totals.posCount} POS + {totals.invoiceCount} inv
            </p>
          </CardContent>
        </Card>

        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-emerald-600 shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3.5 pt-3.5">
            <CardTitle className="text-xs font-semibold text-emerald-700 dark:text-emerald-300 truncate">
              Output GST
            </CardTitle>
            <TrendingUp className="h-4 w-4 text-emerald-600 dark:text-emerald-400 shrink-0" />
          </CardHeader>
          <CardContent className="px-3.5 pb-3.5">
            <div className="text-lg sm:text-2xl font-bold tabular-nums text-slate-900 dark:text-white truncate">
              <CurrencyDisplay amount={totals.totalTax} />
            </div>
            <div className="flex flex-wrap items-center gap-x-2 mt-0.5 text-[11px] text-slate-500 dark:text-slate-400 tabular-nums">
              <span>C: {fmtINR(totals.totalCGST)}</span>
              <span>S: {fmtINR(totals.totalSGST)}</span>
            </div>
          </CardContent>
        </Card>

        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1d4ed8] shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3.5 pt-3.5">
            <CardTitle className="text-xs font-semibold text-[#1d4ed8] dark:text-blue-300 truncate">
              Eligible ITC
            </CardTitle>
            <FileText className="h-4 w-4 text-[#1d4ed8] dark:text-blue-400 shrink-0" />
          </CardHeader>
          <CardContent className="px-3.5 pb-3.5">
            <div className="text-lg sm:text-2xl font-bold tabular-nums text-slate-900 dark:text-white truncate">
              <CurrencyDisplay amount={totals.eligibleItc} />
            </div>
            <p className="text-[11px] sm:text-xs text-slate-500 dark:text-slate-400 mt-0.5 truncate">
              {gstData.itcAllowed ? 'Eligible @ 18% slab' : 'N/A on 5% food rate'}
            </p>
          </CardContent>
        </Card>

        <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#ea580c] shadow-sm">
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-1 px-3.5 pt-3.5">
            <CardTitle className="text-xs font-semibold text-[#ea580c] dark:text-orange-400 truncate">
              Net Payable
            </CardTitle>
            <TrendingDown className="h-4 w-4 text-[#ea580c] dark:text-orange-400 shrink-0" />
          </CardHeader>
          <CardContent className="px-3.5 pb-3.5">
            <div className="text-lg sm:text-2xl font-bold tabular-nums text-[#ea580c] dark:text-orange-400 truncate">
              <CurrencyDisplay amount={totals.netPayable} />
            </div>
            <p className="text-[11px] sm:text-xs text-slate-500 dark:text-slate-400 mt-0.5 truncate">
              Eff. {totals.effectiveRate.toFixed(1)}% · after ITC
            </p>
          </CardContent>
        </Card>
      </div>

      {/* Deadlines Strip — zero badge wrapping */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
        {[
          { key: 'gstr1', label: 'GSTR-1', info: filingDates.gstr1, isAnnual: false },
          { key: 'gstr3b', label: 'GSTR-3B', info: filingDates.gstr3b, isAnnual: false },
          { key: 'gstr9', label: 'GSTR-9 (Annual)', info: filingDates.gstr9, isAnnual: true },
        ].map(({ key, label, info, isAnnual }) => {
          const borderCls = isAnnual
            ? 'border-l-[#1d4ed8] bg-blue-50/80 dark:bg-blue-950/30 border-slate-200 dark:border-slate-800'
            : info.isOverdue
              ? 'border-l-red-500 bg-red-50/80 dark:bg-red-950/30 border-red-200 dark:border-red-900'
              : info.daysRemaining <= 5
                ? 'border-l-amber-500 bg-amber-50/80 dark:bg-amber-950/30 border-amber-200 dark:border-amber-900'
                : 'border-l-emerald-600 bg-emerald-50/80 dark:bg-emerald-950/30 border-emerald-200 dark:border-emerald-900';

          const badgeCls = isAnnual
            ? 'bg-white dark:bg-slate-900 text-[#1e3a8a] dark:text-blue-300 border-blue-200 dark:border-blue-800'
            : info.isOverdue
              ? 'bg-red-600 text-white border-red-600'
              : info.daysRemaining <= 5
                ? 'bg-amber-500 text-white border-amber-500'
                : 'bg-white dark:bg-slate-900 text-emerald-700 dark:text-emerald-300 border-emerald-200 dark:border-emerald-800';

          return (
            <Card key={key} className={`border border-l-4 shadow-sm ${borderCls}`}>
              <CardContent className="p-3.5 sm:p-4">
                <div className="flex items-center justify-between gap-2">
                  <div className="min-w-0">
                    <div className="flex items-center gap-2 flex-nowrap">
                      <h4 className="font-bold text-sm text-slate-900 dark:text-white whitespace-nowrap">
                        {label}
                      </h4>
                      <Badge
                        variant="outline"
                        className={`text-[11px] font-semibold whitespace-nowrap shrink-0 px-2 py-0.5 ${badgeCls}`}
                      >
                        {info.isOverdue
                          ? 'Overdue'
                          : isAnnual
                            ? `${info.daysRemaining} days`
                            : `${info.daysRemaining} days left`}
                      </Badge>
                    </div>
                    <p className="text-xs text-slate-600 dark:text-slate-400 mt-1 whitespace-nowrap">
                      Due: {format(info.date, 'MMM dd, yyyy')}
                    </p>
                    <p className="text-[11px] text-slate-500 dark:text-slate-400 truncate">
                      Period: {info.period}
                    </p>
                  </div>
                  {isAnnual ? (
                    <Calendar className="h-7 w-7 text-[#1d4ed8] dark:text-blue-400 shrink-0" />
                  ) : info.isOverdue ? (
                    <AlertCircle className="h-7 w-7 text-red-500 shrink-0" />
                  ) : info.daysRemaining <= 5 ? (
                    <Clock className="h-7 w-7 text-amber-500 shrink-0" />
                  ) : (
                    <CheckCircle2 className="h-7 w-7 text-emerald-600 dark:text-emerald-400 shrink-0" />
                  )}
                </div>
              </CardContent>
            </Card>
          );
        })}
      </div>

      {/* Tax Collection by Rate — non-wrapping slab headers + empty slab toggle */}
      <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 shadow-sm">
        <CardHeader className="pb-3 px-4 pt-4">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div>
              <CardTitle className="flex items-center gap-2 text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                <Calculator className="h-4 w-4 text-[#1e3a8a] dark:text-blue-400 shrink-0" />
                Tax Collection by Rate
              </CardTitle>
              <p className="text-xs text-slate-500 dark:text-slate-400 mt-0.5">
                Combines POS/QuickServe orders + manual invoices ({gstData.gstConfig.stateCode})
              </p>
            </div>
            {hiddenCount > 0 && activeSlabs.length > 0 && (
              <button
                type="button"
                onClick={() => setShowEmptySlabs((prev) => !prev)}
                className="text-xs font-semibold px-2.5 py-1 rounded-lg border border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800 text-[#1e3a8a] dark:text-blue-300 whitespace-nowrap shrink-0 hover:bg-slate-100 dark:hover:bg-slate-700 transition"
              >
                {showEmptySlabs
                  ? 'Hide empty slabs'
                  : `Show empty slabs (${hiddenCount})`}
              </button>
            )}
          </div>
        </CardHeader>
        <CardContent className="px-4 pb-4">
          <div
            className={`grid grid-cols-1 sm:grid-cols-2 ${
              visibleSlabs.length >= 4 ? 'lg:grid-cols-5' : 'lg:grid-cols-3'
            } gap-3`}
          >
            {visibleSlabs.map(([key, data]) => {
              const meta = SLAB_META[key] || {
                label: key.toUpperCase(),
                cardCls:
                  'border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/50',
                titleCls: 'text-slate-700 dark:text-slate-200',
                taxCls: 'text-slate-700 dark:text-slate-200',
              };
              return (
                <div
                  key={key}
                  className={`p-3.5 rounded-xl border ${meta.cardCls}`}
                >
                  <div className="flex items-center justify-between gap-2 mb-2">
                    <span
                      className={`text-sm font-bold whitespace-nowrap ${meta.titleCls}`}
                    >
                      GST @ {meta.label}
                    </span>
                    <Badge
                      variant="outline"
                      className="text-[11px] whitespace-nowrap shrink-0 bg-white dark:bg-slate-900"
                    >
                      {data.transactions} txns
                    </Badge>
                  </div>
                  <div className="space-y-1 text-xs">
                    <div className="flex justify-between gap-2">
                      <span className="text-slate-500 dark:text-slate-400">
                        Taxable
                      </span>
                      <span className="font-semibold tabular-nums text-slate-900 dark:text-white">
                        <CurrencyDisplay amount={data.taxableAmount} />
                      </span>
                    </div>
                    <div className="flex justify-between gap-2">
                      <span className="text-slate-500 dark:text-slate-400">
                        Tax
                      </span>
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

      {/* Compact 4-Step Filing Helper Banner */}
      <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-l-4 border-l-[#ea580c] shadow-sm">
        <CardContent className="p-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
          <div className="min-w-0">
            <div className="flex items-center gap-2 flex-wrap">
              <h4 className="text-sm font-bold text-slate-900 dark:text-white">
                Ready to File {gstData.periodLabel} GST?
              </h4>
              <Badge
                variant="outline"
                className="whitespace-nowrap shrink-0 text-[11px] font-semibold bg-orange-50 dark:bg-orange-950/40 text-[#ea580c] dark:text-orange-300 border-orange-200 dark:border-orange-800"
              >
                {doneSteps}/4 steps done
              </Badge>
            </div>
            <p className="text-xs text-slate-500 dark:text-slate-400 mt-0.5">
              Use the 4-step checklist to export GSTR-1 JSON or copy exact GSTR-3B portal boxes.
            </p>
          </div>
          <div className="flex flex-wrap gap-2 shrink-0">
            <Button
              type="button"
              onClick={() => onNavigateTab?.('helper')}
              className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold whitespace-nowrap"
            >
              Open Filing Helper
              <ArrowRight className="h-4 w-4 ml-1" />
            </Button>
            <Button
              type="button"
              variant="outline"
              onClick={handleExportGSTR1Json}
              className="whitespace-nowrap"
            >
              GSTR-1 JSON
            </Button>
          </div>
        </CardContent>
      </Card>
    </div>
  );
};

export default GSTDashboard;
