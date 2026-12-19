import { supabase } from './supabase';

// Email notifications through Brevo (supabase/email.sql + Edge Function `email`).
// Every in-app notification has an `event`; the admin picks which events are
// also emailed. Rows are readable / editable by staff with the 'notifications'
// section (RLS).

export interface EmailSettings {
  enabled: boolean;
  site_url: string;
  footer_note: string;
  updated_at: string;
}

/** A From address. Must be a sender (or on a domain) verified in Brevo. */
export interface EmailSender {
  id: string;
  label: string;
  name: string;
  email: string;
  reply_to: string;
  is_default: boolean;
}

export type EmailSenderInput = Omit<EmailSender, 'id'>;

export interface EmailEvent {
  event: string;
  audience: 'customer' | 'partner' | 'admin';
  label: string;
  description: string;
  enabled: boolean;
  sender_id: string | null;
  brevo_template_id: number | null;
  sort_order: number;
}

export interface EmailLogRow {
  id: string;
  event: string;
  to_email: string;
  subject: string;
  status: 'sent' | 'failed' | 'skipped';
  error: string;
  created_at: string;
}

export async function loadEmailSettings(): Promise<EmailSettings | null> {
  const { data, error } = await supabase
    .from('email_settings')
    .select('enabled, site_url, footer_note, updated_at')
    .eq('id', true)
    .maybeSingle();
  if (error) throw new Error(error.message);
  return data as EmailSettings | null;
}

export async function saveEmailSettings(v: Omit<EmailSettings, 'updated_at'>): Promise<void> {
  const { error } = await supabase.from('email_settings').update(v).eq('id', true);
  if (error) throw new Error(error.message);
}

export async function loadEmailEvents(): Promise<EmailEvent[]> {
  const { data, error } = await supabase
    .from('email_events')
    .select('event, audience, label, description, enabled, sender_id, brevo_template_id, sort_order')
    .order('sort_order');
  if (error) throw new Error(error.message);
  return (data ?? []) as EmailEvent[];
}

export async function updateEmailEvent(
  event: string,
  patch: Partial<Pick<EmailEvent, 'enabled' | 'sender_id' | 'brevo_template_id'>>,
): Promise<void> {
  const { error } = await supabase.from('email_events').update(patch).eq('event', event);
  if (error) throw new Error(error.message);
}

export async function loadEmailSenders(): Promise<EmailSender[]> {
  const { data, error } = await supabase
    .from('email_senders')
    .select('id, label, name, email, reply_to, is_default')
    .order('is_default', { ascending: false })
    .order('created_at');
  if (error) throw new Error(error.message);
  return (data ?? []) as EmailSender[];
}

const senderError = (message: string) =>
  /email_senders_email_key|duplicate key/.test(message) ? 'That address is already in the list.' : message;

export async function saveEmailSender(id: string | null, v: EmailSenderInput): Promise<void> {
  const { error } = id
    ? await supabase.from('email_senders').update(v).eq('id', id)
    : await supabase.from('email_senders').insert(v);
  if (error) throw new Error(senderError(error.message));
}

export async function deleteEmailSender(id: string): Promise<void> {
  const { error } = await supabase.from('email_senders').delete().eq('id', id);
  if (error) throw new Error(error.message);
}

export async function loadEmailLog(): Promise<EmailLogRow[]> {
  const { data, error } = await supabase
    .from('email_log')
    .select('id, event, to_email, subject, status, error, created_at')
    .order('created_at', { ascending: false })
    .limit(50);
  if (error) throw new Error(error.message);
  return (data ?? []) as EmailLogRow[];
}

export async function sendTestEmail(to: string, senderId: string | null, templateId: number | null): Promise<void> {
  const { error } = await supabase.functions.invoke('email', {
    body: { test: true, to, sender_id: senderId, template_id: templateId },
  });
  if (!error) return;
  // FunctionsHttpError carries the function's JSON reply in `context`.
  const reply = await (error as { context?: Response }).context?.json?.().catch(() => null);
  throw new Error(reply?.error ?? error.message);
}
