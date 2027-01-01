-- Add cross-device barcode column on inventory_items (nullable, unique per restaurant when set).
-- Safe to run multiple times on both Supabase and self-hosted Oracle Postgres.

ALTER TABLE public.inventory_items
  ADD COLUMN IF NOT EXISTS barcode TEXT;

-- Partial unique index prevents duplicate barcodes within the same restaurant
-- while allowing multiple items without a barcode (NULL or empty string).
CREATE UNIQUE INDEX IF NOT EXISTS idx_inventory_items_restaurant_barcode
  ON public.inventory_items (restaurant_id, barcode)
  WHERE barcode IS NOT NULL AND barcode <> '';

-- Ask PostgREST to refresh its schema cache immediately.
NOTIFY pgrst, 'reload schema';
