import { supabase } from './supabase';

// WhatsApp notifications through Meta's Cloud API (supabase/whatsapp.sql + Edge
// Function `whatsapp`). Works like lib/emails.ts, except that every message is
// a template Meta has to approve before it can be sent.

export interface WhatsAppSettings {
  enabled: boolean;
  team_numbers: string[];
}

interface TemplateVersion {
  name: string;
  language: string;
  body: string;
  button_url: string;
}

export interface WhatsAppEvent {
  event: string;
  audience: 'customer' | 'partner' | 'admin';
  label: string;
  description: string;
  enabled: boolean;
  category: 'UTILITY' | 'MARKETING';
  body: string;
  vars: string[];
  button_label: string;
  submitted: TemplateVersion | null;
  /** The approved version messages are sent with; null = nothing can be sent yet. */
  live: TemplateVersion | null;
  meta_status: string;
  meta_reason: string;
  meta_category: string;
}

export interface WhatsAppLogRow {
  id: string;
  event: string;
  to_phone: string;
  status: 'sending' | 'sent' | 'delivered' | 'read' | 'failed';
  error: string;
  created_at: string;
}

/** Which Meta details are saved on the function (never the values). */
export interface WhatsAppConnection {
  token: boolean;
  phone_number_id: boolean;
  waba_id: boolean;
  app_secret: boolean;
  verify_token: boolean;
  webhook_url: string;
}

export async function loadWhatsAppSettings(): Promise<WhatsAppSettings | null> {
  const { data, error } = await supabase.from('whatsapp_settings').select('enabled, team_numbers').eq('id', true).maybeSingle();
  if (error) throw new Error(error.message);
  return data as WhatsAppSettings | null;
}

export async function saveWhatsAppSettings(v: WhatsAppSettings): Promise<void> {
  const { error } = await supabase.from('whatsapp_settings').update(v).eq('id', true);
  if (error) throw new Error(error.message);
}

export async function loadWhatsAppEvents(): Promise<WhatsAppEvent[]> {
  const { data, error } = await supabase
    .from('whatsapp_events')
    .select(
      'event, audience, label, description, enabled, category, body, vars, button_label, submitted, live, meta_status, meta_reason, meta_category',
    )
    .order('sort_order');
  if (error) throw new Error(error.message);
  return (data ?? []) as WhatsAppEvent[];
}

export async function updateWhatsAppEvent(event: string, patch: Partial<Pick<WhatsAppEvent, 'enabled' | 'body'>>): Promise<void> {
  const { error } = await supabase.from('whatsapp_events').update(patch).eq('event', event);
  if (error) throw new Error(error.message);
}

export async function loadWhatsAppLog(): Promise<WhatsAppLogRow[]> {
  const { data, error } = await supabase
    .from('whatsapp_log')
    .select('id, event, to_phone, status, error, created_at')
    .order('created_at', { ascending: false })
    .limit(50);
  if (error) throw new Error(error.message);
  return (data ?? []) as WhatsAppLogRow[];
}

async function call<T>(body: Record<string, unknown>): Promise<T> {
  const { data, error } = await supabase.functions.invoke('whatsapp', { body });
  if (!error) return data as T;
  // FunctionsHttpError carries the function's JSON reply in `context`.
  const reply = await (error as { context?: Response }).context?.json?.().catch(() => null);
  throw new Error(reply?.error ?? error.message);
}

export const loadWhatsAppConnection = () => call<WhatsAppConnection>({ action: 'status' });
export const syncWhatsAppTemplates = () => call<{ changed: number }>({ action: 'sync' });
export const submitWhatsAppTemplates = (events: string[]) =>
  call<{ results: { event: string; ok: boolean; error?: string }[] }>({ action: 'submit', events });
export const sendTestWhatsApp = (to: string, event: string) => call<{ sent: true }>({ action: 'test', to, event });
