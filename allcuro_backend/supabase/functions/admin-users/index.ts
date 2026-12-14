// Supabase Edge Function: the full admin manages sub-admin (Team) logins.
//
// Deploy:   cd allcuro_backend && supabase functions deploy admin-users
//           (JWT verified by the platform; the caller must be the FULL admin —
//           profiles.role = 'admin', same rule as public.is_admin())
// SQL:      supabase/schema.sql (admin_staff table) + supabase/admin_staff.sql.
// CORS:     open to any origin, like `partners`: the admin panel may run on its
//           own domain or a local port, and every call is authorised by the
//           admin's bearer token (no cookies), so the origin adds no protection.
//
// Routes (relative to https://<project-ref>.supabase.co/functions/v1), all POST:
//   /admin-users/list                                  → { staff: Staff[] }
//   /admin-users/create  { email, password, fullName, sections }  → { staff }
//   /admin-users/update  { userId, fullName?, sections?, isActive? } → { staff }
//   /admin-users/password { userId, password }         → { ok: true }
//   /admin-users/delete  { userId }                    → { deleted: true }
//
// A sub-admin signs in on the admin panel's normal login (email + password)
// and sees only the sections in admin_staff.sections; the database enforces
// the same list (public.has_admin_section).

import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

/** Same ids as the admin panel and the admin_staff.sections check. */
const SECTIONS = [
  'orders', 'verification', 'live_ops', 'centres_beds', 'payouts', 'compliance',
  'analytics', 'services', 'equipment', 'medicines', 'coupons', 'content', 'notifications',
];

const admin = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

class HttpError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

function cors(_req: Request): Record<string, string> {
  return {
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, x-supabase-api-version, content-type',
  };
}

const json = (req: Request, status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', ...cors(req) } });

/** The caller's user id, if they are the full admin. */
async function requireFullAdmin(req: Request): Promise<string> {
  const token = (req.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) throw new HttpError(401, 'Please sign in first.');
  const { data, error } = await admin.auth.getUser(token);
  if (error || !data.user) throw new HttpError(401, 'Your session has expired. Please sign in again.');
  const { data: profile } = await admin.from('profiles').select('role').eq('id', data.user.id).maybeSingle();
  if (profile?.role !== 'admin') throw new HttpError(403, 'Only the ALLCURO admin can manage the team.');
  return data.user.id;
}

const str = (v: unknown) => (typeof v === 'string' ? v.trim() : '');

function cleanSections(v: unknown): string[] {
  if (!Array.isArray(v)) throw new HttpError(400, 'Pick at least one section.');
  const out = [...new Set(v.filter((s): s is string => typeof s === 'string' && SECTIONS.includes(s)))];
  if (!out.length) throw new HttpError(400, 'Pick at least one section.');
  return out;
}

function checkPassword(p: string) {
  if (p.length < 8) throw new HttpError(400, 'The password needs at least 8 characters.');
}

/** A staff row the caller can change: never a full admin. */
async function staffRow(userId: string) {
  if (!userId) throw new HttpError(400, 'Missing userId.');
  const { data, error } = await admin.from('admin_staff').select('*').eq('user_id', userId).maybeSingle();
  if (error) throw new Error(error.message);
  if (!data) throw new HttpError(404, 'This team member no longer exists.');
  return data;
}

async function list() {
  const { data, error } = await admin.from('admin_staff').select('*').order('created_at', { ascending: true });
  if (error) throw new Error(error.message);
  // Last sign-in from auth, for the Team list.
  const staff = await Promise.all(
    (data ?? []).map(async (s) => {
      const { data: u } = await admin.auth.admin.getUserById(s.user_id);
      return { ...s, last_sign_in_at: u?.user?.last_sign_in_at ?? null };
    }),
  );
  return { staff };
}

async function create(body: Record<string, unknown>, by: string) {
  const email = str(body.email).toLowerCase();
  const password = typeof body.password === 'string' ? body.password : '';
  const fullName = str(body.fullName);
  const sections = cleanSections(body.sections);
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) throw new HttpError(400, 'Enter a valid email address.');
  if (!fullName) throw new HttpError(400, 'Enter the team member’s name.');
  checkPassword(password);

  const { data: created, error } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { full_name: fullName },
  });
  if (error || !created.user) {
    const msg = error?.message ?? 'Could not create the login.';
    throw new HttpError(/already|registered|exists/i.test(msg) ? 409 : 400,
      /already|registered|exists/i.test(msg) ? 'An account with this email already exists.' : msg);
  }
  const uid = created.user.id;
  // handle_new_user (schema.sql) makes the profile; set the name in case metadata was ignored.
  await admin.from('profiles').update({ full_name: fullName }).eq('id', uid);
  const { data: row, error: sErr } = await admin
    .from('admin_staff')
    .insert({ user_id: uid, email, full_name: fullName, sections, is_active: true, created_by: by })
    .select()
    .single();
  if (sErr) {
    // Don't leave a login with no access behind.
    await admin.auth.admin.deleteUser(uid);
    throw new Error(sErr.message);
  }
  return { staff: row };
}

async function update(body: Record<string, unknown>) {
  const userId = str(body.userId);
  await staffRow(userId);
  const patch: Record<string, unknown> = {};
  if (body.fullName !== undefined) {
    const name = str(body.fullName);
    if (!name) throw new HttpError(400, 'Enter the team member’s name.');
    patch.full_name = name;
  }
  if (body.sections !== undefined) patch.sections = cleanSections(body.sections);
  if (body.isActive !== undefined) patch.is_active = body.isActive === true;
  if (!Object.keys(patch).length) throw new HttpError(400, 'Nothing to change.');
  const { data, error } = await admin.from('admin_staff').update(patch).eq('user_id', userId).select().single();
  if (error) throw new Error(error.message);
  // A disabled member is signed out everywhere at once (their refresh tokens stop working).
  if (patch.is_active === false) {
    await admin.auth.admin.updateUserById(userId, { ban_duration: '876000h' });
  } else if (patch.is_active === true) {
    await admin.auth.admin.updateUserById(userId, { ban_duration: 'none' });
  }
  return { staff: data };
}

async function setPassword(body: Record<string, unknown>) {
  const userId = str(body.userId);
  await staffRow(userId);
  const password = typeof body.password === 'string' ? body.password : '';
  checkPassword(password);
  const { error } = await admin.auth.admin.updateUserById(userId, { password });
  if (error) throw new Error(error.message);
  return { ok: true };
}

async function remove(body: Record<string, unknown>) {
  const userId = str(body.userId);
  await staffRow(userId);
  // The login was made only for the panel: remove it (cascades profile + admin_staff).
  // If it is also used elsewhere (a customer or partner account), keep the login
  // and only take away panel access.
  const [{ count: orders }, { count: partners }] = await Promise.all([
    admin.from('orders').select('id', { count: 'exact', head: true }).eq('customer_id', userId),
    admin.from('partners').select('id', { count: 'exact', head: true }).eq('user_id', userId),
  ]);
  if ((orders ?? 0) > 0 || (partners ?? 0) > 0) {
    const { error } = await admin.from('admin_staff').delete().eq('user_id', userId);
    if (error) throw new Error(error.message);
    return { deleted: true, loginKept: true };
  }
  const { error } = await admin.auth.admin.deleteUser(userId);
  if (error) throw new Error(error.message);
  return { deleted: true, loginKept: false };
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: cors(req) });
  const route = new URL(req.url).pathname.replace(/^.*?\/admin-users\/?/, '');
  try {
    if (req.method !== 'POST') throw new HttpError(404, 'Not found');
    const by = await requireFullAdmin(req);
    const body = (await req.json().catch(() => ({}))) as Record<string, unknown>;
    switch (route) {
      case 'list':
        return json(req, 200, await list());
      case 'create':
        return json(req, 200, await create(body, by));
      case 'update':
        return json(req, 200, await update(body));
      case 'password':
        return json(req, 200, await setPassword(body));
      case 'delete':
        return json(req, 200, await remove(body));
      default:
        throw new HttpError(404, 'Not found');
    }
  } catch (e) {
    const status = e instanceof HttpError ? e.status : 500;
    if (status === 500) console.error(e);
    return json(req, status, { error: e instanceof Error ? e.message : 'Something went wrong.' });
  }
});
