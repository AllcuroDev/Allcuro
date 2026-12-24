import { useState } from 'react'
import { ArrowIcon } from '../components/Icons'
import { PartnerPhoto } from '../components/ui'
import { visitKindFrom, visitMinutes } from '../data/booking'
import { kindLabel, type Nurse } from '../data/providers'
import { inr, ratingText } from '../lib/format'
import { getServices } from '../state/catalog'
import { startCheckout, type SlotPick } from './draft'
import { Sheet } from './Sheet'
import { SlotPicker } from './SlotPicker'

/**
 * Book a professional from their card or profile: one of their rates (and a
 * speciality, for doctors), a time, then Continue → checkout.
 */
export function ProBookSheet({ nurse, serviceId, onClose }: { nurse: Nurse; serviceId?: string; onClose: () => void }) {
  const rates = nurse.shifts
  const [rateIdx, setRateIdx] = useState(() => {
    const i = rates.findIndex((r) => r.serviceId && r.serviceId === serviceId)
    return i >= 0 ? i : rates.length === 1 ? 0 : -1
  })
  const rate = rateIdx >= 0 ? rates[rateIdx] : undefined
  const service = rate?.serviceId ? getServices().find((s) => s.id === rate.serviceId) : undefined
  // Specialities this professional takes under the service (none ticked = all).
  const subs = (service?.subServices ?? []).filter((x) => !rate?.subServiceIds?.length || rate.subServiceIds.includes(x.id))
  const [subId, setSubId] = useState('')
  const sub = subs.find((x) => x.id === subId)
  const [time, setTime] = useState<SlotPick | null>(null)
  const minutes = visitMinutes(rate?.unit ?? '', service?.duration ?? '', rate?.label ?? '')

  const missing = !rate ? 'Choose a service' : subs.length && !sub ? 'Choose a speciality' : !time ? 'Pick a time' : ''

  const proceed = () => {
    if (!rate || !time || missing) return
    const title = `${service?.name ?? rate.label}${sub ? ` · ${sub.name}` : ''}`
    startCheckout(
      {
        type: 'visit',
        serviceId: service?.id,
        subId: sub?.id,
        offeringId: rate.offeringId,
        partnerId: nurse.partnerId,
        nurseId: nurse.id,
        proName: nurse.name,
        proPhoto: nurse.photo,
        proCityKey: nurse.cityKey,
        title,
        icon: service?.icon,
        imageUrl: service?.imageUrl,
        price: rate.price,
        kind: visitKindFrom(nurse.kind),
        minutes,
        time,
        back: `${window.location.pathname}${window.location.search}`,
      },
      nurse.name,
    )
  }

  return (
    <Sheet
      title={`Book ${nurse.name}`}
      subtitle={[nurse.level || kindLabel[nurse.kind], nurse.experience ? `${nurse.experience} yrs exp` : '', ratingText(nurse.rating, nurse.reviews)].filter(Boolean).join(' · ')}
      onClose={onClose}
      footer={
        <button type="button" className="btn btn-primary btn-lg pp-continue" disabled={!!missing} onClick={proceed}>
          {missing || (
            <>
              Continue · {inr(rate!.price)} <ArrowIcon size={16} />
            </>
          )}
        </button>
      }
    >
      <div className="pbs-head">
        <PartnerPhoto src={nurse.photo} name={nurse.name} className="pp-pro-photo" size={48} />
        <strong>{nurse.name}</strong>
      </div>

      {rates.length > 1 && (
        <>
          <h3 className="sheet-label">Service</h3>
          <div className="pbs-rates" role="radiogroup" aria-label="Service">
            {rates.map((r, i) => (
              <button
                key={`${r.offeringId}-${i}`}
                type="button"
                role="radio"
                aria-checked={rateIdx === i}
                className={`pbs-rate ${rateIdx === i ? 'is-on' : ''}`}
                onClick={() => {
                  setRateIdx(i)
                  setSubId('')
                }}
              >
                <span>
                  <strong>{r.label}</strong>
                  <small>{r.unit}</small>
                </span>
                <span className="pbs-price">
                  {r.mrp > r.price && <s className="muted">{inr(r.mrp)}</s>} {inr(r.price)}
                </span>
              </button>
            ))}
          </div>
        </>
      )}

      {subs.length > 0 && (
        <>
          <h3 className="sheet-label">Speciality</h3>
          <div className="pp-sub-row" role="radiogroup" aria-label="Speciality">
            {subs.map((x) => (
              <button key={x.id} type="button" role="radio" aria-checked={x.id === subId} className={`chip ${x.id === subId ? 'is-active' : ''}`} onClick={() => setSubId(x.id)}>
                {x.name}
              </button>
            ))}
          </div>
        </>
      )}

      {rate && (
        <>
          <h3 className="sheet-label">When should {nurse.name.split(' ')[0]} come?</h3>
          <SlotPicker key={rate.offeringId} partnerId={nurse.partnerId} pro={nurse} minutes={minutes} value={time} onChange={setTime} />
        </>
      )}
    </Sheet>
  )
}
