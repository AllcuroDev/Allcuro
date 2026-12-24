import { useState } from 'react'
import { EquipmentPhoto } from '../components/EquipmentPhoto'
import { ArrowIcon } from '../components/Icons'
import type { Equipment } from '../data/providers'
import { inr } from '../lib/format'
import { startCheckout, type EquipmentPlan, type SlotPick } from './draft'
import { equipmentRent, PLANS } from './equipment'
import { Sheet } from './Sheet'
import { SlotPicker } from './SlotPicker'

/** Rent an item: the plan and a delivery slot, then Continue → checkout. */
export function RentSheet({ item, onClose }: { item: Equipment; onClose: () => void }) {
  const [plan, setPlan] = useState<EquipmentPlan | ''>('')
  const [time, setTime] = useState<SlotPick | null>(null)
  const p = PLANS.find((x) => x.id === plan)
  const missing = !p ? 'Choose a rental plan' : !time ? 'Pick a delivery slot' : ''

  return (
    <Sheet
      title={`Rent ${item.name}`}
      subtitle="Delivered, set up & sanitised at home"
      onClose={onClose}
      footer={
        <button
          type="button"
          className="btn btn-primary btn-lg pp-continue"
          disabled={!!missing}
          onClick={() => p && time && startCheckout({ type: 'equipment', equipmentId: item.id, plan: p.id, time, back: `/equipment?rent=${item.id}` })}
        >
          {missing || (
            <>
              Continue · {inr(equipmentRent(item, p!.days))} <ArrowIcon size={16} />
            </>
          )}
        </button>
      }
    >
      <div className="pbs-head">
        <span className="co-equip-photo">
          <EquipmentPhoto e={item} />
        </span>
        <span>
          <strong>{item.name}</strong>
          <small className="muted">
            {inr(item.perDay)}/day{item.perMonth > 0 ? ` · ${inr(item.perMonth)}/month` : ''} · Deposit {inr(item.deposit)} (refundable)
          </small>
        </span>
      </div>

      <h3 className="sheet-label">Rental plan</h3>
      <div className="pbs-rates three" role="radiogroup" aria-label="Rental plan">
        {PLANS.map((x) => (
          <button key={x.id} type="button" role="radio" aria-checked={x.id === plan} className={`pbs-rate ${x.id === plan ? 'is-on' : ''}`} onClick={() => setPlan(x.id)}>
            <span>
              <strong>{x.label}</strong>
            </span>
            <span className="pbs-price">{inr(equipmentRent(item, x.days))}</span>
          </button>
        ))}
      </div>

      <h3 className="sheet-label">Delivery slot</h3>
      <SlotPicker mode="delivery" value={time} onChange={setTime} />
    </Sheet>
  )
}
