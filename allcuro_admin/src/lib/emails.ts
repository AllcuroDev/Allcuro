import { supabase } from './supabase';

// Email notifications through Brevo (supabase/email.sql + Edge Function `email`).
// Every in-app notification has an `event`; the admin picks which events are
// also emailed. Rows are readable / editable by staff with the 'notifications'
// section (RLS).

export interface EmailSettings {
  enabled: boolean;
  sender_name: string;
  sender_email: string;
  reply_to: string;
  site_url: string;
  updated_at: string;
}

export interface EmailEvent {
  event: string;
  audience: 'customer' | 'partner' | 'admin';
  label: string;
  description: string;
  enabled: boolean;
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
    .select('enabled, sender_name, sender_email, reply_to, site_url, updated_at')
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
    .select('event, audience, label, description, enabled, sort_order')
    .order('sort_order');
  if (error) throw new Error(error.message);
  return (data ?? []) as EmailEvent[];
}

export async function setEmailEvent(event: string, enabled: boolean): Promise<void> {
  const { error } = await supabase.from('email_events').update({ enabled }).eq('event', event);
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

export async function sendTestEmail(to: string): Promise<void> {
  const { error } = await supabase.functions.invoke('email', { body: { test: true, to } });
  if (!error) return;
  // FunctionsHttpError carries the function's JSON reply in `context`.
  const reply = await (error as { context?: Response }).context?.json?.().catch(() => null);
  throw new Error(reply?.error ?? error.message);
}
