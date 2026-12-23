import { useEffect, useState, type ReactNode } from 'react'
import { BookingAddress } from '../components/AddressPicker'
import { BoxIcon, CheckIcon, ShieldIcon } from '../components/Icons'
import { Link } from '../components/Link'
import { PaymentDialog } from '../components/PaymentDialog'
import { ActionBar, Bill, OptionCard, PageHead } from '../components/ui'
import { CouponBox } from '../components/CouponBox'
import { useCheckoutDiscount } from '../lib/coupons'
import { billTotal, deliverySlots, GST_RATE, PLATFORM_FEE, type BillLine } from '../data/booking'
import { equipment, equipmentById, equipmentCategories, type Equipment } from '../data/providers'
import { inr } from '../lib/format'
import { navigate, useQuery } from '../router'
import { requireLogin, useAuth } from '../state/auth'
import { checkoutPlace } from '../state/orders'
import type { CheckoutRequest } from '../lib/cashfree'
import { addAddress, addressFormError, EMPTY_ADDRESS, pickBookingAddress, selectAddress, useLocation, type AddressForm } from '../state/location'
import { NotFound } from './CategoryPage'

/** Medical equipment on rent (the app's EquipmentScreen). */
export function EquipmentPage() {
  const [category, setCategory] = useState<string | null>(null)
  const list = category ? equipment.filter((e) => e.category === category) : equipment

  return (
    <div className="container page">
      <PageHead back="/" title="Medical Equipment" subtitle="Hospital-grade, sanitised & delivered to your home" />
      <div className="chip-row filter-row" role="group" aria-label="Filter equipment">
        <button
          type="button"
          className={`chip ${!category ? 'is-active' : ''}`}
          aria-pressed={!category}
          onClick={() => setCategory(null)}
        >
          All
        </button>
        {equipmentCategories.map((c) => (
          <button
            key={c}
            type="button"
            className={`chip ${category === c ? 'is-active' : ''}`}
            aria-pressed={category === c}
            onClick={() => setCategory(c)}
          >
            {c}
          </button>
        ))}
      </div>
      <div className="card-grid">
        {list.map((e) => (
          <article key={e.id} className="place-card">
            <div className="place-photo">
              <EquipmentPhoto e={e} />
              <span className="place-badge">{e.condition}</span>
              {e.discountPercent > 0 && <span className="place-urgent">{Math.round(e.discountPercent)}% off</span>}
            </div>
            <div className="place-body">
              <span className="muted small">{e.category}</span>
              <h3>{e.name}</h3>
              {e.description && <p className="muted small">{e.description}</p>}
              <p className="place-price">
                {e.discountPercent > 0 && <s className="muted">{inr(e.mrpPerDay)}</s>} <strong>{inr(e.perDay)}</strong> / day ·{' '}
                {inr(e.perMonth)} / month
              </p>
              <div className="place-row">
                <span className="muted small">Deposit {inr(e.deposit)} (refundable)</span>
                {e.inStock ? (
                  <Link to={`/equipment/${e.id}/rent`} className="btn btn-primary btn-sm">
                    Rent
                  </Link>
                ) : (
                  <span className="muted small">Out of stock</span>
                )}
              </div>
            </div>
          </article>
        ))}
        {!list.length && (
          <p className="empty">
            {category ? `Nothing listed under ${category} yet — call us and we’ll source it.` : 'No equipment is listed yet — call us and we’ll source it.'}
          </p>
        )}
      </div>
    </div>
  )
}

const PLANS: { id: 'week' | 'month' | 'quarter'; label: string; days: number }[] = [
  { id: 'week', label: '1 week', days: 7 },
  { id: 'month', label: '1 month', days: 30 },
  { id: 'quarter', label: '3 months', days: 90 },
]

type EquipStep = 'plan' | 'slot' | 'address' | 'review'
const EQUIP_STEPS: EquipStep[] = ['plan', 'slot', 'address', 'review']
const EQUIP_STEP_LABEL: Record<EquipStep, string> = {
  plan: 'Rental plan',
  slot: 'Delivery slot',
  address: 'Address',
  review: 'Review & pay',
}

/**
 * Rental checkout, one step per page (like booking a professional):
 * plan → (login) → delivery slot → address → review & pay. `?step=` keeps the
 * browser's Back button working.
 */
export function EquipmentCheckoutPage({ id }: { id: string }) {
  const item = equipmentById(id)
  const { current, saved } = useLocation()
  const { profile, isLoggedIn: signedIn } = useAuth()
  const stepParam = useQuery('step') as EquipStep | null
  // A saved full address, or (first order) one typed here.
  const chosen = pickBookingAddress(current, saved)
  const [addrForm, setAddrForm] = useState<AddressForm>(EMPTY_ADDRESS)
  // Nothing preselected: the customer picks the plan and the delivery slot.
  const [plan, setPlan] = useState<(typeof PLANS)[number]['id'] | ''>('')
  const [slot, setSlot] = useState('')
  const [paying, setPaying] = useState(false)
  const [error, setError] = useState('')
  const p = PLANS.find((x) => x.id === plan)
  // Monthly rate beats the daily one beyond a few weeks.
  // A monthly rate of 0 means "not set": daily rate only (same rule as the payments function).
  const rentFor = (days: number) =>
    !item ? 0 : !(item.perMonth > 0) ? item.perDay * days : days >= 30 ? item.perMonth * Math.round(days / 30) : Math.min(item.perDay * days, item.perMonth)
  const rent = p ? rentFor(p.days) : 0
  const discounts = useCheckoutDiscount(rent, 'equipment')

  const problem: Record<EquipStep, string> = {
    plan: p ? '' : 'Choose a rental plan',
    slot: slot ? '' : 'Choose a delivery slot',
    address: chosen ? '' : addressFormError(addrForm),
    review: '',
  }
  // Never show a step whose earlier steps aren't done; signed-out customers stop at the plan.
  const firstOpen = EQUIP_STEPS.find((k) => problem[k]) ?? 'review'
  const lastOpen = !signedIn ? 'plan' : firstOpen
  const wanted = stepParam && EQUIP_STEPS.includes(stepParam) ? stepParam : 'plan'
  const step = EQUIP_STEPS.indexOf(wanted) > EQUIP_STEPS.indexOf(lastOpen) ? lastOpen : wanted
  const idx = EQUIP_STEPS.indexOf(step)

  useEffect(() => {
    window.scrollTo({ top: 0 })
  }, [step])

  if (!item) return <NotFound />

  const goTo = (k: EquipStep) => {
    setError('')
    const q = new URLSearchParams(window.location.search)
    q.set('step', k)
    navigate(`${window.location.pathname}?${q.toString()}`)
  }

  const discount = discounts.applied?.amount ?? 0
  const gst = Math.round((rent - discount + PLATFORM_FEE) * GST_RATE)
  const lines: BillLine[] = p
    ? [
        { label: `${item.name} · ${p.label} rent`, amount: rent },
        ...(discount ? [{ label: 'Coupon discount', amount: -discount }] : []),
        { label: 'Delivery, setup & sanitisation', amount: PLATFORM_FEE },
        { label: 'GST (18%)', amount: gst },
        { label: 'Refundable security deposit', amount: item.deposit },
      ]
    : []

  const checkoutRequest = (): CheckoutRequest => ({
    type: 'equipment',
    equipmentId: item.id,
    plan: p?.id ?? 'month',
    slot,
    patient: { name: profile?.name ?? '' },
    contactName: profile?.name || undefined,
    ...checkoutPlace(chosen ?? current, profile?.city),
    couponCode: discounts.applied?.code ?? undefined,
  })

  const next = () => {
    if (problem[step]) return setError(problem[step])
    const to = EQUIP_STEPS[idx + 1]
    // Login comes right after choosing the plan.
    if (step === 'plan' && !signedIn) {
      requireLogin(() => goTo(to), { title: 'Login to Rent', subtitle: 'Verify your mobile number to continue your rental order' })
      return
    }
    // First order: save the typed address (to the account) before review.
    if (step === 'address' && !chosen) addAddress(addrForm)
    else if (step === 'address' && chosen && chosen.id !== current.id) selectAddress(chosen.id)
    goTo(to)
  }

  const pay = () => {
    const open = EQUIP_STEPS.find((k) => problem[k])
    if (open) return goTo(open)
    requireLogin(() => setPaying(true), { title: 'Login to Rent', subtitle: 'Verify your mobile number to place the rental order' })
  }

  const address = chosen ? [chosen.addressLine, chosen.locality].filter(Boolean).join(', ') : ''

  return (
    <>
      <div className="container page page-booking bk">
        <PageHead back="/equipment" title={`Rent ${item.name}`} subtitle="Delivered, set up & sanitised at home" />

        <ol className="bk-steps" aria-label="Rental steps">
          {EQUIP_STEPS.map((k, i) => (
            <li key={k} className={i < idx ? 'is-done' : i === idx ? 'is-current' : ''} aria-current={i === idx ? 'step' : undefined}>
              <button type="button" disabled={i >= idx} onClick={() => goTo(k)}>
                <span className="bk-step-dot">{i < idx ? <CheckIcon size={14} /> : i + 1}</span>
                <span className="bk-step-label">{EQUIP_STEP_LABEL[k]}</span>
              </button>
            </li>
          ))}
        </ol>

        {idx > 0 && p && (
          <p className="bk-summary">
            <strong>{item.name}</strong> · {p.label}
            {idx > 1 && slot && <span> · {slot}</span>}
          </p>
        )}

        <div className="bk-body">
          {step === 'plan' && (
            <section>
              <h2 className="bk-title">Choose a rental plan</h2>
              <div className="panel equip-summary">
                <EquipmentPhoto e={item} />
                <div>
                  <strong>{item.name}</strong>
                  <span className="muted small">
                    {item.condition} · {inr(item.perDay)}/day{item.perMonth > 0 ? ` · ${inr(item.perMonth)}/month` : ''}
                  </span>
                </div>
              </div>
              <div className="duration-grid three">
                {PLANS.map((x) => (
                  <button
                    key={x.id}
                    type="button"
                    className={`duration-tile ${x.id === plan ? 'is-active' : ''}`}
                    aria-pressed={x.id === plan}
                    onClick={() => setPlan(x.id)}
                  >
                    <strong>{x.label}</strong>
                    <span className="muted small">{inr(rentFor(x.days))} rent</span>
                  </button>
                ))}
              </div>
            </section>
          )}

          {step === 'slot' && (
            <section>
              <h2 className="bk-title">When should we deliver?</h2>
              <div className="stack-sm">
                {deliverySlots.map((x) => (
                  <OptionCard key={x} name="delivery" compact checked={x === slot} onSelect={() => setSlot(x)}>
                    <span className="option-text">
                      <strong>{x}</strong>
                    </span>
                  </OptionCard>
                ))}
              </div>
            </section>
          )}

          {step === 'address' && (
            <section>
              <h2 className="bk-title">Where should we deliver?</h2>
              <div className="panel">
                <BookingAddress chosen={chosen} form={addrForm} onForm={setAddrForm} label="Delivery address" />
              </div>
              {item.deposit >= 8000 && (
                <p className="trust-note">
                  <ShieldIcon size={20} /> High-value rental: keep the patient’s Aadhaar handy — the delivery team verifies ID at hand-over.
                </p>
              )}
            </section>
          )}

          {step === 'review' && p && (
            <section>
              <h2 className="bk-title">Review & pay</h2>
              <div className="bk-review">
                <dl className="panel bk-review-list">
                  <EquipReviewRow label="Equipment" onChange={() => goTo('plan')}>
                    {item.name} · {p.label}
                  </EquipReviewRow>
                  <EquipReviewRow label="Delivery" onChange={() => goTo('slot')}>
                    {slot}
                  </EquipReviewRow>
                  <EquipReviewRow label="Address" onChange={() => goTo('address')}>
                    {address}
                  </EquipReviewRow>
                </dl>
                <div className="panel">
                  <h3 className="panel-title">Bill summary</h3>
                  <CouponBox {...discounts} />
                  <Bill lines={lines} />
                </div>
              </div>
            </section>
          )}

          {error && (
            <p className="form-error" role="alert">
              {error}
            </p>
          )}
        </div>
      </div>

      <ActionBar
        label={step === 'review' ? 'Total payable' : problem[step] || (p ? 'Total payable' : 'Rent')}
        amount={p ? inr(billTotal(lines)) : `from ${inr(item.perDay)}/day`}
      >
        <div className="bk-actions">
          {idx > 0 && (
            <button type="button" className="btn btn-outline btn-lg bk-back" onClick={() => goTo(EQUIP_STEPS[idx - 1])}>
              Back
            </button>
          )}
          {step === 'review' ? (
            <button type="button" className="btn btn-primary btn-lg" onClick={pay} disabled={paying}>
              Pay securely
            </button>
          ) : (
            <button type="button" className="btn btn-primary btn-lg" onClick={next} disabled={!!problem[step]} title={problem[step] || undefined}>
              Continue
            </button>
          )}
        </div>
      </ActionBar>

      {paying && p && (
        <PaymentDialog
          title={`${item.name} · ${p.label} rental`}
          lines={lines}
          request={checkoutRequest}
          onClose={() => setPaying(false)}
          onPaid={(orderId) => navigate(`/bookings/${orderId}`, { replace: true })}
        />
      )}
    </>
  )
}

function EquipReviewRow({ label, onChange, children }: { label: string; onChange: () => void; children: ReactNode }) {
  return (
    <div className="bk-review-row">
      <dt>{label}</dt>
      <dd>{children}</dd>
      <button type="button" className="link-btn" onClick={onChange}>
        Change
      </button>
    </div>
  )
}

function EquipmentPhoto({ e }: { e: Equipment }) {
  if (e.photo) return <img src={e.photo} alt="" loading="lazy" />
  return (
    <span className="place-photo-empty" aria-hidden="true">
      <BoxIcon size={40} />
    </span>
  )
}
