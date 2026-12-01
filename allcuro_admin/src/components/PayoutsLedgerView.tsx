import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { ChevronRight, RefreshCw, Search, Wallet } from 'lucide-react';
import { supabase } from '../lib/supabase';
import {
  PAYMENT_LABEL,
  TYPE_LABEL,
  copyText,
  fmtDateTime,
  inr,
  kindTitle,
  paymentTone,
  type OrderRecord,
  type OrderType,
} from '../lib/orders';
import { EmptyState } from './EmptyState';
import { OrderDetail } from './orders/OrderDetail';

// Customer payments collected through Cashfree (public.orders with
// payment_status paid / refunded). Allcuro commission and partner payouts
// aren't recorded anywhere yet, so they're stated as such — no made-up splits.

type Row = Pick<
  OrderRecord,
  | 'id'
  | 'code'
  | 'type'
  | 'visit_kind'
  | 'title'
  | 'status'
  | 'payment_status'
  | 'payment_method'
  | 'amount'
  | 'discount'
  | 'paid_at'
  | 'created_at'
  | 'contact_name'
  | 'cf_order_id'
  | 'cf_payment_id'
>;
const COLS =
  'id, code, type, visit_kind, title, status, payment_status, payment_method, amount, discount, paid_at, created_at, contact_name, cf_order_id, cf_payment_id';

export const PayoutsLedgerView: React.FC<{ onOpenOrders: () => void }> = ({ onOpenOrders }) => {
  const [rows, setRows] = useState<Row[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [query, setQuery] = useState('');
  const [type, setType] = useState<OrderType | ''>('');
  const [openId, setOpenId] = useState<string | null>(null);

  const load = useCallback(async () => {
    const { data, error: err } = await supabase
      .from('orders')
      .select(COLS)
      .in('payment_status', ['paid', 'refunded'])
      .order('paid_at', { ascending: false, nullsFirst: false })
      .limit(5000);
    setError(err?.message ?? null);
    setRows((data as Row[]) ?? []);
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
  }, [load]);

  const stats = useMemo(() => {
    const all = rows ?? [];
    const paid = all.filter((r) => r.payment_status === 'paid');
    const month = new Date();
    month.setDate(1);
    month.setHours(0, 0, 0, 0);
    const toRefund = paid.filter((r) => r.status === 'cancelled');
    const sum = (xs: Row[]) => xs.reduce((n, r) => n + Number(r.amount), 0);
    return {
      gross: sum(paid),
      month: sum(paid.filter((r) => Date.parse(r.paid_at ?? r.created_at) >= month.getTime())),
      discounts: sum(all.map((r) => ({ ...r, amount: r.discount }))),
      refunded: sum(all.filter((r) => r.payment_status === 'refunded')),
      toRefund: toRefund.length,
      toRefundAmt: sum(toRefund),
      count: paid.length,
    };
  }, [rows]);

  const q = query.trim().toLowerCase();
  const visible = (rows ?? []).filter(
    (r) =>
      (!type || r.type === type) &&
      (!q || `${r.code} ${r.contact_name} ${r.cf_order_id ?? ''} ${r.cf_payment_id ?? ''}`.toLowerCase().includes(q)),
  );

  return (
    <div className="payouts-ledger-layout">
      <div className="view-header-row">
        <div>
          <h1 className="view-title">Payouts Ledger</h1>
          <p className="view-subtitle">Customer payments collected through Cashfree, refunds, and what still needs a refund.</p>
        </div>
        <div className="catalog-header-actions">
          <button className="btn-sm-outline" onClick={() => void load()}>
            <RefreshCw size={13} /> Refresh
          </button>
        </div>
      </div>

      {error && <div className="catalog-notice is-error">{error}</div>}

      <div className="payouts-metric-cards-grid">
        <div className="payout-metric-card highlight-green">
          <span className="payout-metric-label">Gross collected</span>
          <div className="payout-metric-val">{rows ? inr(stats.gross) : '—'}</div>
          <span className="payout-metric-sub">{rows ? `${stats.count} paid booking${stats.count === 1 ? '' : 's'}` : '—'}</span>
        </div>
        <div className="payout-metric-card">
          <span className="payout-metric-label">Collected this month</span>
          <div className="payout-metric-val">{rows ? inr(stats.month) : '—'}</div>
          <span className="payout-metric-sub">{rows ? `${inr(stats.discounts)} given in discounts (all time)` : '—'}</span>
        </div>
        <div className="payout-metric-card">
          <span className="payout-metric-label">Refunded</span>
          <div className="payout-metric-val">{rows ? inr(stats.refunded) : '—'}</div>
          <span className="payout-metric-sub">Marked refunded by an admin</span>
        </div>
        <div className={`payout-metric-card ${stats.toRefund ? 'overview-metric is-attention' : ''}`}>
          <span className="payout-metric-label">Cancelled, refund pending</span>
          <div className="payout-metric-val">{rows ? stats.toRefund : '—'}</div>
          <span className="payout-metric-sub">{rows ? `${inr(stats.toRefundAmt)} to refund in Cashfree` : '—'}</span>
        </div>
      </div>

      {rows && rows.length === 0 ? (
        <EmptyState icon={Wallet} title="No payments yet" action={<button className="btn-sm-outline" onClick={onOpenOrders}>Bookings &amp; Orders <ChevronRight size={13} /></button>}>
          Paid bookings appear here as soon as Cashfree confirms a payment.
        </EmptyState>
      ) : (
        <div className="payouts-table-box">
          <div className="catalog-toolbar">
            <div className="catalog-chips">
              <button className={`catalog-chip ${type === '' ? 'active' : ''}`} onClick={() => setType('')}>
                All
              </button>
              {(Object.keys(TYPE_LABEL) as OrderType[]).map((t) => (
                <button key={t} className={`catalog-chip ${type === t ? 'active' : ''}`} onClick={() => setType(t)}>
                  {TYPE_LABEL[t]}
                </button>
              ))}
            </div>
            <label className="catalog-search">
              <Search size={14} />
              <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Code, customer or Cashfree id" />
            </label>
          </div>
          {rows === null ? (
            <div className="catalog-empty">Loading payments…</div>
          ) : (
            <div className="table-scroll">
              <table className="custom-data-table">
                <thead>
                  <tr>
                    <th>Paid</th>
                    <th>Booking</th>
                    <th>Customer</th>
                    <th>Method</th>
                    <th>Cashfree order / payment</th>
                    <th>Amount</th>
                    <th>Payment</th>
                  </tr>
                </thead>
                <tbody>
                  {visible.map((r) => (
                    <tr key={r.id} className="orders-row" onClick={() => setOpenId(r.id)}>
                      <td className="date-sub nowrap">{fmtDateTime(r.paid_at)}</td>
                      <td>
                        <div className="partner-name-bold">
                          <code>{r.code}</code>
                        </div>
                        <div className="date-sub">
                          {kindTitle(r)} · {r.title}
                        </div>
                      </td>
                      <td>{r.contact_name || '—'}</td>
                      <td>{r.payment_method || '—'}</td>
                      <td>
                        <button
                          className="code-subaccount link-like"
                          title="Copy Cashfree order id"
                          onClick={(e) => {
                            e.stopPropagation();
                            if (r.cf_order_id) copyText(r.cf_order_id);
                          }}
                        >
                          {r.cf_order_id ?? '—'}
                        </button>
                        <div className="date-sub">{r.cf_payment_id ?? ''}</div>
                      </td>
                      <td className="txn-id-bold">{inr(r.amount)}</td>
                      <td>
                        <span className={`order-badge tone-${paymentTone(r.payment_status)}`}>{PAYMENT_LABEL[r.payment_status]}</span>
                        {r.status === 'cancelled' && r.payment_status === 'paid' && (
                          <div className="order-flag">Cancelled — refund due</div>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
              {visible.length === 0 && <div className="catalog-empty">Nothing matches.</div>}
            </div>
          )}
        </div>
      )}

      <div className="overview-bookings">
        <EmptyState
          icon={Wallet}
          title="Partner payouts aren’t tracked yet"
          willShow={['Allcuro commission per booking', 'Each partner’s payout and its settlement status', 'GST settlement export']}
        >
          Collections above are real. Commission and partner payout splits aren’t recorded in the database yet, so none are
          shown. Partner bank accounts are already collected at sign-up — see Partners &amp; Approvals.
        </EmptyState>
      </div>

      {openId && <OrderDetail orderId={openId} onClose={() => setOpenId(null)} />}
    </div>
  );
};
