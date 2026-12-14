import react from '@vitejs/plugin-react'
import { defineConfig, loadEnv } from 'vite'

// https://vite.dev/config/
export default defineConfig(({ mode }) => {
  // SUPABASE_URL / SUPABASE_ANON_KEY and GOOGLE_MAPS_API_KEY come from .env
  // locally and from the host's environment variables on Vercel. Only these
  // are exposed to the browser — never a secret like SUPABASE_SERVICE_ROLE_KEY
  // or the Cashfree secret (those live in Supabase Edge Function secrets).
  const env = loadEnv(mode, process.cwd(), ['SUPABASE_', 'GOOGLE_MAPS_', 'FIREBASE_'])
  return {
    plugins: [react()],
    define: {
      'import.meta.env.SUPABASE_URL': JSON.stringify(env.SUPABASE_URL ?? ''),
      'import.meta.env.SUPABASE_ANON_KEY': JSON.stringify(env.SUPABASE_ANON_KEY ?? ''),
      // Browser key — restrict it to your domains (HTTP referrers) in Google Cloud.
      'import.meta.env.GOOGLE_MAPS_API_KEY': JSON.stringify(env.GOOGLE_MAPS_API_KEY ?? ''),
      // Firebase web app config + VAPID key for push (PUSH_SETUP.md). All public
      // identifiers; empty = push off. The server key stays in Supabase secrets.
      ...Object.fromEntries(
        ['API_KEY', 'AUTH_DOMAIN', 'PROJECT_ID', 'MESSAGING_SENDER_ID', 'APP_ID', 'VAPID_KEY'].map((k) => [
          `import.meta.env.FIREBASE_${k}`,
          JSON.stringify(env[`FIREBASE_${k}`] ?? ''),
        ]),
      ),
    },
  }
})
