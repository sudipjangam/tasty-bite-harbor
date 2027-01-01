-- ============================================================================
-- Migration: Add GST registration settings columns & order/invoice GST fields
-- ============================================================================
-- Adds registration mode, default GST rate, tax-inclusive pricing flag,
-- state code (place of supply), and POS buyer GSTIN toggle on restaurants.
-- Adds nullable GST snapshot columns on orders and nullable order_id FK on
-- invoices for linking POS orders to formal tax invoices.
-- Preserves existing GST-registered restaurants by backfilling 'regular'
-- only where gstin is non-empty and not a recognized placeholder
-- ('', 'not set', 'n/a', 'na', 'none', 'null', '-').
--
-- RLS audit note (no policy changes needed here):
--   Existing policies on public.restaurants already permit owners/managers
--   (and franchise owners/admins/platform admins) to UPDATE their own row:
--     - "Admins can manage their restaurant" (20251214154323)
--     - "Users can update their restaurant data" (20250717022053)
--     - "Franchise owners can update branches" (20261006210000)
--   Policies are left untouched to preserve franchise isolation via
--   public.get_user_accessible_restaurants().
-- ============================================================================

ALTER TABLE public.restaurants
  ADD COLUMN IF NOT EXISTS gst_registration_type text NOT NULL DEFAULT 'none'
    CHECK (gst_registration_type IN ('none', 'composition', 'regular')),
  ADD COLUMN IF NOT EXISTS default_gst_rate numeric(5,2) NOT NULL DEFAULT 5.00
    CHECK (default_gst_rate IN (0, 5, 12, 18, 28)),
  ADD COLUMN IF NOT EXISTS prices_include_tax boolean NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS state_code text NOT NULL DEFAULT '27-Maharashtra',
  ADD COLUMN IF NOT EXISTS show_buyer_gstin_on_pos boolean NOT NULL DEFAULT false;

-- Backfill existing GST-registered restaurants without overwriting explicit choices.
-- Matches NON_MEANINGFUL_GSTIN_VALUES in src/utils/gstConfig.ts.
UPDATE public.restaurants
   SET gst_registration_type = 'regular'
 WHERE gst_registration_type = 'none'
   AND gstin IS NOT NULL
   AND lower(btrim(gstin)) NOT IN ('', 'not set', 'n/a', 'na', 'none', 'null', '-');

-- Backfill state_code from first 2 digits of GSTIN when default is still set.
UPDATE public.restaurants
   SET state_code = CASE left(btrim(gstin), 2)
     WHEN '01' THEN '01-Jammu and Kashmir'
     WHEN '02' THEN '02-Himachal Pradesh'
     WHEN '03' THEN '03-Punjab'
     WHEN '04' THEN '04-Chandigarh'
     WHEN '05' THEN '05-Uttarakhand'
     WHEN '06' THEN '06-Haryana'
     WHEN '07' THEN '07-Delhi'
     WHEN '08' THEN '08-Rajasthan'
     WHEN '09' THEN '09-Uttar Pradesh'
     WHEN '10' THEN '10-Bihar'
     WHEN '11' THEN '11-Sikkim'
     WHEN '12' THEN '12-Arunachal Pradesh'
     WHEN '13' THEN '13-Nagaland'
     WHEN '14' THEN '14-Manipur'
     WHEN '15' THEN '15-Mizoram'
     WHEN '16' THEN '16-Tripura'
     WHEN '17' THEN '17-Meghalaya'
     WHEN '18' THEN '18-Assam'
     WHEN '19' THEN '19-West Bengal'
     WHEN '20' THEN '20-Jharkhand'
     WHEN '21' THEN '21-Odisha'
     WHEN '22' THEN '22-Chhattisgarh'
     WHEN '23' THEN '23-Madhya Pradesh'
     WHEN '24' THEN '24-Gujarat'
     WHEN '26' THEN '26-Dadra and Nagar Haveli and Daman and Diu'
     WHEN '27' THEN '27-Maharashtra'
     WHEN '29' THEN '29-Karnataka'
     WHEN '30' THEN '30-Goa'
     WHEN '31' THEN '31-Lakshadweep'
     WHEN '32' THEN '32-Kerala'
     WHEN '33' THEN '33-Tamil Nadu'
     WHEN '34' THEN '34-Puducherry'
     WHEN '35' THEN '35-Andaman and Nicobar Islands'
     WHEN '36' THEN '36-Telangana'
     WHEN '37' THEN '37-Andhra Pradesh'
     WHEN '38' THEN '38-Ladakh'
     ELSE state_code
   END
 WHERE state_code = '27-Maharashtra'
   AND gstin IS NOT NULL
   AND lower(btrim(gstin)) NOT IN ('', 'not set', 'n/a', 'na', 'none', 'null', '-')
   AND left(btrim(gstin), 2) IN (
     '01','02','03','04','05','06','07','08','09','10','11','12',
     '13','14','15','16','17','18','19','20','21','22','23','24',
     '26','27','29','30','31','32','33','34','35','36','37','38'
   );

-- Nullable GST snapshot columns on public.orders (idempotent, metadata-only).
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS tax_amount numeric(12,2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS gst_rate numeric(5,2) DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS prices_include_tax boolean DEFAULT NULL,
  ADD COLUMN IF NOT EXISTS gst_registration_type text DEFAULT NULL
    CHECK (gst_registration_type IS NULL OR gst_registration_type IN ('none', 'composition', 'regular')),
  ADD COLUMN IF NOT EXISTS buyer_gstin text DEFAULT NULL;

-- Nullable order link on public.invoices (idempotent) + partial index.
ALTER TABLE public.invoices
  ADD COLUMN IF NOT EXISTS order_id uuid NULL REFERENCES public.orders(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_invoices_order_id
  ON public.invoices (order_id)
  WHERE order_id IS NOT NULL;
