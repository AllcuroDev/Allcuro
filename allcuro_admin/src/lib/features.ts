import { supabase } from './supabase';
import type { Tone } from './orders';

// Earnings & payouts, SOS alerts, notifications and care-centre inventory —
// see supabase/features.sql and supabase/FEATURES_API.md.

export type EarningStatus = 'pending' | 'processing' | 'paid' | 'on_hold';
export type PayoutStatus = 'processing' | 'paid' | 'failed';

/** A row of public.partner_earnings (written by the database when an order completes). */
export interface EarningRecord {
  id: string;
  /** null once the partner's profile is deleted (the record is kept). */
  partner_id: string | null;
  order_id: string;
  order_code: string;
  title: string;
  gross: number;
  commission_percent: number;
  commission: number;
  amount: number;
  status: EarningStatus;
  payout_id: string | null;
  earned_at: string;
}

/** A row of public.partner_payouts. */
export interface PayoutRecord {
  id: string;
  /** null once the partner's profile is deleted (the record is kept). */
  partner_id: string | null;
  amount: number;
  earnings_count: number;
  period_start: string | null;
  period_end: string | null;
  method: string;
  reference: string;
  status: PayoutStatus;
  note: string;
  created_at: string;
  paid_at: string | null;
}

export const EARNING_LABEL: Record<EarningStatus, string> = {
  pending: 'Pending',
  processing: 'Processing',
  paid: 'Paid',
  on_hold: 'On hold',
};
export const earningTone = (s: EarningStatus): Tone =>
  s === 'paid' ? 'green' : s === 'processing' ? 'blue' : s === 'on_hold' ? 'red' : 'amber';

export const PAYOUT_LABEL: Record<PayoutStatus, string> = { processing: 'Processing', paid: 'Paid', failed: 'Failed' };
export const payoutTone = (s: PayoutStatus): Tone => (s === 'paid' ? 'green' : s === 'failed' ? 'red' : 'blue');

/** partners.bank as the partner apps save it. */
export interface BankDetails {
  holder?: string;
  account?: string;
  ifsc?: string;
  bankName?: string;
  upi?: string;
}
export const asBank = (b: Record<string, unknown> | null | undefined): BankDetails | null => {
  if (!b || typeof b !== 'object') return null;
  const s = (k: string) => (b[k] == null || b[k] === '' ? undefined : String(b[k]));
  const out: BankDetails = { holder: s('holder'), account: s('account'), ifsc: s('ifsc'), bankName: s('bankName'), upi: s('upi') };
  return Object.values(out).some(Boolean) ? out : null;
};

/** Site-wide default commission (site_settings 'payouts'), 20 if unset. */
export async function loadCommissionPercent(): Promise<number> {
  const { data } = await supabase.from('site_settings').select('value').eq('key', 'payouts').maybeSingle();
  const v = Number((data?.value as { commissionPercent?: unknown } | undefined)?.commissionPercent);
  return Number.isFinite(v) ? v : 20;
}

// ---------- SOS ----------

export type SosStatus = 'open' | 'acknowledged' | 'resolved';

/** A row of public.sos_alerts. */
export interface SosAlert {
  id: string;
  order_id: string | null;
  raised_by: string;
  raised_as: 'customer' | 'partner';
  partner_id: string | null;
  lat: number | null;
  lng: number | null;
  note: string;
  status: SosStatus;
  acknowledged_by: string | null;
  acknowledged_at: string | null;
  resolved_by: string | null;
  resolved_at: string | null;
  resolution_note: string;
  created_at: string;
}

export const SOS_LABEL: Record<SosStatus, string> = { open: 'Open', acknowledged: 'Acknowledged', resolved: 'Resolved' };
export const sosTone = (s: SosStatus): Tone => (s === 'open' ? 'red' : s === 'acknowledged' ? 'amber' : 'green');

export async function countOpenSos() {
  const { count } = await supabase.from('sos_alerts').select('id', { count: 'exact', head: true }).eq('status', 'open');
  return count ?? 0;
}

export const mapsLink = (lat: number, lng: number) => `https://www.google.com/maps/search/?api=1&query=${lat},${lng}`;

/** A short, loud two-tone alarm (Web Audio — no asset; silently skipped if the browser blocks audio). */
export function playAlarm() {
  try {
    const Ctx = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!Ctx) return;
    const ctx = new Ctx();
    const gain = ctx.createGain();
    gain.gain.value = 0.25;
    gain.connect(ctx.destination);
    for (let i = 0; i < 6; i++) {
      const osc = ctx.createOscillator();
      osc.type = 'square';
      osc.frequency.value = i % 2 ? 660 : 990;
      osc.connect(gain);
      osc.start(ctx.currentTime + i * 0.22);
      osc.stop(ctx.currentTime + i * 0.22 + 0.18);
    }
    setTimeout(() => void ctx.close(), 2000);
  } catch {
    /* audio blocked */
  }
}

/** Desktop notification, only when the admin has already allowed them. */
export function desktopNotify(title: string, body: string, onClick?: () => void) {
  if (typeof Notification === 'undefined' || Notification.permission !== 'granted') return;
  try {
    const n = new Notification(title, { body, tag: `allcuro-${title}`, requireInteraction: true });
    n.onclick = () => {
      window.focus();
      onClick?.();
      n.close();
    };
  } catch {
    /* some browsers only allow notifications from a service worker */
  }
}

// ---------- Notifications ----------

/** A row of public.notifications. */
export interface NotificationRecord {
  id: string;
  user_id: string;
  audience: 'customer' | 'partner' | 'admin';
  kind: 'order' | 'visit' | 'payment' | 'account' | 'sos' | 'payout' | 'general';
  title: string;
  body: string;
  order_id: string | null;
  link: string;
  read_at: string | null;
  created_at: string;
}

// ---------- Care centre inventory ----------

export interface CentreBed {
  id?: string;
  label?: string;
  occupied?: boolean;
}

export interface CentreRoom {
  id: string;
  partner_id: string;
  ward: string;
  room_number: string;
  rate_per_day: number;
  amenities: string[];
  beds: CentreBed[];
  sort_order: number;
}

export interface CentreStaff {
  id: string;
  partner_id: string;
  name: string;
  role_type: string;
  qualification: string;
  experience_years: number;
  ratio: string;
  shift_rate: number;
  is_certified: boolean;
  certificate_expiring: boolean;
}

export interface CentreEquipment {
  id: string;
  partner_id: string;
  title: string;
  category: string;
  condition: string;
  daily_rate: number;
  monthly_rate: number;
  deposit_amount: number;
  stock_quantity: number;
  specifications: string;
  is_available: boolean;
}

export const STAFF_ROLE_LABEL: Record<string, string> = {
  gnmNurse: 'GNM nurse',
  anmNurse: 'ANM nurse',
  bscNursing: 'B.Sc nursing',
  criticalCareNurse: 'Critical-care nurse',
  careAttendant: 'Care attendant',
  physiotherapist: 'Physiotherapist',
};
export const EQUIPMENT_CATEGORY_LABEL: Record<string, string> = {
  respiratory: 'Respiratory',
  mobility: 'Mobility',
  hospitalBeds: 'Hospital beds',
  icuMonitoring: 'ICU monitoring',
  physiotherapy: 'Physiotherapy',
};
export const CONDITION_LABEL: Record<string, string> = {
  brandNew: 'Brand new',
  refurbishedGradeA: 'Refurbished (A)',
  refurbishedGradeB: 'Refurbished (B)',
};
