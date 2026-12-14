// Supabase Edge Function: send a push notification (Firebase Cloud Messaging).
//
// Deploy:   cd allcuro_backend && supabase functions deploy push --no-verify-jwt
//           (called by the database, not by users: it checks x-push-secret instead)
// Secrets:  PUSH_SECRET                 long random string; the same value goes in
//                                       private.push_config.secret (supabase/push.sql)
//           FIREBASE_SERVICE_ACCOUNT    the Firebase service-account JSON (whole file)
//           SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.
// SQL:      supabase/push.sql (push_tokens + the trigger that calls this function).
// Setup:    PUSH_SETUP.md at the repo root.
//
// POST /push   { notification_id }   header x-push-secret: <PUSH_SECRET>
//   → { sent, failed, removed }
// Loads the notification, finds the recipient's tokens for the matching app
// (audience 'customer' → app 'customer', 'partner' → 'partner'), sends one FCM
// HTTP v1 message per token and deletes tokens FCM says are no longer valid.

import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const PUSH_SECRET = Deno.env.get('PUSH_SECRET') ?? '';
const SERVICE_ACCOUNT = Deno.env.get('FIREBASE_SERVICE_ACCOUNT') ?? '';

const db = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

interface ServiceAccount {
  project_id: string;
  client_email: string;
  private_key: string;
  token_uri?: string;
}

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } });
}

/** Constant-time string comparison (the secret must not leak through timing). */
function sameSecret(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

// --- Google OAuth2 access token from the service account (cached per isolate) ---

let cachedToken: { value: string; expiresAt: number } | null = null;

function base64url(data: Uint8Array | string): string {
  const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : data;
  let bin = '';
  for (const b of bytes) bin += String.fromCharCode(b);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function importKey(pem: string): Promise<CryptoKey> {
  const body = pem.replace(/-----(BEGIN|END) PRIVATE KEY-----/g, '').replace(/\s+/g, '');
  const der = Uint8Array.from(atob(body), (c) => c.charCodeAt(0));
  return crypto.subtle.importKey('pkcs8', der, { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
}

async function accessToken(sa: ServiceAccount): Promise<string> {
  if (cachedToken && cachedToken.expiresAt > Date.now() + 60_000) return cachedToken.value;
  const tokenUri = sa.token_uri || 'https://oauth2.googleapis.com/token';
  const now = Math.floor(Date.now() / 1000);
  const header = base64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = base64url(
    JSON.stringify({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: tokenUri,
      iat: now,
      exp: now + 3600,
    }),
  );
  const key = await importKey(sa.private_key);
  const signature = new Uint8Array(
    await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, new TextEncoder().encode(`${header}.${claims}`)),
  );
  const res = await fetch(tokenUri, {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${header}.${claims}.${base64url(signature)}`,
    }),
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || typeof data.access_token !== 'string') {
    throw new Error(`Google token request failed (HTTP ${res.status}): ${data.error_description ?? data.error ?? ''}`);
  }
  cachedToken = { value: data.access_token, expiresAt: Date.now() + (Number(data.expires_in) || 3600) * 1000 };
  return cachedToken.value;
}

// --- FCM ---

type SendResult = 'sent' | 'invalid' | 'failed';

async function sendOne(sa: ServiceAccount, bearer: string, token: string, message: Record<string, unknown>): Promise<SendResult> {
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${bearer}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ message: { ...message, token } }),
  });
  if (res.ok) return 'sent';
  const err = await res.json().catch(() => ({}));
  const status = err?.error?.status as string | undefined;
  const fcmCode = (err?.error?.details ?? []).find((d: Record<string, unknown>) => d.errorCode)?.errorCode as
    | string
    | undefined;
  // UNREGISTERED: app uninstalled / token deleted. SENDER_ID_MISMATCH: token
  // from another Firebase project. INVALID_ARGUMENT only when it is about the
  // token (a payload mistake must not wipe every device). None ever recover.
  const message_ = String(err?.error?.message ?? '');
  if (
    fcmCode === 'UNREGISTERED' ||
    fcmCode === 'SENDER_ID_MISMATCH' ||
    status === 'NOT_FOUND' ||
    (status === 'INVALID_ARGUMENT' && /registration token/i.test(message_))
  ) {
    return 'invalid';
  }
  console.error(`FCM send failed (HTTP ${res.status}) ${status ?? ''} ${fcmCode ?? ''}: ${message_}`);
  return 'failed';
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return json(405, { error: 'Method not allowed' });
  if (!PUSH_SECRET) return json(503, { error: 'PUSH_SECRET is not set' });
  if (!sameSecret(req.headers.get('x-push-secret') ?? '', PUSH_SECRET)) return json(401, { error: 'Unauthorized' });
  if (!SERVICE_ACCOUNT) return json(503, { error: 'FIREBASE_SERVICE_ACCOUNT is not set' });

  let sa: ServiceAccount;
  try {
    sa = JSON.parse(SERVICE_ACCOUNT);
    if (!sa.project_id || !sa.client_email || !sa.private_key) throw new Error('missing fields');
  } catch (e) {
    return json(503, { error: `FIREBASE_SERVICE_ACCOUNT is not a valid service-account JSON (${(e as Error).message})` });
  }

  const payload = await req.json().catch(() => ({}));
  const id = typeof payload.notification_id === 'string' ? payload.notification_id : '';
  if (!/^[0-9a-f-]{36}$/i.test(id)) return json(400, { error: 'notification_id required' });

  try {
    const { data: n, error } = await db
      .from('notifications')
      .select('id, user_id, audience, kind, title, body, order_id, link')
      .eq('id', id)
      .maybeSingle();
    if (error) throw error;
    if (!n) return json(404, { error: 'Notification not found' });
    const app = n.audience === 'customer' ? 'customer' : n.audience === 'partner' ? 'partner' : null;
    if (!app) return json(200, { sent: 0, failed: 0, removed: 0, skipped: 'audience' });

    const { data: tokens, error: tErr } = await db
      .from('push_tokens')
      .select('token, platform')
      .eq('user_id', n.user_id)
      .eq('app', app);
    if (tErr) throw tErr;
    if (!tokens?.length) return json(200, { sent: 0, failed: 0, removed: 0 });

    // FCM data values must be strings. The apps / site map `link` to a screen.
    const data: Record<string, string> = {
      notification_id: n.id,
      audience: n.audience,
      kind: n.kind ?? 'general',
      link: n.link ?? '',
      order_id: n.order_id ?? '',
    };
    const message = {
      notification: { title: n.title, body: n.body ?? '' },
      data,
      android: {
        priority: 'high',
        notification: { sound: 'default', tag: n.id },
      },
      apns: { payload: { aps: { sound: 'default' } } },
      // Web: shown by the browser; the service worker opens `link` on click.
      webpush: { headers: { Urgency: 'high' } },
    };

    const bearer = await accessToken(sa);
    const results = await Promise.all(tokens.map((t) => sendOne(sa, bearer, t.token, message)));
    const invalid = tokens.filter((_, i) => results[i] === 'invalid').map((t) => t.token);
    if (invalid.length) await db.from('push_tokens').delete().in('token', invalid);

    return json(200, {
      sent: results.filter((r) => r === 'sent').length,
      failed: results.filter((r) => r === 'failed').length,
      removed: invalid.length,
    });
  } catch (e) {
    console.error(`push for notification ${id} failed:`, e);
    return json(500, { error: 'Push failed', detail: (e as Error).message });
  }
});
