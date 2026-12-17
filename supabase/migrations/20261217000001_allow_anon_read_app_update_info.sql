-- Allow anonymous/cold-start clients (before auth hydration) to read only app_update_info
DROP POLICY IF EXISTS "Anon can read app_update_info" ON public.platform_config;
CREATE POLICY "Anon can read app_update_info"
  ON public.platform_config FOR SELECT
  TO anon
  USING (key = 'app_update_info');
