import { useState } from 'react'
import { BookingAddress } from '../components/AddressPicker'
import { IconTile } from '../components/CareIcon'
import { CouponBox } from '../components/CouponBox'
import { EquipmentPhoto } from '../components/EquipmentPhoto'
import { BackIcon, CalendarIcon, LockIcon, ShieldIcon } from '../components/Icons'
import { Link } from '../components/Link'
import { PaymentDialog } from '../components/PaymentDialog'
import { Bill, Field, PartnerPhoto, Select, Spinner, TextArea } from '../components/ui'
import { billTotal, visitBill } from '../data/booking'
import { categoryById } from '../data/categories'
import { equipmentById } from '../data/providers'
import { PaymentError, type CheckoutRequest } from '../lib/cashfree'
import { useCheckoutDiscount } from '../lib/coupons'
import { inr } from '../lib/format'
import { goBack, navigate } from '../router'
import { requireLogin, useAuth } from '../state/auth'
import { getServices } from '../state/catalog'
import { addAddress, addressCity, addressFormError, EMPTY_ADDRESS, pickBookingAddress, selectAddress, useLocation, type AddressForm } from '../state/location'
import { useCityKey } from '../state/nearby'
import { checkoutPlace, visitCoords } from '../state/orders'
import { clearDraft, currentDraft, saveDraft, type CheckoutDraft, type EquipmentDraft, type SlotPick, type VisitDraft } from '../booking/draft'
import { equipmentBill, equipmentRent, PLANS } from '../booking/equipment'
import { Sheet } from '../booking/Sheet'
import { SlotPicker } from '../booking/SlotPicker'

const GENDERS = ['Male', 'Female', 'Other']

/**
 * One simple page to finish any booking (like a quick-commerce cart): where,
 * what / who / when (each changeable), the patient, the bill and Pay. No site
 * header or steps; the choosing happens on the service and equipment pages.
 */
export function CheckoutPage() {
  const [draft, setDraft] = useState<CheckoutDraft | null>(() => currentDraft())
  const update = (d: CheckoutDraft) => {
    saveDraft(d)
    setDraft(d)
  }

  if (!draft)
    return (
      <div className="co">
        <CheckoutTop back="/services/all" />
        <div className="co-body co-empty">
          <h1>Nothing to check out yet</h1>
          <p className="muted">Pick a service and a professional, or an item to rent, then tap Continue.</p>
          <div className="row-actions">
            <Link to="/services/all" className="btn btn-primary">
              See services
            </Link>
            <Link to="/equipment" className="btn btn-outline">
              Rent equipment
            </Link>
          </div>
        </div>
      </div>
    )

  return draft.type === 'visit' ? <VisitCheckout draft={draft} onChange={update} /> : <EquipmentCheckout draft={draft} onChange={update} />
}

function CheckoutTop({ back }: { back: string }) {
  return (
    <header className="co-top">
      <div className="co-top-inner">
        <button type="button" className="icon-btn" aria-label="Go back" onClick={() => goBack(back)}>
          <BackIcon />
        </button>
        <h1>Checkout</h1>
        <span className="co-secure">
          <LockIcon size={13} /> Secure
        </span>
      </div>
    </header>
  )
}

/** The time, changed in place. */
function TimeRow({ time, onChange, picker }: { time: SlotPick; onChange: (t: SlotPick) => void; picker: (value: SlotPick | null, set: (t: SlotPick) => void) => React.ReactNode }) {
  const [open, setOpen] = useState(false)
  const [next, setNext] = useState<SlotPick | null>(time)
  return (
    <div className="co-row">
      <CalendarIcon size={18} />
      <span className="co-row-text">{time.label}</span>
      <button
        type="button"
        className="link-btn"
        onClick={() => {
          setNext(time)
          setOpen(true)
        }}
      >
        Change
      </button>
      {open && (
        <Sheet
          title="Change the time"
          onClose={() => setOpen(false)}
          footer={
            <button
              type="button"
              className="btn btn-primary btn-lg pp-continue"
              disabled={!next}
              onClick={() => {
                if (next) onChange(next)
                setOpen(false)
              }}
            >
              Done
            </button>
          }
        >
          {picker(next, setNext)}
        </Sheet>
      )}
    </div>
  )
}

/** Where: the saved address (Change) or, on a first booking, the address typed in place. */
function useCheckoutAddress() {
  const { current, saved } = useLocation()
  const chosen = pickBookingAddress(current, saved)
  const [form, setForm] = useState<AddressForm>(EMPTY_ADDRESS)
  const error = chosen ? '' : addressFormError(form)
  const commit = () => {
    if (!chosen) addAddress(form)
    else if (chosen.id !== current.id) selectAddress(chosen.id)
  }
  return { current, saved, chosen, form, setForm, error, city: chosen ? addressCity(chosen) : form.city, commit }
}

function PayBar({ total, label, problem, busy, onPay }: { total: number; label: string; problem: string; busy: boolean; onPay: () => void }) {
  return (
    <div className="co-pay">
      <div className="co-pay-inner">
        <div>
          <strong>{inr(total)}</strong>
          <small>{problem || 'Total payable · incl. GST'}</small>
        </div>
        <button type="button" className="btn btn-primary btn-lg" disabled={busy} onClick={onPay}>
          {busy ? <Spinner /> : label}
        </button>
      </div>
    </div>
  )
}

function VisitCheckout({ draft: d, onChange }: { draft: VisitDraft; onChange: (d: VisitDraft) => void }) {
  const { profile } = useAuth()
  const addr = useCheckoutAddress()
  const cityKey = useCityKey(addr.city)
  const [patient, setPatient] = useState({ name: profile?.name ?? '', age: '', gender: '', notes: '' })
  const [error, setError] = useState('')
  const [paying, setPaying] = useState(false)
  const discounts = useCheckoutDiscount(d.price, d.kind)
  const discount = discounts.applied?.amount ?? 0
  const billTitle = d.partnerId ? `${d.proName} · ${d.title}` : d.title
  const lines = visitBill(billTitle, d.price, discount)
  const total = billTotal(lines)
  const service = d.serviceId ? getServices().find((s) => s.id === d.serviceId) : undefined
  const wash = (service && categoryById[service.category]?.wash) || ''

  const ageNum = parseInt(patient.age, 10)
  const proElsewhere = !!d.proCityKey && !!cityKey && d.proCityKey !== cityKey
  const problem = addr.error
    ? addr.error
    : proElsewhere
      ? `${d.proName} doesn’t take visits in ${addr.city}`
      : !patient.name.trim()
        ? 'Enter the patient’s name'
        : !ageNum || ageNum < 0 || ageNum > 120
          ? 'Enter the patient’s age'
          : !patient.gender
            ? 'Choose the patient’s gender'
            : ''

  const pay = () => {
    if (problem) return setError(problem)
    if (d.time.at && new Date(d.time.at).getTime() < Date.now()) return setError('That time has passed. Change the time above.')
    setError('')
    requireLogin(
      () => {
        addr.commit()
        setPaying(true)
      },
      { title: 'Quick Login to Confirm', subtitle: 'Enter your phone number to complete and track your booking' },
    )
  }

  // The payments function prices this itself: the professional's own rate, else the catalog service.
  const request = async (): Promise<CheckoutRequest> => {
    const place = pickBookingAddress(addr.current, addr.saved)
    if (!place) throw new PaymentError('Please add the address for the visit.')
    const coords = await visitCoords(place)
    return {
      type: 'visit',
      ...(d.offeringId ? { offeringId: d.offeringId } : { serviceId: d.serviceId, ...(d.partnerId ? { partnerId: d.partnerId } : {}) }),
      ...(d.subId ? { subServiceId: d.subId } : {}),
      slot: d.time.label,
      slotAt: d.time.at ?? new Date().toISOString(),
      instant: !d.time.at,
      patient: { name: patient.name.trim(), age: ageNum, gender: patient.gender, notes: patient.notes.trim() },
      contactName: profile?.name || undefined,
      ...checkoutPlace(place, profile?.city),
      lat: coords?.lat ?? null,
      lng: coords?.lng ?? null,
      couponCode: discounts.applied?.code ?? undefined,
    }
  }

  return (
    <div className="co">
      <CheckoutTop back={d.back} />
      <div className="co-body">
        <section className="co-card">
          <BookingAddress chosen={addr.chosen} form={addr.form} onForm={addr.setForm} label="Visit address" />
          {proElsewhere && (
            <p className="form-error" role="alert">
              {d.proName} doesn’t take visits in {addr.city}.{' '}
              <button type="button" className="link-btn" onClick={() => navigate(d.back)}>
                Choose someone else
              </button>
            </p>
          )}
        </section>

        <section className="co-card">
          <div className="co-item">
            {d.icon ? <IconTile name={d.icon} image={d.imageUrl} wash={wash} size="48px" /> : null}
            <div className="co-item-text">
              <strong>{d.title}</strong>
              <small>{inr(d.price)}</small>
            </div>
          </div>
          <div className="co-row">
            {d.partnerId ? <PartnerPhoto src={d.proPhoto ?? ''} name={d.proName} className="co-pro-photo" size={28} /> : <ShieldIcon size={18} />}
            <span className="co-row-text">
              {d.proName}
              {!d.partnerId && <small className="muted">Our care desk assigns a verified professional</small>}
            </span>
            {!d.companion && (
              <button type="button" className="link-btn" onClick={() => navigate(d.back)}>
                Change
              </button>
            )}
          </div>
          <TimeRow
            time={d.time}
            onChange={(time) => onChange({ ...d, time })}
            picker={(value, set) => <SlotPicker partnerId={d.partnerId} minutes={d.minutes} value={value} onChange={set} />}
          />
        </section>

        <section className="co-card">
          <h2 className="co-title">Patient details</h2>
          <div className="form-grid">
            <Field label="Patient full name" placeholder="e.g. Ramesh Iyer" value={patient.name} onChange={(e) => setPatient({ ...patient, name: e.target.value })} />
            <div className="form-row">
              <Field
                label="Age"
                inputMode="numeric"
                placeholder="68"
                value={patient.age}
                onChange={(e) => setPatient({ ...patient, age: e.target.value.replace(/\D/g, '').slice(0, 3) })}
              />
              <Select label="Gender" placeholder="Select" options={GENDERS} value={patient.gender} onChange={(e) => setPatient({ ...patient, gender: e.target.value })} />
            </div>
            <TextArea
              label="Medical condition & instructions (optional)"
              placeholder="e.g. Post-op knee recovery, IV antibiotics"
              value={patient.notes}
              onChange={(e) => setPatient({ ...patient, notes: e.target.value })}
            />
          </div>
        </section>

        <section className="co-card">
          <h2 className="co-title">Bill details</h2>
          <CouponBox {...discounts} />
          <Bill lines={lines} />
        </section>

        <p className="co-trust">
          <ShieldIcon size={16} /> Govt ID &amp; police-verified professionals · OTP-verified visit
        </p>
        {error && (
          <p className="form-error" role="alert">
            {error}
          </p>
        )}
      </div>

      <PayBar total={total} label={d.companion ? 'Pay & Book Companion' : 'Pay & Book'} problem={problem} busy={paying} onPay={pay} />

      {paying && (
        <PaymentDialog
          title={d.companion ? `${d.title} · Hospital Companion` : billTitle}
          lines={lines}
          request={request}
          onClose={() => setPaying(false)}
          onPaid={(id) => {
            clearDraft()
            navigate(`/bookings/${id}`, { replace: true })
          }}
        />
      )}
    </div>
  )
}

function EquipmentCheckout({ draft: d, onChange }: { draft: EquipmentDraft; onChange: (d: EquipmentDraft) => void }) {
  const item = equipmentById(d.equipmentId)
  const { profile } = useAuth()
  const addr = useCheckoutAddress()
  const [error, setError] = useState('')
  const [paying, setPaying] = useState(false)
  const plan = PLANS.find((p) => p.id === d.plan) ?? PLANS[1]
  const rent = item ? equipmentRent(item, plan.days) : 0
  const discounts = useCheckoutDiscount(rent, 'equipment')
  if (!item)
    return (
      <div className="co">
        <CheckoutTop back="/equipment" />
        <div className="co-body co-empty">
          <h1>This item isn’t available</h1>
          <p className="muted">It may be out of stock or no longer listed.</p>
          <Link to="/equipment" className="btn btn-primary">
            See equipment
          </Link>
        </div>
      </div>
    )

  const lines = equipmentBill(item, plan.label, rent, discounts.applied?.amount ?? 0)
  const total = billTotal(lines)
  const problem = addr.error

  const pay = () => {
    if (problem) return setError(problem)
    setError('')
    requireLogin(
      () => {
        addr.commit()
        setPaying(true)
      },
      { title: 'Login to Rent', subtitle: 'Verify your mobile number to place the rental order' },
    )
  }

  const request = (): CheckoutRequest => ({
    type: 'equipment',
    equipmentId: item.id,
    plan: plan.id,
    slot: d.time.label,
    patient: { name: profile?.name ?? '' },
    contactName: profile?.name || undefined,
    ...checkoutPlace(pickBookingAddress(addr.current, addr.saved) ?? addr.current, profile?.city),
    couponCode: discounts.applied?.code ?? undefined,
  })

  return (
    <div className="co">
      <CheckoutTop back={d.back} />
      <div className="co-body">
        <section className="co-card">
          <BookingAddress chosen={addr.chosen} form={addr.form} onForm={addr.setForm} label="Delivery address" />
        </section>

        <section className="co-card">
          <div className="co-item">
            <span className="co-equip-photo">
              <EquipmentPhoto e={item} />
            </span>
            <div className="co-item-text">
              <strong>{item.name}</strong>
              <small>{item.condition}</small>
            </div>
          </div>
          <div className="co-plans" role="radiogroup" aria-label="Rental plan">
            {PLANS.map((p) => (
              <button key={p.id} type="button" role="radio" aria-checked={p.id === plan.id} className={`chip ${p.id === plan.id ? 'is-active' : ''}`} onClick={() => onChange({ ...d, plan: p.id })}>
                {p.label} · {inr(equipmentRent(item, p.days))}
              </button>
            ))}
          </div>
          <TimeRow
            time={d.time}
            onChange={(time) => onChange({ ...d, time })}
            picker={(value, set) => <SlotPicker mode="delivery" value={value} onChange={set} />}
          />
        </section>

        <section className="co-card">
          <h2 className="co-title">Bill details</h2>
          <CouponBox {...discounts} />
          <Bill lines={lines} />
        </section>

        <p className="co-trust">
          <ShieldIcon size={16} /> Sanitised, delivered & set up at home · deposit refunded on return
        </p>
        {error && (
          <p className="form-error" role="alert">
            {error}
          </p>
        )}
      </div>

      <PayBar total={total} label="Pay & Rent" problem={problem} busy={paying} onPay={pay} />

      {paying && (
        <PaymentDialog
          title={`Rent ${item.name}`}
          lines={lines}
          request={request}
          onClose={() => setPaying(false)}
          onPaid={(id) => {
            clearDraft()
            navigate(`/bookings/${id}`, { replace: true })
          }}
        />
      )}
    </div>
  )
}
