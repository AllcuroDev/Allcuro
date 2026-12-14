import { useEffect, useState } from 'react';
import type { Session } from '@supabase/supabase-js';
import { isSupabaseConfigured, supabase } from './supabase';
import { STAFF_SECTIONS, type NavSection, type StaffSection } from '../types/admin';

/**
 * 'admin' = the full admin (profiles.role = 'admin'); 'staff' = a sub-admin
 * created in Team, limited to their sections. Both may enter the panel.
 */
export type AdminStatus = 'unconfigured' | 'loading' | 'signed_out' | 'not_admin' | 'admin' | 'staff';

export interface AdminAccess {
  role: 'admin' | 'staff';
  name: string;
  sections: StaffSection[];
}

const ALL_SECTIONS = STAFF_SECTIONS.map((s) => s.id);

/** Panel sections open to everyone who may enter the panel. */
const OPEN_TO_ALL: NavSection[] = ['overview', 'support'];

/** May this account open the section? The database enforces the same rule. */
export function canOpen(access: AdminAccess | null, section: NavSection): boolean {
  if (!access) return false;
  if (OPEN_TO_ALL.includes(section)) return true;
  if (section === 'team' || section === 'payment_test') return access.role === 'admin';
  return access.role === 'admin' || (access.sections as NavSection[]).includes(section);
}

async function loadAccess(): Promise<AdminAccess | null> {
  const { data, error } = await supabase.rpc('my_admin_access');
  if (error) {
    // supabase/admin_staff.sql not run yet: fall back to the full-admin check.
    const { data: isAdmin } = await supabase.rpc('is_admin');
    return isAdmin === true ? { role: 'admin', name: '', sections: ALL_SECTIONS } : null;
  }
  const a = data as { role?: string; name?: string; sections?: string[] } | null;
  if (a?.role === 'admin') return { role: 'admin', name: a.name ?? '', sections: ALL_SECTIONS };
  if (a?.role === 'staff') {
    const sections = (a.sections ?? []).filter((s): s is StaffSection => (ALL_SECTIONS as string[]).includes(s));
    return { role: 'staff', name: a.name ?? '', sections };
  }
  return null;
}

/**
 * The signed-in Supabase session and what it may do in the panel
 * (public.my_admin_access(), checked server-side).
 */
export function useAdminSession() {
  const [session, setSession] = useState<Session | null>(null);
  const [access, setAccess] = useState<AdminAccess | null>(null);
  const [status, setStatus] = useState<AdminStatus>(isSupabaseConfigured ? 'loading' : 'unconfigured');

  useEffect(() => {
    if (!isSupabaseConfigured) return;
    let check = 0;
    // Fires once on subscribe with the stored session, then on every sign-in/out.
    const { data } = supabase.auth.onAuthStateChange((event, next) => {
      setSession(next);
      // Token refreshes don't change who is signed in; don't flash the loading screen.
      if (event === 'TOKEN_REFRESHED') return;
      const current = ++check;
      if (!next) {
        setAccess(null);
        return setStatus('signed_out');
      }
      setStatus('loading');
      // Supabase calls inside this callback can deadlock the auth lock; defer them.
      setTimeout(async () => {
        const a = await loadAccess();
        if (current !== check) return;
        setAccess(a);
        setStatus(a ? a.role : 'not_admin');
      });
    });
    return () => data.subscription.unsubscribe();
  }, []);

  return { status, session, access, signOut: () => supabase.auth.signOut() };
}
