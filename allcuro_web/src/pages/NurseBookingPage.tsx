import { useMemo, useState, type CSSProperties } from 'react'
import { BookingAddress } from '../components/AddressPicker'
import { IconTile } from '../components/CareIcon'
import { CheckIcon, ClockIcon, SearchIcon, ShieldIcon } from '../components/Icons'
import { PaymentDialog } from '../components/PaymentDialog'
import { ActionBar, Bill, Field, OptionCard, PageHead, Select, StepTitle, TextArea, Spinner } from '../components/ui'
import { useCheckoutDiscount } from '../lib/coupons'
import { CouponBox } from '../components/CouponBox'
import { billTotal, bookingPath, servicePrice, visitBill, visitKindFrom, type QuickService } from '../data/booking'
import { kindLabel, nurseById } from '../data/providers'
import { site } from '../data/site'
import { categories, categoryById, isCompanionService } from '../data/categories'
import type { Service } from '../data/types'
import { PaymentError, type CheckoutRequest } from '../lib/cashfree'
import { useServices } from '../state/catalog'
import { inr } from '../lib/format'
import { navigate, useQuery } from '../router'
import { requireLogin, useAuth } from '../state/auth'
import { addAddress, addressCity, addressFormError, EMPTY_ADDRESS, pickBookingAddress, selectAddress, useLocation, type AddressForm } from '../state/location'
import { slotOptions, slotsFor, useCityKey, windowLabel } from '../state/nearby'
import { checkoutPlace, visitCoords } from '../state/orders'

const GENDERS = ['Male', 'Female', 'Other']

/** Home nurse booking (the app's NurseQuickBookingScreen), reached from a service or a nurse. */
export function NurseBookingPage() {
  const serviceId = useQuery('service')
  const nurseId = useQuery('nurse')
  const optionParam = useQuery('option')
  const slotParam = useQuery('slot')
  const { profile } = useAuth()
  const { current, saved } = useLocation()
  const services = useServices()

  const nurse = nurseById(nurseId) ?? null

  // Every nursing service with a price (plus the one picked on the site, e.g. a
  // companion service). A chosen nurse's own rate wins over the catalog price,
  // and is booked as that partner's offering.
  const options = useMemo<BookOption[]>(() => {
    const isNursing = (x: (typeof services)[number]) =>
      x.category === 'Nursing Care' || (x.alsoIn ?? []).includes('Nursing Care') || x.id === serviceId
    const out: BookOption[] = []
    for (const x of services) {
      const shift = nurse?.shifts.find((sh) => sh.serviceId === x.id)
      if (!isNursing(x) && !shift) continue
      const price = shift?.price ?? servicePrice(x)
      if (price == null) continue
      out.push({
        id: x.id,
        title: x.name,
        duration: x.duration,
        price,
        icon: x.icon,
        description: x.description,
        service: x,
        offeringId: shift?.offeringId,
      })
    }
    // The admin's "Quick Book Nurse" picks lead, then the rest in catalog order.
    const rank = (o: (typeof out)[number]) => o.service.quickBookRank ?? Number.MAX_SAFE_INTEGER
    out.sort((a, b) => rank(a) - rank(b))
    // A partner's own rates that aren't tied to a catalog service ("rate-2" from their profile).
    nurse?.shifts.forEach((sh, i) => {
      if (sh.serviceId && services.some((x) => x.id === sh.serviceId)) return
      const id = `rate-${i}`
      const service: Service = {
        id,
        name: sh.label,
        category: 'Nursing Care',
        subcategory: '',
        description: `${nurse.name} · ${sh.unit}`,
        includes: '',
        notIncluded: '',
        duration: sh.unit,
        professional: kindLabel[nurse.kind],
        price: '',
        notes: '',
        badge: '',
        icon: 'nursing',
      }
      out.unshift({ id, title: sh.label, duration: sh.unit, price: sh.price, icon: 'nursing', description: service.description, service, offeringId: sh.offeringId })
    })
    return out
  }, [services, serviceId, nurse])

  // Bookable times; a freelancer only inside the windows they've set.
  const allSlots = useMemo(() => slotOptions(), [])
  const slots = useMemo(() => slotsFor(nurse, allSlots), [nurse, allSlots])

  // The visit address: a saved full address, or (first booking) one typed here.
  const chosen = pickBookingAddress(current, saved)
  const [addrForm, setAddrForm] = useState<AddressForm>(EMPTY_ADDRESS)
  const cityName = chosen ? addressCity(chosen) : addrForm.city
  const cityKey = useCityKey(cityName)
  // A partner from another city can't take this visit (the payments function checks too).
  const nurseElsewhere = !!nurse && !!cityKey && nurse.cityKey !== cityKey

  // Hospital Companion services are non-clinical: the desk assigns a companion, not a nurse.
  const pickedService = services.find((x) => x.id === serviceId)

  const [optionId, setOptionId] = useState(optionParam ?? serviceId ?? options[0]?.id ?? '')
  const [slotLabel, setSlotLabel] = useState(() => allSlots.find((o) => (o.at ? o.at.toISOString() : 'now') === slotParam)?.label ?? '')
  const slot = slots.find((o) => o.label === slotLabel) ?? slots[0]
  const [patient, setPatient] = useState({ name: profile?.name ?? '', age: '', gender: GENDERS[0], notes: '' })
  const [paying, setPaying] = useState(false)
  const [error, setError] = useState('')

  const option = options.find((o) => o.id === optionId) ?? options[0]
  // The full list shows until a service is chosen; a service picked on the site starts chosen.
  const [choosing, setChoosing] = useState(!optionParam && !serviceId)
  const companion = !!pickedService && !!option && isCompanionService(pickedService) && option.id === pickedService.id
  // Coupons are scoped by visit kind, worked out as the payments function does:
  // the booked partner's kind for their own rate, else the service's professional + category.
  const visitKind = option?.offeringId && nurse ? visitKindFrom(nurse.kind) : visitKindFrom(`${option?.service.professional ?? ''} ${option?.service.category ?? ''}`)
  const discounts = useCheckoutDiscount(option?.price ?? 0, visitKind)
  if (!option)
    return (
      <div className="container page page-narrow">
        <PageHead back="/" title="Book a Nurse" subtitle="Prices for this booking aren’t set yet" />
        <div className="empty">
          <p>Our care desk will confirm the price and assign a verified professional.</p>
          <a className="btn btn-primary" href={site.phoneHref}>
            Call {site.phoneDisplay}
          </a>
        </div>
      </div>
    )

  const discount = discounts.applied?.amount ?? 0
  const lines = visitBill(option.title, option.price, discount)
  const total = billTotal(lines)

  const submit = () => {
    if (!patient.name.trim()) return setError('Please enter the patient’s name.')
    const age = parseInt(patient.age, 10)
    if (!age || age < 0 || age > 120) return setError('Please enter the patient’s age.')
    if (!chosen) {
      const err = addressFormError(addrForm)
      if (err) return setError(err)
    }
    if (nurseElsewhere) return setError(`${nurse.name} doesn’t take visits in ${cityName}. Book any ALLCURO professional instead.`)
    if (!slot) return setError(`${nurse?.name ?? 'This professional'} has no free time in the next few days.`)
    setError('')
    requireLogin(() => {
      // First booking: save the typed address (to the account once signed in).
      if (!chosen) addAddress(addrForm)
      else if (chosen.id !== current.id) selectAddress(chosen.id)
      setPaying(true)
    }, {
      title: 'Quick Login to Confirm',
      subtitle: 'Enter your phone number to complete and track your booking',
    })
  }

  // The payments function prices this itself: a partner's offering when one was
  // chosen on their profile, else the catalog service.
  const checkoutRequest = async (): Promise<CheckoutRequest> => {
    const place = pickBookingAddress(current, saved)
    if (!place) throw new PaymentError('Please add the address for the visit.')
    if (!slot) throw new PaymentError('Please choose a time for the visit.')
    const coords = await visitCoords(place)
    return {
      type: 'visit',
      ...(option.offeringId ? { offeringId: option.offeringId } : { serviceId: option.id }),
      slot: slot.label,
      slotAt: (slot.at ?? new Date()).toISOString(),
      instant: !slot.at,
      patient: { name: patient.name.trim(), age: parseInt(patient.age, 10), gender: patient.gender, notes: patient.notes.trim() },
      contactName: profile?.name || undefined,
      ...checkoutPlace(place, profile?.city),
      lat: coords?.lat ?? null,
      lng: coords?.lng ?? null,
      couponCode: discounts.applied?.code ?? undefined,
    }
  }

  return (
    <>
      <div className="container page page-narrow">
        {companion ? (
          <PageHead
            back={`/service/${serviceId}`}
            title="Book a Hospital Companion"
            subtitle="Non-clinical support during a hospital visit"
          />
        ) : (
          <PageHead back="/" title="Book a Nurse" subtitle="Verified home nursing at your doorstep" />
        )}

        <p className="trust-note">
          <ShieldIcon size={20} />{' '}
          {companion
            ? 'Govt ID & police-verified companions · Non-clinical support only'
            : '100% Govt ID & HPR registered nurses · Police checked · Clinical-grade safety'}
        </p>

        <section className="form-section">
          <StepTitle n={1}>{companion ? 'Select service' : 'What do you need?'}</StepTitle>
          {companion ? (
            <ServiceOption option={option} checked onSelect={() => {}} />
          ) : choosing ? (
            <ServicePicker
              options={options}
              selectedId={option.id}
              onSelect={(id) => {
                setOptionId(id)
                setChoosing(false)
              }}
            />
          ) : (
            <div className="svc-picked">
              <ServiceOption option={option} checked onSelect={() => setChoosing(true)} />
              <button type="button" className="link-btn" onClick={() => setChoosing(true)}>
                Change service
              </button>
            </div>
          )}
        </section>

        <section className="form-section">
          <StepTitle n={2}>Timing & shift slot</StepTitle>
          {nurse?.isFreelance && nurse.windows.length > 0 && (
            <p className="avail-line">Free: {nurse.windows.slice(0, 3).map(windowLabel).join(' · ')}</p>
          )}
          {slots.length > 0 ? (
            <div className="stack-sm">
              {slots.map((s) => (
                <OptionCard key={s.label} name="slot" compact checked={s.label === slot?.label} onSelect={() => setSlotLabel(s.label)}>
                  <span className="option-text">
                    <strong>{s.label}</strong>
                  </span>
                </OptionCard>
              ))}
            </div>
          ) : (
            <div className="empty">
              <p>{nurse?.name} has no free time in the next few days.</p>
              <button type="button" className="btn btn-outline" onClick={() => navigate(bookingPath({ service: serviceId ?? undefined }), { replace: true })}>
                Book any ALLCURO professional
              </button>
            </div>
          )}
        </section>

        <section className="form-section">
          <StepTitle n={3}>Patient information</StepTitle>
          <div className="panel form-grid">
            <Field
              label="Patient full name"
              placeholder="e.g. Ramesh Iyer"
              value={patient.name}
              onChange={(e) => setPatient({ ...patient, name: e.target.value })}
            />
            <div className="form-row">
              <Field
                label="Age"
                inputMode="numeric"
                placeholder="68"
                value={patient.age}
                onChange={(e) => setPatient({ ...patient, age: e.target.value.replace(/\D/g, '').slice(0, 3) })}
              />
              <Select
                label="Gender"
                options={GENDERS}
                value={patient.gender}
                onChange={(e) => setPatient({ ...patient, gender: e.target.value })}
              />
            </div>
            <BookingAddress chosen={chosen} form={addrForm} onForm={setAddrForm} />
            {nurseElsewhere && (
              <p className="form-error" role="alert">
                {nurse.name} doesn’t take visits in {cityName}.{' '}
                <button type="button" className="link-btn" onClick={() => navigate(bookingPath({ service: serviceId ?? undefined }), { replace: true })}>
                  Book any ALLCURO professional instead
                </button>
              </p>
            )}
            <TextArea
              label="Medical condition & special instructions"
              placeholder="e.g. Post-op knee recovery, IV antibiotics"
              value={patient.notes}
              onChange={(e) => setPatient({ ...patient, notes: e.target.value })}
            />
          </div>
        </section>

        <section className="form-section">
          <StepTitle n={4}>Bill summary</StepTitle>
          <div className="panel">
            <CouponBox {...discounts} />
            <Bill lines={lines} />
          </div>
        </section>
        {error && (
          <p className="form-error" role="alert">
            {error}
          </p>
        )}
      </div>

      <ActionBar label="Total payable" amount={inr(total)}>
        <button type="button" className="btn btn-primary btn-lg" onClick={submit} disabled={paying}>
          {paying ? <Spinner /> : companion ? 'Book Companion' : 'Book Nurse Now'}
        </button>
      </ActionBar>

      {paying && (
        <PaymentDialog
          title={companion ? `${option.title} · Hospital Companion` : nurse ? `${option.title} · ${nurse.name}` : option.title}
          lines={lines}
          request={checkoutRequest}
          onClose={() => setPaying(false)}
          onPaid={(id) => navigate(`/bookings/${id}`, { replace: true })}
        />
      )}
    </>
  )
}

type BookOption = QuickService & { service: Service; offeringId?: string }

/** Every nursing service with its icon, like /services/nursing: sub-type pills, search, then cards. */
function ServicePicker({
  options,
  selectedId,
  onSelect,
}: {
  options: BookOption[]
  selectedId: string
  onSelect: (id: string) => void
}) {
  const [sub, setSub] = useState('all')
  const [query, setQuery] = useState('')
  const subs = useMemo(
    () => ['all', ...new Set(options.map((o) => o.service.subcategory).filter(Boolean))],
    [options],
  )
  const q = query.trim().toLowerCase()
  const shown = options.filter(
    (o) =>
      (sub === 'all' || o.service.subcategory === sub) &&
      (!q ||
        o.title.toLowerCase().includes(q) ||
        o.description.toLowerCase().includes(q) ||
        o.service.subcategory.toLowerCase().includes(q)),
  )

  return (
    <div className="svc-picker">
      <label className="search-input-wrap">
        <SearchIcon size={18} />
        <input
          type="search"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="Search nursing services"
          className="explorer-search-input"
          aria-label="Search nursing services"
        />
        {query && (
          <button type="button" className="search-clear-btn" onClick={() => setQuery('')} aria-label="Clear search">
            ×
          </button>
        )}
      </label>
      {subs.length > 2 && (
        <div className="subcat-pills" role="group" aria-label="Filter by type">
          {subs.map((x) => (
            <button
              key={x}
              type="button"
              className={`subcat-pill ${sub === x ? 'is-active' : ''}`}
              onClick={() => setSub(x)}
              aria-pressed={sub === x}
            >
              {x === 'all' ? 'All' : x}
            </button>
          ))}
        </div>
      )}
      {shown.length > 0 ? (
        <div className="services-grid" role="radiogroup" aria-label="Nursing service">
          {shown.map((o, i) => (
            <ServiceOption key={o.id} option={o} index={i} checked={o.id === selectedId} onSelect={() => onSelect(o.id)} />
          ))}
        </div>
      ) : (
        <p className="svc-picker-empty">
          No services match &ldquo;{query}&rdquo;.{' '}
          <button
            type="button"
            className="link-btn"
            onClick={() => {
              setQuery('')
              setSub('all')
            }}
          >
            Show all
          </button>
        </p>
      )}
    </div>
  )
}

function ServiceOption({
  option: o,
  checked,
  index = 0,
  onSelect,
}: {
  option: BookOption
  checked: boolean
  index?: number
  onSelect: () => void
}) {
  const cat = categoryById[o.service.category] ?? categories[0]
  return (
    <button
      type="button"
      role="radio"
      aria-checked={checked}
      className={`service-card svc-option ${checked ? 'is-on' : ''}`}
      style={{ '--i': index % 12 } as CSSProperties}
      onClick={onSelect}
    >
      <IconTile name={o.icon} image={o.service.imageUrl} wash={cat.wash} size="var(--card-icon)" />
      <span className="card-body">
        <span className="card-title">{o.title}</span>
        <span className="card-meta">
          {o.service.badge && <span className="card-badge">{o.service.badge}</span>}
          <ClockIcon size={13} />
          <span className="card-meta-text">
            {o.duration}
            {o.service.professional && ` · ${o.service.professional}`}
          </span>
        </span>
      </span>
      <span className="card-price">
        {inr(o.price)}
        {checked && <CheckIcon size={18} />}
      </span>
    </button>
  )
}
