import { supabase } from './supabase';
import type { StaffSection } from '../types/admin';

/** A row of public.admin_staff (supabase/schema.sql + admin_staff.sql). */
export interface StaffMember {
  user_id: string;
  email: string;
  full_name: string;
  sections: StaffSection[];
  is_active: boolean;
  created_at: string;
  last_sign_in_at: string | null;
}

/** Calls the full-admin-only Edge Function `admin-users`. */
async function call<T>(route: string, body: Record<string, unknown> = {}): Promise<T> {
  const { data, error } = await supabase.functions.invoke(`admin-users/${route}`, { body });
  if (!error) return data as T;
  // FunctionsHttpError carries the function's JSON reply in `context`.
  const reply = await (error as { context?: Response }).context?.json?.().catch(() => null);
  throw new Error(reply?.error ?? error.message);
}

export const listStaff = () => call<{ staff: StaffMember[] }>('list').then((r) => r.staff);

export const createStaff = (v: { email: string; password: string; fullName: string; sections: StaffSection[] }) =>
  call<{ staff: StaffMember }>('create', v).then((r) => r.staff);

export const updateStaff = (userId: string, v: { fullName?: string; sections?: StaffSection[]; isActive?: boolean }) =>
  call<{ staff: StaffMember }>('update', { userId, ...v }).then((r) => r.staff);

export const setStaffPassword = (userId: string, password: string) => call('password', { userId, password });

export const deleteStaff = (userId: string) => call<{ deleted: boolean; loginKept: boolean }>('delete', { userId });
