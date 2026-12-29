import { confirmOtp, requestOtp, signOut } from '../lib/phoneAuth'
import { digitsOnly } from '../lib/format'
import { memoryStore, persistedStore } from '../lib/store'
import { supabase } from '../lib/supabase'

// Customer phone + OTP sign-in through Supabase Auth (lib/phoneAuth.ts), with
// the profile kept in public.profiles. The local store is only a cache so the
// header renders instantly; the Supabase session is the source of truth.

export type AuthStatus = 'unauthenticated' | 'authenticated' | 'onboarded'

export interface Profile {
  name: string
  phone: string
  email: string
  city: string
  emergencyContact: string
  kycTier: 'light' | 'id_verified'
  /** Agreed to WhatsApp updates (profiles.whatsapp_opt_in); undefined until loaded. */
  whatsapp?: boolean
  /** Signed in with a partner account (nurse, doctor, physiotherapist or care centre). */
  isPartner?: boolean
}

interface AuthState {
  status: AuthStatus
  profile: Profile | null
}

const auth = persistedStore<AuthState>('auth', { status: 'unauthenticated', profile: null })

export const useAuth = () => {
  const state = auth.use()
  return { ...state, isLoggedIn: state.status !== 'unauthenticated' }
}

export const isLoggedIn = () => auth.get().status !== 'unauthenticated'
export const currentPhone = () => auth.get().profile?.phone ?? ''

export class AuthError extends Error {}

interface ProfileRow {
  full_name: string | null
  phone: string | null
  email: string | null
  city: string | null
  emergency_contact: string | null
  kyc_status: string | null
  whatsapp_opt_in: boolean | null
  role: string | null
}

/** profiles.role values of partner accounts (kept in step with partners.kind). */
const PARTNER_ROLES = ['nurse', 'doctor', 'physiotherapist', 'caregiver', 'centre']

/** Reads public.profiles for the signed-in user into the local cache. */
async function loadProfile(userId: string, phoneFallback = '') {
  if (!supabase) return 'authenticated' as const
  const { data } = await supabase
    .from('profiles')
    .select('full_name, phone, email, city, emergency_contact, kyc_status, role, whatsapp_opt_in')
    .eq('id', userId)
    .maybeSingle<ProfileRow>()
  // A partner who hasn't picked a role yet still has a partners row.
  let isPartner = PARTNER_ROLES.includes(data?.role ?? '')
  if (!isPartner) {
    const { count } = await supabase.from('partners').select('id', { count: 'exact', head: true }).eq('user_id', userId)
    isPartner = (count ?? 0) > 0
  }
  const name = data?.full_name && data.full_name !== 'Member' ? data.full_name : ''
  const profile: Profile = {
    name,
    phone: digitsOnly(data?.phone ?? phoneFallback).slice(-10),
    email: data?.email ?? '',
    // profiles.city defaults to 'Bengaluru'; only a named profile counts as set up.
    city: name ? (data?.city ?? '') : '',
    emergencyContact: data?.emergency_contact ?? '',
    kycTier: data?.kyc_status === 'verified' ? 'id_verified' : 'light',
    whatsapp: data ? data.whatsapp_opt_in === true : undefined,
    isPartner,
  }
  const status: AuthStatus = profile.name && profile.city ? 'onboarded' : 'authenticated'
  auth.set({ status, profile })
  return status
}

// Keep the cache in step with the real session (expired, signed out in another tab…).
if (supabase) {
  const db = supabase
  void db.auth.getSession().then(({ data }) => {
    const user = data.session?.user
    if (!user) auth.set((s) => ({ ...s, status: 'unauthenticated' }))
    else void loadProfile(user.id, user.phone ?? '')
  })
  db.auth.onAuthStateChange((event, session) => {
    if (event === 'SIGNED_OUT') auth.set((s) => ({ ...s, status: 'unauthenticated' }))
    // Signed in elsewhere on the site (e.g. the partner portal): refresh the header's account.
    // Deferred: Supabase calls this inside its auth lock, so querying here would wait on itself.
    if (event === 'SIGNED_IN' && session?.user) {
      const user = session.user
      setTimeout(() => void loadProfile(user.id, user.phone ?? ''), 0)
    }
  })
}

export async function sendOtp(phone: string) {
  try {
    await requestOtp(phone)
  } catch (e) {
    throw new AuthError(e instanceof Error ? e.message : 'Could not send the code.')
  }
}

export async function verifyOtp(phone: string, otp: string) {
  let userId: string
  try {
    userId = await confirmOtp(phone, otp)
  } catch (e) {
    throw new AuthError(e instanceof Error ? e.message : 'Could not verify the code.')
  }
  return loadProfile(userId, phone)
}

export const onboardingCities = [
  'Indiranagar, Bengaluru',
  'Koramangala, Bengaluru',
  'HSR Layout, Bengaluru',
  'Whitefield, Bengaluru',
  'Jayanagar, Bengaluru',
  'Bandra West, Mumbai',
  'South Delhi, New Delhi',
  'Jubilee Hills, Hyderabad',
]

/** `whatsapp` is written only when given (first-time setup asks for it). */
export async function completeOnboarding(details: Pick<Profile, 'name' | 'email' | 'city' | 'emergencyContact' | 'whatsapp'>) {
  if (!details.name.trim()) throw new AuthError('Please enter your full name.')
  if (!details.city.trim()) throw new AuthError('Please select your city / area.')
  if (!supabase) throw new AuthError('Sign-in is unavailable right now.')
  const { data: session } = await supabase.auth.getSession()
  const userId = session.session?.user.id
  if (!userId) throw new AuthError('Your session has expired. Please sign in again.')
  const { error } = await supabase
    .from('profiles')
    .update({
      full_name: details.name.trim(),
      email: details.email.trim() || null,
      city: details.city.trim(),
      emergency_contact: details.emergencyContact.trim() || null,
      ...(details.whatsapp === undefined ? {} : { whatsapp_opt_in: details.whatsapp }),
    })
    .eq('id', userId)
  if (error) throw new AuthError('Could not save your profile. Please try again.')
  auth.set((s) => ({
    status: 'onboarded',
    profile: {
      ...(s.profile ?? { phone: '', kycTier: 'light' }),
      name: details.name.trim(),
      email: details.email.trim(),
      city: details.city.trim(),
      emergencyContact: details.emergencyContact.trim(),
      ...(details.whatsapp === undefined ? {} : { whatsapp: details.whatsapp }),
    },
  }))
}

/** Turns WhatsApp updates on or off for the signed-in person. */
export async function setWhatsappUpdates(on: boolean) {
  if (!supabase) throw new AuthError('This is unavailable right now.')
  const { data: session } = await supabase.auth.getSession()
  const userId = session.session?.user.id
  if (!userId) throw new AuthError('Your session has expired. Please sign in again.')
  const { error } = await supabase.from('profiles').update({ whatsapp_opt_in: on }).eq('id', userId)
  if (error) throw new AuthError('Could not save. Please try again.')
  auth.set((s) => (s.profile ? { ...s, profile: { ...s.profile, whatsapp: on } } : s))
}

export const setKycTier = (kycTier: Profile['kycTier']) =>
  auth.set((s) => (s.profile ? { ...s, profile: { ...s.profile, kycTier } } : s))

export const logout = () => {
  auth.set({ status: 'unauthenticated', profile: null })
  void signOut()
}

// ---- "Login to book" prompt (the app's QuickLoginSheet) ----

interface LoginPrompt {
  title: string
  subtitle: string
  onSuccess?: () => void
}

export const loginPrompt = memoryStore<LoginPrompt | null>(null)

/** Runs `action` now if signed in; otherwise asks the visitor to sign in first and runs it after. */
export function requireLogin(
  action: () => void,
  {
    title = 'Login to Book',
    subtitle = 'Verify your mobile number to proceed with booking',
  }: { title?: string; subtitle?: string } = {},
) {
  if (isLoggedIn()) action()
  else loginPrompt.set({ title, subtitle, onSuccess: action })
}
