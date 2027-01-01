import { useQuery } from '@tanstack/react-query';
import { supabase } from '@/integrations/supabase/client';
import { useAuth } from './useAuth';
import { useRestaurantId } from './useRestaurantId';
import {
  startOfMonth,
  endOfMonth,
  startOfQuarter,
  endOfQuarter,
  startOfYear,
  endOfYear,
  subMonths,
  subQuarters,
  format,
} from 'date-fns';
import {
  GstConfig,
  RESTAURANT_COMPOSITION_RATE,
  calculateBillTax,
  compositionCapForState,
  deriveGstConfigFromRestaurant,
  gstThresholdForState,
  isItcEligibleForRate,
  isValidGstin,
} from '@/utils/gstConfig';

export type GSTReportPeriod =
  | 'current_month'
  | 'last_month'
  | 'current_quarter'
  | 'last_quarter'
  | 'current_year';

export interface GSTSummary {
  gst5: { taxableAmount: number; taxAmount: number; transactions: number };
  gst12: { taxableAmount: number; taxAmount: number; transactions: number };
  gst18: { taxableAmount: number; taxAmount: number; transactions: number };
  gst28: { taxableAmount: number; taxAmount: number; transactions: number };
  exempt: { taxableAmount: number; taxAmount: number; transactions: number };
}

export interface B2BInvoice {
  invoiceNumber: string;
  invoiceDate: string;
  customerName: string;
  customerGstin: string;
  placeOfSupply: string;
  taxableAmount: number;
  cgstAmount: number;
  sgstAmount: number;
  igstAmount: number;
  totalAmount: number;
  source?: 'INVOICE' | 'POS';
  lineItems: Array<{
    description: string;
    hsnCode: string;
    quantity: number;
    unitPrice: number;
    taxableValue: number;
    taxRate: number;
    cgst: number;
    sgst: number;
    igst: number;
  }>;
}

export interface B2CTaxLine {
  taxRate: number;
  taxableAmount: number;
  cgstAmount: number;
  sgstAmount: number;
  placeOfSupply?: string;
}

export interface B2CInvoice {
  invoiceNumber: string;
  invoiceDate: string;
  placeOfSupply: string;
  taxableAmount: number;
  cgstAmount: number;
  sgstAmount: number;
  totalAmount: number;
  source?: 'INVOICE' | 'POS';
  taxRate?: number;
  taxLines?: B2CTaxLine[];
}

export interface HSNSummaryItem {
  hsnCode: string;
  description: string;
  quantity: number;
  taxableValue: number;
  cgstAmount: number;
  sgstAmount: number;
  igstAmount: number;
  totalTax: number;
  taxRate: number;
}

export interface CMP08Summary {
  quarterLabel: string;
  turnover: number;
  cgst: number;
  sgst: number;
  total: number;
  dueDate: Date;
  daysRemaining: number;
  isOverdue: boolean;
  fyCap: number;
  fyPercent: number;
  billCount: number;
}

export interface GSTData {
  invoices: any[];
  orders: any[];
  summary: GSTSummary;
  b2bInvoices: B2BInvoice[];
  b2cInvoices: B2CInvoice[];
  hsnSummary: HSNSummaryItem[];
  totals: {
    totalTaxable: number;
    totalTax: number;
    totalCGST: number;
    totalSGST: number;
    totalIGST: number;
    effectiveRate: number;
    b2bTaxable: number;
    b2bTax: number;
    b2cTaxable: number;
    b2cTax: number;
    posCount: number;
    invoiceCount: number;
    posTaxable: number;
    posTax: number;
    estimatedOrdersCount: number;
    eligibleItc: number;
    netPayable: number;
  };
  periodLabel: string;
  dateRange: { start: Date; end: Date };
  gstConfig: GstConfig;
  restaurantName: string;
  fyTurnover: number;
  fyLabel: string;
  thresholdLimit: number;
  cmp08: CMP08Summary;
  itcAllowed: boolean;
  hasMigrationColumns: boolean;
  fyDataIncomplete: boolean;
  fyDataErrors: string[];
  periodDataIncomplete: boolean;
}

const PAGE_SIZE = 1000;
const MAX_PAGES = 100;

const isMissingColumnError = (err: any): boolean => {
  if (!err) return false;
  const code = String(err.code || '');
  const msg = String(err.message || '');
  return (
    code === '42703' ||
    code === 'PGRST204' ||
    /column .* does not exist|schema cache/i.test(msg)
  );
};

async function fetchAllPages<T = any>(
  fetchPage: (from: number, to: number) => PromiseLike<{ data: T[] | null; error: any }>
): Promise<{ rows: T[]; error: any; truncated: boolean }> {
  const rows: T[] = [];
  for (let page = 0; page < MAX_PAGES; page += 1) {
    const from = page * PAGE_SIZE;
    const to = from + PAGE_SIZE - 1;
    const { data, error } = await fetchPage(from, to);
    if (error) {
      return { rows, error, truncated: false };
    }
    const batch = data || [];
    rows.push(...batch);
    if (batch.length < PAGE_SIZE) {
      return { rows, error: null, truncated: false };
    }
  }
  return { rows, error: null, truncated: true };
}

export const isSingleFilingMonth = (start: Date, end: Date): boolean =>
  start.getFullYear() === end.getFullYear() && start.getMonth() === end.getMonth();

const EXCLUDED_STATUSES = new Set([
  'cancelled',
  'canceled',
  'deleted',
  'void',
  'held',
  'pending_approval',
  'rejected',
  'nc',
  'non-chargeable',
  'non_chargeable',
]);

const EXCLUDED_ORDER_TYPES = new Set(['nc', 'non-chargeable', 'non_chargeable']);
const EXCLUDED_PAYMENT_METHODS = new Set([
  'nc',
  'non-chargeable',
  'non_chargeable',
  'complimentary',
]);
const STANDARD_SLABS = [5, 12, 18, 28];

const round2 = (value: number): number =>
  Math.round((value + Number.EPSILON) * 100) / 100;

const isBillableOrder = (order: any): boolean => {
  const status = String(order?.status ?? '').trim().toLowerCase();
  if (EXCLUDED_STATUSES.has(status)) return false;

  const orderType = String(order?.order_type ?? '').trim().toLowerCase();
  if (EXCLUDED_ORDER_TYPES.has(orderType)) return false;

  const paymentMethod = String(order?.payment_method ?? '').trim().toLowerCase();
  if (EXCLUDED_PAYMENT_METHODS.has(paymentMethod)) return false;

  return true;
};

const snapToStandardSlab = (computedRate: number, fallbackRate: number): number => {
  if (!Number.isFinite(computedRate) || computedRate <= 0) return 0;
  for (const slab of STANDARD_SLABS) {
    if (Math.abs(computedRate - slab) <= 1.5) return slab;
  }
  return STANDARD_SLABS.includes(fallbackRate) ? fallbackRate : 5;
};

const addToSummaryBucket = (
  summary: GSTSummary,
  taxRate: number,
  taxableAmount: number,
  taxAmount: number
) => {
  if (taxRate === 0) {
    summary.exempt.taxableAmount = round2(summary.exempt.taxableAmount + taxableAmount);
    summary.exempt.transactions += 1;
  } else if (taxRate === 5) {
    summary.gst5.taxableAmount = round2(summary.gst5.taxableAmount + taxableAmount);
    summary.gst5.taxAmount = round2(summary.gst5.taxAmount + taxAmount);
    summary.gst5.transactions += 1;
  } else if (taxRate === 12) {
    summary.gst12.taxableAmount = round2(summary.gst12.taxableAmount + taxableAmount);
    summary.gst12.taxAmount = round2(summary.gst12.taxAmount + taxAmount);
    summary.gst12.transactions += 1;
  } else if (taxRate === 18) {
    summary.gst18.taxableAmount = round2(summary.gst18.taxableAmount + taxableAmount);
    summary.gst18.taxAmount = round2(summary.gst18.taxAmount + taxAmount);
    summary.gst18.transactions += 1;
  } else if (taxRate === 28) {
    summary.gst28.taxableAmount = round2(summary.gst28.taxableAmount + taxableAmount);
    summary.gst28.taxAmount = round2(summary.gst28.taxAmount + taxAmount);
    summary.gst28.transactions += 1;
  } else {
    summary.exempt.taxableAmount = round2(summary.exempt.taxableAmount + taxableAmount);
    summary.exempt.transactions += 1;
  }
};

export const getIndianFYRange = (now: Date = new Date()) => {
  const fyStartYear = now.getMonth() >= 3 ? now.getFullYear() : now.getFullYear() - 1;
  const start = new Date(fyStartYear, 3, 1, 0, 0, 0, 0);
  const end = new Date(fyStartYear + 1, 2, 31, 23, 59, 59, 999);
  const label = `FY ${fyStartYear}-${String(fyStartYear + 1).slice(-2)}`;
  return { start, end, label, fyStartYear };
};

export const getIndianQuarterRange = (now: Date = new Date()) => {
  const m = now.getMonth();
  const y = now.getFullYear();
  if (m >= 3 && m <= 5) {
    return {
      start: new Date(y, 3, 1, 0, 0, 0, 0),
      end: new Date(y, 5, 30, 23, 59, 59, 999),
      dueDate: new Date(y, 6, 18),
      label: `Q1 (Apr–Jun ${y})`,
    };
  }
  if (m >= 6 && m <= 8) {
    return {
      start: new Date(y, 6, 1, 0, 0, 0, 0),
      end: new Date(y, 8, 30, 23, 59, 59, 999),
      dueDate: new Date(y, 9, 18),
      label: `Q2 (Jul–Sep ${y})`,
    };
  }
  if (m >= 9 && m <= 11) {
    return {
      start: new Date(y, 9, 1, 0, 0, 0, 0),
      end: new Date(y, 11, 31, 23, 59, 59, 999),
      dueDate: new Date(y + 1, 0, 18),
      label: `Q3 (Oct–Dec ${y})`,
    };
  }
  return {
    start: new Date(y, 0, 1, 0, 0, 0, 0),
    end: new Date(y, 2, 31, 23, 59, 59, 999),
    dueDate: new Date(y, 3, 18),
    label: `Q4 (Jan–Mar ${y})`,
  };
};

// Get date range based on period
export const getDateRange = (period: GSTReportPeriod): { start: Date; end: Date } => {
  const now = new Date();

  switch (period) {
    case 'current_month':
      return { start: startOfMonth(now), end: endOfMonth(now) };
    case 'last_month': {
      const lastMonth = subMonths(now, 1);
      return { start: startOfMonth(lastMonth), end: endOfMonth(lastMonth) };
    }
    case 'current_quarter':
      return { start: startOfQuarter(now), end: endOfQuarter(now) };
    case 'last_quarter': {
      const lastQuarter = subQuarters(now, 1);
      return { start: startOfQuarter(lastQuarter), end: endOfQuarter(lastQuarter) };
    }
    case 'current_year':
      return { start: startOfYear(now), end: endOfYear(now) };
    default:
      return { start: startOfMonth(now), end: endOfMonth(now) };
  }
};

// Get human-readable period label
export const getPeriodLabel = (period: GSTReportPeriod): string => {
  const { start, end } = getDateRange(period);

  switch (period) {
    case 'current_month':
    case 'last_month':
      return format(start, 'MMMM yyyy');
    case 'current_quarter':
    case 'last_quarter': {
      const quarter = Math.floor(start.getMonth() / 3) + 1;
      return `Q${quarter} ${format(start, 'yyyy')}`;
    }
    case 'current_year':
      return `FY ${format(start, 'yyyy')}-${format(end, 'yy')}`;
    default:
      return format(start, 'MMMM yyyy');
  }
};

// Calculate GST filing due dates
export const getFilingDueDates = () => {
  const now = new Date();
  const currentMonth = now.getMonth();
  const currentYear = now.getFullYear();

  // GSTR-1 is due on 11th of next month
  const gstr1DueDate = new Date(currentYear, currentMonth + 1, 11);

  // GSTR-3B is due on 20th of next month
  const gstr3bDueDate = new Date(currentYear, currentMonth + 1, 20);

  // GSTR-9 (Annual) is due on 31st December of next year
  const gstr9DueDate = new Date(currentYear + 1, 11, 31);

  return {
    gstr1: {
      date: gstr1DueDate,
      period: format(now, 'MMMM yyyy'),
      daysRemaining: Math.ceil((gstr1DueDate.getTime() - now.getTime()) / (1000 * 60 * 60 * 24)),
      isOverdue: gstr1DueDate < now,
    },
    gstr3b: {
      date: gstr3bDueDate,
      period: format(now, 'MMMM yyyy'),
      daysRemaining: Math.ceil((gstr3bDueDate.getTime() - now.getTime()) / (1000 * 60 * 60 * 24)),
      isOverdue: gstr3bDueDate < now,
    },
    gstr9: {
      date: gstr9DueDate,
      period: `FY ${currentYear}-${(currentYear + 1).toString().slice(-2)}`,
      daysRemaining: Math.ceil((gstr9DueDate.getTime() - now.getTime()) / (1000 * 60 * 60 * 24)),
      isOverdue: gstr9DueDate < now,
    },
  };
};

// Generate GSTR-1 JSON export format
export const generateGSTR1JSON = (data: GSTData, gstin: string, period: string) => {
  const fp = period.replace('-', '').trim();
  const startFp = format(data.dateRange.start, 'MMyyyy');
  const endFp = format(data.dateRange.end, 'MMyyyy');
  if (!isSingleFilingMonth(data.dateRange.start, data.dateRange.end) || fp !== startFp || fp !== endFp) {
    throw new Error(
      `GSTR-1 portal JSON requires a single filing month matching fp (${fp}); got ${format(
        data.dateRange.start,
        'yyyy-MM-dd'
      )} to ${format(data.dateRange.end, 'yyyy-MM-dd')}.`
    );
  }

  const resolvedGstin = (gstin || data.gstConfig.gstin || '').trim().toUpperCase();
  const manualDocNums = data.invoices
    .map((inv: any) => String(inv?.invoice_number || '').trim())
    .filter(Boolean)
    .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
  const posDocNums = [
    ...data.b2cInvoices.filter((inv) => inv.source === 'POS'),
    ...data.b2bInvoices.filter((inv) => inv.source === 'POS'),
  ]
    .map((inv) => String(inv.invoiceNumber || '').trim())
    .filter(Boolean)
    .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));

  const docs: Array<{
    num: number;
    from: string;
    to: string;
    totnum: number;
    cancel: number;
    net_issue: number;
  }> = [];
  if (manualDocNums.length > 0) {
    docs.push({
      num: docs.length + 1,
      from: manualDocNums[0],
      to: manualDocNums[manualDocNums.length - 1],
      totnum: manualDocNums.length,
      cancel: 0,
      net_issue: manualDocNums.length,
    });
  }
  if (posDocNums.length > 0) {
    docs.push({
      num: docs.length + 1,
      from: posDocNums[0],
      to: posDocNums[posDocNums.length - 1],
      totnum: posDocNums.length,
      cancel: 0,
      net_issue: posDocNums.length,
    });
  }

  const gstr1 = {
    gstin: resolvedGstin,
    fp,
    version: 'GST3.0.4',
    hash: 'hash',
    b2b: data.b2bInvoices.map((inv) => ({
      ctin: inv.customerGstin,
      inv: [
        {
          inum: inv.invoiceNumber,
          idt: format(new Date(inv.invoiceDate), 'dd-MM-yyyy'),
          val: round2(inv.totalAmount),
          pos: (inv.placeOfSupply || data.gstConfig.stateCode).split('-')[0],
          rchrg: 'N',
          inv_typ: 'R',
          itms: inv.lineItems.map((item, idx) => ({
            num: idx + 1,
            itm_det: {
              txval: round2(item.taxableValue),
              rt: item.taxRate,
              camt: round2(item.cgst),
              samt: round2(item.sgst),
              iamt: round2(item.igst),
              csamt: 0,
            },
          })),
        },
      ],
    })),
    b2cs: data.b2cInvoices.reduce((acc: any[], inv) => {
      const lines: B2CTaxLine[] =
        inv.taxLines && inv.taxLines.length > 0
          ? inv.taxLines
          : [
              {
                taxRate:
                  typeof inv.taxRate === 'number'
                    ? inv.taxRate
                    : inv.taxableAmount > 0
                      ? round2(((inv.cgstAmount * 2) / inv.taxableAmount) * 100)
                      : 0,
                taxableAmount: inv.taxableAmount,
                cgstAmount: inv.cgstAmount,
                sgstAmount: inv.sgstAmount,
                placeOfSupply: inv.placeOfSupply,
              },
            ];

      for (const line of lines) {
        const pos = (line.placeOfSupply || inv.placeOfSupply || data.gstConfig.stateCode).split('-')[0];
        const rt = line.taxRate;
        const existing = acc.find((x) => x.pos === pos && x.rt === rt);
        if (existing) {
          existing.txval = round2(existing.txval + line.taxableAmount);
          existing.camt = round2(existing.camt + line.cgstAmount);
          existing.samt = round2(existing.samt + line.sgstAmount);
        } else {
          acc.push({
            pos,
            typ: 'OE',
            txval: round2(line.taxableAmount),
            rt,
            camt: round2(line.cgstAmount),
            samt: round2(line.sgstAmount),
            csamt: 0,
          });
        }
      }
      return acc;
    }, []),
    hsn: {
      data: data.hsnSummary.map((hsn, idx) => ({
        num: idx + 1,
        hsn_sc: hsn.hsnCode,
        desc: hsn.description,
        uqc: 'NOS',
        qty: hsn.quantity,
        val: round2(hsn.taxableValue + hsn.totalTax),
        txval: round2(hsn.taxableValue),
        rt: hsn.taxRate,
        camt: round2(hsn.cgstAmount),
        samt: round2(hsn.sgstAmount),
        iamt: round2(hsn.igstAmount),
        csamt: 0,
      })),
    },
    doc_issue: {
      doc_det: [
        {
          doc_num: 1,
          docs,
        },
      ],
    },
  };

  return gstr1;
};

export const useGSTData = (period: GSTReportPeriod = 'current_month') => {
  const { user } = useAuth();
  const { restaurantId: activeRestaurantId } = useRestaurantId();
  const restaurantId = activeRestaurantId || user?.restaurant_id || undefined;
  const dateRange = getDateRange(period);
  const periodLabel = getPeriodLabel(period);

  return useQuery({
    queryKey: ['gst-data', restaurantId, period],
    queryFn: async (): Promise<GSTData> => {
      if (!restaurantId) {
        throw new Error('No restaurant ID');
      }

      // Fetch restaurant GST settings safely (fallback if migration columns not applied yet)
      let hasMigrationColumns = true;
      let restaurantRow: any = null;
      const { data: restFull, error: restFullErr } = await supabase
        .from('restaurants')
        .select(
          'id, name, gstin, gst_registration_type, default_gst_rate, prices_include_tax, state_code, show_buyer_gstin_on_pos'
        )
        .eq('id', restaurantId)
        .maybeSingle();

      if (restFullErr) {
        hasMigrationColumns = false;
        const { data: restLegacy, error: restLegacyErr } = await supabase
          .from('restaurants')
          .select('id, name, gstin')
          .eq('id', restaurantId)
          .maybeSingle();
        if (restLegacyErr) {
          console.error('Error fetching restaurant GST settings:', restLegacyErr);
        }
        restaurantRow = restLegacy;
      } else {
        restaurantRow = restFull;
      }

      const gstConfig = deriveGstConfigFromRestaurant(restaurantRow);
      const restaurantName = String(restaurantRow?.name || '');
      const defaultPos = gstConfig.stateCode;
      const thresholdLimit = gstThresholdForState(gstConfig.stateCode);
      const itcAllowed =
        gstConfig.registrationType === 'regular' &&
        isItcEligibleForRate(gstConfig.defaultGstRate);

      const fyRange = getIndianFYRange(new Date());
      const qRange = getIndianQuarterRange(new Date());

      const periodStartDateStr = format(dateRange.start, 'yyyy-MM-dd');
      const periodEndDateStr = format(dateRange.end, 'yyyy-MM-dd');
      const periodStartIso = dateRange.start.toISOString();
      const periodEndIso = dateRange.end.toISOString();
      const fyStartDateStr = format(fyRange.start, 'yyyy-MM-dd');
      const fyEndDateStr = format(fyRange.end, 'yyyy-MM-dd');
      const fyStartIso = fyRange.start.toISOString();
      const fyEndIso = fyRange.end.toISOString();

      const fetchPeriodOrders = async () => {
        const full = await fetchAllPages((from, to) =>
          supabase
            .from('orders')
            .select(
              'id, total, status, order_type, created_at, payment_method, items, discount_amount, tax_amount, gst_rate, gst_registration_type, prices_include_tax, buyer_gstin, customer_name, customer_phone'
            )
            .eq('restaurant_id', restaurantId)
            .gte('created_at', periodStartIso)
            .lte('created_at', periodEndIso)
            .in('status', ['completed', 'paid'])
            .order('created_at', { ascending: true })
            .order('id', { ascending: true })
            .range(from, to)
        );
        if (!full.error || !isMissingColumnError(full.error)) {
          return { ...full, missingMigration: false };
        }
        hasMigrationColumns = false;
        const withTax = await fetchAllPages((from, to) =>
          supabase
            .from('orders')
            .select(
              'id, total, status, order_type, created_at, payment_method, items, discount_amount, tax_amount, customer_name, customer_phone'
            )
            .eq('restaurant_id', restaurantId)
            .gte('created_at', periodStartIso)
            .lte('created_at', periodEndIso)
            .in('status', ['completed', 'paid'])
            .order('created_at', { ascending: true })
            .order('id', { ascending: true })
            .range(from, to)
        );
        if (!withTax.error || !isMissingColumnError(withTax.error)) {
          return { ...withTax, missingMigration: true };
        }
        const legacy = await fetchAllPages((from, to) =>
          supabase
            .from('orders')
            .select(
              'id, total, status, order_type, created_at, payment_method, items, discount_amount, customer_name, customer_phone'
            )
            .eq('restaurant_id', restaurantId)
            .gte('created_at', periodStartIso)
            .lte('created_at', periodEndIso)
            .in('status', ['completed', 'paid'])
            .order('created_at', { ascending: true })
            .order('id', { ascending: true })
            .range(from, to)
        );
        return { ...legacy, missingMigration: true };
      };

      const fetchFyInvoices = async () => {
        const full = await fetchAllPages((from, to) =>
          supabase
            .from('invoices')
            .select('id, order_id, total_amount, status, invoice_date')
            .eq('restaurant_id', restaurantId)
            .gte('invoice_date', fyStartDateStr)
            .lte('invoice_date', fyEndDateStr)
            .neq('status', 'cancelled')
            .order('invoice_date', { ascending: true })
            .order('id', { ascending: true })
            .range(from, to)
        );
        if (!full.error || !isMissingColumnError(full.error)) {
          return { ...full, missingMigration: false };
        }
        hasMigrationColumns = false;
        const legacy = await fetchAllPages((from, to) =>
          supabase
            .from('invoices')
            .select('id, total_amount, status, invoice_date')
            .eq('restaurant_id', restaurantId)
            .gte('invoice_date', fyStartDateStr)
            .lte('invoice_date', fyEndDateStr)
            .neq('status', 'cancelled')
            .order('invoice_date', { ascending: true })
            .order('id', { ascending: true })
            .range(from, to)
        );
        return { ...legacy, missingMigration: true };
      };

      // Fetch paginated period invoices, period orders, and FY turnover records in parallel
      const [invoicesRes, ordersRes, fyOrdersRes, fyInvoicesRes] = await Promise.all([
        fetchAllPages((from, to) =>
          supabase
            .from('invoices')
            .select(`*, invoice_line_items (*)`)
            .eq('restaurant_id', restaurantId)
            .gte('invoice_date', periodStartDateStr)
            .lte('invoice_date', periodEndDateStr)
            .neq('status', 'cancelled')
            .order('invoice_date', { ascending: true })
            .order('id', { ascending: true })
            .range(from, to)
        ),
        fetchPeriodOrders(),
        fetchAllPages((from, to) =>
          supabase
            .from('orders')
            .select('id, total, status, order_type, payment_method, created_at')
            .eq('restaurant_id', restaurantId)
            .gte('created_at', fyStartIso)
            .lte('created_at', fyEndIso)
            .in('status', ['completed', 'paid'])
            .order('created_at', { ascending: true })
            .order('id', { ascending: true })
            .range(from, to)
        ),
        fetchFyInvoices(),
      ]);

      const invoices = invoicesRes.rows;
      const orders = ordersRes.rows;
      const fyOrders = fyOrdersRes.rows;
      const fyInvoices = fyInvoicesRes.rows;

      const fyDataErrors: string[] = [];
      if (invoicesRes.error) console.error('Error fetching invoices:', invoicesRes.error);
      if (ordersRes.error) console.error('Error fetching orders:', ordersRes.error);
      if (fyOrdersRes.error) {
        console.error('Error fetching FY orders:', fyOrdersRes.error);
        fyDataErrors.push(`FY orders failed: ${fyOrdersRes.error.message || 'query error'}`);
      } else if (fyOrdersRes.truncated) {
        fyDataErrors.push(`FY orders exceeded ${PAGE_SIZE * MAX_PAGES} rows`);
      }
      if (fyInvoicesRes.error) {
        console.error('Error fetching FY invoices:', fyInvoicesRes.error);
        fyDataErrors.push(`FY invoices failed: ${fyInvoicesRes.error.message || 'query error'}`);
      } else if (fyInvoicesRes.truncated) {
        fyDataErrors.push(`FY invoices exceeded ${PAGE_SIZE * MAX_PAGES} rows`);
      }

      const fyDataIncomplete = fyDataErrors.length > 0;
      const periodDataIncomplete = Boolean(
        invoicesRes.error || ordersRes.error || invoicesRes.truncated || ordersRes.truncated
      );

      const safeInvoices = invoices;
      const safeOrders = orders;

      // Deduplicate POS orders already linked to an invoice
      const linkedOrderIds = new Set<string>();
      for (const inv of safeInvoices) {
        if ((inv as any)?.order_id) linkedOrderIds.add(String((inv as any).order_id));
      }
      for (const inv of fyInvoices || []) {
        if ((inv as any)?.order_id) linkedOrderIds.add(String((inv as any).order_id));
      }

      const summary: GSTSummary = {
        gst5: { taxableAmount: 0, taxAmount: 0, transactions: 0 },
        gst12: { taxableAmount: 0, taxAmount: 0, transactions: 0 },
        gst18: { taxableAmount: 0, taxAmount: 0, transactions: 0 },
        gst28: { taxableAmount: 0, taxAmount: 0, transactions: 0 },
        exempt: { taxableAmount: 0, taxAmount: 0, transactions: 0 },
      };

      const b2bInvoices: B2BInvoice[] = [];
      const b2cInvoices: B2CInvoice[] = [];
      const hsnMap = new Map<string, HSNSummaryItem>();

      const upsertHsn = (
        hsnCode: string,
        description: string,
        quantity: number,
        taxableValue: number,
        cgst: number,
        sgst: number,
        igst: number,
        taxRate: number
      ) => {
        const key = `${hsnCode}_${taxRate}`;
        const existing = hsnMap.get(key);
        if (existing) {
          existing.quantity += quantity;
          existing.taxableValue = round2(existing.taxableValue + taxableValue);
          existing.cgstAmount = round2(existing.cgstAmount + cgst);
          existing.sgstAmount = round2(existing.sgstAmount + sgst);
          existing.igstAmount = round2(existing.igstAmount + igst);
          existing.totalTax = round2(existing.totalTax + cgst + sgst + igst);
        } else {
          hsnMap.set(key, {
            hsnCode,
            description,
            quantity,
            taxableValue: round2(taxableValue),
            cgstAmount: round2(cgst),
            sgstAmount: round2(sgst),
            igstAmount: round2(igst),
            totalTax: round2(cgst + sgst + igst),
            taxRate,
          });
        }
      };

      // 1. Process manual invoices
      safeInvoices.forEach((invoice: any) => {
        const isB2B =
          invoice.is_b2b ||
          (typeof invoice.customer_gstin === 'string' &&
            invoice.customer_gstin.trim().length === 15);
        const pos = invoice.place_of_supply || defaultPos;

        let invoiceTaxable = 0;
        let invoiceCGST = 0;
        let invoiceSGST = 0;
        let invoiceIGST = 0;
        let dominantRate = 0;
        const lineItems: B2BInvoice['lineItems'] = [];
        const b2cRateMap = new Map<number, B2CTaxLine>();

        const addB2cRateLine = (
          rate: number,
          taxableVal: number,
          cgstVal: number,
          sgstVal: number
        ) => {
          const existing = b2cRateMap.get(rate);
          if (existing) {
            existing.taxableAmount = round2(existing.taxableAmount + taxableVal);
            existing.cgstAmount = round2(existing.cgstAmount + cgstVal);
            existing.sgstAmount = round2(existing.sgstAmount + sgstVal);
          } else {
            b2cRateMap.set(rate, {
              taxRate: rate,
              taxableAmount: round2(taxableVal),
              cgstAmount: round2(cgstVal),
              sgstAmount: round2(sgstVal),
              placeOfSupply: pos,
            });
          }
        };

        const rawItems = invoice.invoice_line_items || [];
        if (rawItems.length > 0) {
          rawItems.forEach((item: any) => {
            const qty = Number(item.quantity) || 0;
            const unitPrice = Number(item.unit_price) || 0;
            const taxableAmount = round2(unitPrice * qty);
            const storedTaxRate = Math.max(0, Number(item.tax_rate) || 0);
            const hasStoredCgst =
              item.cgst_amount !== null &&
              item.cgst_amount !== undefined &&
              Number.isFinite(Number(item.cgst_amount));
            const hasStoredSgst =
              item.sgst_amount !== null &&
              item.sgst_amount !== undefined &&
              Number.isFinite(Number(item.sgst_amount));
            const hasStoredIgst =
              item.igst_amount !== null &&
              item.igst_amount !== undefined &&
              Number.isFinite(Number(item.igst_amount));
            const storedCgst = hasStoredCgst ? Math.max(0, Number(item.cgst_amount)) : 0;
            const storedSgst = hasStoredSgst ? Math.max(0, Number(item.sgst_amount)) : 0;
            const storedIgst = hasStoredIgst ? Math.max(0, Number(item.igst_amount)) : 0;
            const hasRecordedTax =
              storedTaxRate > 0 || storedCgst > 0 || storedSgst > 0 || storedIgst > 0;
            const preserveTax = gstConfig.registrationType === 'regular' || hasRecordedTax;

            const taxRate = preserveTax ? storedTaxRate : 0;
            const taxAmount = round2(taxableAmount * (taxRate / 100));
            const igst = preserveTax ? round2(storedIgst) : 0;
            let cgst = 0;
            let sgst = 0;
            if (preserveTax) {
              if (storedCgst > 0 && storedSgst > 0) {
                cgst = round2(storedCgst);
                sgst = round2(storedSgst);
              } else if (storedCgst > 0) {
                cgst = round2(storedCgst);
                sgst =
                  hasStoredSgst && storedSgst === 0
                    ? 0
                    : round2(Math.max(0, taxAmount - cgst));
              } else if (storedSgst > 0) {
                sgst = round2(storedSgst);
                cgst =
                  hasStoredCgst && storedCgst === 0
                    ? 0
                    : round2(Math.max(0, taxAmount - sgst));
              } else if (igst === 0 && taxAmount > 0) {
                cgst = round2(taxAmount / 2);
                sgst = round2(Math.max(0, taxAmount - cgst));
              }
            }
            const lineTax = round2(cgst + sgst + igst);

            invoiceTaxable = round2(invoiceTaxable + taxableAmount);
            invoiceCGST = round2(invoiceCGST + cgst);
            invoiceSGST = round2(invoiceSGST + sgst);
            invoiceIGST = round2(invoiceIGST + igst);
            if (taxRate > dominantRate) dominantRate = taxRate;
            addB2cRateLine(taxRate, taxableAmount, cgst, sgst);

            const hsnCode = item.hsn_code || '996331';
            lineItems.push({
              description: item.description || '',
              hsnCode,
              quantity: qty,
              unitPrice,
              taxableValue: taxableAmount,
              taxRate,
              cgst,
              sgst,
              igst,
            });

            upsertHsn(
              hsnCode,
              item.description || 'Restaurant Services',
              qty,
              taxableAmount,
              cgst,
              sgst,
              igst,
              taxRate
            );
            addToSummaryBucket(summary, taxRate, taxableAmount, lineTax);
          });
        } else {
          const totalAmt = Math.max(0, Number(invoice.total_amount) || 0);
          const recordedInvoiceTax = Math.max(0, Number(invoice.tax_amount) || 0);
          const rawTax =
            gstConfig.registrationType === 'regular' || recordedInvoiceTax > 0
              ? recordedInvoiceTax
              : 0;
          const taxableAmt = round2(Math.max(0, totalAmt - rawTax));
          const inferredRate =
            rawTax > 0 && taxableAmt > 0
              ? snapToStandardSlab((rawTax / taxableAmt) * 100, gstConfig.defaultGstRate)
              : 0;
          invoiceTaxable = taxableAmt;
          invoiceCGST = round2(rawTax / 2);
          invoiceSGST = round2(Math.max(0, rawTax - invoiceCGST));
          dominantRate = inferredRate;
          if (totalAmt > 0) {
            addB2cRateLine(inferredRate, taxableAmt, invoiceCGST, invoiceSGST);
            upsertHsn(
              '996331',
              'Invoice Services',
              1,
              taxableAmt,
              invoiceCGST,
              invoiceSGST,
              0,
              inferredRate
            );
            addToSummaryBucket(summary, inferredRate, taxableAmt, rawTax);
          }
        }

        if (isB2B) {
          b2bInvoices.push({
            invoiceNumber: invoice.invoice_number,
            invoiceDate: invoice.invoice_date,
            customerName: invoice.customer_name,
            customerGstin: invoice.customer_gstin || '',
            placeOfSupply: pos,
            taxableAmount: invoiceTaxable,
            cgstAmount: invoiceCGST,
            sgstAmount: invoiceSGST,
            igstAmount: invoiceIGST,
            totalAmount: Number(invoice.total_amount) || invoiceTaxable + invoiceCGST + invoiceSGST + invoiceIGST,
            lineItems,
          });
        } else {
          b2cInvoices.push({
            invoiceNumber: invoice.invoice_number,
            invoiceDate: invoice.invoice_date,
            placeOfSupply: pos,
            taxableAmount: invoiceTaxable,
            cgstAmount: invoiceCGST,
            sgstAmount: invoiceSGST,
            totalAmount: Number(invoice.total_amount) || invoiceTaxable + invoiceCGST + invoiceSGST,
            source: 'INVOICE',
            taxRate: dominantRate,
            taxLines: Array.from(b2cRateMap.values()),
          });
        }
      });

      // 2. Process completed/paid POS orders (deduped against invoice.order_id)
      let posCount = 0;
      let posTaxable = 0;
      let posTax = 0;
      let estimatedOrdersCount = 0;
      const validPosOrders: any[] = [];

      safeOrders.forEach((order: any) => {
        if (!isBillableOrder(order)) return;
        if (linkedOrderIds.has(String(order.id))) return;

        const grossTotal = Math.max(0, Number(order.total) || 0);
        if (grossTotal <= 0) return;

        validPosOrders.push(order);
        posCount += 1;

        let taxable = grossTotal;
        let tax = 0;
        let cgst = 0;
        let sgst = 0;
        let taxRate = 0;

        const hasExplicitTax =
          order.tax_amount !== null &&
          order.tax_amount !== undefined &&
          String(order.tax_amount).trim() !== '';
        const recordedTax = hasExplicitTax ? Math.max(0, Number(order.tax_amount) || 0) : 0;
        const orderRegType =
          order.gst_registration_type === 'regular' ||
          order.gst_registration_type === 'composition' ||
          order.gst_registration_type === 'none'
            ? order.gst_registration_type
            : null;
        const effectiveRegType = orderRegType ?? gstConfig.registrationType;

        if (recordedTax > 0) {
          // Preserve recorded tax even if restaurant later switched to 'none' or 'composition'
          tax = round2(recordedTax);
          taxable = round2(Math.max(0, grossTotal - tax));
          cgst = round2(tax / 2);
          sgst = round2(Math.max(0, tax - cgst));
          const storedRate = Number(order.gst_rate);
          taxRate =
            Number.isFinite(storedRate) && storedRate > 0
              ? storedRate
              : taxable > 0
                ? snapToStandardSlab((tax / taxable) * 100, gstConfig.defaultGstRate)
                : gstConfig.defaultGstRate;
        } else if (hasExplicitTax) {
          // Explicitly 0 tax -> NEVER invent fake GST
          taxable = round2(grossTotal);
          tax = 0;
          cgst = 0;
          sgst = 0;
          taxRate = 0;
        } else if (effectiveRegType === 'regular') {
          // Regular GST with null tax_amount -> use saved order rate/inclusive mode when present
          const hasOrderRate =
            order.gst_rate !== null &&
            order.gst_rate !== undefined &&
            String(order.gst_rate).trim() !== '' &&
            Number.isFinite(Number(order.gst_rate)) &&
            Number(order.gst_rate) >= 0;
          const effectiveRate = hasOrderRate ? Number(order.gst_rate) : gstConfig.defaultGstRate;
          const effectiveInclusive =
            typeof order.prices_include_tax === 'boolean'
              ? order.prices_include_tax
              : gstConfig.pricesIncludeTax;
          const calc = calculateBillTax({
            amount: grossTotal,
            rate: effectiveRate,
            inclusive: effectiveInclusive,
            registrationType: 'regular',
          });
          taxable = calc.taxable;
          tax = calc.tax;
          cgst = calc.cgst;
          sgst = calc.sgst;
          taxRate = effectiveRate;
          estimatedOrdersCount += 1;
        } else {
          // Non-GST ('none') or Composition ('composition') -> NEVER charge/invent customer GST
          taxable = round2(grossTotal);
          tax = 0;
          cgst = 0;
          sgst = 0;
          taxRate = 0;
        }

        posTaxable = round2(posTaxable + taxable);
        posTax = round2(posTax + tax);

        const orderDate = order.created_at
          ? format(new Date(order.created_at), 'yyyy-MM-dd')
          : format(dateRange.start, 'yyyy-MM-dd');
        const invoiceNumber = `POS-${String(order.id).slice(0, 8).toUpperCase()}`;
        const normalizedBuyerGstin =
          typeof order.buyer_gstin === 'string' ? order.buyer_gstin.trim().toUpperCase() : '';

        if (isValidGstin(normalizedBuyerGstin)) {
          b2bInvoices.push({
            invoiceNumber,
            invoiceDate: orderDate,
            customerName:
              String(order.customer_name || 'Walk-in B2B Customer').trim() ||
              'Walk-in B2B Customer',
            customerGstin: normalizedBuyerGstin,
            placeOfSupply: defaultPos,
            taxableAmount: taxable,
            cgstAmount: cgst,
            sgstAmount: sgst,
            igstAmount: 0,
            totalAmount: round2(taxable + tax),
            source: 'POS',
            lineItems: [
              {
                description: 'Restaurant & food services (POS)',
                hsnCode: '996331',
                quantity: 1,
                unitPrice: taxable,
                taxableValue: taxable,
                taxRate,
                cgst,
                sgst,
                igst: 0,
              },
            ],
          });
        } else {
          b2cInvoices.push({
            invoiceNumber,
            invoiceDate: orderDate,
            placeOfSupply: defaultPos,
            taxableAmount: taxable,
            cgstAmount: cgst,
            sgstAmount: sgst,
            totalAmount: round2(taxable + tax),
            source: 'POS',
            taxRate,
          });
        }

        upsertHsn(
          '996331',
          'Restaurant & food services (POS)',
          1,
          taxable,
          cgst,
          sgst,
          0,
          taxRate
        );
        addToSummaryBucket(summary, taxRate, taxable, tax);
      });

      // 3. Compute Indian FY turnover & current quarter CMP-08
      let fyTurnover = 0;
      let qTurnover = 0;
      let qBillCount = 0;

      for (const order of fyOrders || []) {
        if (!isBillableOrder(order)) continue;
        if (linkedOrderIds.has(String(order.id))) continue;
        const amt = Math.max(0, Number(order.total) || 0);
        if (amt <= 0) continue;
        fyTurnover = round2(fyTurnover + amt);
        const ts = order.created_at ? new Date(order.created_at).getTime() : 0;
        if (ts >= qRange.start.getTime() && ts <= qRange.end.getTime()) {
          qTurnover = round2(qTurnover + amt);
          qBillCount += 1;
        }
      }

      for (const inv of fyInvoices || []) {
        const amt = Math.max(0, Number(inv.total_amount) || 0);
        if (amt <= 0) continue;
        fyTurnover = round2(fyTurnover + amt);
        const ts = inv.invoice_date ? new Date(inv.invoice_date).getTime() : 0;
        if (ts >= qRange.start.getTime() && ts <= qRange.end.getTime()) {
          qTurnover = round2(qTurnover + amt);
          qBillCount += 1;
        }
      }

      const cmp08Total = round2(qTurnover * (RESTAURANT_COMPOSITION_RATE / 100));
      const cmp08Cgst = round2(cmp08Total / 2);
      const cmp08Sgst = round2(Math.max(0, cmp08Total - cmp08Cgst));
      const now = new Date();
      const cmp08Days = Math.ceil((qRange.dueDate.getTime() - now.getTime()) / (1000 * 60 * 60 * 24));
      const fyCap = compositionCapForState(gstConfig.stateCode);

      const cmp08: CMP08Summary = {
        quarterLabel: qRange.label,
        turnover: qTurnover,
        cgst: cmp08Cgst,
        sgst: cmp08Sgst,
        total: cmp08Total,
        dueDate: qRange.dueDate,
        daysRemaining: cmp08Days,
        isOverdue: qRange.dueDate < now,
        fyCap,
        fyPercent: fyCap > 0 ? Math.min(100, (fyTurnover / fyCap) * 100) : 0,
        billCount: qBillCount,
      };

      const hsnSummary = Array.from(hsnMap.values()).sort(
        (a, b) => b.taxableValue - a.taxableValue
      );

      const totalTaxable = round2(
        Object.values(summary).reduce((sum, item) => sum + item.taxableAmount, 0)
      );
      const totalTax = round2(
        Object.values(summary).reduce((sum, item) => sum + item.taxAmount, 0)
      );

      const b2bTaxable = round2(b2bInvoices.reduce((sum, inv) => sum + inv.taxableAmount, 0));
      const b2bTax = round2(
        b2bInvoices.reduce((sum, inv) => sum + inv.cgstAmount + inv.sgstAmount + inv.igstAmount, 0)
      );
      const b2cTaxable = round2(b2cInvoices.reduce((sum, inv) => sum + inv.taxableAmount, 0));
      const b2cTax = round2(
        b2cInvoices.reduce((sum, inv) => sum + inv.cgstAmount + inv.sgstAmount, 0)
      );

      const totalCGST = round2(
        b2bInvoices.reduce((sum, inv) => sum + inv.cgstAmount, 0) +
          b2cInvoices.reduce((sum, inv) => sum + inv.cgstAmount, 0)
      );
      const totalSGST = round2(
        b2bInvoices.reduce((sum, inv) => sum + inv.sgstAmount, 0) +
          b2cInvoices.reduce((sum, inv) => sum + inv.sgstAmount, 0)
      );
      const totalIGST = round2(b2bInvoices.reduce((sum, inv) => sum + inv.igstAmount, 0));

      const effectiveRate = totalTaxable > 0 ? (totalTax / totalTaxable) * 100 : 0;
      const eligibleItc = 0; // Purchase GST bills integration not yet linked
      const netPayable = round2(Math.max(0, totalTax - eligibleItc));

      return {
        invoices: safeInvoices,
        orders: validPosOrders,
        summary,
        b2bInvoices,
        b2cInvoices,
        hsnSummary,
        totals: {
          totalTaxable,
          totalTax,
          totalCGST,
          totalSGST,
          totalIGST,
          effectiveRate,
          b2bTaxable,
          b2bTax,
          b2cTaxable,
          b2cTax,
          posCount,
          invoiceCount: safeInvoices.length,
          posTaxable,
          posTax,
          estimatedOrdersCount,
          eligibleItc,
          netPayable,
        },
        periodLabel,
        dateRange,
        gstConfig,
        restaurantName,
        fyTurnover,
        fyLabel: fyRange.label,
        thresholdLimit,
        cmp08,
        itcAllowed,
        hasMigrationColumns,
        fyDataIncomplete,
        fyDataErrors,
        periodDataIncomplete,
      };
    },
    enabled: !!restaurantId,
  });
};
