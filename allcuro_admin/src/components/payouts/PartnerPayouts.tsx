import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { CheckCircle2, Copy, Percent, Save, Search, Send, Wallet, X, XCircle } from 'lucide-react';
import { supabase, type PartnerKind } from '../../lib/supabase';
import { KIND_LABEL } from '../../lib/partners';
import { channelName, copyText, debounce, fmtDateTime, inr } from '../../lib/orders';
import {
  EARNING_LABEL,
  PAYOUT_LABEL,
  asBank,
  earningTone,
  loadCommissionPercent,
  payoutTone,
  type EarningRecord,
  type EarningStatus,
  type PayoutRecord,
} from '../../lib/features';
import { EmptyState } from '../EmptyState';

// Partner earnings & payouts (public.partner_earnings / partner_payouts).
// Earnings are written by the database when a paid order completes; the admin
// bundles a partner's pending earnings into a payout (admin_create_payout),
// makes the bank transfer outside the panel, then marks it paid with the UTR
// or failed (admin_settle_payout → earnings go back to pending).

type PartnerLite = {
  id: string;
  display_name: string;
  kind: PartnerKind;
  city: string;
  phone: string;
  bank: Record<string, unknown> | null;
  commission_percent: number | null;
};

type Totals = { pending: number; pendingN: number; processing: number; paid: number; commission: number };

const zero = (): Totals => ({ pending: 0, pendingN: 0, processing: 0, paid: 0, commission: 0 });

export const PartnerPayouts: React.FC<{ onOpenOrder: (id: string) => void }> = ({ onOpenOrder }) => {
  const [earnings, setEarnings] = useState<EarningRecord[] | null>(null);
  const [payouts, setPayouts] = useState<PayoutRecord[] | null>(null);
  const [partners, setPartners] = useState<Record<string, PartnerLite>>({});
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const [commission, setCommission] = useState('');
  const [savingCommission, setSavingCommission] = useState(false);

  const [creating, setCreating] = useState<string | null>(null);
  const [settling, setSettling] = useState<{ payout: PayoutRecord; status: 'paid' | 'failed' } | null>(null);

  const [eStatus, setEStatus] = useState<EarningStatus | ''>('');
  const [ePartner, setEPartner] = useState('');
  const [eQuery, setEQuery] = useState('');

  const load = useCallback(async () => {
    const [e, p] = await Promise.all([
      supabase.from('partner_earnings').select('*').order('earned_at', { ascending: false }).limit(5000),
      supabase.from('partner_payouts').select('*').order('created_at', { ascending: false }).limit(2000),
    ]);
    const err = e.error?.message ?? p.error?.message ?? null;
    setError(err ? `${err} — run supabase/features.sql if the earnings tables don’t exist yet.` : null);
    const es = (e.data as EarningRecord[]) ?? [];
    const ps = (p.data as PayoutRecord[]) ?? [];
    const ids = [...new Set([...es.map((x) => x.partner_id), ...ps.map((x) => x.partner_id)])].filter((x): x is string => !!x);
    if (ids.length) {
      const { data } = await supabase
        .from('partners')
        .select('id, display_name, kind, city, phone, bank, commission_percent')
        .in('id', ids);
      setPartners(Object.fromEntries(((data as PartnerLite[]) ?? []).map((x) => [x.id, x])));
    }
    setEarnings(es);
    setPayouts(ps);
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
    void loadCommissionPercent().then((v) => setCommission(String(v)));
    const reload = debounce(() => void load());
    const ch = supabase
      .channel(channelName('admin-payouts'))
      .on('postgres_changes', { event: '*', schema: 'public', table: 'partner_earnings' }, reload)
      .on('postgres_changes', { event: '*', schema: 'public', table: 'partner_payouts' }, reload)
      .subscribe();
    return () => {
      reload.cancel();
      void supabase.removeChannel(ch);
    };
  }, [load]);

  const saveCommission = async () => {
    const v = Number(commission);
    if (commission.trim() === '' || !Number.isFinite(v) || v < 0 || v > 100) return setError('Commission must be between 0 and 100.');
    setSavingCommission(true);
    setError(null);
    const { error: err } = await supabase.from('site_settings').upsert({ key: 'payouts', value: { commissionPercent: v } });
    setSavingCommission(false);
    if (err) return setError(err.message);
    setNotice(`Default commission set to ${v}% — applies to bookings completed from now on.`);
  };

  const { byPartner, totals } = useMemo(() => {
    const byPartner: Record<string, Totals> = {};
    const totals = zero();
    for (const e of earnings ?? []) {
      const t = (byPartner[e.partner_id ?? ''] ??= zero());
      const amt = Number(e.amount);
      for (const x of [t, totals]) {
        x.commission += Number(e.commission);
        if (e.status === 'pending') {
          x.pending += amt;
          x.pendingN += 1;
        } else if (e.status === 'processing') x.processing += amt;
        else if (e.status === 'paid') x.paid += amt;
      }
    }
    return { byPartner, totals };
  }, [earnings]);

  const partnerRows = Object.entries(byPartner).sort((a, b) => b[1].pending - a[1].pending || b[1].processing - a[1].processing);
  const name = (id: string | null) => (id ? partners[id]?.display_name || 'Partner' : 'Deleted partner');

  const q = eQuery.trim().toLowerCase();
  const visibleEarnings = (earnings ?? []).filter(
    (e) =>
      (!eStatus || e.status === eStatus) &&
      (!ePartner || e.partner_id === ePartner) &&
      (!q || `${e.order_code} ${e.title} ${name(e.partner_id)}`.toLowerCase().includes(q)),
  );

  const loading = earnings === null || payouts === null;

  return (
    <div className="partner-payouts">
      <div className="view-header-row payouts-section-head">
        <div>
          <h2 className="section-title">Partner earnings &amp; payouts</h2>
          <p className="view-subtitle">
            Each completed, paid booking earns its partner the service value minus ALLCURO commission. Bundle pending earnings into
            a payout, transfer to the partner’s bank, then mark it paid with the UTR.
          </p>
        </div>
      </div>

      {error && <div className="catalog-notice is-error">{error}</div>}
      {notice && <div className="catalog-notice order-ok">{notice}</div>}

      <div className="payouts-metric-cards-grid">
        <div className={`payout-metric-card ${totals.pending ? 'overview-metric is-attention' : ''}`}>
          <span className="payout-metric-label">Owed to partners</span>
          <div className="payout-metric-val">{loading ? '—' : inr(totals.pending)}</div>
          <span className="payout-metric-sub">{loading ? '—' : `${totals.pendingN} pending earning${totals.pendingN === 1 ? '' : 's'}`}</span>
        </div>
        <div className="payout-metric-card">
          <span className="payout-metric-label">Payouts processing</span>
          <div className="payout-metric-val">{loading ? '—' : inr(totals.processing)}</div>
          <span className="payout-metric-sub">
            {loading ? '—' : `${payouts.filter((p) => p.status === 'processing').length} transfer(s) to confirm`}
          </span>
        </div>
        <div className="payout-metric-card highlight-green">
          <span className="payout-metric-label">Paid out</span>
          <div className="payout-metric-val">{loading ? '—' : inr(totals.paid)}</div>
          <span className="payout-metric-sub">All time</span>
        </div>
        <div className="payout-metric-card">
          <span className="payout-metric-label">ALLCURO commission</span>
          <div className="payout-metric-val">{loading ? '—' : inr(totals.commission)}</div>
          <span className="payout-metric-sub">On {earnings?.length ?? 0} completed booking(s)</span>
        </div>
      </div>

      <div className="payouts-table-box content-section">
        <div className="commission-row">
          <div>
            <h3>
              <Percent size={14} /> Default commission
            </h3>
            <p className="date-sub">
              Kept by ALLCURO from each completed booking’s service value. Override it per partner under Partners &amp; Approvals
              → Prices &amp; commission.
            </p>
          </div>
          <div className="commission-input">
            <input
              type="number"
              min={0}
              max={100}
              step="0.5"
              value={commission}
              onChange={(e) => setCommission(e.target.value)}
              aria-label="Default commission percent"
            />
            <span>%</span>
            <button className="btn-sm-primary" disabled={savingCommission} onClick={() => void saveCommission()}>
              <Save size={13} /> {savingCommission ? 'Saving…' : 'Save'}
            </button>
          </div>
        </div>
      </div>

      {!loading && earnings.length === 0 && payouts.length === 0 ? (
        <EmptyState icon={Wallet} title="No partner earnings yet">
          Earnings appear here automatically when a paid home visit or centre stay is marked completed.
        </EmptyState>
      ) : (
        <>
          <div className="payouts-table-box">
            <div className="box-header-row">
              <span className="box-title">By partner</span>
            </div>
            {loading ? (
              <div className="catalog-empty">Loading earnings…</div>
            ) : (
              <div className="table-scroll">
                <table className="custom-data-table">
                  <thead>
                    <tr>
                      <th>Partner</th>
                      <th>Commission</th>
                      <th>Pending</th>
                      <th>Processing</th>
                      <th>Paid</th>
                      <th>Bank</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {partnerRows.map(([id, t]) => {
                      const p = partners[id];
                      const bank = asBank(p?.bank);
                      return (
                        <tr key={id}>
                          <td>
                            <div className="partner-name-bold">{name(id || null)}</div>
                            <div className="date-sub">{[p ? KIND_LABEL[p.kind] : null, p?.city].filter(Boolean).join(' · ')}</div>
                          </td>
                          <td>{p?.commission_percent != null ? `${p.commission_percent}% (own)` : `${commission || '—'}% (default)`}</td>
                          <td className="txn-id-bold">
                            {inr(t.pending)}
                            <div className="date-sub">{t.pendingN} earning(s)</div>
                          </td>
                          <td>{inr(t.processing)}</td>
                          <td>{inr(t.paid)}</td>
                          <td>{bank ? <span className="order-badge tone-green">On file</span> : <span className="order-badge tone-red">Missing</span>}</td>
                          <td>
                            <button className="btn-sm-primary" disabled={t.pendingN === 0 || !id} onClick={() => setCreating(id)}>
                              <Send size={13} /> Create payout
                            </button>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <div className="payouts-table-box">
            <div className="box-header-row">
              <span className="box-title">Payouts history</span>
            </div>
            {!payouts || payouts.length === 0 ? (
              <div className="catalog-empty">No payouts created yet.</div>
            ) : (
              <div className="table-scroll">
                <table className="custom-data-table">
                  <thead>
                    <tr>
                      <th>Created</th>
                      <th>Partner</th>
                      <th>Amount</th>
                      <th>Earnings period</th>
                      <th>UTR / reference</th>
                      <th>Status</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {payouts.map((po) => (
                      <tr key={po.id}>
                        <td className="date-sub nowrap">{fmtDateTime(po.created_at)}</td>
                        <td>
                          <div className="partner-name-bold">{name(po.partner_id)}</div>
                          {po.note && <div className="date-sub">{po.note}</div>}
                        </td>
                        <td className="txn-id-bold">
                          {inr(po.amount)}
                          <div className="date-sub">{po.earnings_count} earning(s)</div>
                        </td>
                        <td className="date-sub">
                          {fmtDateTime(po.period_start)} – {fmtDateTime(po.period_end)}
                        </td>
                        <td>{po.reference ? <code>{po.reference}</code> : '—'}</td>
                        <td>
                          <span className={`order-badge tone-${payoutTone(po.status)}`}>{PAYOUT_LABEL[po.status]}</span>
                          {po.paid_at && <div className="date-sub">{fmtDateTime(po.paid_at)}</div>}
                        </td>
                        <td>
                          {po.status === 'processing' && (
                            <div className="catalog-row-actions">
                              <button className="btn-sm-primary" onClick={() => setSettling({ payout: po, status: 'paid' })}>
                                <CheckCircle2 size={13} /> Mark paid
                              </button>
                              <button className="btn-sm-outline is-danger" onClick={() => setSettling({ payout: po, status: 'failed' })}>
                                <XCircle size={13} /> Failed
                              </button>
                            </div>
                          )}
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>

          <div className="payouts-table-box">
            <div className="catalog-toolbar">
              <div className="catalog-chips">
                <button className={`catalog-chip ${eStatus === '' ? 'active' : ''}`} onClick={() => setEStatus('')}>
                  All earnings
                </button>
                {(Object.keys(EARNING_LABEL) as EarningStatus[]).map((s) => (
                  <button key={s} className={`catalog-chip ${eStatus === s ? 'active' : ''}`} onClick={() => setEStatus(s)}>
                    {EARNING_LABEL[s]}
                  </button>
                ))}
              </div>
              <div className="orders-filters">
                <select className="orders-select" value={ePartner} onChange={(e) => setEPartner(e.target.value)} aria-label="Partner">
                  <option value="">All partners</option>
                  {partnerRows.map(([id]) => (
                    <option key={id} value={id}>
                      {name(id)}
                    </option>
                  ))}
                </select>
                <label className="catalog-search">
                  <Search size={14} />
                  <input value={eQuery} onChange={(e) => setEQuery(e.target.value)} placeholder="Booking code or title" />
                </label>
              </div>
            </div>
            <div className="table-scroll">
              <table className="custom-data-table">
                <thead>
                  <tr>
                    <th>Earned</th>
                    <th>Booking</th>
                    <th>Partner</th>
                    <th>Service value</th>
                    <th>Commission</th>
                    <th>Partner gets</th>
                    <th>Status</th>
                  </tr>
                </thead>
                <tbody>
                  {visibleEarnings.map((e) => (
                    <tr key={e.id} className="orders-row" onClick={() => onOpenOrder(e.order_id)}>
                      <td className="date-sub nowrap">{fmtDateTime(e.earned_at)}</td>
                      <td>
                        <div className="partner-name-bold">
                          <code>{e.order_code}</code>
                        </div>
                        <div className="date-sub">{e.title}</div>
                      </td>
                      <td>{name(e.partner_id)}</td>
                      <td>{inr(e.gross)}</td>
                      <td>
                        {inr(e.commission)} <span className="date-sub">({Number(e.commission_percent)}%)</span>
                      </td>
                      <td className="txn-id-bold">{inr(e.amount)}</td>
                      <td>
                        <span className={`order-badge tone-${earningTone(e.status)}`}>{EARNING_LABEL[e.status]}</span>
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {visibleEarnings.length === 0 && <div className="catalog-empty">{loading ? 'Loading…' : 'Nothing matches.'}</div>}
            </div>
          </div>
        </>
      )}

      {creating && (
        <CreatePayout
          partner={partners[creating]}
          partnerId={creating}
          totals={byPartner[creating] ?? zero()}
          onClose={() => setCreating(null)}
          onDone={(msg) => {
            setCreating(null);
            setNotice(msg);
            void load();
          }}
        />
      )}
      {settling && (
        <SettlePayout
          payout={settling.payout}
          status={settling.status}
          partnerName={name(settling.payout.partner_id)}
          onClose={() => setSettling(null)}
          onDone={(msg) => {
            setSettling(null);
            setNotice(msg);
            void load();
          }}
        />
      )}
    </div>
  );
};

const CopyRow: React.FC<{ label: string; value?: string }> = ({ label, value }) => (
  <>
    <dt>{label}</dt>
    <dd>
      {value ? (
        <button type="button" className="link-like copy-value" title={`Copy ${label}`} onClick={() => copyText(value)}>
          {value} <Copy size={11} />
        </button>
      ) : (
        '—'
      )}
    </dd>
  </>
);

const CreatePayout: React.FC<{
  partnerId: string;
  partner?: PartnerLite;
  totals: Totals;
  onClose: () => void;
  onDone: (msg: string) => void;
}> = ({ partnerId, partner, totals, onClose, onDone }) => {
  const [reference, setReference] = useState('');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const bank = asBank(partner?.bank);

  const submit = async () => {
    setBusy(true);
    setError(null);
    const { data, error: err } = await supabase.rpc('admin_create_payout', {
      p_partner: partnerId,
      p_reference: reference.trim(),
      p_note: note.trim(),
    });
    setBusy(false);
    if (err) return setError(err.message);
    const po = data as PayoutRecord;
    onDone(`Payout of ${inr(po.amount)} to ${partner?.display_name ?? 'partner'} created — mark it paid once the transfer clears.`);
  };

  return (
    <div className="catalog-modal-backdrop" onClick={onClose}>
      <div className="catalog-modal" onClick={(e) => e.stopPropagation()}>
        <div className="catalog-modal-head">
          <div>
            <h2>Create payout — {partner?.display_name ?? 'Partner'}</h2>
            <div className="date-sub">
              {inr(totals.pending)} from {totals.pendingN} pending earning(s)
            </div>
          </div>
          <button type="button" className="catalog-icon-btn" onClick={onClose} aria-label="Close">
            <X size={18} />
          </button>
        </div>

        <div className="payout-transfer-box">
          <h3>Transfer to</h3>
          {bank ? (
            <dl className="partner-dl">
              <CopyRow label="Holder" value={bank.holder} />
              <CopyRow label="Account" value={bank.account} />
              <CopyRow label="IFSC" value={bank.ifsc} />
              <CopyRow label="Bank" value={bank.bankName} />
              <CopyRow label="UPI" value={bank.upi} />
              <CopyRow label="Amount" value={String(totals.pending)} />
            </dl>
          ) : (
            <div className="catalog-notice is-error">
              This partner hasn’t added bank details. Ask them to add them in their partner app{partner?.phone ? ` (${partner.phone})` : ''}{' '}
              before transferring.
            </div>
          )}
        </div>

        <div className="catalog-form-grid">
          <label className="catalog-field">
            <span>UTR / reference (optional now)</span>
            <input value={reference} onChange={(e) => setReference(e.target.value)} placeholder="Add now or when marking paid" />
          </label>
          <label className="catalog-field">
            <span>Note</span>
            <input value={note} onChange={(e) => setNote(e.target.value)} placeholder="e.g. November visits" />
          </label>
        </div>
        <p className="date-sub">
          All of the partner’s pending earnings move to “processing”. Mark the payout paid after the bank confirms, or failed to
          return them to pending.
        </p>

        {error && <div className="catalog-notice is-error">{error}</div>}
        <div className="catalog-modal-actions">
          <button type="button" className="btn-sm-outline" onClick={onClose}>
            Cancel
          </button>
          <button type="button" className="btn-sm-primary" disabled={busy || totals.pendingN === 0} onClick={() => void submit()}>
            <Send size={13} /> {busy ? 'Creating…' : `Create payout of ${inr(totals.pending)}`}
          </button>
        </div>
      </div>
    </div>
  );
};

const SettlePayout: React.FC<{
  payout: PayoutRecord;
  status: 'paid' | 'failed';
  partnerName: string;
  onClose: () => void;
  onDone: (msg: string) => void;
}> = ({ payout, status, partnerName, onClose, onDone }) => {
  const [reference, setReference] = useState(payout.reference);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const submit = async () => {
    if (status === 'paid' && !reference.trim()) return setError('Enter the bank UTR / transfer reference.');
    setBusy(true);
    setError(null);
    const { error: err } = await supabase.rpc('admin_settle_payout', {
      p_payout: payout.id,
      p_status: status,
      p_reference: reference.trim() || null,
    });
    setBusy(false);
    if (err) return setError(err.message);
    onDone(
      status === 'paid'
        ? `Marked ${inr(payout.amount)} to ${partnerName} as paid — the partner is notified.`
        : `Payout marked failed — ${payout.earnings_count} earning(s) are pending again.`,
    );
  };

  return (
    <div className="catalog-modal-backdrop" onClick={onClose}>
      <div className="catalog-modal is-narrow" onClick={(e) => e.stopPropagation()}>
        <div className="catalog-modal-head">
          <h2>
            {status === 'paid' ? 'Mark paid' : 'Mark failed'} — {inr(payout.amount)} to {partnerName}
          </h2>
          <button type="button" className="catalog-icon-btn" onClick={onClose} aria-label="Close">
            <X size={18} />
          </button>
        </div>
        <label className="catalog-field">
          <span>{status === 'paid' ? 'Bank UTR / reference' : 'Reference (optional)'}</span>
          <input value={reference} onChange={(e) => setReference(e.target.value)} autoFocus />
        </label>
        <p className="date-sub">
          {status === 'paid'
            ? 'Its earnings become paid and the partner gets a notification.'
            : 'Use this if the transfer bounced. Its earnings go back to pending so you can create a new payout.'}
        </p>
        {error && <div className="catalog-notice is-error">{error}</div>}
        <div className="catalog-modal-actions">
          <button type="button" className="btn-sm-outline" onClick={onClose}>
            Cancel
          </button>
          <button
            type="button"
            className={status === 'paid' ? 'btn-sm-primary' : 'btn-sm-outline is-danger'}
            disabled={busy}
            onClick={() => void submit()}
          >
            {busy ? 'Saving…' : status === 'paid' ? 'Mark paid' : 'Mark failed'}
          </button>
        </div>
      </div>
    </div>
  );
};
