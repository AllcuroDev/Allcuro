import { EarningsView } from '../EarningsView'
import { PR } from '../routes'
import { PBody, PPageHead } from '../ui'
import './centre.css'

// Revenue (features/centre/presentation/revenue/revenue_screen.dart): what the
// centre earns per completed stay and the payouts ALLCURO sends — from
// partner_earnings / partner_payouts (../earnings.ts).

export function CentreRevenuePage() {
  return (
    <>
      <PPageHead title="Revenue" subtitle="Earnings per completed stay and payouts to your bank" back={PR.centreHome} />
      <PBody narrow>
        <EarningsView unit="stay" />
      </PBody>
    </>
  )
}
