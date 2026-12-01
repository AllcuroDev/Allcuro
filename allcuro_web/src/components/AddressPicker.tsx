import { useState } from 'react'
import {
  addAddress,
  addressForm,
  deleteAddress,
  detectGpsLocation,
  editAddress,
  fullAddress,
  selectAddress,
  useLocation,
  type AddressForm,
  type AddressTag,
  type UserAddress,
} from '../state/location'
import { CheckIcon, NavigateIcon, PencilIcon, PinIcon, PlusIcon, TrashIcon } from './Icons'
import { Field, Modal, Spinner } from './ui'
import { toast } from '../lib/toast'

// The app's LocationSheet: pick a saved address, use GPS, or add / edit / remove one.
// Signed in, every change is saved to the account (state/location.ts).

const TAGS: { tag: AddressTag; label: string }[] = [
  { tag: 'home', label: 'Home' },
  { tag: 'parents', label: 'Parents' },
  { tag: 'work', label: 'Work' },
  { tag: 'other', label: 'Other' },
]

const EMPTY: AddressForm = { houseNo: '', landmark: '', locality: '', tag: 'home' }

export function AddressPicker({ onClose }: { onClose: () => void }) {
  const { current, saved } = useLocation()
  // null: list only; 'new': adding; else the id being edited.
  const [editing, setEditing] = useState<string | null>(null)
  const adding = editing !== null
  const [detecting, setDetecting] = useState(false)
  const [form, setForm] = useState<AddressForm>(EMPTY)
  const [error, setError] = useState('')
  const [gpsError, setGpsError] = useState('')

  const useGps = async () => {
    setDetecting(true)
    setGpsError('')
    try {
      await detectGpsLocation()
      toast('📍 Location updated to your current position')
      onClose()
    } catch (e) {
      setGpsError(e instanceof Error ? e.message : 'We couldn’t get your location.')
    } finally {
      setDetecting(false)
    }
  }

  const save = () => {
    if (!form.houseNo.trim()) {
      setError('Please enter flat / house number')
      return
    }
    if (editing && editing !== 'new') {
      editAddress(editing, form)
      toast('📍 Address updated')
      setEditing(null)
      return
    }
    addAddress(form)
    toast('📍 Address saved and selected')
    onClose()
  }

  const startAdd = () => {
    setForm(EMPTY)
    setError('')
    setEditing('new')
  }

  const startEdit = (a: UserAddress) => {
    setForm(addressForm(a))
    setError('')
    setEditing(a.id)
  }

  const remove = (a: UserAddress) => {
    if (!window.confirm(`Remove “${a.title}” (${fullAddress(a)}) from your saved addresses?`)) return
    deleteAddress(a.id)
    if (editing === a.id) setEditing(null)
    toast('Address removed', 'info')
  }

  return (
    <Modal onClose={onClose} labelledBy="addr-title">
      <h2 id="addr-title" className="login-title">
        Select care location
      </h2>
      <p className="login-sub">Nurses and deliveries are sent to this address.</p>

      <button type="button" className="addr-action" onClick={useGps} disabled={detecting}>
        <span className="addr-action-icon">{detecting ? <Spinner /> : <NavigateIcon size={18} />}</span>
        <span>
          <strong>{detecting ? 'Detecting your location…' : 'Use current location'}</strong>
          <small>Fastest nurse dispatch in your area</small>
        </span>
      </button>
      {gpsError && (
        <p className="form-error" role="alert">
          {gpsError}
        </p>
      )}

      {!adding ? (
        <button type="button" className="addr-action" onClick={startAdd}>
          <span className="addr-action-icon">
            <PlusIcon />
          </span>
          <span>
            <strong>Add new address</strong>
            <small>Home, clinic, hospital or a relative’s house</small>
          </span>
        </button>
      ) : (
        <div className="addr-form" role="group" aria-label={editing === 'new' ? 'New address' : 'Edit address'}>
          {editing !== 'new' && <strong className="addr-form-title">Edit address</strong>}
          <Field
            label="Flat / House No / Building"
            value={form.houseNo}
            onChange={(e) => setForm({ ...form, houseNo: e.target.value })}
            autoFocus
          />
          <Field label="Street / Landmark" value={form.landmark} onChange={(e) => setForm({ ...form, landmark: e.target.value })} />
          <Field
            label="Area & City"
            placeholder="Indiranagar, Bengaluru"
            value={form.locality}
            onChange={(e) => setForm({ ...form, locality: e.target.value })}
          />
          <span className="field-label">Save as</span>
          <div className="chip-row">
            {TAGS.map((t) => (
              <button
                key={t.tag}
                type="button"
                className={`chip ${form.tag === t.tag ? 'is-active' : ''}`}
                aria-pressed={form.tag === t.tag}
                onClick={() => setForm({ ...form, tag: t.tag })}
              >
                {t.label}
              </button>
            ))}
          </div>
          {error && <p className="form-error">{error}</p>}
          <div className="row-actions">
            <button type="button" className="btn btn-outline" onClick={() => setEditing(null)}>
              Cancel
            </button>
            <button type="button" className="btn btn-primary" onClick={save}>
              {editing === 'new' ? 'Save address' : 'Save changes'}
            </button>
          </div>
        </div>
      )}

      <span className="eyebrow addr-saved-label">SAVED ADDRESSES</span>
      <ul className="addr-list">
        {saved.map((a) => (
          <li key={a.id} className="addr-row">
            <button
              type="button"
              className={`addr-item ${a.id === current.id ? 'is-active' : ''}`}
              aria-pressed={a.id === current.id}
              onClick={() => {
                selectAddress(a.id)
                toast(`📍 Location changed to ${a.title}`)
                onClose()
              }}
            >
              <PinIcon />
              <span>
                <strong>{a.title}</strong>
                <small>{fullAddress(a)}</small>
              </span>
              {a.id === current.id && <CheckIcon />}
            </button>
            <div className="addr-tools">
              <button type="button" className="icon-btn" onClick={() => startEdit(a)} aria-label={`Edit ${a.title}`}>
                <PencilIcon />
              </button>
              <button type="button" className="icon-btn" onClick={() => remove(a)} aria-label={`Remove ${a.title}`}>
                <TrashIcon size={16} />
              </button>
            </div>
          </li>
        ))}
      </ul>
    </Modal>
  )
}
