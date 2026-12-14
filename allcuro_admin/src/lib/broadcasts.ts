import { supabase } from './supabase';

// Admin-sent notifications (supabase/admin_notifications.sql). Each send writes
// one notifications row per recipient, which shows in their inbox and is pushed
// to their phone / browser by the push trigger.

export type BroadcastTarget = 'user' | 'all_customers' | 'all_partners';
export type PartnerKind = 'nurse' | 'doctor' | 'physiotherapist' | 'caregiver' | 'centre';

export interface Recipient {
  user_id: string;
  full_name: string;
  phone: string | null;
  email: string | null;
  role: string;
  partner_name: string | null;
  partner_kind: string | null;
}

export interface Broadcast {
  id: string;
  target: BroadcastTarget;
  audience: 'customer' | 'partner';
  partner_kind: string | null;
  user_id: string | null;
  title: string;
  body: string;
  link: string;
  recipients: number;
  created_at: string;
}

export async function findRecipients(query: string): Promise<Recipient[]> {
  const { data, error } = await supabase.rpc('admin_find_recipients', { p_query: query });
  if (error) throw new Error(error.message);
  return (data ?? []) as Recipient[];
}

export async function sendNotification(v: {
  target: BroadcastTarget;
  title: string;
  body: string;
  link: string;
  userId?: string | null;
  audience?: 'customer' | 'partner';
  partnerKind?: PartnerKind | null;
}): Promise<number> {
  const { data, error } = await supabase.rpc('admin_send_notification', {
    p_target: v.target,
    p_title: v.title,
    p_body: v.body,
    p_link: v.link,
    p_user: v.userId ?? null,
    p_audience: v.audience ?? 'customer',
    p_partner_kind: v.partnerKind ?? null,
  });
  if (error) throw new Error(error.message);
  return Number(data) || 0;
}

export async function recentBroadcasts(): Promise<Broadcast[]> {
  const { data, error } = await supabase
    .from('admin_broadcasts')
    .select('id, target, audience, partner_kind, user_id, title, body, link, recipients, created_at')
    .order('created_at', { ascending: false })
    .limit(30);
  if (error) throw new Error(error.message);
  return (data ?? []) as Broadcast[];
}
