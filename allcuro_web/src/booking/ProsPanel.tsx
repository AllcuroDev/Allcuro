import { useEffect, useState } from 'react'
import { IconTile } from '../components/CareIcon'
import { ArrowIcon, BackIcon, CheckIcon, ChevronDownIcon, ClockIcon, CloseIcon, MinusIcon, PhoneIcon, ShieldIcon } from '../components/Icons'
import { PartnerPhoto, Rating } from '../components/ui'
import { servicePrice, visitKindFrom } from '../data/booking'
import { categories, categoryById, isCompanionService } from '../data/categories'
import { kindLabel, type Nurse } from '../data/providers'
import { site } from '../data/site'
import type { Service } from '../data/types'
import { inr } from '../lib/format'
import { availabilityText, availableAt, useNearbyNurses } from '../state/nearby'
import { startCheckout, type SlotPick, type VisitDraft } from './draft'
import { useIsMobile } from './media'
import { Sheet } from './Sheet'
import { SlotPicker } from './SlotPicker'
import { ANY, candidatesFor, freeAt, proNoun, serviceMinutes, serviceVisitKind, type Candidate } from './visit'

type SortKey = 'recommended' | 'rating' | 'experience' | 'price'
const SORTS: { key: SortKey; label: string }[] = [
  { key: 'recommended', label: 'Recommended' },
  { key: 'rating', label: 'Top rated' },
  { key: 'experience', label: 'Most experienced' },
  { key: 'price', label: 'Lowest price' },
]

const split = (text: string) =>
  text
    .split(';')
    .map((t) => t.trim().replace(/\.$/, ''))
    .filter(Boolean)

/**
 * A chosen service and the professionals who can take it (like Practo / 1mg):
 * pick one (or "Any available"), pick a time, Continue → checkout.
 * `layout="side"`: the right-hand column next to the services (desktop).
 * `layout="full"`: the whole screen with "Change service" on top (phones).
 */
export function ProsPanel({
  service: s,
  subId,
  onSub,
  layout,
  onClose,
  onChangeService,
}: {
  service: Service
  subId: string | null
  onSub: (id: string) => void
  layout: 'side' | 'full'
  onClose: () => void
  onChangeService?: () => void
}) {
  const mobile = useIsMobile()
  const nearby = useNearbyNurses()
  const cat = categoryById[s.category] ?? categories[0]
  const subs = s.subServices ?? []
  const sub = subs.find((x) => x.id === subId)
  const needSub = subs.length > 0 && !sub
  const companion = isCompanionService(s)
  const catalog = servicePrice(s)
  const noun = proNoun(s)
  const minutes = serviceMinutes(s)
  const candidates: Candidate[] = companion || needSub ? [] : candidatesFor(nearby.list, s, sub)

  const [sort, setSort] = useState<SortKey>('recommended')
  const [nowOnly, setNowOnly] = useState(false)
  const [pickedId, setPicked] = useState<string | null>(null)
  const [time, setTime] = useState<SlotPick | null>(null)

  // Who is on another visit right now (for the "available now" badges).
  const [busyNow, setBusyNow] = useState<Set<string> | null>(null)
  const ids = candidates.map((c) => c.nurse.partnerId).join(',')
  useEffect(() => {
    if (!ids) return
    let live = true
    void freeAt(ids.split(','), new Date(), minutes).then((free) => {
      if (live) setBusyNow(free ? new Set(ids.split(',').filter((id) => !free.has(id))) : null)
    })
    return () => {
      live = false
    }
  }, [ids, minutes])

  const now = new Date()
  const freeNow = (n: Nurse) => availableAt(n, now) && !busyNow?.has(n.partnerId)
  const rated = (n: Nurse) => (n.reviews > 0 && n.rating != null ? n.rating : 0)
  const list = candidates
    .filter((c) => !nowOnly || freeNow(c.nurse))
    .sort((a, b) => {
      if (sort === 'price') return a.price - b.price
      if (sort === 'experience') return b.nurse.experience - a.nurse.experience
      if (sort === 'rating') return rated(b.nurse) - rated(a.nurse) || b.nurse.reviews - a.nurse.reviews
      return Number(freeNow(b.nurse)) - Number(freeNow(a.nurse)) || rated(b.nurse) - rated(a.nurse) || b.nurse.reviews - a.nurse.reviews || b.nurse.experience - a.nurse.experience
    })

  const pickedPro = pickedId && pickedId !== ANY ? candidates.find((c) => c.nurse.id === pickedId) : undefined
  // Their pick can leave the list (e.g. logging in brings another city): nothing is picked then, never "Any available" instead.
  const picked = pickedId === ANY || pickedPro ? pickedId : null

  const choose = (id: string) => {
    if (id !== pickedId) setTime(null)
    setPicked(id === picked && !mobile ? null : id)
  }

  const proceed = () => {
    if (!picked || !time) return
    const c = pickedPro
    const price = c?.price ?? catalog
    if (price == null) return
    const draft: VisitDraft = {
      type: 'visit',
      serviceId: s.id,
      subId: sub?.id,
      offeringId: c?.offeringId,
      partnerId: c?.nurse.partnerId,
      nurseId: c?.nurse.id,
      proName: c ? c.nurse.name : companion ? 'A verified ALLCURO companion' : `Any available ${noun}`,
      proPhoto: c?.nurse.photo,
      proCityKey: c?.nurse.cityKey,
      title: `${s.name}${sub ? ` · ${sub.name}` : ''}`,
      icon: s.icon,
      imageUrl: s.imageUrl,
      price,
      kind: c?.offeringId ? visitKindFrom(c.nurse.kind) : serviceVisitKind(s),
      companion,
      minutes,
      time,
      back: `${window.location.pathname}${window.location.search}`,
    }
    startCheckout(draft, c?.nurse.name)
  }

  const slotFor = (who: string, c?: Candidate) => (
    <SlotPicker key={who} partnerId={c?.nurse.partnerId} pro={c?.nurse} minutes={minutes} value={time} onChange={setTime} />
  )
  const continueBtn = (price: number | null) => (
    <button type="button" className="btn btn-primary btn-lg pp-continue" disabled={!time} onClick={proceed}>
      {time ? (
        <>
          Continue{price != null ? ` · ${inr(price)}` : ''} <ArrowIcon size={16} />
        </>
      ) : (
        'Pick a time to continue'
      )}
    </button>
  )

  // The time picker: inside the picked card on wide screens, a bottom sheet on phones.
  const inline = (who: string, c?: Candidate) =>
    !mobile && picked === who ? (
      <div className="pp-slot">
        {slotFor(who, c)}
        {continueBtn(c?.price ?? catalog)}
      </div>
    ) : null

  return (
    <div className={`pp pp-${layout}`}>
      {layout === 'full' ? (
        <div className="pp-bar">
          <button type="button" className="icon-btn" onClick={onClose} aria-label="Back to services">
            <BackIcon />
          </button>
          <button type="button" className="pp-change" onClick={onChangeService}>
            <span>
              <small>{cat.label}</small>
              <strong>{s.name}</strong>
            </span>
            <span className="pp-change-cta">
              Change <ChevronDownIcon size={14} />
            </span>
          </button>
        </div>
      ) : (
        <button type="button" className="icon-btn pp-close" onClick={onClose} aria-label="Close">
          <CloseIcon size={20} />
        </button>
      )}

      <section className="pp-svc">
        <IconTile name={s.icon} image={s.imageUrl} wash={cat.wash} size="56px" />
        <div className="pp-svc-text">
          {layout === 'side' && <h2>{s.name}</h2>}
          <p className="pp-svc-meta">
            <ClockIcon size={13} /> {s.duration}
            {catalog != null && <strong> · from {inr(catalog)}</strong>}
          </p>
          <p className="pp-svc-desc">{s.description}</p>
          {(s.includes || s.notIncluded) && (
            <details className="pp-details">
              <summary>What’s included</summary>
              <ul className="list-yes">
                {split(s.includes).map((t) => (
                  <li key={t}>
                    <CheckIcon size={14} /> <span>{t}</span>
                  </li>
                ))}
              </ul>
              {split(s.notIncluded).length > 0 && (
                <ul className="list-no">
                  {split(s.notIncluded).map((t) => (
                    <li key={t}>
                      <MinusIcon size={14} /> <span>{t}</span>
                    </li>
                  ))}
                </ul>
              )}
            </details>
          )}
        </div>
      </section>

      {subs.length > 0 && (
        <section className="pp-subs">
          <h3>Choose a speciality</h3>
          <div className="pp-sub-row" role="radiogroup" aria-label="Speciality">
            {subs.map((x) => (
              <button
                key={x.id}
                type="button"
                role="radio"
                aria-checked={x.id === subId}
                className={`chip ${x.id === subId ? 'is-active' : ''}`}
                title={x.detail || undefined}
                onClick={() => {
                  setPicked(null)
                  setTime(null)
                  onSub(x.id)
                }}
              >
                {x.name}
              </button>
            ))}
          </div>
          {sub?.detail && <p className="muted small">{sub.detail}</p>}
        </section>
      )}

      {catalog == null && !candidates.length && !needSub ? (
        <div className="pp-empty">
          <p>Prices for this service aren’t set yet. Our care desk will confirm the price and assign a verified professional.</p>
          <a className="btn btn-primary" href={site.phoneHref}>
            <PhoneIcon size={18} /> Call {site.phoneDisplay}
          </a>
        </div>
      ) : needSub ? (
        <p className="pp-empty muted">Choose a speciality to see the {noun}s near you.</p>
      ) : companion ? (
        <section className="pp-list">
          <div className={`pp-pro pp-any ${picked === ANY ? 'is-on' : ''}`}>
            <div className="pp-pro-main">
              <span className="pp-any-icon" aria-hidden="true">
                <ShieldIcon size={24} />
              </span>
              <span className="pp-pro-text">
                <strong>A verified ALLCURO companion</strong>
                <small>Police-verified · non-clinical support during your hospital visit</small>
              </span>
              <span className="pp-pro-side">
                {catalog != null && <strong>{inr(catalog)}</strong>}
                <button type="button" className="btn btn-primary btn-sm" onClick={() => choose(ANY)}>
                  Book
                </button>
              </span>
            </div>
            {inline(ANY)}
          </div>
        </section>
      ) : (
        <section className="pp-list" aria-label="Professionals">
          <div className="pp-list-head">
            <h3>
              {candidates.length
                ? `${candidates.length} ${candidates.length === 1 ? noun : `${noun}s`} ${nearby.city ? `in ${nearby.city}` : 'near you'}`
                : nearby.loading
                  ? `Finding ${noun}s near you…`
                  : `No ${noun}s ${nearby.city ? `in ${nearby.city}` : 'near you'} yet`}
            </h3>
            {candidates.length > 1 && (
              <div className="chip-row pp-sorts" role="group" aria-label="Sort">
                {SORTS.map((x) => (
                  <button key={x.key} type="button" className={`chip ${sort === x.key ? 'is-active' : ''}`} aria-pressed={sort === x.key} onClick={() => setSort(x.key)}>
                    {x.label}
                  </button>
                ))}
                <button type="button" className={`chip ${nowOnly ? 'is-active' : ''}`} aria-pressed={nowOnly} onClick={() => setNowOnly(!nowOnly)}>
                  Available now
                </button>
              </div>
            )}
          </div>

          {list.map((c) => {
            const n = c.nurse
            const busy = busyNow?.has(n.partnerId)
            const on = picked === n.id
            return (
              <div key={n.id} className={`pp-pro ${on ? 'is-on' : ''}`}>
                <div className="pp-pro-main">
                  <PartnerPhoto src={n.photo} name={n.name} className="pp-pro-photo" size={56} />
                  <span className="pp-pro-text">
                    <strong>
                      {n.name} <ShieldIcon size={14} />
                    </strong>
                    <small>{[n.level || kindLabel[n.kind], n.experience ? `${n.experience} yrs exp` : ''].filter(Boolean).join(' · ')}</small>
                    <Rating value={n.rating} count={n.reviews} />
                    <small className={busy ? 'muted' : 'avail-dot'}>{busy ? 'On a visit now · book for later' : availabilityText(n)}</small>
                    <a className="link-btn pp-profile" href={`/nurses/${n.id}`} target="_blank" rel="noopener">
                      View profile
                    </a>
                  </span>
                  <span className="pp-pro-side">
                    <strong>{inr(c.price)}</strong>
                    <button type="button" className={`btn btn-sm ${on ? 'btn-outline' : 'btn-primary'}`} aria-expanded={on} onClick={() => choose(n.id)}>
                      {on && !mobile ? 'Close' : 'Book'}
                    </button>
                  </span>
                </div>
                {inline(n.id, c)}
              </div>
            )
          })}
          {nowOnly && !list.length && candidates.length > 0 && <p className="pp-empty muted">Nobody is free right now. Turn off “Available now” to book for later.</p>}

          {catalog != null && (
            <div className={`pp-pro pp-any ${picked === ANY ? 'is-on' : ''}`}>
              <div className="pp-pro-main">
                <span className="pp-any-icon" aria-hidden="true">
                  <ShieldIcon size={24} />
                </span>
                <span className="pp-pro-text">
                  <strong>Any available {noun}</strong>
                  <small>Our care desk assigns the best verified match near you</small>
                </span>
                <span className="pp-pro-side">
                  <strong>{inr(catalog)}</strong>
                  <button type="button" className={`btn btn-sm ${picked === ANY ? 'btn-outline' : 'btn-primary'}`} aria-expanded={picked === ANY} onClick={() => choose(ANY)}>
                    {picked === ANY && !mobile ? 'Close' : 'Book'}
                  </button>
                </span>
              </div>
              {inline(ANY)}
            </div>
          )}
        </section>
      )}

      {mobile && picked && (
        <Sheet
          title={pickedPro ? `Book ${pickedPro.nurse.name}` : companion ? 'Book a companion' : `Any available ${noun}`}
          subtitle={`${s.name}${sub ? ` · ${sub.name}` : ''}`}
          onClose={() => setPicked(null)}
          footer={continueBtn(pickedPro?.price ?? catalog)}
        >
          {slotFor(picked, pickedPro)}
        </Sheet>
      )}
    </div>
  )
}
