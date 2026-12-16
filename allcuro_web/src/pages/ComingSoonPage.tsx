import type { ReactNode } from 'react'
import { BuildingIcon, PhoneIcon, PillIcon } from '../components/Icons'
import { Link } from '../components/Link'
import { site } from '../data/site'

function ComingSoon({ icon, title, children }: { icon: ReactNode; title: string; children: ReactNode }) {
  return (
    <section className="container">
      <div className="soon">
        <span className="soon-icon" aria-hidden="true">
          {icon}
        </span>
        <span className="soon-tag">Coming soon</span>
        <h1>{title}</h1>
        <p>{children}</p>
        <div className="soon-actions">
          <a className="btn btn-primary" href={site.phoneHref}>
            <PhoneIcon size={16} /> Call {site.phoneDisplay}
          </a>
          <Link to="/" className="btn btn-outline">
            Back to home
          </Link>
        </div>
      </div>
    </section>
  )
}

/** Medicine ordering isn't live yet; every /medicines link lands here. */
export function MedicinesComingSoonPage() {
  return (
    <ComingSoon icon={<PillIcon size={40} />} title="Order medicines">
      Medicine delivery to your door is on its way. Soon you'll be able to search medicines or upload a prescription
      right here. Until then, our care team is happy to help.
    </ComingSoon>
  )
}

/** Care centre booking isn't live yet; every /centres link lands here. */
export function CentresComingSoonPage() {
  return (
    <ComingSoon icon={<BuildingIcon size={40} />} title="Care centres">
      Booking ICU step-down, rehab and senior-living centres is on its way. Until then, our care team can help you find
      the right centre — or book a nurse, doctor or physiotherapist at home.
    </ComingSoon>
  )
}
