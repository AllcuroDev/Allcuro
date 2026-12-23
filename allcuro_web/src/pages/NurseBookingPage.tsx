import { useEffect, useMemo, useState, type CSSProperties, type ReactNode } from 'react'
import { BookingAddress } from '../components/AddressPicker'
import { IconTile } from '../components/CareIcon'
import { CheckIcon, ClockIcon, SearchIcon, ShieldIcon } from '../components/Icons'
import { PaymentDialog } from '../components/PaymentDialog'
import { ActionBar, Bill, Field, PageHead, PartnerPhoto, Rating, Select, Spinner, TextArea } from '../components/ui'
import { VisitTimePicker } from '../components/VisitTime'
import { resolveVisitTime, type VisitTimeChoice } from '../state/visitTime'
import { useCheckoutDiscount } from '../lib/coupons'
import { CouponBox } from '../components/CouponBox'
import { billTotal, servicePrice, visitBill, visitKindFrom, visitMinutes, type QuickService } from '../data/booking'
import { canServe, coversSub, kindLabel, nurseById, type Nurse, type PartnerKind } from '../data/providers'
import { site } from '../data/site'
import { categories, categoryById, isCompanionService } from '../data/categories'
import type { Service } from '../data/types'
import { PaymentError, type CheckoutRequest } from '../lib/cashfree'
import { supabase } from '../lib/supabase'
import { useServices } from '../state/catalog'
import { inr } from '../lib/format'
import { navigate, useQuery } from '../router'
import { requireLogin, useAuth } from '../state/auth'
import { addAddress, addressCity, addressFormError, EMPTY_ADDRESS, pickBookingAddress, selectAddress, useLocation, type AddressForm } from '../state/location'
import { availabilityText, availableAt, useCityKey, useNearbyNurses } from '../state/nearby'
import { checkoutPlace, visitCoords } from '../state/orders'

const GENDERS = ['Male', 'Female', 'Other']

/** Each kind of professional's home category: its services make up the list. */
const KIND_CATEGORY: Record<PartnerKind, string> = {
  nurse: 'Nursing Care',
  doctor: 'Doctor Care',
  physiotherapist: 'Physiotherapy',
  caregiver: 'Caregivers',
}

/** Wording that follows who is being booked. */
const KIND_COPY: Record<PartnerKind, { subtitle: string; trust: string; noun: string }> = {
  nurse: {
    subtitle: 'Verified home nursing at your doorstep',
    trust: '100% Govt ID & HPR registered nurses · Police checked · Clinical-grade safety',
    noun: 'nursing',
  },
  doctor: {
    subtitle: 'Verified doctors visiting you at home',
    trust: '100% Govt ID & medical-council registered doctors · Police checked',
    noun: 'doctor',
  },
  physiotherapist: {
    subtitle: 'Verified physiotherapy at your doorstep',
    trust: '100% Govt ID & registered physiotherapists · Police checked',
    noun: 'physiotherapy',
  },
  caregiver: {
    subtitle: 'Trained caregivers at your doorstep',
    trust: 'Govt ID & police-verified caregivers',
    noun: 'caregiver',
  },
}

/** Who a catalog service is booked with, from its category (then its professional). */
function kindForService(s: Service | undefined): PartnerKind {
  if (!s) return 'nurse'
  const cats = [s.category, ...(s.alsoIn ?? [])]
  const hit = (Object.keys(KIND_CATEGORY) as PartnerKind[]).find((k) => k !== 'nurse' && cats.includes(KIND_CATEGORY[k]))
  return hit ?? visitKindFrom(`${s.professional} ${s.category}`)
}

type BookOption = QuickService & { service: Service; offeringId?: string }

/** "Any available professional": the care desk assigns one. */
const ANY = 'any'

type StepKey = 'service' | 'pro' | 'time' | 'patient' | 'address' | 'review'
const STEP_LABEL: Record<StepKey, string> = {
  service: 'Service',
  pro: 'Professional',
  time: 'Date & time',
  patient: 'Patient',
  address: 'Address',
  review: 'Review & pay',
}

/** What the chosen professional charges for an option (their own rate first, else the catalog price). */
function proQuote(n: Nurse, o: BookOption): { price: number; offeringId?: string } | null {
  const own = n.shifts.find((s) => s.serviceId && s.serviceId === o.service.id)
  if (own) return { price: own.price, offeringId: own.offeringId }
  const catalog = servicePrice(o.service)
  return n.serviceIds.length === 0 && catalog != null ? { price: catalog } : null
}

/** Which of these partners can take a visit at `at` for `minutes` (public.partners_free_at). null = couldn't check. */
async function freeAt(ids: string[], at: Date, minutes: number): Promise<Set<string> | null> {
  if (!supabase || ids.length === 0) return null
  const { data, error } = await supabase.rpc('partners_free_at', { p_ids: ids, p_at: at.toISOString(), p_minutes: minutes })
  if (error) return null
  return new Set(((data ?? []) as unknown[]).map(String))
}

/**
 * Home visit booking for any professional, one step per page:
 * service (+ sub-service) → professional → date & time → patient → address → review & pay.
 * Reached from a service, a professional's profile or the home page.
 */
export function NurseBookingPage() {
  const serviceId = useQuery('service')
  const nurseId = useQuery('nurse')
  const optionParam = useQuery('option')
  const subParam = useQuery('sub')
  const stepParam = useQuery('step') as StepKey | null
  // `?kind=doctor` (header "Doctors"): book that kind of professional without a service picked yet.
  const kindParam = useQuery('kind') as PartnerKind | null
  const { profile, isLoggedIn: signedIn } = useAuth()
  const { current, saved } = useLocation()
  const services = useServices()

  // The professional the customer came from (their profile), if any.
  const fromPro = nurseById(nurseId) ?? null
  const proKind: PartnerKind =
    fromPro?.kind ??
    (serviceId ? kindForService(services.find((x) => x.id === serviceId)) : kindParam && kindParam in KIND_CATEGORY ? kindParam : 'nurse')
  const proLabel = kindLabel[proKind]
  const copy = KIND_COPY[proKind]

  // Every service of that kind with a price (plus the one picked on the site,
  // e.g. a companion service). Prices shown here are the starting price; the
  // professional chosen next sets the final one.
  const options = useMemo<BookOption[]>(() => {
    const home = KIND_CATEGORY[proKind]
    const inHome = (x: Service) => x.category === home || (x.alsoIn ?? []).includes(home) || x.id === serviceId
    const out: BookOption[] = []
    for (const x of services) {
      const shift = fromPro?.shifts.find((sh) => sh.serviceId === x.id)
      if (!inHome(x) && !shift) continue
      const price = shift?.price ?? servicePrice(x)
      if (price == null) continue
      out.push({ id: x.id, title: x.name, duration: x.duration, price, icon: x.icon, description: x.description, service: x })
    }
    // The admin's "Quick Book Nurse" picks lead, then the rest in catalog order.
    const rank = (o: BookOption) => o.service.quickBookRank ?? Number.MAX_SAFE_INTEGER
    out.sort((a, b) => rank(a) - rank(b))
    // A professional's own rates that aren't tied to a catalog service ("rate-2" from their profile).
    fromPro?.shifts.forEach((sh, i) => {
      if (sh.serviceId && services.some((x) => x.id === sh.serviceId)) return
      const id = `rate-${i}`
      const service: Service = {
        id,
        name: sh.label,
        category: KIND_CATEGORY[fromPro.kind],
        subcategory: '',
        description: `${fromPro.name} · ${sh.unit}`,
        includes: '',
        notIncluded: '',
        duration: sh.unit,
        professional: kindLabel[fromPro.kind],
        price: '',
        notes: '',
        badge: '',
        icon: categoryById[KIND_CATEGORY[fromPro.kind]]?.icon ?? 'nursing',
      }
      out.unshift({ id, title: sh.label, duration: sh.unit, price: sh.price, icon: service.icon, description: service.description, service, offeringId: sh.offeringId })
    })
    return out
  }, [services, serviceId, fromPro, proKind])

  // ---- Choices (kept while moving between steps) ----
  const [optionId, setOptionId] = useState(optionParam ?? serviceId ?? '')
  const [subId, setSubId] = useState(subParam ?? '')
  const [proPick, setProId] = useState(fromPro?.id ?? '')
  const [timeChoice, setTimeChoice] = useState<VisitTimeChoice | null>(null)
  const [patient, setPatient] = useState({ name: profile?.name ?? '', age: '', gender: '', notes: '' })
  const [addrForm, setAddrForm] = useState<AddressForm>(EMPTY_ADDRESS)
  const [paying, setPaying] = useState(false)
  const [checking, setChecking] = useState(false)
  const [error, setError] = useState('')

  const option = options.find((o) => o.id === optionId)
  const subs = option?.service.subServices ?? []
  const sub = subs.find((x) => x.id === subId)
  const pickedService = services.find((x) => x.id === serviceId)
  // Hospital Companion services are non-clinical: the desk assigns a companion.
  const companion = !!pickedService && !!option && isCompanionService(pickedService) && option.id === pickedService.id
  // A professional's own non-catalog rate can only be booked with them.
  const ownRate = !!option?.id.startsWith('rate-')
  const choosesPro = !companion && !ownRate
  const minutes = visitMinutes(option?.duration ?? '', option?.title ?? '')

  // Professionals in the customer's city who can do this service, with their price.
  const nearby = useNearbyNurses()
  const candidates: Candidate[] = (() => {
    if (!option || !choosesPro) return []
    // Only professionals who take the chosen area (e.g. Gynaecologist → Obstetrician).
    const list = nearby.list.filter((n) => canServe(n, option.service) && coversSub(n, option.service.id, sub?.id))
    if (fromPro && !list.some((n) => n.id === fromPro.id) && fromPro.shifts.some((s) => s.serviceId === option.service.id) && coversSub(fromPro, option.service.id, sub?.id))
      list.unshift(fromPro)
    return list.flatMap((n) => {
      const q = proQuote(n, option)
      return q ? [{ nurse: n, ...q }] : []
    })
  })()
  // Nobody nearby does this service yet: the care desk assigns one.
  const proId = proPick || (option && choosesPro && !nearby.loading && candidates.length === 0 ? ANY : '')

  const pro = ownRate ? fromPro : proId && proId !== ANY ? (candidates.find((c) => c.nurse.id === proId)?.nurse ?? null) : null
  const catalogPrice = option && !ownRate ? servicePrice(option.service) : null
  const quote = !option
    ? null
    : ownRate
      ? { price: option.price, offeringId: option.offeringId }
      : pro
        ? proQuote(pro, option)
        : proId === ANY || companion
          ? catalogPrice != null
            ? { price: catalogPrice }
            : null
          : null

  // The visit address: a saved full address, or (first booking) one typed here.
  const chosen = pickBookingAddress(current, saved)
  const cityName = chosen ? addressCity(chosen) : addrForm.city
  const cityKey = useCityKey(cityName)
  // A professional from another city can't take this visit (the payments function checks too).
  const proElsewhere = !!pro && !!cityKey && pro.cityKey !== cityKey

  const visitTime = resolveVisitTime(timeChoice, pro)

  // Coupons are scoped by visit kind, worked out as the payments function does.
  const visitKind = quote?.offeringId && pro ? visitKindFrom(pro.kind) : visitKindFrom(`${option?.service.professional ?? ''} ${option?.service.category ?? ''}`)
  const discounts = useCheckoutDiscount(quote?.price ?? 0, visitKind)

  // ---- Steps ----
  const steps: StepKey[] = ['service', ...(choosesPro ? (['pro'] as const) : []), 'time', 'patient', 'address', 'review']
  const ageNum = parseInt(patient.age, 10)
  const problem: Record<StepKey, string> = {
    service: !option ? 'Choose a service' : subs.length && !sub ? 'Choose a speciality' : '',
    pro: choosesPro && !proId ? `Choose a ${proLabel.toLowerCase()}` : choosesPro && !quote ? 'Choose who should come' : '',
    time: !timeChoice ? 'Choose a time' : visitTime.error,
    patient: !patient.name.trim()
      ? 'Enter the patient’s name'
      : !ageNum || ageNum < 0 || ageNum > 120
        ? 'Enter the patient’s age'
        : !patient.gender
          ? 'Choose the patient’s gender'
          : '',
    address: !chosen && addressFormError(addrForm)
      ? addressFormError(addrForm) || ''
      : proElsewhere
        ? `${pro?.name} doesn’t take visits in ${cityName}`
        : '',
    review: '',
  }
  // Never show a step whose earlier steps aren't done (a reload, a hand-typed URL).
  const firstOpen = steps.find((k) => problem[k]) ?? 'review'
  // Signing in comes right after choosing the professional (the step before the time):
  // a signed-out customer can't get past it.
  const loginGate = steps[steps.indexOf('time') - 1]
  const lastOpen = !signedIn && steps.indexOf(firstOpen) > steps.indexOf(loginGate) ? loginGate : firstOpen
  const wanted = stepParam && steps.includes(stepParam) ? stepParam : steps[0]
  const step = steps.indexOf(wanted) > steps.indexOf(lastOpen) ? lastOpen : wanted
  const idx = steps.indexOf(step)

  useEffect(() => {
    window.scrollTo({ top: 0 })
  }, [step])

  // Who is busy right now (for the "available now" badges on step 2).
  const [busyNow, setBusyNow] = useState<Set<string> | null>(null)
  const candidateIds = candidates.map((c) => c.nurse.partnerId).join(',')
  useEffect(() => {
    if (step !== 'pro' || !candidateIds) return
    let live = true
    void freeAt(candidateIds.split(','), new Date(), minutes).then((free) => {
      if (live) setBusyNow(free ? new Set(candidateIds.split(',').filter((id) => !free.has(id))) : null)
    })
    return () => {
      live = false
    }
  }, [step, candidateIds, minutes])

  const goTo = (k: StepKey) => {
    setError('')
    const q = new URLSearchParams(window.location.search)
    q.set('step', k)
    navigate(`${window.location.pathname}?${q.toString()}`)
  }

  if (options.length === 0)
    return (
      <div className="container page page-booking">
        <PageHead back="/" title={`Book a ${proLabel}`} subtitle="Prices for this booking aren’t set yet" />
        <div className="empty">
          <p>Our care desk will confirm the price and assign a verified professional.</p>
          <a className="btn btn-primary" href={site.phoneHref}>
            Call {site.phoneDisplay}
          </a>
        </div>
      </div>
    )

  const discount = discounts.applied?.amount ?? 0
  const titleBase = option ? `${option.title}${sub ? ` · ${sub.name}` : ''}` : ''
  const billTitle = pro ? `${pro.name} · ${titleBase}` : titleBase
  const lines = quote ? visitBill(billTitle, quote.price, discount) : []
  const total = billTotal(lines)

  const next = async () => {
    if (problem[step]) return setError(problem[step])
    // A chosen professional must not already be on another visit then.
    if (step === 'time' && pro && visitTime.value) {
      setChecking(true)
      const free = await freeAt([pro.partnerId], visitTime.value.at ?? new Date(), minutes)
      setChecking(false)
      if (free && !free.has(pro.partnerId))
        return setError(`${pro.name} already has a visit around then. Pick another time, or go back and choose someone else.`)
    }
    setError('')
    const to = steps[idx + 1]
    if (to === 'time' && !signedIn) {
      requireLogin(() => goTo('time'), {
        title: 'Quick Login to Continue',
        subtitle: pro ? `Enter your phone number to book ${pro.name}` : 'Enter your phone number to continue your booking',
      })
      return
    }
    // The signed-in customer's name starts as the patient's (they can change it).
    if (to === 'patient' && !patient.name.trim() && profile?.name) setPatient({ ...patient, name: profile.name })
    goTo(to)
  }

  const pay = () => {
    const open = steps.find((k) => problem[k])
    if (open) {
      goTo(open)
      return
    }
    requireLogin(
      () => {
        // First booking: save the typed address (to the account once signed in).
        if (!chosen) addAddress(addrForm)
        else if (chosen.id !== current.id) selectAddress(chosen.id)
        setPaying(true)
      },
      { title: 'Quick Login to Confirm', subtitle: 'Enter your phone number to complete and track your booking' },
    )
  }

  // The payments function prices this itself: the professional's own rate, else the catalog service.
  const checkoutRequest = async (): Promise<CheckoutRequest> => {
    const place = pickBookingAddress(current, saved)
    if (!place) throw new PaymentError('Please add the address for the visit.')
    const slot = resolveVisitTime(timeChoice, pro).value
    if (!option || !slot || !quote) throw new PaymentError('Please choose a time for the visit.')
    const coords = await visitCoords(place)
    return {
      type: 'visit',
      ...(quote.offeringId ? { offeringId: quote.offeringId } : { serviceId: option.id, ...(pro ? { partnerId: pro.partnerId } : {}) }),
      ...(sub ? { subServiceId: sub.id } : {}),
      slot: slot.label,
      slotAt: (slot.at ?? new Date()).toISOString(),
      instant: !slot.at,
      patient: { name: patient.name.trim(), age: ageNum, gender: patient.gender, notes: patient.notes.trim() },
      contactName: profile?.name || undefined,
      ...checkoutPlace(place, profile?.city),
      lat: coords?.lat ?? null,
      lng: coords?.lng ?? null,
      couponCode: discounts.applied?.code ?? undefined,
    }
  }

  const proName = pro ? pro.name : companion ? 'A verified ALLCURO companion' : proId === ANY ? `Any available ${proLabel.toLowerCase()}` : ''

  return (
    <>
      <div className="container page page-booking bk">
        {companion ? (
          <PageHead back={`/service/${serviceId}`} title="Book a Hospital Companion" subtitle="Non-clinical support during a hospital visit" />
        ) : (
          <PageHead back="/" title={`Book a ${proLabel}`} subtitle={copy.subtitle} />
        )}

        <ol className="bk-steps" aria-label="Booking steps">
          {steps.map((k, i) => (
            <li key={k} className={i < idx ? 'is-done' : i === idx ? 'is-current' : ''} aria-current={i === idx ? 'step' : undefined}>
              <button type="button" disabled={i >= idx} onClick={() => goTo(k)}>
                <span className="bk-step-dot">{i < idx ? <CheckIcon size={14} /> : i + 1}</span>
                <span className="bk-step-label">{STEP_LABEL[k]}</span>
              </button>
            </li>
          ))}
        </ol>

        {idx > 0 && option && (
          <p className="bk-summary">
            <strong>{titleBase}</strong>
            {proName && <span> · {proName}</span>}
            {idx > steps.indexOf('time') && visitTime.value && <span> · {visitTime.value.label}</span>}
          </p>
        )}

        <div className="bk-body">
          {step === 'service' && (
            <section>
              <h2 className="bk-title">{companion ? 'Your service' : 'What do you need?'}</h2>
              <p className="trust-note">
                <ShieldIcon size={20} /> {companion ? 'Govt ID & police-verified companions · Non-clinical support only' : copy.trust}
              </p>
              {companion && option ? (
                <ServiceOption option={option} checked onSelect={() => {}} />
              ) : (
                <ServicePicker
                  options={options}
                  noun={copy.noun}
                  selectedId={option?.id ?? ''}
                  onSelect={(id) => {
                    if (id !== optionId) {
                      setOptionId(id)
                      setSubId('')
                    }
                  }}
                />
              )}
              {subs.length > 0 && (
                <div className="bk-subs" id="bk-subs">
                  <h3 className="bk-subtitle">Choose a speciality · {option?.title}</h3>
                  <div className="bk-sub-grid" role="radiogroup" aria-label="Speciality">
                    {subs.map((x) => (
                      <button
                        key={x.id}
                        type="button"
                        role="radio"
                        aria-checked={x.id === subId}
                        className={`sub-svc-item ${x.id === subId ? 'is-on' : ''}`}
                        onClick={() => setSubId(x.id)}
                      >
                        <span className="option-text">
                          <strong>{x.name}</strong>
                          {x.detail && <small>{x.detail}</small>}
                        </span>
                        {x.id === subId && <CheckIcon size={18} />}
                      </button>
                    ))}
                  </div>
                </div>
              )}
            </section>
          )}

          {step === 'pro' && option && (
            <ProStep
              option={option}
              candidates={candidates}
              city={nearby.city}
              loading={nearby.loading}
              busyNow={busyNow}
              selected={proId}
              anyPrice={catalogPrice}
              proLabel={proLabel}
              onSelect={setProId}
            />
          )}

          {step === 'time' && (
            <section>
              <h2 className="bk-title">When should {pro ? pro.name.split(' ')[0] : 'we'} come?</h2>
              <VisitTimePicker value={timeChoice} onChange={setTimeChoice} pro={pro} />
            </section>
          )}

          {step === 'patient' && (
            <section>
              <h2 className="bk-title">Patient information</h2>
              <div className="panel form-grid">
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
                  label="Medical condition & special instructions"
                  placeholder="e.g. Post-op knee recovery, IV antibiotics"
                  value={patient.notes}
                  onChange={(e) => setPatient({ ...patient, notes: e.target.value })}
                />
              </div>
            </section>
          )}

          {step === 'address' && (
            <section>
              <h2 className="bk-title">Where is the visit?</h2>
              <div className="panel form-grid">
                <BookingAddress chosen={chosen} form={addrForm} onForm={setAddrForm} />
                {proElsewhere && (
                  <p className="form-error" role="alert">
                    {pro?.name} doesn’t take visits in {cityName}.{' '}
                    <button
                      type="button"
                      className="link-btn"
                      onClick={() => {
                        setProId(ANY)
                        goTo('pro')
                      }}
                    >
                      Choose another professional
                    </button>
                  </p>
                )}
              </div>
            </section>
          )}

          {step === 'review' && option && (
            <section>
              <h2 className="bk-title">Review & pay</h2>
              <div className="bk-review">
                <dl className="panel bk-review-list">
                  <ReviewRow label="Service" onChange={() => goTo('service')}>
                    {titleBase}
                  </ReviewRow>
                  {choosesPro && (
                    <ReviewRow label="Professional" onChange={() => goTo('pro')}>
                      {proName}
                      {!pro && <small className="muted"> · our care desk assigns a verified professional</small>}
                    </ReviewRow>
                  )}
                  <ReviewRow label="Date & time" onChange={() => goTo('time')}>
                    {visitTime.value?.label}
                  </ReviewRow>
                  <ReviewRow label="Patient" onChange={() => goTo('patient')}>
                    {patient.name.trim()} · {ageNum} yrs · {patient.gender}
                  </ReviewRow>
                  <ReviewRow label="Address" onChange={() => goTo('address')}>
                    {chosen ? [chosen.addressLine, chosen.locality].filter(Boolean).join(', ') : [addrForm.houseNo, addrForm.locality, addrForm.city, addrForm.pincode].filter(Boolean).join(', ')}
                  </ReviewRow>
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
        label={step === 'review' ? 'Total payable' : problem[step] || (quote ? 'Total payable' : 'Price')}
        amount={quote ? inr(step === 'review' ? total : billTotal(visitBill('', quote.price, 0))) : option ? `from ${inr(option.price)}` : '—'}
      >
        <div className="bk-actions">
        {idx > 0 && (
          <button type="button" className="btn btn-outline btn-lg bk-back" onClick={() => goTo(steps[idx - 1])}>
            Back
          </button>
        )}
        {step === 'review' ? (
          <button type="button" className="btn btn-primary btn-lg" onClick={pay} disabled={paying || !quote}>
            {paying ? <Spinner /> : companion ? 'Pay & Book Companion' : `Pay ${quote ? inr(total) : ''} & Book`}
          </button>
        ) : (
          <button type="button" className="btn btn-primary btn-lg" onClick={() => void next()} disabled={checking || !!problem[step]} title={problem[step] || undefined}>
            {checking ? <Spinner /> : 'Continue'}
          </button>
        )}
        </div>
      </ActionBar>

      {paying && option && (
        <PaymentDialog
          title={companion ? `${option.title} · Hospital Companion` : billTitle}
          lines={lines}
          request={checkoutRequest}
          onClose={() => setPaying(false)}
          onPaid={(id) => navigate(`/bookings/${id}`, { replace: true })}
        />
      )}
    </>
  )
}

function ReviewRow({ label, onChange, children }: { label: string; onChange: () => void; children: ReactNode }) {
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

type Candidate = { nurse: Nurse; price: number; offeringId?: string }
type SortKey = 'recommended' | 'rating' | 'experience' | 'price'
const SORTS: { key: SortKey; label: string }[] = [
  { key: 'recommended', label: 'Recommended' },
  { key: 'rating', label: 'Top rated' },
  { key: 'experience', label: 'Most experienced' },
  { key: 'price', label: 'Price: low to high' },
]

/** Step 2: verified professionals near the customer who do this service, like a doctor listing. */
function ProStep({
  option,
  candidates,
  city,
  loading,
  busyNow,
  selected,
  anyPrice,
  proLabel,
  onSelect,
}: {
  option: BookOption
  candidates: Candidate[]
  city: string
  loading: boolean
  busyNow: Set<string> | null
  selected: string
  anyPrice: number | null
  proLabel: string
  onSelect: (id: string) => void
}) {
  const [sort, setSort] = useState<SortKey>('recommended')
  const [nowOnly, setNowOnly] = useState(false)
  const now = new Date()
  const freeNow = (n: Nurse) => availableAt(n, now) && !busyNow?.has(n.partnerId)
  const rated = (n: Nurse) => (n.reviews > 0 && n.rating != null ? n.rating : 0)
  const list = candidates
    .filter((c) => !nowOnly || freeNow(c.nurse))
    .sort((a, b) => {
      if (sort === 'price') return a.price - b.price
      if (sort === 'experience') return b.nurse.experience - a.nurse.experience
      if (sort === 'rating') return rated(b.nurse) - rated(a.nurse) || b.nurse.reviews - a.nurse.reviews
      // Recommended: free now, then rating, reviews and experience.
      return (
        Number(freeNow(b.nurse)) - Number(freeNow(a.nurse)) ||
        rated(b.nurse) - rated(a.nurse) ||
        b.nurse.reviews - a.nurse.reviews ||
        b.nurse.experience - a.nurse.experience
      )
    })

  return (
    <section>
      <h2 className="bk-title">Choose your {proLabel.toLowerCase()}</h2>
      <p className="muted bk-lead">
        {candidates.length
          ? `${candidates.length} verified ${candidates.length === 1 ? 'professional' : 'professionals'} for ${option.title}${city ? ` in ${city}` : ''}`
          : loading
            ? 'Finding professionals near you…'
            : `No ALLCURO professionals for ${option.title}${city ? ` in ${city}` : ''} yet — our care desk will assign one.`}
      </p>

      {candidates.length > 1 && (
        <div className="bk-pro-tools">
          <div className="chip-row" role="group" aria-label="Sort professionals">
            {SORTS.map((s) => (
              <button key={s.key} type="button" className={`chip ${sort === s.key ? 'is-active' : ''}`} aria-pressed={sort === s.key} onClick={() => setSort(s.key)}>
                {s.label}
              </button>
            ))}
            <button type="button" className={`chip ${nowOnly ? 'is-active' : ''}`} aria-pressed={nowOnly} onClick={() => setNowOnly(!nowOnly)}>
              Available now
            </button>
          </div>
        </div>
      )}

      <div className="bk-pro-list" role="radiogroup" aria-label="Professional">
        {list.map(({ nurse: n, price }) => {
          const on = selected === n.id
          const busy = busyNow?.has(n.partnerId)
          return (
            <div key={n.id} className={`bk-pro ${on ? 'is-on' : ''}`}>
              <button type="button" role="radio" aria-checked={on} className="bk-pro-main" onClick={() => onSelect(n.id)}>
                <PartnerPhoto src={n.photo} name={n.name} className="bk-pro-photo" size={64} />
                <span className="bk-pro-text">
                  <span className="bk-pro-name">
                    {n.name} <ShieldIcon size={15} />
                  </span>
                  <span className="bk-pro-meta">
                    {[n.level || kindLabel[n.kind], n.experience ? `${n.experience} yrs exp` : ''].filter(Boolean).join(' · ')}
                  </span>
                  <Rating value={n.rating} count={n.reviews} />
                  {n.tags.length > 0 && (
                    <span className="tag-row">
                      {n.tags.slice(0, 3).map((t) => (
                        <span key={t} className="tag">
                          {t}
                        </span>
                      ))}
                    </span>
                  )}
                  <span className={busy ? 'muted bk-pro-avail' : 'avail-dot bk-pro-avail'}>{busy ? 'On another visit now · book for later' : availabilityText(n)}</span>
                </span>
                <span className="bk-pro-price">
                  {inr(price)}
                  {on && <CheckIcon size={18} />}
                </span>
              </button>
              <a className="link-btn bk-pro-profile" href={`/nurses/${n.id}`} target="_blank" rel="noopener">
                View profile
              </a>
            </div>
          )
        })}
        {nowOnly && list.length === 0 && candidates.length > 0 && <p className="svc-picker-empty">Nobody is free right now. Turn off “Available now” to book for later.</p>}

        {anyPrice != null && (
          <div className={`bk-pro bk-pro-any ${selected === ANY ? 'is-on' : ''}`}>
            <button type="button" role="radio" aria-checked={selected === ANY} className="bk-pro-main" onClick={() => onSelect(ANY)}>
              <span className="bk-pro-any-icon" aria-hidden="true">
                <ShieldIcon size={26} />
              </span>
              <span className="bk-pro-text">
                <span className="bk-pro-name">Any available {proLabel.toLowerCase()}</span>
                <span className="bk-pro-meta">Our care desk assigns the best verified match near you</span>
              </span>
              <span className="bk-pro-price">
                {inr(anyPrice)}
                {selected === ANY && <CheckIcon size={18} />}
              </span>
            </button>
          </div>
        )}
      </div>
    </section>
  )
}

/** Every service of the kind with its icon, like /services/nursing: sub-type pills, search, then cards. */
function ServicePicker({
  options,
  noun,
  selectedId,
  onSelect,
}: {
  options: BookOption[]
  noun: string
  selectedId: string
  onSelect: (id: string) => void
}) {
  const [sub, setSub] = useState('all')
  const [query, setQuery] = useState('')
  const subs = useMemo(() => ['all', ...new Set(options.map((o) => o.service.subcategory).filter(Boolean))], [options])
  const q = query.trim().toLowerCase()
  const shown = options.filter(
    (o) =>
      (sub === 'all' || o.service.subcategory === sub) &&
      (!q ||
        o.title.toLowerCase().includes(q) ||
        o.description.toLowerCase().includes(q) ||
        o.service.subcategory.toLowerCase().includes(q) ||
        (o.service.subServices ?? []).some((x) => `${x.name} ${x.detail}`.toLowerCase().includes(q))),
  )

  return (
    <div className="svc-picker">
      <label className="search-input-wrap">
        <SearchIcon size={18} />
        <input
          type="search"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder={`Search ${noun} services`}
          className="explorer-search-input"
          aria-label={`Search ${noun} services`}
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
            <button key={x} type="button" className={`subcat-pill ${sub === x ? 'is-active' : ''}`} onClick={() => setSub(x)} aria-pressed={sub === x}>
              {x === 'all' ? 'All' : x}
            </button>
          ))}
        </div>
      )}
      {shown.length > 0 ? (
        <div className="services-grid" role="radiogroup" aria-label="Service">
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

function ServiceOption({ option: o, checked, index = 0, onSelect }: { option: BookOption; checked: boolean; index?: number; onSelect: () => void }) {
  const cat = categoryById[o.service.category] ?? categories[0]
  const subCount = o.service.subServices?.length ?? 0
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
            {subCount > 0 ? ` · ${subCount} specialities` : o.service.professional && ` · ${o.service.professional}`}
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
