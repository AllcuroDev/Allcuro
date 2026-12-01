import { isActive, statusLabel, useOrderOtp, useOrders, usePartner } from '../state/orders'
import { ArrowIcon, NurseIcon } from './Icons'
import { Link } from './Link'

/** Docked card for a home visit that's under way — the app's home-screen "live visit" popup. */
export function ActiveVisitBar() {
  const { orders } = useOrders()
  const visit = orders.find((o) => o.type === 'visit' && isActive(o)) ?? null
  const partner = usePartner(visit?.partner_id)
  const otp = useOrderOtp(visit)
  if (!visit) return null
  const who = partner?.display_name ?? 'your visit'

  return (
    <Link to={`/bookings/${visit.id}`} className="visit-bar" aria-label={`Track ${who}`}>
      <span className="booking-icon">
        <NurseIcon />
      </span>
      <span className="visit-bar-text">
        <strong>{partner?.display_name ?? visit.title}</strong>
        <small>
          Live visit · {statusLabel(visit, partner?.display_name)}
          {otp && ` · OTP ${otp}`}
        </small>
      </span>
      <span className="visit-bar-cta">
        Track <ArrowIcon size={16} />
      </span>
    </Link>
  )
}
