import type { Equipment } from '../data/providers'
import { BoxIcon } from './Icons'

export function EquipmentPhoto({ e }: { e: Equipment }) {
  if (e.photo) return <img src={e.photo} alt="" loading="lazy" />
  return (
    <span className="place-photo-empty" aria-hidden="true">
      <BoxIcon size={40} />
    </span>
  )
}
