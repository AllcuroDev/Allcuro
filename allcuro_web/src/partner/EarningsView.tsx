import { Link } from '../components/Link'
import { inr } from '../lib/format'
import { commissionText, EARNING_STATUS, earningTotals, PAYOUT_STATUS, shortDate, useEarnings } from './earnings'
import { PR } from './routes'
import { usePartnerSession } from './session'
import { EmptyState, PBadge, PCard, PIcon, PSectionTitle, StatTile } from './ui'

// The earnings & payouts body shared by the nurse / doctor / physio Earnings
// page and the centre Revenue page (data: ./earnings.ts).

export function EarningsView({ unit }: { unit: 'visit' | 'stay' }) {
  const s = usePartnerSession()
  const partnerId = s.role ? s.partnerIds?.[s.role] : undefined
  const { phase, earnings, payouts, error } = useEarnings(partnerId)
  const totals = earningTotals(earnings)
  const plural = unit === 'visit' ? 'visits' : 'stays'
  const rate = commissionText(earnings, plural)
  const bank = s.bank?.account ? `${s.bank.bankName || 'your bank'} ····${s.bank.account.slice(-4)}` : null

  if (phase === 'offline' || phase === 'none')
    return (
      <PCard>
        <EmptyState
          icon="wallet"
          title="No earnings yet"
          text={
            phase === 'offline'
              ? 'Earnings aren’t available in this build.'
              : `Earnings appear here once your profile is saved and your first ${unit} is completed.`
          }
        />
      </PCard>
    )

  return (
    <>
      <div className="p-note is-info p-earn-note">
        <PIcon name="wallet" size={18} />
        <span>
          {rate ? `ALLCURO keeps ${rate} commission on each completed ${unit}` : `ALLCURO keeps a small commission on each completed ${unit}`}
          {bank ? `; payouts are sent to ${bank}.` : '; payouts are sent to your bank account.'}{' '}
          {!bank && (
            <Link to={PR.bankAccount} className="p-earn-link">
              Add bank account
            </Link>
          )}
        </span>
      </div>

      {error && phase === 'error' && <div className="p-note">Couldn’t load your earnings: {error}</div>}

      <div className="p-stats" aria-busy={phase === 'loading'}>
        <StatTile label="This month" value={inr(totals.thisMonth)} tone="ok" />
        <StatTile label="Pending" value={inr(totals.pending)} hint="Not yet in a payout" tone="warn" />
        <StatTile label="Processing" value={inr(totals.processing)} hint="Payout on its way" />
        <StatTile label="Paid out" value={inr(totals.paid)} />
      </div>
      {totals.onHold > 0 && (
        <div className="p-note">
          <PIcon name="help" size={18} />
          <span>{inr(totals.onHold)} is on hold. The care desk will contact you about it.</span>
        </div>
      )}

      <section className="p-earn-section" aria-labelledby="p-earn-list">
        <PSectionTitle>
          <span id="p-earn-list">Earnings</span>
        </PSectionTitle>
        {phase === 'loading' ? (
          <PCard>
            <p className="p-muted">Loading your earnings…</p>
          </PCard>
        ) : earnings.length === 0 ? (
          <PCard>
            <EmptyState icon="wallet" title="No earnings yet" text={`Each completed ${unit} shows up here with ALLCURO’s commission and what you receive.`} />
          </PCard>
        ) : (
          <ul className="p-list">
            {earnings.map((e) => {
              const st = EARNING_STATUS[e.status] ?? EARNING_STATUS.pending
              return (
                <li key={e.id} className="p-card p-earn-row">
                  <div className="p-earn-main">
                    <strong className="p-earn-title">{e.title || 'Completed ' + unit}</strong>
                    <span className="p-muted p-earn-meta">
                      {e.order_code && <span>{e.order_code}</span>}
                      <span>{shortDate(e.earned_at)}</span>
                    </span>
                    <span className="p-muted p-earn-meta">
                      <span>Gross {inr(e.gross)}</span>
                      <span>
                        Commission {e.commission_percent}% ({inr(e.commission)})
                      </span>
                    </span>
                  </div>
                  <div className="p-earn-side">
                    <strong className="p-earn-amount">{inr(e.amount)}</strong>
                    <PBadge tone={st.tone}>{st.label}</PBadge>
                  </div>
                </li>
              )
            })}
          </ul>
        )}
      </section>

      <section className="p-earn-section" aria-labelledby="p-earn-payouts">
        <PSectionTitle>
          <span id="p-earn-payouts">Payouts</span>
        </PSectionTitle>
        {phase !== 'loading' && payouts.length === 0 ? (
          <PCard>
            <EmptyState icon="bank" title="No payouts yet" text="ALLCURO bundles your pending earnings into a bank transfer. Each one is listed here with its reference." />
          </PCard>
        ) : (
          <ul className="p-list">
            {payouts.map((p) => {
              const st = PAYOUT_STATUS[p.status] ?? PAYOUT_STATUS.processing
              return (
                <li key={p.id} className="p-card p-earn-row">
                  <div className="p-earn-main">
                    <strong className="p-earn-title">
                      {p.earnings_count} {p.earnings_count === 1 ? unit : plural}
                    </strong>
                    <span className="p-muted p-earn-meta">
                      <span>{p.status === 'paid' ? `Paid ${shortDate(p.paid_at)}` : `Created ${shortDate(p.created_at)}`}</span>
                      {p.reference && <span className="p-earn-ref">Ref {p.reference}</span>}
                    </span>
                    {p.note && <span className="p-muted p-earn-meta">{p.note}</span>}
                  </div>
                  <div className="p-earn-side">
                    <strong className="p-earn-amount">{inr(p.amount)}</strong>
                    <PBadge tone={st.tone}>{st.label}</PBadge>
                  </div>
                </li>
              )
            })}
          </ul>
        )}
      </section>
    </>
  )
}
