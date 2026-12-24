import { useState } from 'react'
import { CheckIcon, ShieldIcon } from '../components/Icons'
import { NearbyEmpty } from '../components/Nearby'
import { NurseCard } from '../components/NurseCard'
import { ProBookSheet } from '../booking/ProBookSheet'
import { ActionBar, PageHead, PageLoading, PartnerPhoto, Rating } from '../components/ui'
import { kindLabel, lowestPrice, nurseById, nurseFilters, type Nurse } from '../data/providers'
import { site } from '../data/site'
import { inr } from '../lib/format'
import { navigate, useQuery } from '../router'
import { availabilityText, listable, useNearbyNurses, monthLabel, usePartnerReviews, windowLabel } from '../state/nearby'
import { NotFound } from './CategoryPage'

const matches = (n: Nurse, words: string[]) =>
  words.length === 0 ||
  words.some((w) => (w.startsWith('kind:') ? n.kind === w.slice(5) : n.level.includes(w) || n.tags.some((t) => t.includes(w))))

/** Verified nurses with specialty filters (the app's NursesListScreen). */
export function NursesPage() {
  const initial = useQuery('specialty')
  const [filter, setFilter] = useState(nurseFilters.find((f) => f.label === initial)?.label ?? nurseFilters[0].label)
  const active = nurseFilters.find((f) => f.label === filter)!
  // Only professionals in the customer's city who are taking visits.
  const nearby = useNearbyNurses()
  const list = nearby.list.filter((n) => matches(n, active.match))
  const isFiltered = active.match.length > 0
  if (nearby.loading) return <PageLoading />

  return (
    <div className="container page">
      <PageHead
        back="/"
        title={isFiltered ? filter : 'Nurses, Doctors & Caregivers'}
        subtitle={nearby.city ? `Verified ALLCURO professionals in ${nearby.city}` : 'Every professional here is verified and approved by ALLCURO'}
      />
      <div className="chip-row filter-row" role="group" aria-label="Filter by specialty">
        {nurseFilters.map((f) => (
          <button
            key={f.label}
            type="button"
            className={`chip ${f.label === filter ? 'is-active' : ''}`}
            aria-pressed={f.label === filter}
            onClick={() => setFilter(f.label)}
          >
            {f.label}
          </button>
        ))}
      </div>
      {list.length ? (
        <div className="card-grid">
          {list.map((n) => (
            <NurseCard key={n.id} nurse={n} />
          ))}
        </div>
      ) : nearby.list.length ? (
        <div className="empty">
          <p>No professionals under “{filter}” in {nearby.city} yet.</p>
          <button type="button" className="btn btn-outline" onClick={() => setFilter(nurseFilters[0].label)}>
            View everyone
          </button>
        </div>
      ) : (
        <NearbyEmpty city={nearby.city} onBook={() => navigate('/services/nursing')} />
      )}
    </div>
  )
}

const CHECKS = ['Police verified', 'Medically fit', 'Reference checked']

/**
 * A professional's public profile: name, photo, qualification, experience,
 * specialisations, availability and reviews. Never any contact details.
 */
export function NursePage({ id }: { id: string }) {
  const nurse = nurseById(id)
  const reviews = usePartnerReviews(id)
  const [booking, setBooking] = useState(false)
  if (!nurse) return <NotFound />
  const from = lowestPrice(nurse)
  const bookable = listable(nurse)
  const upcoming = nurse.windows.filter((w) => w.end > new Date()).slice(0, 6)

  // Their rates and a time in a sheet, then Continue → checkout.
  const book = () => setBooking(true)

  return (
    <>
      <div className="container page">
        <PageHead back="/nurses" title={nurse.name} subtitle={kindLabel[nurse.kind]} />
        <div className="detail-grid">
          <section className="panel profile-hero">
            <PartnerPhoto src={nurse.photo} name={nurse.name} className="profile-photo" size={120} />
            <div>
              <h2>
                {nurse.name} <ShieldIcon size={18} />
              </h2>
              <p className="muted">
                {[nurse.level || kindLabel[nurse.kind], nurse.experience ? `${nurse.experience} yrs experience` : '']
                  .filter(Boolean)
                  .join(' · ')}
              </p>
              <Rating value={nurse.rating} count={nurse.reviews} />
              <p className={`avail-line ${bookable ? '' : 'is-off'}`}>{availabilityText(nurse)}</p>
              <ul className="check-row">
                {CHECKS.map((c) => (
                  <li key={c}>
                    <CheckIcon size={15} /> {c}
                  </li>
                ))}
              </ul>
            </div>
          </section>

          <div className="stack">
            {nurse.tags.length > 0 && (
              <section className="panel">
                <h3 className="panel-title">Specialisations</h3>
                <div className="tag-row">
                  {nurse.tags.map((t) => (
                    <span key={t} className="tag">
                      {t}
                    </span>
                  ))}
                </div>
              </section>
            )}

            {nurse.isFreelance && (
              <section className="panel">
                <h3 className="panel-title">Free to visit</h3>
                {upcoming.length ? (
                  <ul className="shift-list">
                    {upcoming.map((w) => (
                      <li key={w.start.toISOString()}>
                        <span>{windowLabel(w)}</span>
                      </li>
                    ))}
                  </ul>
                ) : (
                  <p className="muted">No free times set yet.</p>
                )}
              </section>
            )}

            <section className="panel">
              <h3 className="panel-title">Services & rates</h3>
              {nurse.shifts.length ? (
                <ul className="shift-list">
                  {nurse.shifts.map((s, i) => (
                    <li key={`${s.label}-${i}`}>
                      <span>
                        {s.label} <small className="muted">· {s.unit}</small>
                      </span>
                      <strong>
                        {s.mrp > s.price && <s className="muted">{inr(s.mrp)}</s>} {inr(s.price)}
                      </strong>
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="muted">Rates are being set up. Call {site.phoneDisplay} to book.</p>
              )}
            </section>

            <section className="panel">
              <h3 className="panel-title">Reviews</h3>
              {reviews === null ? (
                <p className="muted">Loading reviews…</p>
              ) : reviews.length ? (
                <ul className="review-list">
                  {reviews.map((r, i) => (
                    <li key={i}>
                      <Rating value={r.rating} />
                      {r.review && <p>{r.review}</p>}
                      {r.month && <small className="muted">{monthLabel(r.month)}</small>}
                    </li>
                  ))}
                </ul>
              ) : (
                <p className="muted">No reviews yet.</p>
              )}
            </section>
          </div>
        </div>
      </div>
      {from != null && bookable ? (
        <ActionBar label="From" amount={inr(from)}>
          <button type="button" className="btn btn-primary btn-lg" onClick={book}>
            Book {nurse.name.split(' ')[0]}
          </button>
        </ActionBar>
      ) : (
        <ActionBar label="Pricing" amount={from != null ? `from ${inr(from)}` : 'On request'}>
          <a href={site.phoneHref} className="btn btn-primary btn-lg">
            Call ALLCURO
          </a>
        </ActionBar>
      )}
      {booking && <ProBookSheet nurse={nurse} onClose={() => setBooking(false)} />}
    </>
  )
}
