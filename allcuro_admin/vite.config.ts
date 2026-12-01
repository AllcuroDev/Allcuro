import { defineConfig, loadEnv } from 'vite'
import react from '@vitejs/plugin-react'

// https://vite.dev/config/
export default defineConfig(({ mode }) => {
  // SUPABASE_URL / SUPABASE_ANON_KEY and GOOGLE_MAPS_API_KEY come from .env
  // locally and from the host's environment variables when deployed. Only
  // these are exposed to the browser — never a secret like
  // SUPABASE_SERVICE_ROLE_KEY. The Maps key is a browser key (restrict it by
  // HTTP referrer in Google Cloud).
  const env = loadEnv(mode, process.cwd(), ['SUPABASE_', 'GOOGLE_MAPS_', 'VITE_GOOGLE_MAPS_'])
  return {
    plugins: [react()],
    define: {
      'import.meta.env.SUPABASE_URL': JSON.stringify(env.SUPABASE_URL ?? ''),
      'import.meta.env.SUPABASE_ANON_KEY': JSON.stringify(env.SUPABASE_ANON_KEY ?? ''),
      'import.meta.env.GOOGLE_MAPS_API_KEY': JSON.stringify(
        env.GOOGLE_MAPS_API_KEY || env.VITE_GOOGLE_MAPS_API_KEY || '',
      ),
    },
  }
})
