import React from 'react';
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { CurrencyDisplay } from '@/components/ui/currency-display';
import { Download, FileText, Info, CheckSquare, Copy } from 'lucide-react';
import { useGSTData, GSTReportPeriod } from '@/hooks/useGSTData';
import { useToast } from '@/components/ui/use-toast';

interface GSTR3BPanelProps {
  period: GSTReportPeriod;
}

export const GSTR3BPanel: React.FC<GSTR3BPanelProps> = ({ period }) => {
  const { data: gstData, isLoading } = useGSTData(period);
  const { toast } = useToast();

  if (isLoading) {
    return (
      <div className="animate-pulse h-96 bg-slate-200 dark:bg-slate-800 rounded-2xl" />
    );
  }

  const totals = gstData?.totals || {
    totalTaxable: 0,
    totalTax: 0,
    totalCGST: 0,
    totalSGST: 0,
    totalIGST: 0,
    eligibleItc: 0,
    netPayable: 0,
  };
  const itcAllowed = gstData?.itcAllowed ?? false;
  const defaultRate = gstData?.gstConfig.defaultGstRate ?? 5;
  const exemptTaxable = gstData?.summary?.exempt?.taxableAmount ?? 0;
  const taxable31a = Math.max(
    0,
    Math.round((totals.totalTaxable - exemptTaxable + Number.EPSILON) * 100) / 100
  );

  const copyBox = async (value: string, label: string) => {
    try {
      if (!navigator.clipboard?.writeText) {
        throw new Error('Clipboard API unavailable');
      }
      await navigator.clipboard.writeText(value);
      toast({
        title: `Copied ${label}`,
        description: 'Ready to paste on gst.gov.in',
      });
    } catch {
      toast({
        title: `Could not copy ${label}`,
        description: 'Clipboard access failed. Please copy the value manually.',
        variant: 'destructive',
      });
    }
  };

  const round2 = (value: number): number =>
    Math.round((value + Number.EPSILON) * 100) / 100;
  const fmt2 = (value: number): string => round2(value).toFixed(2);

  // Offset ITC against IGST first (Rule 88A / Sec 49), then split symmetrically across CGST/SGST with spill
  const itcAvailable = Math.max(0, round2(totals.eligibleItc));
  const itcToIgst = round2(Math.min(Math.max(0, totals.totalIGST), itcAvailable));
  const remAfterIgst = round2(Math.max(0, itcAvailable - itcToIgst));
  const halfRem = round2(remAfterIgst / 2);
  let itcToCgst = round2(Math.min(Math.max(0, totals.totalCGST), halfRem));
  let itcToSgst = round2(
    Math.min(Math.max(0, totals.totalSGST), round2(Math.max(0, remAfterIgst - halfRem)))
  );
  let itcSpill = round2(Math.max(0, remAfterIgst - itcToCgst - itcToSgst));
  if (itcSpill > 0) {
    const cgstRoom = round2(Math.max(0, totals.totalCGST - itcToCgst));
    const addCgst = round2(Math.min(cgstRoom, itcSpill));
    itcToCgst = round2(itcToCgst + addCgst);
    itcSpill = round2(Math.max(0, itcSpill - addCgst));
  }
  if (itcSpill > 0) {
    const sgstRoom = round2(Math.max(0, totals.totalSGST - itcToSgst));
    const addSgst = round2(Math.min(sgstRoom, itcSpill));
    itcToSgst = round2(itcToSgst + addSgst);
    itcSpill = round2(Math.max(0, itcSpill - addSgst));
  }
  const table4ItcCgst = round2(itcToCgst + itcSpill / 2);
  const table4ItcSgst = round2(Math.max(0, remAfterIgst - table4ItcCgst));

  const cashIgst = round2(Math.max(0, totals.totalIGST - itcToIgst));
  const cashCgst = round2(Math.max(0, totals.totalCGST - itcToCgst));
  const cashSgst = round2(Math.max(0, totals.totalSGST - itcToSgst));
  const cashTotal = round2(cashIgst + cashCgst + cashSgst);

  const allBoxesText = `3.1(a) Taxable=${fmt2(taxable31a)}, IGST=${fmt2(totals.totalIGST)}, CGST=${fmt2(totals.totalCGST)}, SGST=${fmt2(totals.totalSGST)} | 3.1(c) Exempt=${fmt2(exemptTaxable)} | 4(A)(5) ITC=${fmt2(itcAvailable)} | 6.1 Net Cash Payable=${fmt2(cashTotal)}`;

  const handleExport = () => {
    const gstr3bData = {
      gstin: gstData?.gstConfig.gstin || '',
      state_code: gstData?.gstConfig.stateCode || '',
      period: gstData?.periodLabel,
      itc_allowed: itcAllowed,
      generatedAt: new Date().toISOString(),
      table3_1: {
        a_outward_taxable: {
          taxable_value: taxable31a,
          igst: totals.totalIGST,
          cgst: totals.totalCGST,
          sgst: totals.totalSGST,
          cess: 0,
        },
        b_outward_zero_rated: { taxable_value: 0, igst: 0 },
        c_nil_rated: { taxable_value: exemptTaxable },
        d_inward_reverse_charge: { taxable_value: 0, igst: 0, cgst: 0, sgst: 0 },
        e_non_gst: { taxable_value: 0 },
      },
      table4: {
        eligible_itc: {
          igst: itcToIgst,
          cgst: table4ItcCgst,
          sgst: table4ItcSgst,
          cess: 0,
        },
        reversed_itc: { igst: 0, cgst: 0, sgst: 0, cess: 0 },
        net_itc: {
          igst: itcToIgst,
          cgst: table4ItcCgst,
          sgst: table4ItcSgst,
          cess: 0,
        },
      },
      table6: {
        tax_payable: {
          igst: totals.totalIGST,
          cgst: totals.totalCGST,
          sgst: totals.totalSGST,
        },
        paid_through_itc: {
          igst: itcToIgst,
          cgst: itcToCgst,
          sgst: itcToSgst,
        },
        paid_through_cash: {
          igst: cashIgst,
          cgst: cashCgst,
          sgst: cashSgst,
        },
      },
    };

    const blob = new Blob([JSON.stringify(gstr3bData, null, 2)], {
      type: 'application/json',
    });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = `GSTR3B-${gstData?.periodLabel?.replace(/\s+/g, '-')}.json`;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    URL.revokeObjectURL(url);

    toast({
      title: 'GSTR-3B Exported',
      description: 'JSON file downloaded successfully',
    });
  };

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex flex-col sm:flex-row justify-between items-start sm:items-center gap-3">
        <div>
          <h3 className="text-lg sm:text-xl font-bold text-slate-900 dark:text-white">
            GSTR-3B — Portal Ready Box Numbers
          </h3>
          <p className="text-xs sm:text-sm text-slate-500 dark:text-slate-400">
            Matches exact table codes on <strong>gst.gov.in</strong> · {gstData?.periodLabel}
          </p>
        </div>
        <div className="flex flex-wrap gap-2 shrink-0">
          <Button
            type="button"
            variant="outline"
            onClick={() => copyBox(allBoxesText, 'all GSTR-3B boxes')}
            className="whitespace-nowrap"
          >
            <Copy className="h-4 w-4 mr-1.5" />
            Copy All Boxes
          </Button>
          <Button
            type="button"
            onClick={handleExport}
            className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold whitespace-nowrap"
          >
            <Download className="h-4 w-4 mr-1.5" />
            Export JSON
          </Button>
        </div>
      </div>

      {/* Table 3.1 */}
      <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] shadow-sm">
        <CardHeader className="bg-blue-50/70 dark:bg-blue-950/30 py-3.5 px-4">
          <div className="flex items-center justify-between gap-2 flex-wrap">
            <div className="flex items-center gap-2">
              <FileText className="h-4 w-4 text-[#1e3a8a] dark:text-blue-400 shrink-0" />
              <CardTitle className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                3.1 Outward &amp; Reverse Charge Supplies
              </CardTitle>
            </div>
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() =>
                copyBox(
                  `3.1(a) Taxable=${fmt2(taxable31a)}, IGST=${fmt2(totals.totalIGST)}, CGST=${fmt2(totals.totalCGST)}, SGST=${fmt2(totals.totalSGST)}`,
                  'Box 3.1(a)'
                )
              }
              className="h-7 text-xs whitespace-nowrap"
            >
              <Copy className="h-3 w-3 mr-1" />
              Copy 3.1(a)
            </Button>
          </div>
        </CardHeader>
        <CardContent className="p-4">
          <div className="overflow-x-auto">
            <table className="w-full text-xs sm:text-sm">
              <thead>
                <tr className="border-b border-slate-200 dark:border-slate-700 text-slate-500 dark:text-slate-400">
                  <th className="text-left py-2 px-3">Portal Table</th>
                  <th className="text-right py-2 px-3 whitespace-nowrap">
                    Taxable Value
                  </th>
                  <th className="text-right py-2 px-3 whitespace-nowrap">IGST</th>
                  <th className="text-right py-2 px-3 whitespace-nowrap">CGST</th>
                  <th className="text-right py-2 px-3 whitespace-nowrap">SGST</th>
                  <th className="text-right py-2 px-3 whitespace-nowrap">Cess</th>
                </tr>
              </thead>
              <tbody className="tabular-nums">
                <tr className="border-b border-slate-200 dark:border-slate-800 bg-emerald-50/70 dark:bg-emerald-950/20">
                  <td className="py-3 px-3 font-medium">
                    <Badge className="bg-[#1e3a8a] text-white mr-2 whitespace-nowrap">
                      3.1(a)
                    </Badge>
                    Outward taxable supplies
                  </td>
                  <td className="text-right py-3 px-3 font-bold whitespace-nowrap">
                    <CurrencyDisplay amount={taxable31a} />
                  </td>
                  <td className="text-right py-3 px-3 whitespace-nowrap">
                    <CurrencyDisplay amount={totals.totalIGST} />
                  </td>
                  <td className="text-right py-3 px-3 whitespace-nowrap">
                    <CurrencyDisplay amount={totals.totalCGST} />
                  </td>
                  <td className="text-right py-3 px-3 whitespace-nowrap">
                    <CurrencyDisplay amount={totals.totalSGST} />
                  </td>
                  <td className="text-right py-3 px-3 whitespace-nowrap">₹0.00</td>
                </tr>
                <tr className="border-b border-slate-200 dark:border-slate-800 text-slate-500 dark:text-slate-400">
                  <td className="py-2.5 px-3">
                    <strong>3.1(b)</strong> Zero rated supplies
                  </td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3">—</td>
                  <td className="text-right py-2.5 px-3">—</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                </tr>
                <tr className="border-b border-slate-200 dark:border-slate-800 text-slate-500 dark:text-slate-400">
                  <td className="py-2.5 px-3">
                    <strong>3.1(c)</strong> Nil rated, exempted
                  </td>
                  <td className="text-right py-2.5 px-3 font-medium whitespace-nowrap">
                    <CurrencyDisplay amount={exemptTaxable} />
                  </td>
                  <td className="text-right py-2.5 px-3" colSpan={4}>
                    —
                  </td>
                </tr>
                <tr className="border-b border-slate-200 dark:border-slate-800 text-slate-500 dark:text-slate-400">
                  <td className="py-2.5 px-3">
                    <strong>3.1(d)</strong> Inward reverse charge
                  </td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                </tr>
                <tr className="text-slate-500 dark:text-slate-400">
                  <td className="py-2.5 px-3">
                    <strong>3.1(e)</strong> Non-GST outward supplies
                  </td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3" colSpan={4}>
                    —
                  </td>
                </tr>
              </tbody>
            </table>
          </div>
        </CardContent>
      </Card>

      {/* Table 4 - Eligible ITC */}
      <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-emerald-600 shadow-sm">
        <CardHeader className="bg-emerald-50/70 dark:bg-emerald-950/30 py-3.5 px-4">
          <div className="flex items-center justify-between gap-2 flex-wrap">
            <div className="flex items-center gap-2">
              <CheckSquare className="h-4 w-4 text-emerald-600 dark:text-emerald-400 shrink-0" />
              <CardTitle className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                4. Eligible ITC
              </CardTitle>
            </div>
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() =>
                copyBox(
                  `4(A)(5) Eligible ITC=${fmt2(itcAvailable)}`,
                  'Box 4(A)(5)'
                )
              }
              className="h-7 text-xs whitespace-nowrap"
            >
              <Copy className="h-3 w-3 mr-1" />
              Copy 4(A)(5)
            </Button>
          </div>
        </CardHeader>
        <CardContent className="p-4 space-y-3">
          {!itcAllowed ? (
            <div className="bg-amber-50 dark:bg-amber-950/30 border border-amber-200 dark:border-amber-800 rounded-xl p-3 flex items-start gap-2 text-xs text-amber-900 dark:text-amber-200">
              <Info className="h-4 w-4 text-amber-600 shrink-0 mt-0.5" />
              <span>
                <strong>Ineligible at {defaultRate}% rate:</strong> Restaurants charging
                5% GST cannot claim Input Tax Credit under Notification 11/2017. Box{' '}
                <strong>4(A)(5)</strong> stays ₹0.00.
              </span>
            </div>
          ) : (
            <div className="bg-blue-50 dark:bg-blue-950/30 border border-blue-200 dark:border-blue-800 rounded-xl p-3 flex items-start gap-2 text-xs text-[#1e3a8a] dark:text-blue-200">
              <Info className="h-4 w-4 shrink-0 mt-0.5" />
              <span>
                Eligible under <strong>18% slab</strong>. Purchase GST invoices are not
                yet linked, so enter your GSTR-2B figure manually in portal Box{' '}
                <strong>4(A)(5)</strong>.
              </span>
            </div>
          )}

          <div className="overflow-x-auto">
            <table className="w-full text-xs sm:text-sm">
              <thead>
                <tr className="border-b border-slate-200 dark:border-slate-700 text-slate-500 dark:text-slate-400">
                  <th className="text-left py-2 px-3">Details</th>
                  <th className="text-right py-2 px-3">IGST</th>
                  <th className="text-right py-2 px-3">CGST</th>
                  <th className="text-right py-2 px-3">SGST</th>
                  <th className="text-right py-2 px-3">Cess</th>
                </tr>
              </thead>
              <tbody className="tabular-nums">
                <tr className="border-b border-slate-200 dark:border-slate-800">
                  <td className="py-3 px-3 font-medium">
                    <Badge
                      variant="outline"
                      className="mr-2 whitespace-nowrap border-emerald-300 dark:border-emerald-800 text-emerald-700 dark:text-emerald-300"
                    >
                      4(A)(5)
                    </Badge>
                    All other ITC
                  </td>
                  <td className="text-right py-3 px-3">
                    <CurrencyDisplay amount={itcToIgst} />
                  </td>
                  <td className="text-right py-3 px-3">
                    <CurrencyDisplay amount={table4ItcCgst} />
                  </td>
                  <td className="text-right py-3 px-3">
                    <CurrencyDisplay amount={table4ItcSgst} />
                  </td>
                  <td className="text-right py-3 px-3">₹0.00</td>
                </tr>
                <tr className="border-b border-slate-200 dark:border-slate-800 text-slate-500 dark:text-slate-400">
                  <td className="py-2.5 px-3">(B) ITC Reversed</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                </tr>
                <tr className="bg-slate-50 dark:bg-slate-800/60 font-bold">
                  <td className="py-3 px-3">(C) Net ITC Available (A − B)</td>
                  <td className="text-right py-3 px-3">
                    <CurrencyDisplay amount={itcToIgst} />
                  </td>
                  <td className="text-right py-3 px-3">
                    <CurrencyDisplay amount={table4ItcCgst} />
                  </td>
                  <td className="text-right py-3 px-3">
                    <CurrencyDisplay amount={table4ItcSgst} />
                  </td>
                  <td className="text-right py-3 px-3">₹0.00</td>
                </tr>
              </tbody>
            </table>
          </div>
        </CardContent>
      </Card>

      {/* Table 6.1 - Payment of Tax */}
      <Card className="bg-white dark:bg-slate-900 border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#ea580c] shadow-sm">
        <CardHeader className="bg-orange-50/70 dark:bg-orange-950/30 py-3.5 px-4">
          <div className="flex items-center justify-between gap-2 flex-wrap">
            <div className="flex items-center gap-2">
              <FileText className="h-4 w-4 text-[#ea580c] dark:text-orange-400 shrink-0" />
              <CardTitle className="text-sm sm:text-base font-bold text-slate-900 dark:text-white">
                6.1 Payment of Tax
              </CardTitle>
            </div>
            <Button
              type="button"
              size="sm"
              variant="outline"
              onClick={() =>
                copyBox(
                  `6.1 Cash Payable=${fmt2(cashTotal)} (IGST=${fmt2(cashIgst)}, CGST=${fmt2(cashCgst)}, SGST=${fmt2(cashSgst)})`,
                  'Box 6.1'
                )
              }
              className="h-7 text-xs whitespace-nowrap"
            >
              <Copy className="h-3 w-3 mr-1" />
              Copy 6.1
            </Button>
          </div>
        </CardHeader>
        <CardContent className="p-4">
          <div className="overflow-x-auto">
            <table className="w-full text-xs sm:text-sm">
              <thead>
                <tr className="border-b border-slate-200 dark:border-slate-700 text-slate-500 dark:text-slate-400">
                  <th className="text-left py-2 px-3">Description</th>
                  <th className="text-right py-2 px-3">IGST</th>
                  <th className="text-right py-2 px-3">CGST</th>
                  <th className="text-right py-2 px-3">SGST</th>
                  <th className="text-right py-2 px-3">Cess</th>
                </tr>
              </thead>
              <tbody className="tabular-nums">
                <tr className="border-b border-slate-200 dark:border-slate-800">
                  <td className="py-2.5 px-3">Tax Payable</td>
                  <td className="text-right py-2.5 px-3">
                    <CurrencyDisplay amount={totals.totalIGST} />
                  </td>
                  <td className="text-right py-2.5 px-3">
                    <CurrencyDisplay amount={totals.totalCGST} />
                  </td>
                  <td className="text-right py-2.5 px-3">
                    <CurrencyDisplay amount={totals.totalSGST} />
                  </td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                </tr>
                <tr className="border-b border-slate-200 dark:border-slate-800 text-slate-500 dark:text-slate-400">
                  <td className="py-2.5 px-3">Paid through ITC</td>
                  <td className="text-right py-2.5 px-3">
                    <CurrencyDisplay amount={itcToIgst} />
                  </td>
                  <td className="text-right py-2.5 px-3">
                    <CurrencyDisplay amount={itcToCgst} />
                  </td>
                  <td className="text-right py-2.5 px-3">
                    <CurrencyDisplay amount={itcToSgst} />
                  </td>
                  <td className="text-right py-2.5 px-3">₹0.00</td>
                </tr>
                <tr className="bg-orange-50/80 dark:bg-orange-950/30 font-bold text-[#ea580c] dark:text-orange-400">
                  <td className="py-3 px-3">
                    <Badge className="bg-[#ea580c] text-white mr-2 whitespace-nowrap">
                      6.1
                    </Badge>
                    Net Tax Payable (Cash)
                  </td>
                  <td className="text-right py-3 px-3 whitespace-nowrap">
                    <CurrencyDisplay amount={cashIgst} />
                  </td>
                  <td className="text-right py-3 px-3 whitespace-nowrap">
                    <CurrencyDisplay amount={cashCgst} />
                  </td>
                  <td className="text-right py-3 px-3 whitespace-nowrap">
                    <CurrencyDisplay amount={cashSgst} />
                  </td>
                  <td className="text-right py-3 px-3 whitespace-nowrap">₹0.00</td>
                </tr>
              </tbody>
            </table>
          </div>

          <div className="mt-4 p-4 bg-orange-50 dark:bg-orange-950/30 rounded-xl border border-orange-200 dark:border-orange-800 flex flex-wrap items-center justify-between gap-2">
            <span className="font-bold text-sm text-slate-900 dark:text-white">
              Total GST Liability (Cash)
            </span>
            <span className="text-2xl font-extrabold tabular-nums text-[#ea580c] dark:text-orange-400">
              <CurrencyDisplay amount={cashTotal} />
            </span>
          </div>
        </CardContent>
      </Card>
    </div>
  );
};

export default GSTR3BPanel;
