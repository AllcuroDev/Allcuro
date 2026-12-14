import { useEffect, useId, useRef, useState } from 'react'
import { initials } from '../lib/format'
import { toast } from '../lib/toast'
import { navigate } from '../router'
import { logout, useAuth } from '../state/auth'
import { LogoutIcon, UserIcon } from './Icons'
import { Link } from './Link'

/** The signed-in customer's menu (top right): profile, bookings and sign out — even before setup is done. */
export function AccountMenu() {
  const { profile, status } = useAuth()
  const [open, setOpen] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const menuId = useId()

  useEffect(() => {
    if (!open) return
    const onDown = (e: MouseEvent) => box.current && !box.current.contains(e.target as Node) && setOpen(false)
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false)
    document.addEventListener('mousedown', onDown)
    document.addEventListener('keydown', onKey)
    return () => {
      document.removeEventListener('mousedown', onDown)
      document.removeEventListener('keydown', onKey)
    }
  }, [open])

  const close = () => setOpen(false)
  return (
    <div className="account-menu" ref={box}>
      <button
        type="button"
        className="account-btn"
        aria-haspopup="menu"
        aria-expanded={open}
        aria-controls={menuId}
        aria-label={profile?.name ? `Account menu (${profile.name})` : 'Account menu'}
        onClick={() => setOpen((o) => !o)}
      >
        {profile?.name ? initials(profile.name) : <UserIcon size={18} />}
      </button>
      {open && (
        <div id={menuId} className="account-pop" role="menu">
          {profile?.name && <strong className="account-pop-name">{profile.name}</strong>}
          <Link to="/profile" role="menuitem" onClick={close}>
            {status === 'authenticated' ? 'Complete your profile' : 'My profile'}
          </Link>
          {status === 'onboarded' && (
            <Link to="/bookings" role="menuitem" onClick={close}>
              My bookings
            </Link>
          )}
          <button
            type="button"
            role="menuitem"
            onClick={() => {
              close()
              logout()
              toast('Signed out', 'info')
              navigate('/')
            }}
          >
            <LogoutIcon size={16} /> Sign out
          </button>
        </div>
      )}
    </div>
  )
}
