import { useState } from 'react'
import { toast } from '../../lib/toast'
import { EarningsView } from '../EarningsView'
import { PR } from '../routes'
import { usePartnerSession } from '../session'
import { EmptyState, PBody, PCard, PIcon, PPageHead, PSectionTitle } from '../ui'
import { SOS_PHONE } from './data'
import { currentVisit, isActive, useVisits } from './orders'
import { ProgressBar, SosDialog } from './parts'
import { continueCourse, coursesStore, telUrl } from './state'

// The smaller tool screens from the home grid: earnings, training,
// referral and support (features/nurse/presentation/{earnings,training,referral,support}).
// Earnings come from partner_earnings / partner_payouts (../EarningsView.tsx);
// there is no referrals backend yet, so that page shows an empty state.

// ---------------------------------------------------------------- earnings

export function NurseEarningsPage() {
  return (
    <>
      <PPageHead title="Earnings" subtitle="What you earn per visit and every payout to your bank" back={PR.nurseHome} />
      <PBody narrow>
        <EarningsView unit="visit" />
      </PBody>
    </>
  )
}

// ---------------------------------------------------------------- training

export function NurseTrainingPage() {
  const courses = coursesStore.use()
  const certified = courses.filter((c) => c.progress >= 100).length
  return (
    <>
      <PPageHead title="Training & certification" subtitle="Micro-courses that unlock skill-based pricing tiers" back={PR.nurseHome} />
      <PBody narrow>
        <p className="p-muted pn-small pn-m0">
          {certified} of {courses.length} courses certified
        </p>
        <ul className="p-list">
          {courses.map((c, i) => {
            const done = c.progress >= 100
            return (
              <li key={c.title}>
                <PCard className="pn-stack pn-gap8">
                  <div className="pn-card-head">
                    <strong className="pn-title">{c.title}</strong>
                    {done ? (
                      <span className="p-pill is-ok">
                        Certified <PIcon name="check" size={12} />
                      </span>
                    ) : (
                      <button
                        type="button"
                        className="p-btn p-btn-ghost p-btn-sm"
                        onClick={() => {
                          continueCourse(i)
                          if (c.progress + 25 >= 100) toast(`Certified in ${c.title}!`)
                        }}
                        aria-label={`Continue ${c.title}`}
                      >
                        {c.progress === 0 ? 'Start' : 'Continue'}
                      </button>
                    )}
                  </div>
                  <span className="p-muted pn-small">
                    {c.duration} · {c.progress}% complete
                  </span>
                  <ProgressBar value={c.progress} tone={done ? 'ok' : 'primary'} label={`${c.title} progress`} />
                </PCard>
              </li>
            )
          })}
        </ul>
      </PBody>
    </>
  )
}

// ---------------------------------------------------------------- referral

export function NurseReferralPage() {
  const session = usePartnerSession()
  const noun = session.role === 'clinician' ? 'clinician' : 'nurse'
  const link = `${window.location.origin}${PR.welcome}`
  const message = `Join ALLCURO as a home care partner: ${link}`

  const share = async () => {
    if (navigator.share) {
      try {
        await navigator.share({ title: 'ALLCURO Partner', text: message })
      } catch {
        // Share sheet dismissed.
      }
    } else {
      window.open(`https://wa.me/?text=${encodeURIComponent(message)}`, '_blank', 'noopener')
    }
  }

  return (
    <>
      <PPageHead title={`Refer a ${noun}`} subtitle="Invite colleagues to join ALLCURO" back={PR.nurseHome} />
      <PBody narrow>
        <PCard as="section" className="pn-stack pn-center">
          <span className="p-muted pn-small">Know a {noun} who’d be a good fit? Send them the partner sign-up link.</span>
          <button type="button" className="p-btn p-btn-primary pn-accent-btn" onClick={share}>
            <PIcon name="gift" size={16} /> Share invite
          </button>
        </PCard>
        <section className="pn-stack" aria-labelledby="pn-refs">
          <PSectionTitle>
            <span id="pn-refs">Your referrals</span>
          </PSectionTitle>
          <PCard>
            <EmptyState icon="users" title="No referrals yet" text="Colleagues who join through your invite will be listed here." />
          </PCard>
        </section>
      </PBody>
    </>
  )
}

// ---------------------------------------------------------------- support

export function NurseSupportPage() {
  const [open, setOpen] = useState(false)
  const active = currentVisit(useVisits().orders)
  return (
    <>
      <PPageHead title="Support & SOS" back={PR.nurseHome} />
      <PBody narrow>
        <button type="button" className="pn-sos-big" onClick={() => setOpen(true)} aria-haspopup="dialog">
          <PIcon name="sos" size={22} /> Emergency SOS — Alert ALLCURO Ops
        </button>

        <section className="pn-stack" aria-labelledby="pn-general">
          <PSectionTitle>
            <span id="pn-general">General support</span>
          </PSectionTitle>
          <a className="p-card pn-rowcard pn-tap" href={telUrl(SOS_PHONE)}>
            <span className="pn-primary-text">
              <PIcon name="phone" size={22} />
            </span>
            <strong className="p-row-grow pn-title pn-left">Call the ALLCURO care desk</strong>
            <PIcon name="chevron" size={18} />
          </a>
          <button type="button" className="p-card pn-rowcard pn-tap" onClick={() => toast('Chat with support is coming soon.', 'info')}>
            <span className="pn-primary-text">
              <PIcon name="help" size={22} />
            </span>
            <strong className="p-row-grow pn-title pn-left">Chat with support</strong>
            <PIcon name="chevron" size={18} />
          </button>
          <p className="p-muted pn-small pn-m0">Support hours: Mon–Sat, 8 AM – 10 PM · SOS is answered 24x7</p>
        </section>

        {open && (
          <SosDialog
            text="For genuine emergencies during a visit or on the way. ALLCURO’s 24x7 desk is alerted with your location."
            orderId={active && isActive(active) ? active.id : null}
            onClose={() => setOpen(false)}
          />
        )}
      </PBody>
    </>
  )
}
