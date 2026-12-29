import type { ReactNode } from 'react'
import { site } from '../data/site'
import { CheckIcon } from './Icons'

const POINTS = ['Verified nurses, doctors and caregivers', 'A visit OTP for every home visit', 'Clear prices before you pay']

/** A heartbeat that becomes a home: ALLCURO's care, at your door. */
const PulseHome = () => (
  <svg className="auth-pulse" viewBox="0 0 400 120" fill="none" aria-hidden="true">
    <path pathLength={1} d="M-600 96H84l10-20 14 34 10-14h34V50l48-38 48 38v46h34l10-14 14 34 10-20h684" />
    <path className="auth-plus" d="M200 52v28M186 66h28" />
  </svg>
)

/**
 * The look shared by /login, first-time setup and the quick login: a soft
 * green panel beside the form, or a slim band above it on phones.
 */
export function AuthShell({ children }: { children: ReactNode }) {
  return (
    <div className="auth">
      <aside className="auth-art">
        <span className="brand-wordmark">{site.brand}</span>
        <PulseHome />
        <div className="auth-pitch">
          <p className="auth-headline">
            {site.heroHeadline} {site.heroHighlight}
          </p>
          <ul>
            {POINTS.map((t) => (
              <li key={t}>
                <CheckIcon size={16} /> {t}
              </li>
            ))}
          </ul>
        </div>
      </aside>
      <div className="auth-main">{children}</div>
    </div>
  )
}
