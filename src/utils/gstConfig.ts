export type GstRegistrationType = 'none' | 'composition' | 'regular';

export interface GstConfig {
  registrationType: GstRegistrationType;
  gstin: string;
  defaultGstRate: number;
  pricesIncludeTax: boolean;
  stateCode: string;
  showBuyerGstinOnPos: boolean;
}

export interface RestaurantGstFields {
  gst_registration_type?: string | null;
  gstin?: string | null;
  default_gst_rate?: number | string | null;
  prices_include_tax?: boolean | null;
  state_code?: string | null;
  show_buyer_gstin_on_pos?: boolean | null;
}

export interface BillTaxInput {
  amount: number;
  rate: number;
  inclusive: boolean;
  registrationType: GstRegistrationType;
}

export interface BillTaxResult {
  taxable: number;
  tax: number;
  cgst: number;
  sgst: number;
  total: number;
}

export const DEFAULT_STATE_CODE = '27-Maharashtra';
export const DEFAULT_GST_RATE = 5;
// Section 10 CGST Act: restaurants under composition pay 5% (2.5% CGST + 2.5% SGST), not 1%.
export const RESTAURANT_COMPOSITION_RATE = 5;

const ALLOWED_GST_RATES = new Set([0, 5, 12, 18, 28]);
const SPECIAL_CATEGORY_STATE_CODES = new Set(['13', '14', '15', '16']);
const SPECIAL_CATEGORY_STATE_NAMES = new Set(['nagaland', 'manipur', 'mizoram', 'tripura']);
// Notification 14/2019-CT: Uttarakhand, Sikkim, Arunachal, Nagaland, Manipur, Mizoram, Tripura, Meghalaya -> ₹75L cap.
export const COMPOSITION_SPECIAL_STATE_CODES = new Set([
  '05',
  '11',
  '12',
  '13',
  '14',
  '15',
  '16',
  '17',
]);
const COMPOSITION_SPECIAL_STATE_NAMES = new Set([
  'uttarakhand',
  'sikkim',
  'arunachal pradesh',
  'nagaland',
  'manipur',
  'mizoram',
  'tripura',
  'meghalaya',
]);
const NON_MEANINGFUL_GSTIN_VALUES = new Set(['', 'not set', 'n/a', 'na', 'none', 'null', '-']);

export const INDIAN_STATES: readonly string[] = [
  '01-Jammu and Kashmir',
  '02-Himachal Pradesh',
  '03-Punjab',
  '04-Chandigarh',
  '05-Uttarakhand',
  '06-Haryana',
  '07-Delhi',
  '08-Rajasthan',
  '09-Uttar Pradesh',
  '10-Bihar',
  '11-Sikkim',
  '12-Arunachal Pradesh',
  '13-Nagaland',
  '14-Manipur',
  '15-Mizoram',
  '16-Tripura',
  '17-Meghalaya',
  '18-Assam',
  '19-West Bengal',
  '20-Jharkhand',
  '21-Odisha',
  '22-Chhattisgarh',
  '23-Madhya Pradesh',
  '24-Gujarat',
  '26-Dadra and Nagar Haveli and Daman and Diu',
  '27-Maharashtra',
  '29-Karnataka',
  '30-Goa',
  '31-Lakshadweep',
  '32-Kerala',
  '33-Tamil Nadu',
  '34-Puducherry',
  '35-Andaman and Nicobar Islands',
  '36-Telangana',
  '37-Andhra Pradesh',
  '38-Ladakh',
];

const STATE_BY_PREFIX = new Map<string, string>(
  INDIAN_STATES.map((entry) => [entry.slice(0, 2), entry])
);

export const GSTIN_REGEX = /^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$/;

export const COMPOSITION_DECLARATION =
  'Composition taxable person, not eligible to collect tax on supplies';

function toPaisa(value: number): number {
  const safe = Number.isFinite(value) ? value : 0;
  if (safe === 0) return 0;
  const sign = safe < 0 ? -1 : 1;
  const abs = Math.abs(safe);
  const str = abs.toString();
  if (str.includes('e') || str.includes('E')) {
    return sign * Math.floor(abs * 100 + 0.5 + 1e-12);
  }
  const [intPart, fracPart = ''] = str.split('.');
  const padded = (fracPart + '00').slice(0, 2);
  const rest = fracPart.slice(2);
  let paisa = Number(intPart) * 100 + Number(padded);
  if (rest.length > 0 && rest[0] >= '5') {
    paisa += 1;
  }
  return sign * paisa;
}

function roundHalfUpDiv(numerator: number, denominator: number): number {
  const quotient = Math.floor(numerator / denominator);
  const remainder = numerator - quotient * denominator;
  return remainder * 2 >= denominator ? quotient + 1 : quotient;
}

function round2(value: number): number {
  return toPaisa(value) / 100;
}

function isGstRegistrationType(value: unknown): value is GstRegistrationType {
  return value === 'none' || value === 'composition' || value === 'regular';
}

export function isMeaningfulGstin(value: string | null | undefined): boolean {
  if (typeof value !== 'string') return false;
  return !NON_MEANINGFUL_GSTIN_VALUES.has(value.trim().toLowerCase());
}

export function isValidGstin(value: string | null | undefined): boolean {
  if (!isMeaningfulGstin(value)) return false;
  return GSTIN_REGEX.test(value!.trim().toUpperCase());
}

export function deriveStateCodeFromGstin(gstin: string | null | undefined): string | null {
  if (!isMeaningfulGstin(gstin)) return null;
  const prefix = gstin!.trim().slice(0, 2);
  if (!/^[0-9]{2}$/.test(prefix)) return null;
  return STATE_BY_PREFIX.get(prefix) ?? null;
}

export function deriveGstConfigFromRestaurant(
  restaurant?: RestaurantGstFields | null
): GstConfig {
  if (!restaurant) {
    return {
      registrationType: 'none',
      gstin: '',
      defaultGstRate: DEFAULT_GST_RATE,
      pricesIncludeTax: true,
      stateCode: DEFAULT_STATE_CODE,
      showBuyerGstinOnPos: false,
    };
  }

  const gstin = isMeaningfulGstin(restaurant.gstin)
    ? restaurant.gstin!.trim().toUpperCase()
    : '';

  const registrationType: GstRegistrationType = isGstRegistrationType(
    restaurant.gst_registration_type
  )
    ? restaurant.gst_registration_type
    : gstin
      ? 'regular'
      : 'none';

  const rawRate = restaurant.default_gst_rate;
  const parsedRate =
    rawRate !== null && rawRate !== undefined && String(rawRate).trim() !== ''
      ? Number(rawRate)
      : NaN;
  const defaultGstRate =
    Number.isFinite(parsedRate) && ALLOWED_GST_RATES.has(parsedRate)
      ? parsedRate
      : DEFAULT_GST_RATE;

  const pricesIncludeTax =
    typeof restaurant.prices_include_tax === 'boolean'
      ? restaurant.prices_include_tax
      : true;

  const rawState = typeof restaurant.state_code === 'string' ? restaurant.state_code.trim() : '';
  const stateCode =
    (rawState && (STATE_BY_PREFIX.get(rawState.slice(0, 2)) === rawState || /^\d{2}-.+/.test(rawState)
      ? rawState
      : '')) ||
    deriveStateCodeFromGstin(gstin) ||
    DEFAULT_STATE_CODE;

  return {
    registrationType,
    gstin,
    defaultGstRate,
    pricesIncludeTax,
    stateCode,
    showBuyerGstinOnPos: Boolean(restaurant.show_buyer_gstin_on_pos),
  };
}

export function isItcEligibleForRate(rate: number): boolean {
  return Number.isFinite(rate) && Number(rate) >= 18;
}

export function getDocumentTitle(mode: GstRegistrationType): 'TAX INVOICE' | 'BILL OF SUPPLY' {
  return mode === 'regular' ? 'TAX INVOICE' : 'BILL OF SUPPLY';
}

export function calculateBillTax({
  amount,
  rate,
  inclusive,
  registrationType,
}: BillTaxInput): BillTaxResult {
  const safeAmount = Number.isFinite(amount) ? Math.max(0, amount) : 0;
  const safeRate = Number.isFinite(rate) ? Math.max(0, rate) : 0;

  if (registrationType !== 'regular' || safeRate === 0 || safeAmount === 0) {
    const total = toPaisa(safeAmount) / 100;
    return {
      taxable: total,
      tax: 0,
      cgst: 0,
      sgst: 0,
      total,
    };
  }

  const rateBps = toPaisa(safeRate);

  if (inclusive) {
    const totalPaisa = toPaisa(safeAmount);
    const denom = 10000 + rateBps;
    const taxablePaisa = roundHalfUpDiv(totalPaisa * 10000, denom);
    const taxPaisa = Math.max(0, totalPaisa - taxablePaisa);
    const cgstPaisa = Math.floor(taxPaisa / 2);
    const sgstPaisa = taxPaisa - cgstPaisa;
    return {
      taxable: taxablePaisa / 100,
      tax: taxPaisa / 100,
      cgst: cgstPaisa / 100,
      sgst: sgstPaisa / 100,
      total: totalPaisa / 100,
    };
  }

  const taxablePaisa = toPaisa(safeAmount);
  const taxPaisa = roundHalfUpDiv(taxablePaisa * rateBps, 10000);
  const cgstPaisa = Math.floor(taxPaisa / 2);
  const sgstPaisa = taxPaisa - cgstPaisa;
  const totalPaisa = taxablePaisa + taxPaisa;
  return {
    taxable: taxablePaisa / 100,
    tax: taxPaisa / 100,
    cgst: cgstPaisa / 100,
    sgst: sgstPaisa / 100,
    total: totalPaisa / 100,
  };
}

export function gstThresholdForState(stateCode: string | null | undefined): number {
  if (typeof stateCode !== 'string') return 2000000;
  const trimmed = stateCode.trim();
  const prefix = trimmed.slice(0, 2);
  if (SPECIAL_CATEGORY_STATE_CODES.has(prefix)) return 1000000;
  if (SPECIAL_CATEGORY_STATE_NAMES.has(trimmed.toLowerCase())) return 1000000;
  return 2000000;
}

export function compositionCapForState(stateCode: string | null | undefined): number {
  if (typeof stateCode !== 'string') return 15000000;
  const trimmed = stateCode.trim();
  const prefix = trimmed.slice(0, 2);
  if (COMPOSITION_SPECIAL_STATE_CODES.has(prefix)) return 7500000;
  if (COMPOSITION_SPECIAL_STATE_NAMES.has(trimmed.toLowerCase())) return 7500000;
  return 15000000;
}
