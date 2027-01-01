import React from 'react';
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from '@/components/ui/card';
import { Badge } from '@/components/ui/badge';
import {
  ShoppingCart,
  Info,
  ArrowDownLeft,
  ArrowUpRight,
  Minus,
  AlertTriangle,
} from 'lucide-react';
import { GSTReportPeriod, useGSTData } from '@/hooks/useGSTData';

interface InputTaxCreditProps {
  period: GSTReportPeriod;
}

export const InputTaxCredit: React.FC<InputTaxCreditProps> = ({ period }) => {
  const { data: gstData } = useGSTData(period);
  const itcAllowed = gstData?.itcAllowed ?? false;
  const regType = gstData?.gstConfig.registrationType ?? 'none';
  const rate = gstData?.gstConfig.defaultGstRate ?? 5;

  return (
    <div className="space-y-5">
      {/* Header */}
      <div className="flex items-center gap-3">
        <div className="p-2.5 bg-gradient-to-br from-[#0f2547] to-[#1e3a8a] rounded-xl shrink-0">
          <ShoppingCart className="h-5 w-5 text-white" />
        </div>
        <div>
          <div className="flex items-center gap-2 flex-wrap">
            <h3 className="text-lg sm:text-xl font-bold text-slate-900 dark:text-white">
              Input Tax Credit (ITC)
            </h3>
            <Badge
              variant="outline"
              className={`whitespace-nowrap shrink-0 text-[11px] font-semibold ${
                itcAllowed
                  ? 'bg-emerald-50 dark:bg-emerald-950/40 text-emerald-700 dark:text-emerald-300 border-emerald-200 dark:border-emerald-800'
                  : 'bg-amber-50 dark:bg-amber-950/40 text-amber-700 dark:text-amber-300 border-amber-200 dark:border-amber-800'
              }`}
            >
              {itcAllowed ? 'Eligible @ 18%' : `Blocked @ ${rate}%`}
            </Badge>
          </div>
          <p className="text-xs sm:text-sm text-slate-500 dark:text-slate-400">
            Track GST paid on supplier purchases for credit (Box 4(A)(5))
          </p>
        </div>
      </div>

      {/* Prominent 5%-no-ITC or Non-GST / Composition Notice */}
      {!itcAllowed ? (
        <Card className="border border-amber-300 dark:border-amber-800 bg-amber-50 dark:bg-amber-950/30">
          <CardContent className="p-4 sm:p-5">
            <div className="flex items-start gap-3">
              <div className="p-2.5 bg-amber-100 dark:bg-amber-900/50 rounded-xl shrink-0">
                <AlertTriangle className="h-5 w-5 text-amber-700 dark:text-amber-400" />
              </div>
              <div className="space-y-1">
                <h4 className="font-bold text-sm text-amber-900 dark:text-amber-200">
                  {regType === 'regular'
                    ? `No ITC Available at ${rate}% Restaurant Rate`
                    : regType === 'composition'
                      ? 'No ITC Under Composition Scheme'
                      : 'ITC Not Applicable for Non-GST Cafes'}
                </h4>
                <p className="text-xs sm:text-sm text-amber-800 dark:text-amber-300 leading-relaxed">
                  {regType === 'regular'
                    ? 'Under Section 9(1) / Notification 11/2017 (CGST Rate), restaurants charging 5% GST cannot claim Input Tax Credit on raw materials, packaging, or rent. Only businesses charging 18% GST (e.g. outdoor catering or specified hotel premises) can claim ITC.'
                    : regType === 'composition'
                      ? 'Composition restaurants pay a flat 5% on quarterly turnover (CMP-08: 2.5% CGST + 2.5% SGST) and cannot claim Input Tax Credit on purchases.'
                      : 'Unregistered businesses do not charge GST and cannot claim Input Tax Credit.'}
                </p>
              </div>
            </div>
          </CardContent>
        </Card>
      ) : (
        <Card className="border border-blue-200 dark:border-blue-800 bg-blue-50/70 dark:bg-blue-950/30">
          <CardContent className="p-4 sm:p-5">
            <div className="flex items-start gap-3">
              <div className="p-2.5 bg-blue-100 dark:bg-blue-900/50 rounded-xl shrink-0">
                <Info className="h-5 w-5 text-[#1e3a8a] dark:text-blue-300" />
              </div>
              <div className="space-y-1.5">
                <h4 className="font-bold text-sm text-[#1e3a8a] dark:text-blue-200">
                  Eligible Under 18% Slab — Supplier Bill Sync Pending
                </h4>
                <p className="text-xs sm:text-sm text-slate-700 dark:text-blue-200/90">
                  Your restaurant is set to <strong>18% GST</strong>, so ITC is allowed on
                  eligible business purchases matching GSTR-2B. Automated supplier GST
                  invoice reconciliation is coming soon; verify your GSTR-2B total directly
                  on <strong>gst.gov.in</strong> before filling Box <strong>4(A)(5)</strong>.
                </p>
              </div>
            </div>
          </CardContent>
        </Card>
      )}

      {/* ITC Summary */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
        <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-emerald-600 shadow-sm">
          <CardContent className="p-4">
            <div className="flex items-center gap-3">
              <ArrowDownLeft className="h-7 w-7 text-emerald-600 shrink-0" />
              <div>
                <p className="text-xs text-slate-500 dark:text-slate-400">
                  ITC Available (4(A)(5))
                </p>
                <p className="text-2xl font-bold tabular-nums text-emerald-700 dark:text-emerald-300">
                  ₹0.00
                </p>
              </div>
            </div>
          </CardContent>
        </Card>

        <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#ea580c] shadow-sm">
          <CardContent className="p-4">
            <div className="flex items-center gap-3">
              <ArrowUpRight className="h-7 w-7 text-[#ea580c] shrink-0" />
              <div>
                <p className="text-xs text-slate-500 dark:text-slate-400">ITC Utilized</p>
                <p className="text-2xl font-bold tabular-nums text-[#ea580c] dark:text-orange-400">
                  ₹0.00
                </p>
              </div>
            </div>
          </CardContent>
        </Card>

        <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#1e3a8a] shadow-sm">
          <CardContent className="p-4">
            <div className="flex items-center gap-3">
              <Minus className="h-7 w-7 text-[#1e3a8a] dark:text-blue-400 shrink-0" />
              <div>
                <p className="text-xs text-slate-500 dark:text-slate-400">Balance ITC</p>
                <p className="text-2xl font-bold tabular-nums text-[#1e3a8a] dark:text-blue-300">
                  ₹0.00
                </p>
              </div>
            </div>
          </CardContent>
        </Card>
      </div>

      {/* ITC Rules Reference */}
      <Card className="bg-white dark:bg-slate-900 border-slate-200 dark:border-slate-800 shadow-sm">
        <CardHeader>
          <CardTitle className="text-base font-bold text-slate-900 dark:text-white">
            ITC Eligibility Rules
          </CardTitle>
          <CardDescription>
            Quick reference for claiming Input Tax Credit (18% slab only)
          </CardDescription>
        </CardHeader>
        <CardContent>
          <div className="grid grid-cols-1 md:grid-cols-2 gap-6 text-xs sm:text-sm">
            <div>
              <h5 className="font-bold text-emerald-700 dark:text-emerald-300 mb-3 flex items-center gap-2">
                <Badge className="bg-emerald-600 text-white">✓</Badge>
                Eligible for ITC (18% rate)
              </h5>
              <ul className="space-y-2 text-slate-700 dark:text-slate-300">
                <li>• Raw materials and ingredients</li>
                <li>• Kitchen equipment and machinery</li>
                <li>• POS systems and IT equipment</li>
                <li>• Furniture and fixtures</li>
                <li>• Professional services (accounting, legal)</li>
              </ul>
            </div>
            <div>
              <h5 className="font-bold text-red-700 dark:text-red-300 mb-3 flex items-center gap-2">
                <Badge variant="destructive">✗</Badge>
                Not Eligible for ITC
              </h5>
              <ul className="space-y-2 text-slate-700 dark:text-slate-300">
                <li>• All purchases under 5% restaurant GST slab</li>
                <li>• Motor vehicles (except specified use)</li>
                <li>• Food &amp; beverages for personal consumption</li>
                <li>• Club / fitness memberships</li>
                <li>• Goods stolen or lost</li>
              </ul>
            </div>
          </div>
        </CardContent>
      </Card>

      {/* ITC Conditions */}
      <Card className="bg-amber-50 dark:bg-amber-950/30 border-amber-200 dark:border-amber-800">
        <CardContent className="p-4 sm:p-5">
          <h4 className="font-bold text-sm text-amber-900 dark:text-amber-200 mb-3">
            Conditions for Claiming ITC
          </h4>
          <div className="grid grid-cols-1 md:grid-cols-2 gap-3 text-xs sm:text-sm text-amber-800 dark:text-amber-300">
            {[
              'Supplier must have filed GSTR-1',
              'Invoice must appear in GSTR-2B',
              'Goods/services must be received',
              'Valid tax invoice must be available',
              'Supplier paid within 180 days',
              'GSTR-3B must be filed on time',
            ].map((text, idx) => (
              <div key={idx} className="flex items-start gap-2">
                <Badge variant="outline" className="shrink-0 mt-0.5 whitespace-nowrap">
                  {idx + 1}
                </Badge>
                <span>{text}</span>
              </div>
            ))}
          </div>
        </CardContent>
      </Card>
    </div>
  );
};

export default InputTaxCredit;
