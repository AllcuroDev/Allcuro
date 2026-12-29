import { useEffect, useState, type FormEvent } from 'react'
import { digitsOnly, formatPhone } from '../lib/format'
import {
  AuthError,
  completeOnboarding,
  loginPrompt,
  logout,
  onboardingCities,
  sendOtp,
  useAuth,
  verifyOtp,
} from '../state/auth'
import { detectCityArea, locationAllowed, selectAddress, useLocation } from '../state/location'
import { navigate } from '../router'
import { toast } from '../lib/toast'
import { ArrowIcon, NavigateIcon, ShieldIcon } from './Icons'
import { Field, Spinner } from './ui'

// Phone → OTP → (first time only) profile setup. Mirrors PhoneAuthScreen +
// OnboardingScreen in the app; used by /login and by the "Login to book" dialog.

type Step = 'phone' | 'otp' | 'profile'

const RESEND_SECONDS = 30
const errorText = (e: unknown, fallback: string) => (e instanceof AuthError ? e.message : fallback)

export function LoginForm({
  onDone,
  headingId,
  title = 'Log in or sign up',
  subtitle = 'Enter your mobile number and we’ll text you a code.',
}: {
  onDone: () => void
  headingId: string
  /** What the first step says, e.g. "Login to Rent". */
  title?: string
  subtitle?: string
}) {
  const { status } = useAuth()
  // Signed in earlier but never finished setup: go straight to the profile step.
  const [step, setStep] = useState<Step>(status === 'authenticated' ? 'profile' : 'phone')
  const [phone, setPhone] = useState('')

  return (
    <div className="login-form">
      {step === 'phone' && (
        <PhoneStep
          headingId={headingId}
          title={title}
          subtitle={subtitle}
          initial={phone}
          onSent={(p) => {
            setPhone(p)
            setStep('otp')
          }}
        />
      )}
      {step === 'otp' && (
        <OtpStep
          headingId={headingId}
          phone={phone}
          onEdit={() => setStep('phone')}
          onVerified={(result) => {
            if (result === 'onboarded') onDone()
            else setStep('profile')
          }}
        />
      )}
      {step === 'profile' && <ProfileStep headingId={headingId} onDone={onDone} />}
    </div>
  )
}

function PhoneStep({
  headingId,
  title,
  subtitle,
  initial,
  onSent,
}: {
  headingId: string
  title: string
  subtitle: string
  initial: string
  onSent: (phone: string) => void
}) {
  const [phone, setPhone] = useState(initial)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const valid = digitsOnly(phone).length === 10

  const submit = async (e: FormEvent) => {
    e.preventDefault()
    setBusy(true)
    setError('')
    try {
      await sendOtp(phone)
      onSent(digitsOnly(phone))
    } catch (err) {
      setError(errorText(err, 'Something went wrong. Please try again.'))
    } finally {
      setBusy(false)
    }
  }

  return (
    <form onSubmit={submit} noValidate>
      <h2 id={headingId} className="login-title">
        {title}
      </h2>
      <p className="login-sub">{subtitle}</p>

      <label className="field">
        <span className="field-label">Mobile Number</span>
        <span className="phone-input">
          <span className="phone-prefix">+91</span>
          <input
            className="input"
            type="tel"
            inputMode="numeric"
            autoComplete="tel-national"
            placeholder="98765 43210"
            maxLength={14}
            value={phone}
            onChange={(e) => setPhone(digitsOnly(e.target.value).slice(0, 10))}
            autoFocus
            aria-invalid={!!error}
          />
        </span>
      </label>
      {error && <p className="form-error">{error}</p>}

      <button type="submit" className="btn btn-primary btn-lg btn-block" disabled={!valid || busy}>
        {busy ? <Spinner /> : <>Continue <ArrowIcon /></>}
      </button>
      <p className="login-fine">
        <ShieldIcon size={16} /> Used only for booking updates and OTPs.
      </p>
    </form>
  )
}

function OtpStep({
  headingId,
  phone,
  onEdit,
  onVerified,
}: {
  headingId: string
  phone: string
  onEdit: () => void
  onVerified: (result: 'onboarded' | 'authenticated') => void
}) {
  const [code, setCode] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [cooldown, setCooldown] = useState(RESEND_SECONDS)

  useEffect(() => {
    if (cooldown <= 0) return
    const id = setTimeout(() => setCooldown((c) => c - 1), 1000)
    return () => clearTimeout(id)
  }, [cooldown])

  const verify = async (value = code) => {
    setBusy(true)
    setError('')
    try {
      onVerified(await verifyOtp(phone, value))
    } catch (err) {
      setError(errorText(err, 'Verification failed. Please try again.'))
      setBusy(false)
    }
  }

  const resend = async () => {
    setError('')
    try {
      await sendOtp(phone)
      setCooldown(RESEND_SECONDS)
    } catch (err) {
      setError(errorText(err, 'Could not resend code. Try again later.'))
    }
  }

  return (
    <form
      onSubmit={(e) => {
        e.preventDefault()
        verify()
      }}
      noValidate
    >
      <h2 id={headingId} className="login-title">
        Enter the code
      </h2>
      <p className="login-sub">
        Sent to <strong>{formatPhone(phone)}</strong>{' '}
        <button type="button" className="link-btn" onClick={onEdit}>
          Change
        </button>
      </p>

      {/* One real input (so SMS autofill and paste work) under six drawn boxes. */}
      <div className={`otp-boxes ${error ? 'has-error' : ''}`}>
        <input
          aria-label="6-digit code"
          inputMode="numeric"
          autoComplete="one-time-code"
          maxLength={6}
          value={code}
          onChange={(e) => {
            const v = digitsOnly(e.target.value).slice(0, 6)
            setCode(v)
            if (v.length === 6) verify(v)
          }}
          autoFocus
          aria-invalid={!!error}
        />
        {Array.from({ length: 6 }, (_, i) => (
          <span key={i} aria-hidden="true" className={i === Math.min(code.length, 5) ? 'is-next' : ''}>
            {code[i]}
          </span>
        ))}
      </div>
      {error && (
        <p className="form-error" role="alert">
          {error}
        </p>
      )}

      <button type="submit" className="btn btn-primary btn-lg btn-block" disabled={code.length !== 6 || busy}>
        {busy ? <Spinner /> : 'Verify & Continue'}
      </button>
      <p className="login-fine">
        Didn’t get it?
        <button type="button" className="link-btn" disabled={cooldown > 0} onClick={resend}>
          {cooldown > 0 ? `Resend in ${cooldown}s` : 'Resend code'}
        </button>
      </p>
    </form>
  )
}

function ProfileStep({ headingId, onDone }: { headingId: string; onDone: () => void }) {
  const { profile } = useAuth()
  const { saved } = useLocation()
  const [name, setName] = useState(profile?.name ?? '')
  const [email, setEmail] = useState(profile?.email ?? '')
  const [city, setCity] = useState(profile?.city ?? '')
  const [emergency, setEmergency] = useState(profile?.emergencyContact ?? '')
  const [whatsapp, setWhatsapp] = useState(profile?.whatsapp ?? false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [locating, setLocating] = useState(false)
  const [locNote, setLocNote] = useState('')

  const fromLocation = async (quiet = false) => {
    setLocating(true)
    if (!quiet) setLocNote('')
    try {
      const { area, city: c } = await detectCityArea()
      setCity((prev) => (quiet && prev.trim() ? prev : area ? `${area}, ${c}` : c))
      setLocNote('Filled from your current location — change it if needed.')
    } catch (e) {
      if (!quiet) setLocNote(e instanceof Error ? e.message : 'We couldn’t get your location. Please choose your city.')
    } finally {
      setLocating(false)
    }
  }

  // Location already allowed: fill the city by itself (no permission prompt).
  useEffect(() => {
    if (profile?.city) return
    let live = true
    void locationAllowed().then((ok) => {
      if (ok && live) void fromLocation(true)
    })
    return () => {
      live = false
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  const submit = async (e: FormEvent) => {
    e.preventDefault()
    if (!city.trim()) return setError('Please choose or type your city.')
    setBusy(true)
    setError('')
    try {
      await completeOnboarding({ name, email, city: city.trim(), emergencyContact: emergency, whatsapp })
      // Point the care location at a saved address in the chosen area, if there is one.
      const match = saved.find((a) => a.locality === city)
      if (match) selectAddress(match.id)
      onDone()
    } catch (err) {
      setError(errorText(err, 'Could not complete profile setup. Please try again.'))
      setBusy(false)
    }
  }

  return (
    <form onSubmit={submit} noValidate>
      <h2 id={headingId} className="login-title">
        Tell us about you
      </h2>
      <p className="login-sub">
        Just once, so we can send the right care to the right place.
      </p>

      <Field label="Full Name" value={name} onChange={(e) => setName(e.target.value)} autoComplete="name" autoFocus />
      <Field
        label="Email Address (Optional)"
        type="email"
        value={email}
        onChange={(e) => setEmail(e.target.value)}
        autoComplete="email"
      />
      <Field
        label="Primary Care Location (City / Area)"
        placeholder="e.g. Indiranagar, Bengaluru"
        list="onboarding-cities"
        value={city}
        onChange={(e) => setCity(e.target.value)}
        autoComplete="address-level2"
      />
      <datalist id="onboarding-cities">
        {onboardingCities.map((c) => (
          <option key={c} value={c} />
        ))}
      </datalist>
      <button type="button" className="link-btn auth-locate" onClick={() => void fromLocation()} disabled={locating}>
        {locating ? <Spinner /> : <NavigateIcon size={16} />} Use my current location
      </button>
      {locNote && <small className="muted">{locNote}</small>}
      <Field
        label="Emergency Family Contact (For Safety & SOS)"
        placeholder="+91 91234 56789 (Brother)"
        value={emergency}
        onChange={(e) => setEmergency(e.target.value)}
        hint="Used for 24/7 SOS safety alerts during home visits."
      />
      <label className="check-row">
        <input type="checkbox" checked={whatsapp} onChange={(e) => setWhatsapp(e.target.checked)} />
        <span>Send me ALLCURO updates on WhatsApp. I can stop them any time.</span>
      </label>
      {error && <p className="form-error">{error}</p>}

      <button type="submit" className="btn btn-primary btn-lg btn-block" disabled={busy}>
        {busy ? <Spinner /> : 'Save & Continue'}
      </button>
      <button
        type="button"
        className="link-btn auth-signout"
        onClick={() => {
          logout()
          loginPrompt.set(null)
          toast('Signed out', 'info')
          navigate('/')
        }}
      >
        Sign out
      </button>
    </form>
  )
}
