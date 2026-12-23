import { useEffect, useState } from 'react'
import { ALL_SLUG, categoryPath } from '../data/categories'
import { site } from '../data/site'
import { usePath, useSearch } from '../router'
import { PR } from '../partner/routes'
import { useAuth } from '../state/auth'
import { AccountMenu } from './AccountMenu'
import { Link } from './Link'
import { LocationButton } from './LocationButton'
import { NotificationBell } from './NotificationBell'
import { CloseIcon, MenuIcon, PhoneIcon, UserIcon } from './Icons'

// Main sections, matching the app's bottom tabs (Home, Care Centres, 45 Mins, Equipments, Bookings).
const NAV = [
  { to: categoryPath(ALL_SLUG), label: 'Services', match: '/service' },
  { to: '/book-nurse', label: 'Nurses', match: '/book-nurse', kind: '' },
  { to: '/book-nurse?kind=doctor', label: 'Doctors', match: '/book-nurse', kind: 'doctor' },
  { to: '/centres', label: 'Care Centres', match: '/centres' },
  { to: '/equipment', label: 'Equipment', match: '/equipment' },
  { to: '/bookings', label: 'My Bookings', match: '/bookings', authOnly: true },
]

export function Header() {
  const [open, setOpen] = useState(false)
  const [scrolled, setScrolled] = useState(false)
  const path = usePath()
  const search = useSearch()
  const { isLoggedIn, profile } = useAuth()

  // A soft shadow once the page moves, so the header separates from the content.
  useEffect(() => {
    const onScroll = () => setScrolled(window.scrollY > 8)
    onScroll()
    window.addEventListener('scroll', onScroll, { passive: true })
    return () => window.removeEventListener('scroll', onScroll)
  }, [])

  const close = () => setOpen(false)

  return (
    <header className={`header ${scrolled ? 'is-scrolled' : ''}`}>
      <div className="container header-inner">
        {/* Brand with the care location under it, like the app header. */}
        {/* ALLCURO with the care location beside it, and the tagline underneath both. */}
        <div className="header-brand-wrap">
          <div className="header-brand-row">
            <Link to="/" className="header-brand" aria-label={`${site.brand} home`}>
              <span className="brand-wordmark">ALLCURO</span>
            </Link>
            <LocationButton />
          </div>
          <span className="header-tagline">{site.tagline || 'Healthcare, Made Simple.'}</span>
        </div>

        <nav className={`header-nav ${open ? 'is-open' : ''}`} aria-label="Main">
          {NAV.filter((n) => isLoggedIn || !n.authOnly).map((n) => (
            <Link
              key={n.to}
              to={n.to}
              onClick={close}
              aria-current={
                path.startsWith(n.match) && (n.kind === undefined || n.kind === (new URLSearchParams(search).get('kind') ?? ''))
                  ? 'page'
                  : undefined
              }
            >
              {n.label}
            </Link>
          ))}
          <a className="header-nav-phone" href={site.phoneHref}>
            <PhoneIcon size={16} /> {site.phoneDisplay}
          </a>
        </nav>

        <div className="header-actions">
          <a className="btn btn-outline header-cta" href={site.phoneHref} aria-label={`Call ${site.phoneDisplay}`}>
            <PhoneIcon size={16} />
            <span>{site.phoneDisplay}</span>
          </a>
          <NotificationBell />
          {isLoggedIn && profile?.isPartner ? (
            // Partner accounts go to their own portal, not the customer profile.
            <Link to={PR.root} className="btn btn-primary header-signin" aria-label="Partner dashboard" onClick={close}>
              <UserIcon size={16} />
              <span>Partner dashboard</span>
            </Link>
          ) : isLoggedIn ? (
            // Customers: profile, bookings and sign out (also before setup is complete).
            <AccountMenu />
          ) : (
            <Link to="/login" className="btn btn-primary header-signin" onClick={close}>
              <UserIcon size={16} />
              <span>Sign in</span>
            </Link>
          )}
          <button
            type="button"
            className="menu-btn"
            onClick={() => setOpen((o) => !o)}
            aria-expanded={open}
            aria-label={open ? 'Close menu' : 'Open menu'}
          >
            {open ? <CloseIcon /> : <MenuIcon />}
          </button>
        </div>
      </div>
    </header>
  )
}
