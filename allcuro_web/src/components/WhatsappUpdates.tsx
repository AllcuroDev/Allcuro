import { useState } from 'react'
import { persistedStore } from '../lib/store'
import { toast } from '../lib/toast'
import { setWhatsappUpdates, useAuth } from '../state/auth'

// "Get updates on WhatsApp": the person's own choice (profiles.whatsapp_opt_in).
// Nothing goes out on WhatsApp without it; replying STOP there turns it off too.

const prompt = persistedStore<{ dismissed: boolean }>('whatsapp-prompt', { dismissed: false })

function useSave() {
  const [busy, setBusy] = useState(false)
  const save = async (on: boolean) => {
    setBusy(true)
    try {
      await setWhatsappUpdates(on)
      toast(on ? 'WhatsApp updates are on' : 'WhatsApp updates are off')
    } catch (e) {
      toast(e instanceof Error ? e.message : 'Could not save. Please try again.', 'danger')
    }
    setBusy(false)
  }
  return { busy, save }
}

/** Row in the profile's "Account & preferences" list. */
export function WhatsappRow() {
  const { profile } = useAuth()
  const { busy, save } = useSave()
  const on = profile?.whatsapp === true
  return (
    <button type="button" className="menu-row" role="switch" aria-checked={on} disabled={busy} onClick={() => void save(!on)}>
      <strong>Get updates on WhatsApp</strong>
      <span>{on ? 'On · tap to turn off' : 'Off · tap to turn on'}</span>
    </button>
  )
}

/** One-time ask on My Bookings, until they answer. */
export function WhatsappPrompt() {
  const { profile } = useAuth()
  const { dismissed } = prompt.use()
  const { busy, save } = useSave()
  if (dismissed || profile?.whatsapp !== false) return null
  return (
    <section className="panel whatsapp-prompt" aria-label="WhatsApp updates">
      <div>
        <strong>Get booking updates on WhatsApp?</strong>
        <p className="muted small">Sent to your login number. You can turn it off any time in your profile.</p>
      </div>
      <div className="row-actions">
        <button type="button" className="btn btn-primary btn-sm" disabled={busy} onClick={() => void save(true)}>
          Turn on
        </button>
        <button type="button" className="btn btn-outline btn-sm" onClick={() => prompt.set({ dismissed: true })}>
          Not now
        </button>
      </div>
    </section>
  )
}
