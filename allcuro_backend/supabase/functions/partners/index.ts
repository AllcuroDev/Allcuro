// Supabase Edge Function: admin actions on partner accounts.
//
// Deploy:   cd allcuro_backend && supabase functions deploy partners
//           (JWT verified by the platform; the caller must be an admin —
//           profiles.role = 'admin' — or an active sub-admin with the
//           'verification' section, same rule as has_admin_section('verification'))
// CORS:     open to any origin (see cors()); the admin JWT is the guard.
//
// Routes (relative to https://<project-ref>.supabase.co/functions/v1):
//   POST /partners/delete   { partnerId }   → { deleted: true, files: <count> }
//        409 when the partner is already live (approved / suspended):
//        suspend them instead, so bookings and payouts keep their history.
//
// Deletes a partner that is still signing up or waiting for approval, and
// every file they gave us while doing so: KYC documents (Aadhaar photos,
// registration certificate, degree, medical report — kyc-documents
// `<uid>/<role>/…`), plus their profile and centre photos. Their login stays
// (it may also be a customer account); they can sign up as a partner again.
// Rows that point at the partner cascade or are set null (see marketplace.sql,
// features.sql, orders.sql).

import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

/** Statuses before a partner goes live: sign-up, setup, review, changes requested. */
const DELETABLE = ['incomplete', 'onboarding', 'under_review', 'site_visit_scheduled', 'rejected'];

const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

// Any origin: the admin panel may be served from its own domain or a local
// port, and every call is authorised by the admin's bearer token (no cookies),
// so the origin adds no protection here.
function cors(_req: Request): Record<string, string> {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, x-supabase-api-version, content-type',
  };
}

const json = (req: Request, status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', ...cors(req) } });

async function requireAdmin(req: Request) {
  const token = (req.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) throw new HttpError(401, 'Please sign in first.');
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) throw new HttpError(401, 'Your session has expired. Please sign in again.');
  const { data: profile } = await admin.from('profiles').select('role').eq('id', data.user.id).maybeSingle();
  if (profile?.role === 'admin') return;
  // Sub-admins with the Partner verification section (public.has_admin_section('verification')).
  const { data: staff } = await admin
    .from('admin_staff')
    .select('sections, is_active')
    .eq('user_id', data.user.id)
    .maybeSingle();
  if (staff?.is_active && (staff.sections ?? []).includes('verification')) return;
  throw new HttpError(403, 'Only ALLCURO admins can do this.');
}

/** Every object path under `prefix` in `bucket` (storage list isn't recursive). */
async function listAll(bucket: string, prefix: string): Promise<string[]> {
  const out: string[] = [];
  for (let offset = 0; ; offset += 100) {
    const { data, error } = await admin.storage.from(bucket).list(prefix, { limit: 100, offset });
    if (error) {
      if (error.message.toLowerCase().includes('not found')) return out;
      throw new Error(`${bucket}: ${error.message}`);
    }
    if (!data?.length) break;
    for (const entry of data) {
      const path = `${prefix}/${entry.name}`;
      if (entry.id) out.push(path);
      else out.push(...(await listAll(bucket, path)));
    }
    if (data.length < 100) break;
  }
  return out;
}

/** Storage files the partner row points at: document paths and public photo URLs, inside the user's own folder. */
function referencedFiles(row: Record<string, unknown>, uid: string): Map<string, Set<string>> {
  const files = new Map<string, Set<string>>();
  const add = (bucket: string, path: string) => {
    if (!path.startsWith(`${uid}/`)) return; // never touch anyone else's files
    if (!files.has(bucket)) files.set(bucket, new Set());
    files.get(bucket)!.add(path);
  };
  const visit = (v: unknown) => {
    if (typeof v === 'string') {
      const m = v.match(/\/storage\/v1\/object\/(?:public|sign|authenticated)\/([^/]+)\/([^?#]+)/);
      if (m) add(m[1], decodeURIComponent(m[2]));
    } else if (Array.isArray(v)) {
      v.forEach(visit);
    } else if (v && typeof v === 'object') {
      for (const value of Object.values(v)) visit(value);
    }
  };
  visit(row);
  // details.documents[id].path → kyc-documents
  const docs = ((row.details as Record<string, unknown> | null)?.documents ?? {}) as Record<string, { path?: unknown }>;
  for (const doc of Object.values(docs)) if (typeof doc?.path === 'string') add('kyc-documents', doc.path);
  return files;
}

async function deletePartner(req: Request) {
  await requireAdmin(req);
  const body = await req.json().catch(() => ({}));
  const partnerId = typeof body?.partnerId === 'string' ? body.partnerId : '';
  if (!partnerId) throw new HttpError(400, 'Missing partnerId.');

  const { data: row, error } = await admin.from('partners').select('*').eq('id', partnerId).maybeSingle();
  if (error) throw new Error(error.message);
  if (!row) throw new HttpError(404, 'This partner no longer exists.');
  if (!DELETABLE.includes(row.status)) {
    throw new HttpError(409, 'This partner is live. Suspend them instead — deleting would break their bookings and payout history.');
  }

  const uid: string = row.user_id;
  const files = referencedFiles(row, uid);
  // Everything uploaded for this role during sign-up and review.
  const kyc = files.get('kyc-documents') ?? new Set<string>();
  for (const path of await listAll('kyc-documents', `${uid}/${row.role}`)) kyc.add(path);
  files.set('kyc-documents', kyc);

  // Keep anything the same login still uses: their customer profile photo, or
  // files referenced by another partner role they hold.
  const [{ data: profile }, { data: others }] = await Promise.all([
    admin.from('profiles').select('avatar_url').eq('id', uid).maybeSingle(),
    admin.from('partners').select('*').eq('user_id', uid).neq('id', partnerId),
  ]);
  const keep = referencedFiles({ profile, others: others ?? [] }, uid);
  for (const [bucket, paths] of keep) for (const path of paths) files.get(bucket)?.delete(path);

  // Delete the row first so nothing is left pointing at removed files.
  const { error: dErr } = await admin.from('partners').delete().eq('id', partnerId);
  if (dErr) throw new Error(dErr.message);

  let count = 0;
  for (const [bucket, paths] of files) {
    const list = [...paths];
    for (let i = 0; i < list.length; i += 100) {
      const { data, error: rErr } = await admin.storage.from(bucket).remove(list.slice(i, i + 100));
      if (rErr) console.error(`${bucket}: ${rErr.message}`);
      count += data?.length ?? 0;
    }
  }
  return { deleted: true, files: count };
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(req) });
  const route = new URL(req.url).pathname.replace(/^.*?\/partners\/?/, '');
  try {
    if (req.method !== 'POST' || route !== 'delete') throw new HttpError(404, 'Not found');
    return json(req, 200, await deletePartner(req));
  } catch (e) {
    const status = e instanceof HttpError ? e.status : 500;
    if (status === 500) console.error(e);
    return json(req, status, { error: e instanceof Error ? e.message : 'Something went wrong.' });
  }
});
