import { useEffect, useState } from 'react'
import { MailIcon, PhoneIcon, TrashIcon } from '../components/Icons'
import { Link } from '../components/Link'
import { Field, PageHead, Spinner } from '../components/ui'
import {
  legalLinkLabels,
  legalPaths,
  privacyPolicy,
  termsAndConditions,
  type LegalDoc,
  type LegalLink,
} from '../data/legal'
import { site } from '../data/site'
import { functionsUrl, supabase, supabaseAnonKey } from '../lib/supabase'
import { toast } from '../lib/toast'
import { navigate } from '../router'
import { logout, requireLogin, useAuth } from '../state/auth'

// Privacy Policy, Terms & Conditions and Delete Account. The legal text lives in
// data/legal.ts (same text as both apps); contact details come from site_settings.

function ContactDetails() {
  return (
    <ul className="legal-contact">
      <li>
        <MailIcon size={16} /> Email: <a href={`mailto:${site.email}`}>{site.email}</a>
      </li>
      <li>
        <PhoneIcon size={16} /> Phone: <a href={site.phoneHref}>{site.phoneDisplay}</a>
      </li>
    </ul>
  )
}

function LegalLinks({ links }: { links: LegalLink[] }) {
  return (
    <p className="legal-links">
      {links.map((l) => (
        <Link key={l} to={legalPaths[l]}>
          {legalLinkLabels[l]}
        </Link>
      ))}
    </p>
  )
}

function LegalDocument({ doc }: { doc: LegalDoc }) {
  return (
    <div className="container page page-narrow">
      <PageHead back="/" title={doc.title} subtitle={`Last updated: ${doc.lastUpdated}`} />
      <article className="panel legal">
        {doc.intro.map((p) => (
          <p key={p}>{p}</p>
        ))}
        {doc.introLinks.length > 0 && <LegalLinks links={doc.introLinks} />}
        {doc.sections.map((s) => (
          <section key={s.heading}>
            <h2>{s.heading}</h2>
            {s.body.map((b, i) =>
              typeof b === 'string' ? (
                <p key={i}>{b}</p>
              ) : (
                <ul key={i}>
                  {b.map((item) => (
                    <li key={item}>{item}</li>
                  ))}
                </ul>
              ),
            )}
            {s.contact && <ContactDetails />}
            {s.links && <LegalLinks links={s.links} />}
          </section>
        ))}
        <p className="muted small">Last updated: {doc.lastUpdated}</p>
      </article>
    </div>
  )
}

export const PrivacyPage = () => <LegalDocument doc={privacyPolicy} />
export const TermsPage = () => <LegalDocument doc={termsAndConditions} />

// ---- Delete account ----

class DeleteError extends Error {
  blockers: string[]
  signedOut: boolean

  constructor(message: string, blockers: string[] = [], signedOut = false) {
    super(message)
    this.blockers = blockers
    this.signedOut = signedOut
  }
}

async function fetchBlockers(): Promise<string[]> {
  if (!supabase) return []
  const { data, error } = await supabase.rpc('my_account_deletion_blockers')
  if (error) throw new Error('Could not check your account. Please try again.')
  return Array.isArray(data) ? (data as string[]) : []
}

/** POST account/delete as the signed-in user (same pattern as lib/cashfree.ts). */
async function deleteAccount() {
  if (!supabase || !functionsUrl) throw new DeleteError('Account deletion isn’t available in this build.')
  const { data } = await supabase.auth.getSession()
  const token = data.session?.access_token
  if (!token) throw new DeleteError('Your session has expired. Please sign in again.', [], true)
  let res: Response
  try {
    res = await fetch(`${functionsUrl}/account/delete`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, apikey: supabaseAnonKey },
      body: JSON.stringify({ confirm: 'DELETE' }),
    })
  } catch {
    throw new DeleteError('Could not reach ALLCURO. Check your connection and try again.')
  }
  const json = await res.json().catch(() => ({}))
  if (res.ok && json?.deleted) return
  const message = typeof json?.error === 'string' && json.error ? json.error : 'Your account could not be deleted. Please try again.'
  if (res.status === 409) throw new DeleteError(message, Array.isArray(json?.blockers) ? json.blockers : [])
  if (res.status === 401) throw new DeleteError(message, [], true)
  throw new DeleteError(message)
}

/** Signs out on this device and drops every cached account (customer and partner portal). */
async function clearLocalAccount() {
  try {
    await supabase?.auth.signOut({ scope: 'local' })
  } catch {
    // The user no longer exists; the local session is cleared either way.
  }
  logout()
  try {
    localStorage.removeItem('allcuro.partner.session')
  } catch {
    // Storage unavailable: nothing cached.
  }
}

export function DeleteAccountPage() {
  const { isLoggedIn } = useAuth()
  const [blockers, setBlockers] = useState<string[] | null>(null)
  const [checkError, setCheckError] = useState('')
  const [confirmText, setConfirmText] = useState('')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [attempt, setAttempt] = useState(0)

  useEffect(() => {
    if (!isLoggedIn || !supabase) return
    let live = true
    fetchBlockers()
      .then((b) => {
        if (!live) return
        setBlockers(b)
        setCheckError('')
      })
      .catch((e: Error) => live && setCheckError(e.message))
    return () => {
      live = false
    }
  }, [isLoggedIn, attempt])

  const onDelete = async () => {
    if (confirmText.trim() !== 'DELETE' || busy) return
    setBusy(true)
    setError('')
    try {
      await deleteAccount()
      await clearLocalAccount()
      toast('Your ALLCURO account has been deleted')
      navigate('/', { replace: true })
    } catch (e) {
      const err = e instanceof DeleteError ? e : new DeleteError('Your account could not be deleted. Please try again.')
      if (err.blockers.length) setBlockers(err.blockers)
      if (err.signedOut) {
        await clearLocalAccount()
        toast(err.message, 'info')
      } else setError(err.message)
    } finally {
      setBusy(false)
    }
  }

  let action
  if (!supabase) {
    action = (
      <p className="legal-note">
        Account deletion isn’t available in this build. Please contact us at{' '}
        <a href={`mailto:${site.email}`}>{site.email}</a> to delete your account.
      </p>
    )
  } else if (!isLoggedIn) {
    action = (
      <>
        <p>Sign in with the mobile number of the account you want to delete.</p>
        <button
          type="button"
          className="btn btn-primary btn-lg"
          onClick={() =>
            requireLogin(() => {}, { title: 'Sign in to continue', subtitle: 'Verify your mobile number to manage your account' })
          }
        >
          Sign in with phone
        </button>
      </>
    )
  } else if (checkError) {
    action = (
      <>
        <p className="form-error">{checkError}</p>
        <button type="button" className="btn btn-outline" onClick={() => setAttempt((n) => n + 1)}>
          Try again
        </button>
      </>
    )
  } else if (blockers === null) {
    action = (
      <p className="muted">
        <Spinner /> Checking your account…
      </p>
    )
  } else if (blockers.length > 0) {
    action = (
      <>
        <p>
          <strong>Your account can’t be deleted yet.</strong> Please finish or resolve the following first:
        </p>
        <ul className="legal-blockers">
          {blockers.map((b) => (
            <li key={b}>{b}</li>
          ))}
        </ul>
        <p className="muted small">
          Need help? Contact our care desk on <a href={site.phoneHref}>{site.phoneDisplay}</a> or{' '}
          <a href={`mailto:${site.email}`}>{site.email}</a>.
        </p>
        <button type="button" className="btn btn-outline" onClick={() => setAttempt((n) => n + 1)}>
          Check again
        </button>
      </>
    )
  } else {
    action = (
      <form
        onSubmit={(e) => {
          e.preventDefault()
          void onDelete()
        }}
      >
        <p>
          This is permanent and can’t be undone. To confirm, type <strong>DELETE</strong> below.
        </p>
        <Field
          label="Type DELETE to confirm"
          value={confirmText}
          autoComplete="off"
          autoCapitalize="characters"
          spellCheck={false}
          onChange={(e) => setConfirmText(e.target.value)}
        />
        {error && <p className="form-error">{error}</p>}
        <button type="submit" className="btn btn-danger btn-lg btn-block" disabled={confirmText.trim() !== 'DELETE' || busy}>
          {busy ? <Spinner /> : <TrashIcon />} {busy ? 'Deleting…' : 'Delete my account'}
        </button>
      </form>
    )
  }

  return (
    <div className="container page page-narrow">
      <PageHead back="/" title="Delete Account" subtitle="Permanently delete your ALLCURO account" />
      <div className="stack">
        <section className="panel legal">
          <p>
            You can delete your ALLCURO account at any time. This works for customer and partner accounts — they use the
            same sign-in.
          </p>
          <h2>What is deleted</h2>
          <ul>
            <li>Your profile, sign-in and phone number</li>
            <li>Saved addresses and emergency contact</li>
            <li>Partner profile, KYC and registration documents, bank details and uploaded photos</li>
            <li>Notifications and other personal settings</li>
          </ul>
          <h2>What is kept (anonymised)</h2>
          <ul>
            <li>
              Booking and payment records, with your name, phone number and address removed, because Indian tax and
              accounting laws require us to keep them
            </li>
            <li>Partner earnings and payout records, for the same reason</li>
          </ul>
          <p className="muted small">
            Active bookings, visits in progress, pending admission requests, unpaid earnings or open SOS alerts must be
            completed or resolved first. See our <Link to="/privacy">Privacy Policy</Link> for details.
          </p>
        </section>
        <section className="panel legal-action">{action}</section>
      </div>
    </div>
  )
}
