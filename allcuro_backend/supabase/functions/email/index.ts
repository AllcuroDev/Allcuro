// Supabase Edge Function: send a notification by email through Brevo.
//
// Deploy:   cd allcuro_backend && supabase functions deploy email --no-verify-jwt
//           (the database calls it with x-email-secret; the admin panel's
//           "Send test email" calls it with the admin's bearer token)
// Secrets:  BREVO_API_KEY   Brevo → SMTP & API → API keys (starts with xkeysib-)
//           EMAIL_SECRET    long random string; the same value goes in
//                           private.email_config.secret (supabase/email.sql)
//           SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.
// SQL:      supabase/email.sql. Setup: EMAIL_SETUP.md at the repo root.
//
// POST /email { notification_id }        header x-email-secret: <EMAIL_SECRET>
//   Loads the notification, re-checks that emails and its event are switched
//   on, finds the recipient's address and sends it. Every outcome is written
//   to public.email_log. A notification is emailed at most once.
// POST /email { test: true, to }         header Authorization: Bearer <admin JWT>
//   Sends a sample email so the admin can check the sender and the look.
//   Caller must be the full admin or staff with the 'notifications' section.

import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const BREVO_API_KEY = Deno.env.get('BREVO_API_KEY') ?? '';
const EMAIL_SECRET = Deno.env.get('EMAIL_SECRET') ?? '';

const db = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

const BRAND = '#26593B';
const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

interface Settings {
  enabled: boolean;
  sender_name: string;
  sender_email: string;
  reply_to: string;
  site_url: string;
}

interface Contact {
  phoneDisplay?: string;
  email?: string;
}

// The admin panel may run on its own domain or a local port; test calls are
// authorised by the admin's bearer token, so the origin adds no protection.
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, x-supabase-api-version, content-type',
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json', ...CORS } });
}

/** Constant-time string comparison (the secret must not leak through timing). */
function sameSecret(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

const esc = (s: string) =>
  s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');

async function loadSettings(): Promise<Settings> {
  const { data, error } = await db
    .from('email_settings')
    .select('enabled, sender_name, sender_email, reply_to, site_url')
    .eq('id', true)
    .maybeSingle();
  if (error) throw error;
  if (!data) throw new Error('email_settings row missing — run supabase/email.sql');
  return data as Settings;
}

async function loadContact(): Promise<Contact> {
  const { data } = await db.from('site_settings').select('value').eq('key', 'contact').maybeSingle();
  return ((data?.value ?? {}) as Contact) || {};
}

/** Same rule as public.email_address_for(): partner email first for partner notifications. */
async function addressFor(userId: string, audience: string): Promise<{ email: string; name: string } | null> {
  const { data: profile } = await db.from('profiles').select('email, full_name').eq('id', userId).maybeSingle();
  let email = '';
  let name = profile?.full_name ?? '';
  if (audience === 'partner') {
    const { data: partner } = await db
      .from('partners')
      .select('email, display_name')
      .eq('user_id', userId)
      .order('updated_at', { ascending: false })
      .limit(1)
      .maybeSingle();
    email = (partner?.email ?? '').trim();
    name = partner?.display_name || name;
  }
  if (!email) email = (profile?.email ?? '').trim();
  email = email.toLowerCase();
  return EMAIL_RE.test(email) ? { email, name: name.trim() } : null;
}

/**
 * Where the button in the email goes. Mirrors how the website maps an inbox
 * link (allcuro_web/src/partner/notifications.ts); partner paths live under
 * /partner on the website.
 */
function buttonFor(n: { audience: string; kind: string; link: string; order_id: string | null }, site: string) {
  const link = (n.link ?? '').trim();
  if (link.startsWith('https://')) return { href: link, label: 'Open' };
  if (n.audience === 'customer') {
    if (link.startsWith('/')) return { href: site + link, label: link.startsWith('/bookings') ? 'View booking' : 'Open ALLCURO' };
    if (n.order_id) return { href: `${site}/bookings/${n.order_id}`, label: 'View booking' };
    return { href: site, label: 'Open ALLCURO' };
  }
  if (n.audience === 'partner') {
    const visit = link.match(/^\/nurse\/visits?\/([0-9a-f-]{36})/i);
    if (visit) return { href: `${site}/partner/nurse/visit/${visit[1]}`, label: 'View visit' };
    if (link.startsWith('/partner/')) return { href: site + link, label: 'Open partner portal' };
    if (link.startsWith('/centre/requests')) return { href: `${site}/partner/centre/requests`, label: 'View admission' };
    return { href: `${site}/partner`, label: 'Open partner portal' };
  }
  return null; // admin: the panel has its own URL; the email is the alert.
}

function render(opts: {
  title: string;
  body: string;
  greetingName: string;
  button: { href: string; label: string } | null;
  contact: Contact;
  audience: string;
}): { html: string; text: string } {
  const { title, body, greetingName, button, contact } = opts;
  const hello = greetingName ? `Hi ${esc(greetingName.split(' ')[0])},` : 'Hi,';
  const bodyHtml = esc(body).replace(/\n/g, '<br>');
  const help = [contact.phoneDisplay, contact.email].filter(Boolean).map((s) => esc(String(s))).join(' · ');
  const why =
    opts.audience === 'admin'
      ? 'You get this because you are on the ALLCURO admin team.'
      : 'You get this email because you have an ALLCURO account.';
  const html = `<!doctype html>
<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(title)}</title></head>
<body style="margin:0;padding:0;background:#F3F5F4;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#1F2A24;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#F3F5F4;padding:24px 12px;">
<tr><td align="center">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:16px;overflow:hidden;border:1px solid #E3E8E5;">
<tr><td style="background:${BRAND};padding:20px 28px;">
<span style="font-size:22px;font-weight:800;color:#ffffff;letter-spacing:-0.3px;">Allcuro</span>
</td></tr>
<tr><td style="padding:28px 28px 8px;">
<p style="margin:0 0 14px;font-size:15px;color:#4A5751;">${hello}</p>
<h1 style="margin:0 0 12px;font-size:20px;line-height:1.35;color:#1F2A24;">${esc(title)}</h1>
${bodyHtml ? `<p style="margin:0 0 20px;font-size:15px;line-height:1.6;color:#33403A;">${bodyHtml}</p>` : ''}
${
  button
    ? `<table role="presentation" cellpadding="0" cellspacing="0" style="margin:4px 0 24px;"><tr><td style="background:${BRAND};border-radius:10px;">
<a href="${esc(button.href)}" style="display:inline-block;padding:12px 22px;font-size:15px;font-weight:600;color:#ffffff;text-decoration:none;">${esc(button.label)}</a>
</td></tr></table>`
    : ''
}
</td></tr>
<tr><td style="padding:16px 28px 24px;border-top:1px solid #EEF1EF;font-size:12px;line-height:1.6;color:#7A8680;">
${help ? `Need help? ALLCURO care desk: ${help}<br>` : ''}${why}
</td></tr>
</table>
</td></tr></table>
</body></html>`;
  const text = [
    hello,
    '',
    title,
    body,
    button ? `\n${button.label}: ${button.href}` : '',
    '',
    help ? `Need help? ALLCURO care desk: ${[contact.phoneDisplay, contact.email].filter(Boolean).join(' · ')}` : '',
    why,
  ]
    .filter((l) => l !== undefined)
    .join('\n');
  return { html, text };
}

async function brevoSend(
  settings: Settings,
  to: { email: string; name: string },
  subject: string,
  content: { html: string; text: string },
  tag: string,
): Promise<{ ok: true; messageId: string } | { ok: false; error: string }> {
  const payload: Record<string, unknown> = {
    sender: { name: settings.sender_name, email: settings.sender_email },
    to: [to.name ? { email: to.email, name: to.name } : { email: to.email }],
    subject,
    htmlContent: content.html,
    textContent: content.text,
    tags: [tag],
  };
  if (settings.reply_to) payload.replyTo = { email: settings.reply_to };
  const res = await fetch('https://api.brevo.com/v3/smtp/email', {
    method: 'POST',
    headers: { 'api-key': BREVO_API_KEY, 'Content-Type': 'application/json', Accept: 'application/json' },
    body: JSON.stringify(payload),
  });
  const data = await res.json().catch(() => ({}));
  if (res.ok) return { ok: true, messageId: String(data.messageId ?? '') };
  return { ok: false, error: `Brevo HTTP ${res.status}: ${data.message ?? data.code ?? 'unknown error'}`.slice(0, 500) };
}

async function log(row: Record<string, unknown>) {
  const { error } = await db.from('email_log').insert(row);
  if (error) console.error('email_log insert failed:', error.message);
}

// --- notification → email ---

async function sendForNotification(id: string): Promise<Response> {
  const { data: n, error } = await db
    .from('notifications')
    .select('id, user_id, audience, kind, title, body, order_id, link, event')
    .eq('id', id)
    .maybeSingle();
  if (error) throw error;
  if (!n) return json(404, { error: 'Notification not found' });

  const settings = await loadSettings();
  const base = { notification_id: n.id, user_id: n.user_id, event: n.event ?? '', subject: n.title };
  if (!settings.enabled) return json(200, { skipped: 'emails off' });
  const { data: ev } = await db.from('email_events').select('enabled').eq('event', n.event ?? '').maybeSingle();
  if (!ev?.enabled) return json(200, { skipped: 'event off' });

  // Once per notification (pg_net may retry; the unique index backs this up).
  const { data: done } = await db
    .from('email_log')
    .select('id')
    .eq('notification_id', n.id)
    .eq('status', 'sent')
    .maybeSingle();
  if (done) return json(200, { skipped: 'already sent' });

  const to = await addressFor(n.user_id, n.audience);
  if (!to) {
    await log({ ...base, status: 'skipped', error: 'No email address on the account' });
    return json(200, { skipped: 'no address' });
  }

  const contact = await loadContact();
  const content = render({
    title: n.title,
    body: n.body ?? '',
    greetingName: to.name,
    button: buttonFor(n, settings.site_url),
    contact,
    audience: n.audience,
  });
  const result = await brevoSend(settings, to, n.title, content, n.event || n.kind || 'general');
  if (result.ok) {
    await log({ ...base, to_email: to.email, status: 'sent', provider_message_id: result.messageId });
    return json(200, { sent: true });
  }
  console.error(`email for notification ${n.id} failed: ${result.error}`);
  await log({ ...base, to_email: to.email, status: 'failed', error: result.error });
  return json(502, { error: result.error });
}

// --- admin test email ---

async function requireEmailAdmin(req: Request): Promise<string> {
  const token = (req.headers.get('authorization') ?? '').replace(/^Bearer\s+/i, '');
  if (!token) throw Object.assign(new Error('Please sign in first.'), { status: 401 });
  const { data, error } = await db.auth.getUser(token);
  if (error || !data.user) throw Object.assign(new Error('Your session has expired. Please sign in again.'), { status: 401 });
  const uid = data.user.id;
  const { data: profile } = await db.from('profiles').select('role').eq('id', uid).maybeSingle();
  if (profile?.role === 'admin') return uid;
  const { data: staff } = await db
    .from('admin_staff')
    .select('sections, is_active')
    .eq('user_id', uid)
    .maybeSingle();
  if (staff?.is_active && Array.isArray(staff.sections) && staff.sections.includes('notifications')) return uid;
  throw Object.assign(new Error('Only admins with Send Notifications access can send a test email.'), { status: 403 });
}

async function sendTest(req: Request, to: string): Promise<Response> {
  const uid = await requireEmailAdmin(req);
  const email = to.trim().toLowerCase();
  if (!EMAIL_RE.test(email)) return json(400, { error: 'Enter a valid email address.' });
  const settings = await loadSettings();
  const contact = await loadContact();
  const subject = 'Test email from ALLCURO';
  const content = render({
    title: subject,
    body: `This is how ALLCURO emails look. It was sent from ${settings.sender_name} <${settings.sender_email}>.\nIf you can read this, Brevo is set up correctly.`,
    greetingName: '',
    button: { href: settings.site_url, label: 'Open ALLCURO' },
    contact,
    audience: 'customer',
  });
  const result = await brevoSend(settings, { email, name: '' }, subject, content, 'test');
  await log({
    user_id: uid,
    event: 'test',
    to_email: email,
    subject,
    status: result.ok ? 'sent' : 'failed',
    provider_message_id: result.ok ? result.messageId : null,
    error: result.ok ? '' : result.error,
  });
  return result.ok ? json(200, { sent: true }) : json(502, { error: result.error });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json(405, { error: 'Method not allowed' });
  if (!BREVO_API_KEY) return json(503, { error: 'BREVO_API_KEY is not set on the email function.' });

  const payload = await req.json().catch(() => ({}));
  try {
    if (payload.test === true) return await sendTest(req, typeof payload.to === 'string' ? payload.to : '');

    if (!EMAIL_SECRET) return json(503, { error: 'EMAIL_SECRET is not set' });
    if (!sameSecret(req.headers.get('x-email-secret') ?? '', EMAIL_SECRET)) return json(401, { error: 'Unauthorized' });
    const id = typeof payload.notification_id === 'string' ? payload.notification_id : '';
    if (!/^[0-9a-f-]{36}$/i.test(id)) return json(400, { error: 'notification_id required' });
    return await sendForNotification(id);
  } catch (e) {
    const status = (e as { status?: number }).status ?? 500;
    if (status === 500) console.error('email function failed:', e);
    return json(status, { error: (e as Error).message });
  }
});
