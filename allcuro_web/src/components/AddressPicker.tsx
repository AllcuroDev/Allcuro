import { useEffect, useState } from 'react'
import {
  addAddress,
  addressForm,
  deleteAddress,
  detectAddressForm,
  detectGpsLocation,
  editAddress,
  fullAddress,
  isBookable,
  addressFormError,
  isBlankAddress,
  selectAddress,
  useGpsAddressForm,
  useLocation,
  type AddressForm,
  type AddressTag,
  type UserAddress,
} from '../state/location'
import { CheckIcon, NavigateIcon, PencilIcon, PinIcon, PlusIcon, TrashIcon } from './Icons'
import { Field, Screen, Spinner } from './ui'
import { toast } from '../lib/toast'

// The app's LocationSheet as a full page: pick a saved address, add / edit /
// remove one. Signed in, every change is saved to the account (state/location.ts).
// New addresses start from the detected location (street, locality, city, PIN);
// the customer adds the house / flat number and can correct everything.

const TAGS: { tag: AddressTag; label: string }[] = [
  { tag: 'home', label: 'Home' },
  { tag: 'parents', label: 'Parents' },
  { tag: 'work', label: 'Work' },
  { tag: 'other', label: 'Other' },
]

/** The address fields. Required: house / flat, city, PIN code; street & landmark and locality are optional. */
export function AddressFields({ form, onChange }: { form: AddressForm; onChange: (f: AddressForm) => void }) {
  const [busy, setBusy] = useState(false)
  const [note, setNote] = useState('')
  const fill = async () => {
    setBusy(true)
    setNote('')
    try {
      const gps = await detectAddressForm()
      onChange({ ...gps, houseNo: form.houseNo, tag: form.tag })
      setNote('Filled from your current location — check it and add your flat / house number.')
    } catch (e) {
      setNote(e instanceof Error ? e.message : 'We couldn’t get your location.')
    } finally {
      setBusy(false)
    }
  }
  return (
    <div className="addr-form" role="group" aria-label="Address">
      <Field
        label="Flat / House No / Building *"
        placeholder="e.g. Flat 402, Green Glen Palms"
        value={form.houseNo}
        onChange={(e) => onChange({ ...form, houseNo: e.target.value })}
      />
      <Field
        label="Street & landmark (optional)"
        placeholder="e.g. 12th Main Road, near City Hospital"
        value={form.landmark}
        onChange={(e) => onChange({ ...form, landmark: e.target.value })}
      />
      <Field
        label="Locality (optional)"
        placeholder="e.g. Indiranagar"
        value={form.locality}
        onChange={(e) => onChange({ ...form, locality: e.target.value })}
      />
      <div className="form-row">
        <Field label="City *" placeholder="e.g. Bengaluru" value={form.city} onChange={(e) => onChange({ ...form, city: e.target.value })} />
        <Field
          label="PIN code *"
          inputMode="numeric"
          placeholder="560038"
          value={form.pincode}
          onChange={(e) => onChange({ ...form, pincode: e.target.value.replace(/\D/g, '').slice(0, 6) })}
        />
      </div>
      <button type="button" className="link-btn" onClick={() => void fill()} disabled={busy}>
        {busy ? <Spinner /> : <NavigateIcon size={16} />} Use my current location
      </button>
      {note && <small className="muted">{note}</small>}
      <span className="field-label">Save as</span>
      <div className="chip-row">
        {TAGS.map((t) => (
          <button
            key={t.tag}
            type="button"
            className={`chip ${form.tag === t.tag ? 'is-active' : ''}`}
            aria-pressed={form.tag === t.tag}
            onClick={() => onChange({ ...form, tag: t.tag })}
          >
            {t.label}
          </button>
        ))}
      </div>
    </div>
  )
}

/**
 * Pick / add / edit addresses. `forBooking`: only typed addresses can be
 * chosen (no "current location"), as a visit needs the exact address.
 */
export function AddressPicker({ onClose, forBooking = false }: { onClose: () => void; forBooking?: boolean }) {
  const { current, saved } = useLocation()
  const gpsForm = useGpsAddressForm()
  const list = forBooking ? saved.filter(isBookable) : saved
  // null: list only; 'new': adding; else the id being edited.
  const [editing, setEditing] = useState<string | null>(list.length ? null : 'new')
  const [detecting, setDetecting] = useState(false)
  const [form, setForm] = useState<AddressForm>(gpsForm)
  const [error, setError] = useState('')
  const [gpsError, setGpsError] = useState('')
  // A location detected after the form opened fills it while it is still blank.
  useEffect(() => {
    if (editing === 'new' && !isBlankAddress(gpsForm) && isBlankAddress(form)) setForm(gpsForm) // eslint-disable-line react-hooks/set-state-in-effect
  }, [editing, gpsForm, form])

  const detectHere = async () => {
    setDetecting(true)
    setGpsError('')
    try {
      await detectGpsLocation()
      toast('📍 Showing care near your current location')
      onClose()
    } catch (e) {
      setGpsError(e instanceof Error ? e.message : 'We couldn’t get your location.')
    } finally {
      setDetecting(false)
    }
  }

  const save = () => {
    const err = addressFormError(form)
    if (err) return setError(err)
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

  if (editing !== null)
    return (
      <Screen
        title={editing === 'new' ? 'Add address' : 'Edit address'}
        subtitle="We’ve filled in your current location. Add your flat / house number and check the rest."
        onClose={() => (list.length ? setEditing(null) : onClose())}
      >
        <div className="panel">
          <AddressFields form={form} onChange={setForm} />
          {error && (
            <p className="form-error" role="alert">
              {error}
            </p>
          )}
          <div className="screen-actions">
            <button type="button" className="btn btn-primary btn-lg" onClick={save}>
              {editing === 'new' ? 'Save address' : 'Save changes'}
            </button>
          </div>
        </div>
      </Screen>
    )

  return (
    <Screen title="Select care location" subtitle="Professionals and deliveries are sent to this address." onClose={onClose}>
      <div className="stack">
        {!forBooking && (
          <>
            <button type="button" className="addr-action" onClick={() => void detectHere()} disabled={detecting}>
              <span className="addr-action-icon">{detecting ? <Spinner /> : <NavigateIcon size={18} />}</span>
              <span>
                <strong>{detecting ? 'Detecting your location…' : 'Use current location'}</strong>
                <small>Shows care available near you</small>
              </span>
            </button>
            {gpsError && (
              <p className="form-error" role="alert">
                {gpsError}
              </p>
            )}
          </>
        )}

        <button
          type="button"
          className="addr-action"
          onClick={() => {
            setForm(gpsForm)
            setError('')
            setEditing('new')
          }}
        >
          <span className="addr-action-icon">
            <PlusIcon />
          </span>
          <span>
            <strong>Add new address</strong>
            <small>Home, clinic, hospital or a relative’s house</small>
          </span>
        </button>

        {list.length > 0 && <span className="eyebrow addr-saved-label">SAVED ADDRESSES</span>}
        <ul className="addr-list">
          {list.map((a) => (
            <li key={a.id} className="addr-row">
              <button
                type="button"
                className={`addr-item ${a.id === current.id ? 'is-active' : ''}`}
                aria-pressed={a.id === current.id}
                onClick={() => {
                  selectAddress(a.id)
                  toast(`📍 ${a.title} selected`)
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
              {a.id !== 'gps' && (
                <div className="addr-tools">
                  <button type="button" className="icon-btn" onClick={() => startEdit(a)} aria-label={`Edit ${a.title}`}>
                    <PencilIcon />
                  </button>
                  <button type="button" className="icon-btn" onClick={() => remove(a)} aria-label={`Remove ${a.title}`}>
                    <TrashIcon size={16} />
                  </button>
                </div>
              )}
            </li>
          ))}
        </ul>
      </div>
    </Screen>
  )
}

/**
 * The visit address on a booking form. With a saved address: it, with Change
 * (pick another or add one). First booking: the full address typed in place —
 * the page saves it (addAddress) when the customer books.
 */
export function BookingAddress({
  chosen,
  form,
  onForm,
  label = 'Service address',
}: {
  chosen: UserAddress | null
  form: AddressForm
  onForm: (f: AddressForm) => void
  label?: string
}) {
  const [picking, setPicking] = useState(false)
  const gpsForm = useGpsAddressForm()
  // First booking: start from the detected location as soon as it is known.
  useEffect(() => {
    if (!chosen && !isBlankAddress(gpsForm) && isBlankAddress(form)) onForm(gpsForm)
  }, [chosen, gpsForm, form, onForm])
  if (!chosen)
    return (
      <div className="field">
        <span className="field-label">{label}</span>
        <p className="muted small">
          {isBlankAddress(gpsForm)
            ? 'Add the address for the visit. It’s saved to your account for next time.'
            : 'Filled from your current location — add your flat / house number and check the rest. Saved for next time.'}
        </p>
        <AddressFields form={form} onChange={onForm} />
      </div>
    )
  return (
    <div className="field">
      <span className="field-label">{label}</span>
      <div className="address-box">
        <PinIcon />
        <span>
          <strong>{chosen.title}</strong>
          <small>{fullAddress(chosen)}</small>
        </span>
        <button type="button" className="link-btn" onClick={() => setPicking(true)}>
          Change
        </button>
      </div>
      {picking && <AddressPicker forBooking onClose={() => setPicking(false)} />}
    </div>
  )
}
