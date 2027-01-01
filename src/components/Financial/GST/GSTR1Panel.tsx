import React, { useState } from 'react';
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { CurrencyDisplay } from '@/components/ui/currency-display';
import { useToast } from '@/components/ui/use-toast';
import {
  FileJson,
  FileSpreadsheet,
  Building2,
  Users,
  ChevronDown,
  ChevronUp,
  AlertCircle,
  CheckCircle2,
  Copy,
} from 'lucide-react';
import {
  useGSTData,
  GSTReportPeriod,
  generateGSTR1JSON,
  isSingleFilingMonth,
} from '@/hooks/useGSTData';
import { format } from 'date-fns';

interface GSTR1PanelProps {
  period: GSTReportPeriod;
}

export const GSTR1Panel: React.FC<GSTR1PanelProps> = ({ period }) => {
  const { data, isLoading } = useGSTData(period);
  const { toast } = useToast();
  const [expandedB2B, setExpandedB2B] = useState<string | null>(null);

  const copyValue = async (text: string, label: string) => {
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

  const isSingleMonth = data
    ? isSingleFilingMonth(data.dateRange.start, data.dateRange.end)
    : true;

  const handleExportJSON = () => {
    if (!data) return;

    if (!isSingleFilingMonth(data.dateRange.start, data.dateRange.end)) {
      toast({
        title: 'Select a single month for GSTR-1 JSON',
        description: `GSTN portal JSON requires one filing month (fp). Switch from "${data.periodLabel}" to Current Month or Last Month.`,
        variant: 'destructive',
      });
      return;
    }

    const gstin = data.gstConfig.gstin || '';
    const periodStr = format(data.dateRange.start, 'MMyyyy');

    let gstr1Data;
    try {
      gstr1Data = generateGSTR1JSON(data, gstin, periodStr);
    } catch (err: any) {
      toast({
        title: 'Cannot export GSTR-1 JSON',
        description: err?.message || 'Selected period cannot be exported as a single GSTR-1 filing.',
        variant: 'destructive',
      });
      return;
    }

    const blob = new Blob([JSON.stringify(gstr1Data, null, 2)], {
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
        ? `Exported for ${gstin}`
        : 'Saved as draft — configure your GSTIN in GST Setup before portal upload.',
    });
  };

  const handleExportCSV = () => {
    if (!data) return;

    const b2bHeaders = [
      'Invoice No',
      'Date',
      'Customer',
      'GSTIN',
      'Place of Supply',
      'Taxable',
      'CGST',
      'SGST',
      'IGST',
      'Total',
    ];
    const b2bRows = data.b2bInvoices.map((inv) => [
      inv.invoiceNumber,
      inv.invoiceDate,
      inv.customerName,
      inv.customerGstin,
      inv.placeOfSupply,
      inv.taxableAmount.toFixed(2),
      inv.cgstAmount.toFixed(2),
      inv.sgstAmount.toFixed(2),
      inv.igstAmount.toFixed(2),
      inv.totalAmount.toFixed(2),
    ]);

    const csvContent = [
      b2bHeaders.join(','),
      ...b2bRows.map((row) => row.join(',')),
    ].join('\n');
    const blob = new Blob([csvContent], { type: 'text/csv' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = isSingleMonth
      ? `GSTR1_B2B_${format(data.dateRange.start, 'MMM_yyyy')}.csv`
      : `GSTR1_B2B_${format(data.dateRange.start, 'yyyy-MM-dd')}_to_${format(data.dateRange.end, 'yyyy-MM-dd')}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  };

  if (isLoading) {
    return (
      <div className="space-y-4 animate-pulse">
        <div className="h-24 bg-slate-200 dark:bg-slate-800 rounded-xl" />
        <div className="h-64 bg-slate-200 dark:bg-slate-800 rounded-xl" />
      </div>
    );
  }

  const b2bInvoices = data?.b2bInvoices || [];
  const b2cInvoices = data?.b2cInvoices || [];
  const totals = data?.totals || {
    b2bTaxable: 0,
    b2bTax: 0,
    b2cTaxable: 0,
    b2cTax: 0,
  };
  const placeOfSupply = data?.gstConfig.stateCode || '';

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3">
        <div className="flex items-center gap-3 min-w-0">
          <div className="p-2.5 bg-gradient-to-br from-[#0f2547] to-[#1e3a8a] rounded-xl shrink-0">
            <FileSpreadsheet className="h-5 w-5 text-white" />
          </div>
          <div className="min-w-0">
            <h3 className="text-lg sm:text-xl font-bold text-slate-900 dark:text-white">
              GSTR-1 — Outward Supplies
            </h3>
            <p className="text-xs sm:text-sm text-slate-500 dark:text-slate-400 truncate">
              {data?.periodLabel} · Place of supply: {placeOfSupply}
            </p>
          </div>
        </div>
        <div className="flex gap-2 shrink-0">
          <Button variant="outline" onClick={handleExportCSV} disabled={!data}>
            <FileSpreadsheet className="mr-1.5 h-4 w-4" />
            CSV
          </Button>
          <Button
            onClick={handleExportJSON}
            disabled={!data}
            className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold"
          >
            <FileJson className="mr-1.5 h-4 w-4" />
            Portal JSON
          </Button>
        </div>
      </div>

      {!isSingleMonth && data && (
        <div className="rounded-xl border border-amber-300 dark:border-amber-800 bg-amber-50 dark:bg-amber-950/30 p-3 flex items-start gap-2 text-xs text-amber-900 dark:text-amber-200">
          <AlertCircle className="h-4 w-4 text-amber-600 shrink-0 mt-0.5" />
          <span>
            <strong>Multi-month range ({data.periodLabel}):</strong> GSTN GSTR-1 portal JSON
            requires a single filing month (<code className="font-mono">fp</code>). Switch to{' '}
            <strong>Current Month</strong> or <strong>Last Month</strong> to export Portal JSON.
          </span>
        </div>
      )}

      {/* Portal Box Code Cards: Table 4A & Table 7 */}
      <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
        <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] shadow-sm">
          <CardContent className="p-4 flex items-start justify-between gap-3">
            <div className="min-w-0">
              <div className="flex items-center gap-2 flex-wrap mb-1">
                <Badge className="bg-[#1e3a8a] text-white whitespace-nowrap shrink-0">
                  Table 4A
                </Badge>
                <span className="text-xs font-bold text-slate-700 dark:text-slate-200">
                  B2B Invoices ({b2bInvoices.length})
                </span>
              </div>
              <div className="text-xl font-extrabold tabular-nums text-slate-900 dark:text-white">
                <CurrencyDisplay amount={totals.b2bTaxable} />
              </div>
              <p className="text-xs text-slate-500 dark:text-slate-400 tabular-nums mt-0.5">
                GST: <CurrencyDisplay amount={totals.b2bTax} />
              </p>
            </div>
            <Button
              type="button"
              variant="outline"
              size="sm"
              className="shrink-0 whitespace-nowrap"
              onClick={() =>
                copyValue(
                  `Table 4A (B2B) Count=${b2bInvoices.length}, Taxable=${totals.b2bTaxable.toFixed(2)}, Tax=${totals.b2bTax.toFixed(2)}`,
                  'Table 4A'
                )
              }
            >
              <Copy className="h-3.5 w-3.5 mr-1" />
              Copy
            </Button>
          </CardContent>
        </Card>

        <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#ea580c] shadow-sm">
          <CardContent className="p-4 flex items-start justify-between gap-3">
            <div className="min-w-0">
              <div className="flex items-center gap-2 flex-wrap mb-1">
                <Badge className="bg-[#ea580c] text-white whitespace-nowrap shrink-0">
                  Table 7
                </Badge>
                <span className="text-xs font-bold text-slate-700 dark:text-slate-200">
                  B2CS / POS Walk-ins ({b2cInvoices.length})
                </span>
              </div>
              <div className="text-xl font-extrabold tabular-nums text-slate-900 dark:text-white">
                <CurrencyDisplay amount={totals.b2cTaxable} />
              </div>
              <p className="text-xs text-slate-500 dark:text-slate-400 tabular-nums mt-0.5">
                GST: <CurrencyDisplay amount={totals.b2cTax} />
              </p>
            </div>
            <Button
              type="button"
              variant="outline"
              size="sm"
              className="shrink-0 whitespace-nowrap"
              onClick={() =>
                copyValue(
                  `Table 7 (B2CS) POS=${placeOfSupply}, Count=${b2cInvoices.length}, Taxable=${totals.b2cTaxable.toFixed(2)}, Tax=${totals.b2cTax.toFixed(2)}`,
                  'Table 7'
                )
              }
            >
              <Copy className="h-3.5 w-3.5 mr-1" />
              Copy
            </Button>
          </CardContent>
        </Card>
      </div>

      {/* B2B and B2C Tabs */}
      <Tabs defaultValue="b2b">
        <TabsList className="grid w-full grid-cols-2">
          <TabsTrigger value="b2b" className="flex items-center gap-2 whitespace-nowrap">
            <Building2 className="h-4 w-4 shrink-0" />
            Table 4A · B2B ({b2bInvoices.length})
          </TabsTrigger>
          <TabsTrigger value="b2c" className="flex items-center gap-2 whitespace-nowrap">
            <Users className="h-4 w-4 shrink-0" />
            Table 7 · B2C ({b2cInvoices.length})
          </TabsTrigger>
        </TabsList>

        <TabsContent value="b2b" className="mt-4">
          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800">
            <CardHeader>
              <CardTitle className="text-base sm:text-lg flex items-center gap-2 flex-wrap">
                <span>B2B — Business to Business</span>
                <Badge variant="outline" className="whitespace-nowrap shrink-0">
                  Table 4A
                </Badge>
              </CardTitle>
              <CardDescription>Invoices with customer GSTIN</CardDescription>
            </CardHeader>
            <CardContent>
              {b2bInvoices.length > 0 ? (
                <div className="space-y-3">
                  {b2bInvoices.map((invoice) => (
                    <div
                      key={invoice.invoiceNumber}
                      className="border border-slate-200 dark:border-slate-700 rounded-xl overflow-hidden"
                    >
                      <div
                        className="flex flex-wrap items-center justify-between gap-3 p-3.5 cursor-pointer hover:bg-slate-50 dark:hover:bg-slate-800"
                        onClick={() =>
                          setExpandedB2B(
                            expandedB2B === invoice.invoiceNumber
                              ? null
                              : invoice.invoiceNumber
                          )
                        }
                      >
                        <div className="flex items-center gap-3 min-w-0">
                          <CheckCircle2 className="h-5 w-5 text-emerald-600 shrink-0" />
                          <div className="min-w-0">
                            <p className="font-semibold text-sm truncate">
                              {invoice.invoiceNumber}
                            </p>
                            <p className="text-xs text-slate-500 dark:text-slate-400 truncate">
                              {invoice.customerName}
                            </p>
                          </div>
                        </div>
                        <div className="flex items-center gap-3 shrink-0">
                          <Badge variant="outline" className="font-mono text-[11px]">
                            {invoice.customerGstin}
                          </Badge>
                          <div className="text-right tabular-nums">
                            <p className="font-bold text-sm">
                              <CurrencyDisplay amount={invoice.totalAmount} />
                            </p>
                            <p className="text-[11px] text-slate-500 dark:text-slate-400">
                              {invoice.invoiceDate}
                            </p>
                          </div>
                          {expandedB2B === invoice.invoiceNumber ? (
                            <ChevronUp className="h-4 w-4" />
                          ) : (
                            <ChevronDown className="h-4 w-4" />
                          )}
                        </div>
                      </div>

                      {expandedB2B === invoice.invoiceNumber && (
                        <div className="border-t border-slate-200 dark:border-slate-700 p-4 bg-slate-50 dark:bg-slate-800/60">
                          <div className="grid grid-cols-2 sm:grid-cols-4 gap-3 mb-4 text-xs">
                            <div>
                              <span className="text-slate-500 dark:text-slate-400">
                                Place of Supply
                              </span>
                              <p className="font-semibold">{invoice.placeOfSupply}</p>
                            </div>
                            <div>
                              <span className="text-slate-500 dark:text-slate-400">CGST</span>
                              <p className="font-semibold tabular-nums">
                                <CurrencyDisplay amount={invoice.cgstAmount} />
                              </p>
                            </div>
                            <div>
                              <span className="text-slate-500 dark:text-slate-400">SGST</span>
                              <p className="font-semibold tabular-nums">
                                <CurrencyDisplay amount={invoice.sgstAmount} />
                              </p>
                            </div>
                            <div>
                              <span className="text-slate-500 dark:text-slate-400">IGST</span>
                              <p className="font-semibold tabular-nums">
                                <CurrencyDisplay amount={invoice.igstAmount} />
                              </p>
                            </div>
                          </div>

                          <div className="overflow-x-auto">
                            <table className="w-full text-xs">
                              <thead>
                                <tr className="border-b border-slate-200 dark:border-slate-700">
                                  <th className="text-left py-2">Description</th>
                                  <th className="text-left py-2">HSN</th>
                                  <th className="text-right py-2">Qty</th>
                                  <th className="text-right py-2">Rate</th>
                                  <th className="text-right py-2">Tax %</th>
                                  <th className="text-right py-2">Tax</th>
                                </tr>
                              </thead>
                              <tbody className="tabular-nums">
                                {invoice.lineItems.map((item, idx) => (
                                  <tr
                                    key={idx}
                                    className="border-b border-slate-200 dark:border-slate-700"
                                  >
                                    <td className="py-2">{item.description}</td>
                                    <td className="py-2 font-mono">{item.hsnCode}</td>
                                    <td className="text-right py-2">{item.quantity}</td>
                                    <td className="text-right py-2">
                                      <CurrencyDisplay amount={item.unitPrice} />
                                    </td>
                                    <td className="text-right py-2">{item.taxRate}%</td>
                                    <td className="text-right py-2">
                                      <CurrencyDisplay
                                        amount={item.cgst + item.sgst + item.igst}
                                      />
                                    </td>
                                  </tr>
                                ))}
                              </tbody>
                            </table>
                          </div>
                        </div>
                      )}
                    </div>
                  ))}
                </div>
              ) : (
                <div className="text-center py-8 text-slate-500 dark:text-slate-400">
                  <AlertCircle className="h-10 w-10 mx-auto mb-3 opacity-50" />
                  <p className="font-medium">No B2B invoices found for this period</p>
                  <p className="text-xs mt-1">
                    B2B invoices require a valid 15-character customer GSTIN
                  </p>
                </div>
              )}
            </CardContent>
          </Card>
        </TabsContent>

        <TabsContent value="b2c" className="mt-4">
          <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800">
            <CardHeader>
              <CardTitle className="text-base sm:text-lg flex items-center gap-2 flex-wrap">
                <span>B2CS — Walk-in POS &amp; B2C Invoices</span>
                <Badge variant="outline" className="whitespace-nowrap shrink-0">
                  Table 7
                </Badge>
              </CardTitle>
              <CardDescription>
                Combines completed POS/QuickServe bills + B2C manual invoices
              </CardDescription>
            </CardHeader>
            <CardContent>
              {b2cInvoices.length > 0 ? (
                <div className="overflow-x-auto">
                  <table className="w-full text-xs sm:text-sm">
                    <thead>
                      <tr className="border-b border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800">
                        <th className="text-left py-2.5 px-3 whitespace-nowrap">Ref #</th>
                        <th className="text-left py-2.5 px-3 whitespace-nowrap">Source</th>
                        <th className="text-left py-2.5 px-3 whitespace-nowrap">Date</th>
                        <th className="text-left py-2.5 px-3 whitespace-nowrap">
                          Place of Supply
                        </th>
                        <th className="text-right py-2.5 px-3 whitespace-nowrap">
                          Taxable
                        </th>
                        <th className="text-right py-2.5 px-3 whitespace-nowrap">CGST</th>
                        <th className="text-right py-2.5 px-3 whitespace-nowrap">SGST</th>
                        <th className="text-right py-2.5 px-3 whitespace-nowrap">Total</th>
                      </tr>
                    </thead>
                    <tbody className="tabular-nums">
                      {b2cInvoices.map((invoice) => (
                        <tr
                          key={`${invoice.source || 'INV'}-${invoice.invoiceNumber}`}
                          className="border-b border-slate-200 dark:border-slate-800 hover:bg-slate-50 dark:hover:bg-slate-800/50"
                        >
                          <td className="py-2.5 px-3 font-medium whitespace-nowrap">
                            {invoice.invoiceNumber}
                          </td>
                          <td className="py-2.5 px-3">
                            <Badge
                              variant="outline"
                              className={`text-[10px] whitespace-nowrap shrink-0 ${
                                invoice.source === 'POS'
                                  ? 'bg-blue-50 dark:bg-blue-950/40 text-[#1e3a8a] dark:text-blue-300 border-blue-200 dark:border-blue-800'
                                  : 'bg-orange-50 dark:bg-orange-950/40 text-[#ea580c] dark:text-orange-300 border-orange-200 dark:border-orange-800'
                              }`}
                            >
                              {invoice.source === 'POS' ? 'POS' : 'Invoice'}
                            </Badge>
                          </td>
                          <td className="py-2.5 px-3 whitespace-nowrap">
                            {invoice.invoiceDate}
                          </td>
                          <td className="py-2.5 px-3 whitespace-nowrap">
                            {invoice.placeOfSupply}
                          </td>
                          <td className="text-right py-2.5 px-3 whitespace-nowrap">
                            <CurrencyDisplay amount={invoice.taxableAmount} />
                          </td>
                          <td className="text-right py-2.5 px-3 whitespace-nowrap">
                            <CurrencyDisplay amount={invoice.cgstAmount} />
                          </td>
                          <td className="text-right py-2.5 px-3 whitespace-nowrap">
                            <CurrencyDisplay amount={invoice.sgstAmount} />
                          </td>
                          <td className="text-right py-2.5 px-3 font-semibold whitespace-nowrap">
                            <CurrencyDisplay amount={invoice.totalAmount} />
                          </td>
                        </tr>
                      ))}
                    </tbody>
                    <tfoot>
                      <tr className="bg-slate-100 dark:bg-slate-800 font-bold tabular-nums">
                        <td colSpan={4} className="py-3 px-3">
                          Total
                        </td>
                        <td className="text-right py-3 px-3 whitespace-nowrap">
                          <CurrencyDisplay amount={totals.b2cTaxable} />
                        </td>
                        <td className="text-right py-3 px-3 whitespace-nowrap">
                          <CurrencyDisplay
                            amount={b2cInvoices.reduce((s, i) => s + i.cgstAmount, 0)}
                          />
                        </td>
                        <td className="text-right py-3 px-3 whitespace-nowrap">
                          <CurrencyDisplay
                            amount={b2cInvoices.reduce((s, i) => s + i.sgstAmount, 0)}
                          />
                        </td>
                        <td className="text-right py-3 px-3 whitespace-nowrap">
                          <CurrencyDisplay
                            amount={b2cInvoices.reduce((s, i) => s + i.totalAmount, 0)}
                          />
                        </td>
                      </tr>
                    </tfoot>
                  </table>
                </div>
              ) : (
                <div className="text-center py-8 text-slate-500 dark:text-slate-400">
                  <AlertCircle className="h-10 w-10 mx-auto mb-3 opacity-50" />
                  <p>No B2C sales or invoices found for this period</p>
                </div>
              )}
            </CardContent>
          </Card>
        </TabsContent>
      </Tabs>
    </div>
  );
};

export default GSTR1Panel;
