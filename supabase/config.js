// Browser-safe Supabase settings. Use only the project URL and publishable/anon key.
// Never put a service_role / secret key in this file.
export const SUPABASE_URL = "https://vhqmrvwgbcfpqizubtdq.supabase.co";
export const SUPABASE_PUBLIC_KEY = "sb_publishable_iEtHN4wYRUqI1u0LYJAS9w_sf0TxC-Z";
export const isSupabaseConfigured = () =>
  SUPABASE_URL.startsWith("https://") &&
  !SUPABASE_URL.includes("YOUR_") &&
  !SUPABASE_PUBLIC_KEY.includes("YOUR_") &&
  SUPABASE_PUBLIC_KEY.length > 10;
