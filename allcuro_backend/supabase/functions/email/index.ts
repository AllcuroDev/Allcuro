// Supabase Edge Function: send a notification by email through Brevo.
//
// Deploy:   cd allcuro_backend && supabase functions deploy email --no-verify-jwt
//           (the database calls it with x-email-secret; the admin panel's
//           "Send test" calls it with the admin's bearer token)
// Secrets:  BREVO_API_KEY   Brevo → SMTP & API → API keys (starts with xkeysib-)
//           EMAIL_SECRET    long random string; the same value goes in
//                           private.email_config.secret (supabase/email.sql)
//           SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.
// SQL:      supabase/email.sql. Setup: EMAIL_SETUP.md at the repo root.
//
// POST /email { notification_id }        header x-email-secret: <EMAIL_SECRET>
//   Loads the notification, re-checks that emails and its event are switched
//   on, finds the recipient's address and sends it from the event's sender
//   (or the default sender), with the event's Brevo template when one is set,
//   else ALLCURO's built-in layout. Every outcome goes to public.email_log.
//   A notification is emailed at most once.
// POST /email { test: true, to, sender_id?, template_id? }   header Authorization: Bearer <admin JWT>
//   Sends a sample so the admin can check a sender / template.
//   Caller must be the full admin or staff with the 'notifications' section.
//
// Brevo template params (use them in Brevo's editor as {{ params.title }} …):
//   title, body, first_name, button_url, button_label, site_url, event

import { createClient } from 'npm:@supabase/supabase-js@2.45.4';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const BREVO_API_KEY = Deno.env.get('BREVO_API_KEY') ?? '';
const EMAIL_SECRET = Deno.env.get('EMAIL_SECRET') ?? '';

const db = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });

const BRAND = '#26593B';
const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;
const UUID_RE = /^[0-9a-f-]{36}$/i;

interface Settings {
  enabled: boolean;
  site_url: string;
  footer_note: string;
}

interface Sender {
  id: string;
  name: string;
  email: string;
  reply_to: string;
}

interface Contact {
  phoneDisplay?: string;
  email?: string;
}

interface Params {
  title: string;
  body: string;
  first_name: string;
  button_url: string;
  button_label: string;
  site_url: string;
  event: string;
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
  const { data, error } = await db.from('email_settings').select('enabled, site_url, footer_note').eq('id', true).maybeSingle();
  if (error) throw error;
  if (!data) throw new Error('email_settings row missing — run supabase/email.sql');
  return data as Settings;
}

/** The given sender, else the default one. */
async function loadSender(id: string | null | undefined): Promise<Sender> {
  if (id) {
    const { data } = await db.from('email_senders').select('id, name, email, reply_to').eq('id', id).maybeSingle();
    if (data) return data as Sender;
  }
  const { data, error } = await db.from('email_senders').select('id, name, email, reply_to').eq('is_default', true).maybeSingle();
  if (error) throw error;
  if (!data) throw new Error('No default sender — add one in Admin → Send Notifications → Emails.');
  return data as Sender;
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
function buttonFor(n: { audience: string; link: string; order_id: string | null }, site: string) {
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

/** ALLCURO's built-in layout (used when the event has no Brevo template). */
function render(
  p: Params,
  ctx: { settings: Settings; sender: Sender; contact: Contact; audience: string },
): { html: string; text: string } {
  const { settings, sender, contact } = ctx;
  const site = settings.site_url;
  const hello = p.first_name ? `Hi ${esc(p.first_name)},` : 'Hello,';
  const bodyHtml = esc(p.body).replace(/\n/g, '<br>');
  const preheader = esc((p.body || p.title).slice(0, 140));
  const helpParts = [
    contact.phoneDisplay
      ? `<a href="tel:${esc(String(contact.phoneDisplay).replace(/\s+/g, ''))}" style="color:${BRAND};text-decoration:none;">${esc(String(contact.phoneDisplay))}</a>`
      : '',
    contact.email ? `<a href="mailto:${esc(contact.email)}" style="color:${BRAND};text-decoration:none;">${esc(contact.email)}</a>` : '',
  ].filter(Boolean);
  const noReply = /^(no-?reply|do-?not-?reply)@/i.test(sender.email) && !sender.reply_to;
  const why =
    ctx.audience === 'admin'
      ? 'You get this because you are on the ALLCURO admin team.'
      : 'You get this email because you have an ALLCURO account.';
  const button = p.button_url
    ? `<table role="presentation" cellpadding="0" cellspacing="0" border="0" style="margin:8px 0 8px;"><tr>
<td align="center" bgcolor="${BRAND}" style="border-radius:10px;">
<a href="${esc(p.button_url)}" target="_blank" style="display:inline-block;padding:13px 26px;font-size:15px;font-weight:600;color:#ffffff;text-decoration:none;border-radius:10px;">${esc(p.button_label)}</a>
</td></tr></table>`
    : '';

  const html = `<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light"><meta name="supported-color-schemes" content="light">
<title>${esc(p.title)}</title></head>
<body style="margin:0;padding:0;background:#F2F4F3;-webkit-font-smoothing:antialiased;">
<div style="display:none;max-height:0;overflow:hidden;opacity:0;color:transparent;">${preheader}&#8203;&nbsp;&#8203;&nbsp;&#8203;&nbsp;</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background:#F2F4F3;">
<tr><td align="center" style="padding:28px 12px;">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:580px;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;">
  <tr><td style="padding:0 4px 18px;">
    <a href="${esc(site)}" style="text-decoration:none;">
      <span style="font-size:24px;font-weight:800;color:${BRAND};letter-spacing:-0.4px;">Allcuro</span>
    </a>
  </td></tr>
  <tr><td style="background:#ffffff;border-radius:16px;border:1px solid #E2E8E4;">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0">
      <tr><td style="height:5px;background:${BRAND};border-radius:16px 16px 0 0;font-size:0;line-height:0;">&nbsp;</td></tr>
      <tr><td style="padding:30px 32px 30px;">
        <p style="margin:0 0 16px;font-size:15px;line-height:1.5;color:#55635C;">${hello}</p>
        <h1 style="margin:0 0 14px;font-size:22px;line-height:1.3;font-weight:700;color:#17231C;">${esc(p.title)}</h1>
        ${bodyHtml ? `<p style="margin:0 0 22px;font-size:15px;line-height:1.65;color:#33413A;">${bodyHtml}</p>` : ''}
        ${button}
        <p style="margin:24px 0 0;font-size:15px;line-height:1.5;color:#33413A;">Warm regards,<br><b>Team ALLCURO</b></p>
      </td></tr>
      ${
        helpParts.length
          ? `<tr><td style="padding:16px 32px;background:#F7F9F8;border-top:1px solid #EDF1EE;border-radius:0 0 16px 16px;font-size:13px;line-height:1.6;color:#55635C;">
        <b style="color:#17231C;">Need help?</b> Our care desk is here for you: ${helpParts.join(' &nbsp;·&nbsp; ')}
      </td></tr>`
          : ''
      }
    </table>
  </td></tr>
  <tr><td align="center" style="padding:20px 16px 0;font-size:12px;line-height:1.7;color:#8A9690;">
    ${noReply ? 'This is an automated message; replies to this address are not read.<br>' : ''}${why}<br>
    ${settings.footer_note ? `${esc(settings.footer_note)}<br>` : ''}
    <a href="${esc(site)}/privacy" style="color:#8A9690;">Privacy Policy</a> &nbsp;·&nbsp;
    <a href="${esc(site)}/terms" style="color:#8A9690;">Terms</a> &nbsp;·&nbsp;
    <a href="${esc(site)}" style="color:#8A9690;">allcuro.com</a>
  </td></tr>
</table>
</td></tr></table>
</body></html>`;

  const text = [
    p.first_name ? `Hi ${p.first_name},` : 'Hello,',
    '',
    p.title,
    '',
    p.body,
    p.button_url ? `\n${p.button_label}: ${p.button_url}` : '',
    '',
    'Warm regards,',
    'Team ALLCURO',
    '',
    contact.phoneDisplay || contact.email
      ? `Need help? ALLCURO care desk: ${[contact.phoneDisplay, contact.email].filter(Boolean).join(' · ')}`
      : '',
    noReply ? 'This is an automated message; replies to this address are not read.' : '',
    why,
    settings.footer_note,
  ]
    .filter((l, i, a) => !(l === '' && a[i - 1] === ''))
    .join('\n')
    .trim();
  return { html, text };
}

async function brevoSend(
  sender: Sender,
  to: { email: string; name: string },
  subject: string,
  content: { html: string; text: string } | { templateId: number; params: Params },
  tag: string,
): Promise<{ ok: true; messageId: string } | { ok: false; error: string }> {
  const payload: Record<string, unknown> = {
    sender: { name: sender.name, email: sender.email },
    to: [to.name ? { email: to.email, name: to.name } : { email: to.email }],
    tags: [tag],
  };
  if (sender.reply_to) payload.replyTo = { email: sender.reply_to };
  if ('templateId' in content) {
    // The template's own subject is used (it may contain {{ params.title }}).
    payload.templateId = content.templateId;
    payload.params = content.params;
  } else {
    payload.subject = subject;
    payload.htmlContent = content.html;
    payload.textContent = content.text;
  }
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

const firstName = (name: string) => name.trim().split(/\s+/)[0] ?? '';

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
  const { data: ev } = await db
    .from('email_events')
    .select('enabled, sender_id, brevo_template_id')
    .eq('event', n.event ?? '')
    .maybeSingle();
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

  const [sender, contact] = await Promise.all([loadSender(ev.sender_id), loadContact()]);
  const button = buttonFor(n, settings.site_url);
  const params: Params = {
    title: n.title,
    body: n.body ?? '',
    first_name: firstName(to.name),
    button_url: button?.href ?? '',
    button_label: button?.label ?? '',
    site_url: settings.site_url,
    event: n.event ?? '',
  };
  const content = ev.brevo_template_id
    ? { templateId: Number(ev.brevo_template_id), params }
    : render(params, { settings, sender, contact, audience: n.audience });
  const result = await brevoSend(sender, to, n.title, content, n.event || n.kind || 'general');
  if (result.ok) {
    await log({ ...base, to_email: to.email, status: 'sent', provider_message_id: result.messageId });
    return json(200, { sent: true });
  }
  console.error(`email for notification ${n.id} failed: ${result.error}`);
  await log({ ...base, to_email: to.email, status: 'failed', error: `From ${sender.email}: ${result.error}` });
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
  const { data: staff } = await db.from('admin_staff').select('sections, is_active').eq('user_id', uid).maybeSingle();
  if (staff?.is_active && Array.isArray(staff.sections) && staff.sections.includes('notifications')) return uid;
  throw Object.assign(new Error('Only admins with Send Notifications access can send a test email.'), { status: 403 });
}

async function sendTest(req: Request, payload: Record<string, unknown>): Promise<Response> {
  const uid = await requireEmailAdmin(req);
  const email = String(payload.to ?? '').trim().toLowerCase();
  if (!EMAIL_RE.test(email)) return json(400, { error: 'Enter a valid email address.' });
  const senderId = typeof payload.sender_id === 'string' && UUID_RE.test(payload.sender_id) ? payload.sender_id : null;
  const templateId = Number(payload.template_id) > 0 ? Math.floor(Number(payload.template_id)) : null;
  const [settings, sender, contact] = await Promise.all([loadSettings(), loadSender(senderId), loadContact()]);
  const subject = 'Your ALLCURO booking is confirmed (test)';
  const params: Params = {
    title: subject,
    body: `This is a test email sent from ${sender.name} <${sender.email}>.\nReal emails look like this, with the booking details in this space.`,
    first_name: '',
    button_url: `${settings.site_url}/bookings`,
    button_label: 'View booking',
    site_url: settings.site_url,
    event: 'test',
  };
  const content = templateId ? { templateId, params } : render(params, { settings, sender, contact, audience: 'customer' });
  const result = await brevoSend(sender, { email, name: '' }, subject, content, 'test');
  await log({
    user_id: uid,
    event: 'test',
    to_email: email,
    subject: templateId ? `${subject} · template #${templateId}` : subject,
    status: result.ok ? 'sent' : 'failed',
    provider_message_id: result.ok ? result.messageId : null,
    error: result.ok ? '' : `From ${sender.email}: ${result.error}`,
  });
  return result.ok ? json(200, { sent: true }) : json(502, { error: result.error });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return json(405, { error: 'Method not allowed' });
  if (!BREVO_API_KEY) return json(503, { error: 'BREVO_API_KEY is not set on the email function.' });

  const payload = await req.json().catch(() => ({}));
  try {
    if (payload.test === true) return await sendTest(req, payload);

    if (!EMAIL_SECRET) return json(503, { error: 'EMAIL_SECRET is not set' });
    if (!sameSecret(req.headers.get('x-email-secret') ?? '', EMAIL_SECRET)) return json(401, { error: 'Unauthorized' });
    const id = typeof payload.notification_id === 'string' ? payload.notification_id : '';
    if (!UUID_RE.test(id)) return json(400, { error: 'notification_id required' });
    return await sendForNotification(id);
  } catch (e) {
    const status = (e as { status?: number }).status ?? 500;
    if (status === 500) console.error('email function failed:', e);
    return json(status, { error: (e as Error).message });
  }
});
