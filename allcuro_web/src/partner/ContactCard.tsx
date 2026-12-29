import { useEffect, useState } from 'react'
import { supabase } from '../lib/supabase'
import { toast } from '../lib/toast'
import { PCard, PField, Toggle } from './ui'

// How ALLCURO reaches the partner: the email address (partners.email, saved
// with the page) and WhatsApp updates (profiles.whatsapp_opt_in, saved on tap).
// Families never see either.

export function ContactCard({ email, onEmail }: { email: string; onEmail: (v: string) => void }) {
  const [whatsapp, setWhatsapp] = useState<boolean | null>(null)

  useEffect(() => {
    if (!supabase) return
    const db = supabase
    void (async () => {
      const { data: auth } = await db.auth.getSession()
      const uid = auth.session?.user.id
      if (!uid) return
      const { data } = await db.from('profiles').select('whatsapp_opt_in').eq('id', uid).maybeSingle<{ whatsapp_opt_in: boolean }>()
      if (data) setWhatsapp(data.whatsapp_opt_in)
    })()
  }, [])

  const change = async (on: boolean) => {
    if (!supabase) return
    const before = whatsapp
    setWhatsapp(on)
    const { data: auth } = await supabase.auth.getSession()
    const { error } = await supabase.from('profiles').update({ whatsapp_opt_in: on }).eq('id', auth.session?.user.id ?? '')
    if (error) {
      setWhatsapp(before)
      toast('Could not save. Please try again.', 'danger')
    } else toast(on ? 'WhatsApp updates are on' : 'WhatsApp updates are off')
  }

  return (
    <PCard as="section" className="pp-section">
      <h2 className="pa-h2">How we reach you</h2>
      <PField label="Email address" hint="For visit reports, payouts and account updates. Families don’t see it.">
        <input type="email" autoComplete="email" value={email} onChange={(e) => onEmail(e.target.value)} placeholder="you@example.com" />
      </PField>
      {whatsapp !== null && (
        <div className="pp-toggle">
          <span>Get updates on WhatsApp</span>
          <Toggle checked={whatsapp} onChange={(v) => void change(v)} label="Get updates on WhatsApp" />
        </div>
      )}
    </PCard>
  )
}
