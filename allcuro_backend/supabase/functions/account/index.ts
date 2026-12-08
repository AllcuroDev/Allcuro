// Supabase Edge Function: delete my account (customers and partners).
//
// Deploy:   cd allcuro_backend && supabase functions deploy account
//           (JWT verified by the platform and again here)
// Secrets:  ALLOWED_ORIGINS (same as payments) for browser calls from the website.
// SQL:      supabase/account_deletion.sql must be run first.
//
// Routes (relative to https://<project-ref>.supabase.co/functions/v1):
//   POST /account/delete   { confirm: 'DELETE' }   → { deleted: true }
//        409 { error, blockers: string[] } while something is still open
//
// Steps: blockers → scrub personal data on kept records (orders, earnings) →
// remove the user's files from storage → delete the auth user (cascades the
// profile, partner rows, addresses, notifications, centre inventory…).

import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const ALLOWED_ORIGINS = (Deno.env.get('ALLOWED_ORIGINS') ?? '').split(',').map((o) => o.trim()).filter(Boolean);

// Buckets whose objects live under `<uid>/…` (see marketplace.sql / orders.sql storage policies).
const USER_BUCKETS = ['avatars', 'centre-photos', 'kyc-documents', 'prescriptions'];

const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

class HttpError extends Error {
  constructor(public status: number, message: string, public extra: Record<string, unknown> = {}) {
    super(message);
  }
}

function cors(req: Request): Record<string, string> {
  const origin = req.headers.get('origin');
  if (!origin) return {};
  const allow = ALLOWED_ORIGINS.includes('*') ? '*' : ALLOWED_ORIGINS.includes(origin) ? origin : '';
  if (!allow) return {};
  return {
    'Access-Control-Allow-Origin': allow,
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, content-type',
    ...(allow === '*' ? {} : { Vary: 'Origin' }),
  };
}

const json = (req: Request, status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', ...cors(req) } });

async function callerId(req: Request): Promise<string> {
  const token = (req.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) throw new HttpError(401, 'Please sign in first.');
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) throw new HttpError(401, 'Your session has expired. Please sign in again.');
  return data.user.id;
}

/** Every object path under `prefix` in `bucket` (storage list isn't recursive). */
async function listAll(bucket: string, prefix: string): Promise<string[]> {
  const out: string[] = [];
  for (let offset = 0; ; offset += 100) {
    const { data, error } = await admin.storage.from(bucket).list(prefix, { limit: 100, offset });
    if (error) throw new Error(`${bucket}: ${error.message}`);
    if (!data?.length) break;
    for (const entry of data) {
      const path = `${prefix}/${entry.name}`;
      // Folders come back without an id.
      if (entry.id) out.push(path);
      else out.push(...(await listAll(bucket, path)));
    }
    if (data.length < 100) break;
  }
  return out;
}

async function removeFiles(uid: string) {
  for (const bucket of USER_BUCKETS) {
    const paths = await listAll(bucket, uid).catch((e) => {
      // A bucket that doesn't exist on this project is fine.
      if (String(e).includes('not found')) return [];
      throw e;
    });
    for (let i = 0; i < paths.length; i += 100) {
      const { error } = await admin.storage.from(bucket).remove(paths.slice(i, i + 100));
      if (error) throw new Error(`${bucket}: ${error.message}`);
    }
  }
}

async function deleteAccount(req: Request) {
  const uid = await callerId(req);
  const body = await req.json().catch(() => ({}));
  if (body?.confirm !== 'DELETE') throw new HttpError(400, 'Type DELETE to confirm.');

  const { data: blockers, error: bErr } = await admin.rpc('account_deletion_blockers', { p_user: uid });
  if (bErr) throw new Error(bErr.message);
  if (Array.isArray(blockers) && blockers.length) {
    throw new HttpError(409, 'Your account can’t be deleted yet.', { blockers });
  }

  const { error: pErr } = await admin.rpc('prepare_account_deletion', { p_user: uid });
  if (pErr) throw new HttpError(409, pErr.message, { blockers: [pErr.message] });

  await removeFiles(uid);

  const { error: dErr } = await admin.auth.admin.deleteUser(uid);
  if (dErr) throw new Error(dErr.message);
  return { deleted: true };
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(req) });
  const route = new URL(req.url).pathname.replace(/^.*?\/account\/?/, '');
  try {
    if (req.method !== 'POST' || route !== 'delete') throw new HttpError(404, 'Not found');
    return json(req, 200, await deleteAccount(req));
  } catch (e) {
    const status = e instanceof HttpError ? e.status : 500;
    if (status === 500) console.error(e);
    return json(req, status, {
      error: e instanceof Error ? e.message : 'Something went wrong.',
      ...(e instanceof HttpError ? e.extra : {}),
    });
  }
});
