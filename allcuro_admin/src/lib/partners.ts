import { supabase, type PartnerKind, type PartnerRecord, type PartnerStatus } from './supabase';

// Labels and helpers for public.partners (see supabase/marketplace.sql).

export const KIND_LABEL: Record<PartnerKind, string> = {
  nurse: 'Nurse',
  doctor: 'Doctor',
  physiotherapist: 'Physiotherapist',
  caregiver: 'Caregiver',
  centre: 'Care centre',
};

/**
 * How they work with ALLCURO, for the tag under their name: what they chose at
 * sign-up (it also decides how they are booked), else the Employment field.
 * null for care centres.
 */
export function workType(p: Pick<PartnerRecord, 'kind' | 'details' | 'employment_type'>): { label: string; tone: string } | null {
  if (p.kind === 'centre') return null;
  const chosen = p.details?.engagement;
  const label = chosen === 'freelance' ? 'Freelance' : chosen === 'fullTime' ? 'Full-time' : p.employment_type?.trim();
  if (!label) return null;
  return { label, tone: label === 'Full-time' ? 'tone-green' : label === 'Freelance' ? 'tone-purple' : 'tone-grey' };
}

export const STATUS_LABEL: Record<PartnerStatus, string> = {
  incomplete: 'Signing up',
  onboarding: 'Setting up',
  under_review: 'Awaiting review',
  site_visit_scheduled: 'Site visit',
  approved: 'Live',
  rejected: 'Changes requested',
  suspended: 'Suspended',
};

export const statusClass = (s: PartnerStatus) =>
  s === 'approved' ? 'is-live' : s === 'rejected' || s === 'suspended' ? 'is-hidden' : 'is-pending';

export const fmtDate = (iso: string | null) =>
  iso ? new Date(iso).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }) : '—';

/** Before a partner goes live: these can be deleted. Live (approved / suspended) partners can only be suspended. */
export const canDeletePartner = (s: PartnerStatus) =>
  s === 'incomplete' || s === 'onboarding' || s === 'under_review' || s === 'site_visit_scheduled' || s === 'rejected';

export const DELETE_PARTNER_CONFIRM = (name: string) =>
  `Delete ${name || 'this partner'} permanently?\n\nThis removes their partner profile and every document they uploaded while signing up and applying (Aadhaar photos, certificates, medical report, photos). Their login stays, so they can sign up again. This can't be undone.`;

/**
 * Deletes a partner who is still signing up or awaiting approval, with all
 * their uploaded files (Edge Function `partners`, admin only).
 */
export async function deletePartner(partnerId: string): Promise<void> {
  const { error } = await supabase.functions.invoke('partners/delete', { body: { partnerId } });
  if (!error) return;
  // FunctionsHttpError carries the function's JSON reply in `context`.
  const reply = await (error as { context?: Response }).context?.json?.().catch(() => null);
  throw new Error(reply?.error ?? error.message);
}

/** Count shown on the sidebar's badge. */
export async function countPendingPartners() {
  const { count } = await supabase
    .from('partners')
    .select('id', { count: 'exact', head: true })
    .in('status', ['under_review', 'site_visit_scheduled']);
  return count ?? 0;
}

