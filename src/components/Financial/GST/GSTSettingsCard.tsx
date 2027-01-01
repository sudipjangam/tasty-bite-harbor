import React, { useEffect, useState } from 'react';
import { useQuery, useQueryClient } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from '@/hooks/useAuth';
import { useRestaurantId } from '@/hooks/useRestaurantId';
import { useToast } from '@/components/ui/use-toast';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Badge } from '@/components/ui/badge';
import { Checkbox } from '@/components/ui/checkbox';
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select';
import {
  CheckCircle2,
  AlertTriangle,
  Loader2,
  Save,
  ShieldCheck,
  Receipt,
} from 'lucide-react';
import {
  GstRegistrationType,
  INDIAN_STATES,
  calculateBillTax,
  deriveGstConfigFromRestaurant,
  deriveStateCodeFromGstin,
  isValidGstin,
} from '@/utils/gstConfig';

interface GSTSettingsCardProps {
  restaurantId?: string;
  compact?: boolean;
  onSaved?: () => void;
}

const MODE_OPTIONS: Array<{
  id: GstRegistrationType;
  title: string;
  badge: string;
  desc: string;
  accentHex: string;
  badgeClass: string;
  activeBorderClass: string;
  activeBgClass: string;
}> = [
  {
    id: 'none',
    title: 'Not GST Registered',
    badge: 'Small Cafe',
    desc: '₹0 tax on bills. Prints Bill of Supply. Tracks FY sales vs ₹20L limit.',
    accentHex: '#059669',
    badgeClass: 'bg-emerald-600 text-white',
    activeBorderClass: 'border-emerald-600 dark:border-emerald-500',
    activeBgClass: 'bg-emerald-50/70 dark:bg-emerald-950/30',
  },
  {
    id: 'composition',
    title: 'Composition Scheme',
    badge: '5% Flat',
    desc: 'No tax charged to buyers. Quarterly CMP-08 summary at 5% (no ITC).',
    accentHex: '#b45309',
    badgeClass: 'bg-amber-600 text-white',
    activeBorderClass: 'border-amber-600 dark:border-amber-500',
    activeBgClass: 'bg-amber-50/70 dark:bg-amber-950/30',
  },
  {
    id: 'regular',
    title: 'Regular GST',
    badge: 'Most Restaurants',
    desc: 'Charges CGST/SGST on bills. Full GSTR-1, GSTR-3B, HSN & CA export.',
    accentHex: '#1e3a8a',
    badgeClass: 'bg-[#1e3a8a] text-white',
    activeBorderClass: 'border-[#1e3a8a] dark:border-blue-500',
    activeBgClass: 'bg-blue-50/70 dark:bg-blue-950/30',
  },
];

const RATE_OPTIONS = [
  { value: 5, label: '5% Food', sub: 'No ITC' },
  { value: 12, label: '12%', sub: 'Standard' },
  { value: 18, label: '18%', sub: 'With ITC' },
];

const formatINR2 = (amount: number) =>
  '₹' +
  Number(amount).toLocaleString('en-IN', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });

export const GSTSettingsCard: React.FC<GSTSettingsCardProps> = ({
  restaurantId: propRestaurantId,
  compact = false,
  onSaved,
}) => {
  const { user } = useAuth();
  const { restaurantId: hookRestaurantId } = useRestaurantId();
  const { toast } = useToast();
  const queryClient = useQueryClient();

  const resolvedRestaurantId =
    propRestaurantId || hookRestaurantId || user?.restaurant_id || undefined;

  const {
    data: gstDataRow,
    isLoading,
    isError,
    isSuccess,
    error: loadError,
    refetch,
  } = useQuery({
    queryKey: ['restaurant-gst-settings', resolvedRestaurantId],
    enabled: !!resolvedRestaurantId,
    queryFn: async () => {
      const { data, error } = await supabase
        .from('restaurants')
        .select(
          'id, gstin, gst_registration_type, default_gst_rate, prices_include_tax, state_code, show_buyer_gstin_on_pos'
        )
        .eq('id', resolvedRestaurantId!)
        .maybeSingle();

      if (error) {
        // Fallback when DB migration columns are not applied yet
        const { data: legacy, error: legacyErr } = await supabase
          .from('restaurants')
          .select('id, gstin')
          .eq('id', resolvedRestaurantId!)
          .maybeSingle();
        if (legacyErr) throw legacyErr;
        return { row: legacy, hasMigrationColumns: false };
      }

      return { row: data, hasMigrationColumns: true };
    },
  });

  const [registrationType, setRegistrationType] = useState<GstRegistrationType>('none');
  const [gstin, setGstin] = useState('');
  const [defaultGstRate, setDefaultGstRate] = useState<number>(5);
  const [pricesIncludeTax, setPricesIncludeTax] = useState<boolean>(true);
  const [stateCode, setStateCode] = useState<string>('27-Maharashtra');
  const [showBuyerGstinOnPos, setShowBuyerGstinOnPos] = useState<boolean>(false);
  const [saving, setSaving] = useState(false);
  const [saveError, setSaveError] = useState<string | null>(null);

  useEffect(() => {
    if (!gstDataRow) return;
    const cfg = deriveGstConfigFromRestaurant(gstDataRow.row);
    setRegistrationType(cfg.registrationType);
    setGstin(cfg.gstin);
    setDefaultGstRate(
      [5, 12, 18, 28].includes(cfg.defaultGstRate) ? cfg.defaultGstRate : 5
    );
    setPricesIncludeTax(cfg.pricesIncludeTax);
    setStateCode(cfg.stateCode);
    setShowBuyerGstinOnPos(cfg.showBuyerGstinOnPos);
  }, [gstDataRow]);

  const gstinTrimmed = gstin.trim().toUpperCase();
  const gstinValid = isValidGstin(gstinTrimmed);
  const needsGstin = registrationType !== 'none';
  const sampleCalc = calculateBillTax({
    amount: 200,
    rate: registrationType === 'regular' ? defaultGstRate : 0,
    inclusive: pricesIncludeTax,
    registrationType,
  });

  const handleGstinChange = (raw: string) => {
    const next = raw.toUpperCase().replace(/[^0-9A-Z]/g, '').slice(0, 15);
    setGstin(next);
    setSaveError(null);
    const derivedState = deriveStateCodeFromGstin(next);
    if (derivedState && next.length >= 2) {
      setStateCode(derivedState);
    }
  };

  const settingsLoaded = isSuccess && !isError && Boolean(gstDataRow?.row);
  const visibleRateOptions =
    defaultGstRate === 28
      ? [...RATE_OPTIONS, { value: 28, label: '28%', sub: 'High / Legacy' }]
      : RATE_OPTIONS;

  const handleSave = async () => {
    if (!resolvedRestaurantId) {
      toast({
        title: 'Restaurant not loaded',
        description: 'Please wait for restaurant details to finish loading.',
        variant: 'destructive',
      });
      return;
    }

    if (!settingsLoaded) {
      toast({
        title: 'Current settings not loaded',
        description: 'Retry loading your existing GST settings before saving to avoid overwriting them.',
        variant: 'destructive',
      });
      return;
    }

    if (needsGstin && !gstinValid) {
      setSaveError('Enter a valid 15-character GSTIN (e.g. 27AABCK4821F1Z3).');
      toast({
        title: 'Invalid GSTIN',
        description: 'Please enter a valid 15-character GSTIN before saving.',
        variant: 'destructive',
      });
      return;
    }

    setSaving(true);
    setSaveError(null);

    try {
      const payload = {
        gstin: needsGstin ? gstinTrimmed : gstinTrimmed || null,
        gst_registration_type: registrationType,
        default_gst_rate: defaultGstRate,
        prices_include_tax: pricesIncludeTax,
        state_code: stateCode,
        show_buyer_gstin_on_pos: registrationType === 'regular' ? showBuyerGstinOnPos : false,
      };

      const { error } = await supabase
        .from('restaurants')
        .update(payload)
        .eq('id', resolvedRestaurantId);

      if (error) {
        const msg = String(error.message || '');
        const missingCol =
          error.code === '42703' ||
          error.code === 'PGRST204' ||
          /column .* does not exist|schema cache/i.test(msg);
        const displayError = missingCol
          ? 'Database migration 20270101000003_gst_registration_settings.sql is not applied yet on Supabase. Apply it first to save GST mode, rate, and state settings.'
          : msg || 'Failed to save GST settings. Check permissions (RLS) and try again.';
        setSaveError(displayError);
        toast({
          title: 'Could not save GST settings',
          description: displayError,
          variant: 'destructive',
        });
        return;
      }

      await Promise.all([
        queryClient.invalidateQueries({ queryKey: ['gst-data'] }),
        queryClient.invalidateQueries({ queryKey: ['restaurant-info-pos'] }),
        queryClient.invalidateQueries({ queryKey: ['restaurant-settings'] }),
        queryClient.invalidateQueries({ queryKey: ['restaurant'] }),
        queryClient.invalidateQueries({ queryKey: ['restaurant-gst-settings'] }),
      ]);

      toast({
        title: 'GST settings saved',
        description:
          registrationType === 'none'
            ? 'Non-GST Cafe mode active — bills print as Bill of Supply with ₹0 tax.'
            : registrationType === 'composition'
              ? 'Composition Scheme (5% CMP-08) saved for bills and reports.'
              : `Regular GST (${defaultGstRate}% ${pricesIncludeTax ? 'Inclusive' : 'Exclusive'}) active across Web & POS.`,
      });

      onSaved?.();
    } catch (err: any) {
      const displayError = err?.message || 'Unexpected error while saving GST settings.';
      setSaveError(displayError);
      toast({
        title: 'Save failed',
        description: displayError,
        variant: 'destructive',
      });
    } finally {
      setSaving(false);
    }
  };

  if (isLoading) {
    return (
      <div className="rounded-2xl border border-slate-200 dark:border-slate-800 bg-white dark:bg-slate-900 p-5 animate-pulse space-y-3">
        <div className="h-5 w-52 bg-slate-200 dark:bg-slate-700 rounded" />
        <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
          <div className="h-24 bg-slate-200 dark:bg-slate-800 rounded-xl" />
          <div className="h-24 bg-slate-200 dark:bg-slate-800 rounded-xl" />
          <div className="h-24 bg-slate-200 dark:bg-slate-800 rounded-xl" />
        </div>
      </div>
    );
  }

  return (
    <div
      className={`rounded-2xl border border-slate-200 dark:border-slate-800 border-t-[3px] border-t-[#ea580c] bg-white dark:bg-slate-900 shadow-sm ${
        compact ? 'p-4 sm:p-5 space-y-4' : 'p-4 sm:p-6 space-y-5'
      }`}
    >
      {/* Header */}
      <div className="flex flex-col sm:flex-row sm:items-start justify-between gap-2">
        <div className="flex items-start gap-2.5 min-w-0">
          <div className="p-2 rounded-xl bg-gradient-to-br from-[#0f2547] to-[#1e3a8a] text-white shrink-0">
            <ShieldCheck className="h-5 w-5" />
          </div>
          <div className="min-w-0">
            <div className="flex items-center gap-2 flex-wrap">
              <h3 className="text-base sm:text-lg font-bold text-slate-900 dark:text-white">
                Restaurant GST &amp; Billing Setup
              </h3>
              <Badge
                variant="outline"
                className="whitespace-nowrap shrink-0 text-[11px] font-semibold border-blue-200 dark:border-blue-800 text-[#1e3a8a] dark:text-blue-300 bg-blue-50 dark:bg-blue-950/40"
              >
                {registrationType === 'none'
                  ? 'Non-GST'
                  : registrationType === 'composition'
                    ? 'Composition 5%'
                    : `Regular ${defaultGstRate}%`}
              </Badge>
            </div>
            <p className="text-xs text-slate-500 dark:text-slate-400 mt-0.5">
              One setting controls Web POS, QuickServe, Mobile POS, Flutter &amp; GST Reports.
            </p>
          </div>
        </div>
      </div>

      {/* Settings load failure warning */}
      {!isLoading && !settingsLoaded && (
        <div className="rounded-xl border border-red-300 dark:border-red-800 bg-red-50 dark:bg-red-950/30 p-3 flex flex-col sm:flex-row sm:items-center justify-between gap-2.5 text-xs text-red-800 dark:text-red-200">
          <div className="flex items-start gap-2">
            <AlertTriangle className="h-4 w-4 text-red-600 dark:text-red-400 shrink-0 mt-0.5" />
            <span>
              <strong>Could not load current GST settings.</strong>{' '}
              {(loadError as Error | null)?.message ||
                'Saving is disabled until existing restaurant settings load successfully.'}
            </span>
          </div>
          <Button
            type="button"
            size="sm"
            variant="outline"
            onClick={() => refetch()}
            className="shrink-0 whitespace-nowrap border-red-300 dark:border-red-700"
          >
            Retry
          </Button>
        </div>
      )}

      {/* Missing migration warning */}
      {gstDataRow && !gstDataRow.hasMigrationColumns && (
        <div className="rounded-xl border border-amber-300 dark:border-amber-800 bg-amber-50 dark:bg-amber-950/30 p-3 flex items-start gap-2.5 text-xs text-amber-900 dark:text-amber-200">
          <AlertTriangle className="h-4 w-4 text-amber-600 dark:text-amber-400 shrink-0 mt-0.5" />
          <span>
            <strong>Migration pending:</strong> New GST columns are not yet applied in Supabase.
            Current mode is safely derived from your existing GSTIN until{' '}
            <code className="font-mono">20270101000003_gst_registration_settings.sql</code> runs.
          </span>
        </div>
      )}

      {/* 3 Registration Mode Radio Cards */}
      <div className="grid grid-cols-1 md:grid-cols-3 gap-3" role="radiogroup" aria-label="GST Registration Type">
        {MODE_OPTIONS.map((opt) => {
          const active = registrationType === opt.id;
          return (
            <button
              key={opt.id}
              type="button"
              role="radio"
              aria-checked={active}
              onClick={() => {
                setRegistrationType(opt.id);
                setSaveError(null);
              }}
              className={`text-left p-3.5 rounded-2xl border-2 transition-all focus:outline-none focus:ring-2 focus:ring-[#1e3a8a]/30 ${
                active
                  ? `${opt.activeBorderClass} ${opt.activeBgClass}`
                  : 'border-slate-200 dark:border-slate-700 bg-slate-50 dark:bg-slate-800/50 hover:border-slate-300 dark:hover:border-slate-600'
              }`}
            >
              <div className="flex items-center justify-between gap-2 mb-1.5">
                <span
                  className={`px-2 py-0.5 rounded-full text-[11px] font-bold whitespace-nowrap shrink-0 ${opt.badgeClass}`}
                >
                  {opt.badge}
                </span>
                <span
                  className="text-xs font-bold whitespace-nowrap shrink-0"
                  style={{ color: active ? opt.accentHex : undefined }}
                >
                  {active ? '● Selected' : 'Select'}
                </span>
              </div>
              <div className="text-sm font-bold text-slate-900 dark:text-white">{opt.title}</div>
              <p className="text-xs text-slate-600 dark:text-slate-400 mt-1 leading-relaxed">
                {opt.desc}
              </p>
            </button>
          );
        })}
      </div>

      {/* GSTIN + State when registered */}
      {needsGstin && (
        <div className="grid grid-cols-1 md:grid-cols-2 gap-4 pt-3 border-t border-slate-200 dark:border-slate-800">
          <div>
            <label className="block text-xs font-bold text-slate-800 dark:text-slate-200 mb-1.5">
              Restaurant GSTIN (15 characters)
            </label>
            <Input
              value={gstin}
              onChange={(e) => handleGstinChange(e.target.value)}
              maxLength={15}
              placeholder="27AABCK4821F1Z3"
              className={`font-mono font-bold uppercase tracking-wide bg-slate-50 dark:bg-slate-800 ${
                gstinTrimmed.length === 0
                  ? ''
                  : gstinValid
                    ? 'border-emerald-500 focus-visible:ring-emerald-500'
                    : 'border-red-500 focus-visible:ring-red-500'
              }`}
            />
            <p
              className={`text-xs mt-1 flex items-center gap-1 ${
                gstinTrimmed.length === 0
                  ? 'text-slate-500 dark:text-slate-400'
                  : gstinValid
                    ? 'text-emerald-600 dark:text-emerald-400'
                    : 'text-red-600 dark:text-red-400'
              }`}
            >
              {gstinValid ? (
                <>
                  <CheckCircle2 className="h-3.5 w-3.5 shrink-0" />
                  Valid GSTIN format
                </>
              ) : (
                'Enter 15-character GSTIN (e.g. 27AABCK4821F1Z3)'
              )}
            </p>
          </div>

          <div>
            <label className="block text-xs font-bold text-slate-800 dark:text-slate-200 mb-1.5">
              State / Place of Supply
            </label>
            <Select value={stateCode} onValueChange={setStateCode}>
              <SelectTrigger className="bg-slate-50 dark:bg-slate-800 font-semibold">
                <SelectValue placeholder="Select state" />
              </SelectTrigger>
              <SelectContent className="max-h-72">
                {INDIAN_STATES.map((s) => (
                  <SelectItem key={s} value={s}>
                    {s}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
            <p className="text-xs text-slate-500 dark:text-slate-400 mt-1">
              Used automatically on GSTR-1, B2CS &amp; turnover threshold tracking.
            </p>
          </div>
        </div>
      )}

      {/* Regular GST controls */}
      {registrationType === 'regular' && (
        <div className="space-y-4 pt-3 border-t border-slate-200 dark:border-slate-800">
          <div className="grid grid-cols-1 md:grid-cols-2 gap-4">
            {/* Rate Pills */}
            <div>
              <label className="block text-xs font-bold text-slate-800 dark:text-slate-200 mb-1.5">
                Default GST Rate
              </label>
              <div
                className={`grid gap-2 ${
                  visibleRateOptions.length === 4 ? 'grid-cols-2 sm:grid-cols-4' : 'grid-cols-3'
                }`}
              >
                {visibleRateOptions.map((opt) => {
                  const active = defaultGstRate === opt.value;
                  return (
                    <button
                      key={opt.value}
                      type="button"
                      onClick={() => setDefaultGstRate(opt.value)}
                      className={`p-2.5 rounded-xl border text-center transition ${
                        active
                          ? 'bg-[#1e3a8a] border-[#1e3a8a] text-white shadow-sm'
                          : 'bg-slate-50 dark:bg-slate-800 border-slate-200 dark:border-slate-700 text-slate-900 dark:text-slate-100 hover:border-slate-300 dark:hover:border-slate-600'
                      }`}
                    >
                      <div className="text-xs font-bold whitespace-nowrap">{opt.label}</div>
                      <div className={`text-[11px] ${active ? 'text-blue-100' : 'text-slate-500 dark:text-slate-400'}`}>
                        {opt.sub}
                      </div>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Inclusive / Exclusive toggle + Live ₹200 Paneer Butter Masala preview */}
            <div>
              <label className="block text-xs font-bold text-slate-800 dark:text-slate-200 mb-1.5">
                Menu Prices Include GST?
              </label>
              <div className="grid grid-cols-2 gap-2">
                <button
                  type="button"
                  onClick={() => setPricesIncludeTax(true)}
                  className={`p-2.5 rounded-xl border text-xs font-bold transition whitespace-nowrap ${
                    pricesIncludeTax
                      ? 'bg-[#ea580c] border-[#ea580c] text-white shadow-sm'
                      : 'bg-slate-50 dark:bg-slate-800 border-slate-200 dark:border-slate-700 text-slate-900 dark:text-slate-100'
                  }`}
                >
                  Inclusive (MRP)
                </button>
                <button
                  type="button"
                  onClick={() => setPricesIncludeTax(false)}
                  className={`p-2.5 rounded-xl border text-xs font-bold transition whitespace-nowrap ${
                    !pricesIncludeTax
                      ? 'bg-[#ea580c] border-[#ea580c] text-white shadow-sm'
                      : 'bg-slate-50 dark:bg-slate-800 border-slate-200 dark:border-slate-700 text-slate-900 dark:text-slate-100'
                  }`}
                >
                  Exclusive (+ GST)
                </button>
              </div>
              <div className="mt-2 px-3 py-2 rounded-xl bg-slate-50 dark:bg-slate-800/70 border border-slate-200 dark:border-slate-700 text-[11px] sm:text-xs text-slate-700 dark:text-slate-300 flex items-start gap-2 tabular-nums">
                <Receipt className="h-3.5 w-3.5 text-[#ea580c] shrink-0 mt-0.5" />
                <span>
                  ₹200 Paneer Butter Masala → Taxable{' '}
                  <strong className="text-slate-900 dark:text-white">
                    {formatINR2(sampleCalc.taxable)}
                  </strong>{' '}
                  + GST{' '}
                  <strong className="text-[#1e3a8a] dark:text-blue-300">
                    {formatINR2(sampleCalc.tax)}
                  </strong>{' '}
                  = Total{' '}
                  <strong className="text-[#ea580c] dark:text-orange-400">
                    {formatINR2(sampleCalc.total)}
                  </strong>
                </span>
              </div>
            </div>
          </div>

          {/* Optional Buyer GSTIN checkbox */}
          <label className="flex items-start gap-2.5 cursor-pointer select-none pt-1">
            <Checkbox
              checked={showBuyerGstinOnPos}
              onCheckedChange={(checked) => setShowBuyerGstinOnPos(Boolean(checked))}
              className="mt-0.5"
            />
            <span className="text-xs text-slate-700 dark:text-slate-300">
              <strong className="text-slate-900 dark:text-white">
                Show optional Buyer GSTIN field on POS checkout
              </strong>{' '}
              — useful for corporate B2B dining &amp; catering bills.
            </span>
          </label>
        </div>
      )}

      {/* State selector hint for Non-GST so threshold is accurate */}
      {registrationType === 'none' && (
        <div className="pt-3 border-t border-slate-200 dark:border-slate-800 grid grid-cols-1 md:grid-cols-2 gap-4 items-center">
          <div>
            <label className="block text-xs font-bold text-slate-800 dark:text-slate-200 mb-1.5">
              Business State (for ₹20L / ₹10L threshold meter)
            </label>
            <Select value={stateCode} onValueChange={setStateCode}>
              <SelectTrigger className="bg-slate-50 dark:bg-slate-800 font-semibold">
                <SelectValue placeholder="Select state" />
              </SelectTrigger>
              <SelectContent className="max-h-72">
                {INDIAN_STATES.map((s) => (
                  <SelectItem key={s} value={s}>
                    {s}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <p className="text-xs text-slate-500 dark:text-slate-400">
            Special category states (Nagaland, Manipur, Mizoram, Tripura) have a ₹10L limit;
            all other states have a ₹20L restaurant services limit.
          </p>
        </div>
      )}

      {/* Error banner */}
      {saveError && (
        <div className="rounded-xl border border-red-300 dark:border-red-800 bg-red-50 dark:bg-red-950/30 p-3 flex items-start gap-2 text-xs text-red-700 dark:text-red-300">
          <AlertTriangle className="h-4 w-4 shrink-0 mt-0.5" />
          <span>{saveError}</span>
        </div>
      )}

      {/* Footer Save Bar */}
      <div className="pt-3 border-t border-slate-200 dark:border-slate-800 flex flex-col sm:flex-row sm:items-center justify-between gap-2.5">
        <p className="text-[11px] text-slate-500 dark:text-slate-400">
          Applies to Dine-In, QuickServe, Mobile POS, Manual Invoices &amp; WhatsApp bills.
        </p>
        <Button
          type="button"
          onClick={handleSave}
          disabled={
            saving ||
            isLoading ||
            !settingsLoaded ||
            !resolvedRestaurantId ||
            (needsGstin && !gstinValid)
          }
          className="bg-gradient-to-r from-[#f97316] to-[#ea580c] hover:from-[#ea580c] hover:to-[#c2410c] text-white font-bold shadow-sm whitespace-nowrap shrink-0"
        >
          {saving ? (
            <>
              <Loader2 className="h-4 w-4 mr-2 animate-spin" />
              Saving...
            </>
          ) : (
            <>
              <Save className="h-4 w-4 mr-2" />
              Save GST Settings
            </>
          )}
        </Button>
      </div>
    </div>
  );
};

export default GSTSettingsCard;
