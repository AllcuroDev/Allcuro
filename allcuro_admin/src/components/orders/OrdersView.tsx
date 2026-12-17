import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { AlertTriangle, RefreshCw, Search } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import {
  ORDER_SELECT,
  withCustomerPhones,
  ORDER_STATUS_LABEL,
  PAYMENT_LABEL,
  TYPE_LABEL,
  VISIT_KIND_LABEL,
  CENTRE_RESPONSE_LABEL,
  centreResponseTone,
  channelName,
  debounce,
  fmtDateTime,
  inr,
  paymentTone,
  statusLabel,
  type OrderRecord,
  type OrderStatus,
  type OrderType,
} from '../../lib/orders';
import { OrderBadge, OrderDetail } from './OrderDetail';

// Every booking (public.orders), newest first, live: a realtime subscription
// on orders reloads the list whenever one is created or changes.

export type OrdersQuick = 'all' | 'needs_assignment' | 'active' | 'early' | 'centre_followup' | 'unpaid';

const QUICK: { id: OrdersQuick; label: string }[] = [
  { id: 'all', label: 'All' },
  { id: 'needs_assignment', label: 'Needs assignment' },
  { id: 'active', label: 'Active visits' },
  { id: 'early', label: 'Finished early' },
  { id: 'centre_followup', label: 'Centre declined / waitlisted' },
  { id: 'unpaid', label: 'Unpaid / failed' },
];

const STATUSES: OrderStatus[] = [
  'awaiting_payment',
  'payment_failed',
  'paid',
  'assigned',
  'confirmed',
  'en_route',
  'arrived',
  'in_progress',
  'completed',
  'cancelled',
];

const LIMIT = 500;

const matchesQuick = (o: OrderRecord, q: OrdersQuick) => {
  switch (q) {
    case 'all':
      return true;
    case 'needs_assignment':
      return o.type === 'visit' && o.status === 'paid';
    case 'active':
      return o.type === 'visit' && ['assigned', 'en_route', 'arrived', 'in_progress'].includes(o.status);
    case 'centre_followup':
      // Paid admissions the centre didn't accept: call the family, rebook or refund.
      return o.type === 'centre' && (o.status === 'paid' || o.status === 'confirmed') && (o.centre_response === 'declined' || o.centre_response === 'waitlisted');
    case 'early':
      return !!o.early_finish_reason;
    case 'unpaid':
      return o.status === 'awaiting_payment' || o.status === 'payment_failed';
  }
};

interface Props {
  initialQuick?: OrdersQuick;
  /** Sidebar badge refresh. */
  onNeedsAssignmentChange?: (n: number) => void;
}

export const OrdersView: React.FC<Props> = ({ initialQuick = 'all', onNeedsAssignmentChange }) => {
  const [rows, setRows] = useState<OrderRecord[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [quick, setQuick] = useState<OrdersQuick>(initialQuick);
  const [type, setType] = useState<OrderType | ''>('');
  const [status, setStatus] = useState<OrderStatus | ''>('');
  const [query, setQuery] = useState('');
  const [openId, setOpenId] = useState<string | null>(null);

  const load = useCallback(async () => {
    const { data, error: err } = await supabase
      .from('orders')
      .select(ORDER_SELECT)
      .order('created_at', { ascending: false })
      .limit(LIMIT);
    setError(err?.message ?? null);
    const list = await withCustomerPhones((data as OrderRecord[]) ?? []);
    setRows(list);
    setLoading(false);
    onNeedsAssignmentChange?.(list.filter((o) => o.type === 'visit' && o.status === 'paid').length);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
    const reload = debounce(() => void load());
    const ch = supabase
      .channel(channelName('admin-orders'))
      .on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, reload)
      .subscribe();
    return () => {
      reload.cancel();
      void supabase.removeChannel(ch);
    };
  }, [load]);

  const counts = useMemo(
    () => Object.fromEntries(QUICK.map((q) => [q.id, rows.filter((o) => matchesQuick(o, q.id)).length])) as Record<OrdersQuick, number>,
    [rows],
  );

  const q = query.trim().toLowerCase();
  const digits = q.replace(/\D/g, '');
  const visible = rows.filter((o) => {
    if (!matchesQuick(o, quick)) return false;
    if (type && o.type !== type) return false;
    if (status && o.status !== status) return false;
    if (!q) return true;
    const hay = `${o.code} ${o.patient?.name ?? ''} ${o.contact_name} ${o.title} ${o.partner?.display_name ?? ''}`.toLowerCase();
    return hay.includes(q) || (digits.length >= 3 && o.contact_phone.replace(/\D/g, '').includes(digits));
  });

  return (
    <div className="services-catalog-layout">
      <div className="view-header-row">
        <div>
          <h1 className="view-title">Bookings &amp; Orders</h1>
          <p className="view-subtitle">
            Every home visit, care-centre admission, equipment rental and medicine order — live. Assign partners to paid
            visits and move other orders along.
          </p>
        </div>
        <div className="catalog-header-actions">
          <button className="btn-sm-outline" onClick={() => void load()}>
            <RefreshCw size={13} /> Refresh
          </button>
        </div>
      </div>

      {error && (
        <div className="catalog-notice is-error">
          {error}
          {/orders|relation/i.test(error) && (
            <>
              {' '}
              — run <code>supabase/orders.sql</code> in the Supabase SQL editor.
            </>
          )}
        </div>
      )}

      <div className="payouts-table-box">
        <div className="catalog-toolbar">
          <div className="catalog-chips">
            {QUICK.map((x) => (
              <button
                key={x.id}
                className={`catalog-chip ${quick === x.id ? 'active' : ''} ${x.id === 'needs_assignment' && counts[x.id] ? 'is-attention' : ''}`}
                onClick={() => setQuick(x.id)}
              >
                {x.label} ({counts[x.id] ?? 0})
              </button>
            ))}
          </div>
          <div className="orders-filters">
            <select className="orders-select" value={type} onChange={(e) => setType(e.target.value as OrderType | '')}>
              <option value="">All types</option>
              {(Object.keys(TYPE_LABEL) as OrderType[]).map((t) => (
                <option key={t} value={t}>
                  {TYPE_LABEL[t]}
                </option>
              ))}
            </select>
            <select className="orders-select" value={status} onChange={(e) => setStatus(e.target.value as OrderStatus | '')}>
              <option value="">Any status</option>
              {STATUSES.map((s) => (
                <option key={s} value={s}>
                  {type ? statusLabel(type, s) : ORDER_STATUS_LABEL[s]}
                </option>
              ))}
            </select>
            <label className="catalog-search">
              <Search size={14} />
              <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Code, patient or phone" />
            </label>
          </div>
        </div>

        {loading ? (
          <div className="catalog-empty">Loading bookings…</div>
        ) : visible.length === 0 ? (
          <div className="catalog-empty">
            {rows.length ? 'Nothing matches these filters.' : 'No bookings yet. They appear here the moment a family checks out.'}
          </div>
        ) : (
          <div className="table-scroll">
            <table className="custom-data-table orders-table">
              <thead>
                <tr>
                  <th>Booking</th>
                  <th>Patient</th>
                  <th>Area</th>
                  <th>Slot</th>
                  <th>Amount</th>
                  <th>Status</th>
                  <th>Partner</th>
                  <th>Created</th>
                </tr>
              </thead>
              <tbody>
                {visible.map((o) => (
                  <tr key={o.id} className="orders-row" onClick={() => setOpenId(o.id)}>
                    <td>
                      <div className="partner-name-bold">
                        <code>{o.code}</code> {o.is_test && <span className="order-badge tone-amber">Test</span>}
                      </div>
                      <div className="date-sub">
                        {o.type === 'visit' && o.visit_kind ? `${VISIT_KIND_LABEL[o.visit_kind]} visit` : TYPE_LABEL[o.type]} · {o.title}
                      </div>
                    </td>
                    <td>
                      <div>{o.patient?.name || o.contact_name || '—'}</div>
                      <div className="date-sub">{o.contact_phone || '—'}</div>
                    </td>
                    <td>
                      <div>{o.locality || '—'}</div>
                      <div className="date-sub">{o.city}</div>
                    </td>
                    <td className="orders-slot">
                      {o.slot || '—'}
                      {o.is_instant && <span className="catalog-badge">Instant</span>}
                    </td>
                    <td>
                      <div className="txn-id-bold">{inr(o.amount)}</div>
                      <span className={`order-badge tone-${paymentTone(o.payment_status)}`}>{PAYMENT_LABEL[o.payment_status]}</span>
                    </td>
                    <td>
                      <OrderBadge order={o} />
                      {o.early_finish_reason && (
                        <div className="order-flag" title={o.early_finish_reason}>
                          <AlertTriangle size={11} /> Finished early
                        </div>
                      )}
                      {o.type === 'centre' && o.centre_response && (
                        <div>
                          <span
                            className={`order-badge tone-${centreResponseTone(o.centre_response)}`}
                            title={[o.centre_response_note, fmtDateTime(o.centre_response_at)].filter(Boolean).join(' · ')}
                          >
                            {CENTRE_RESPONSE_LABEL[o.centre_response]}
                          </span>
                        </div>
                      )}
                    </td>
                    <td>
                      {o.partner?.display_name ??
                        (o.type === 'visit' ? (
                          <span className="date-sub">Unassigned</span>
                        ) : o.type === 'centre' && typeof o.item?.centreName === 'string' ? (
                          o.item.centreName
                        ) : (
                          <span className="date-sub">—</span>
                        ))}
                    </td>
                    <td className="nowrap date-sub">{fmtDateTime(o.created_at)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            {rows.length >= LIMIT && <p className="date-sub overview-note">Showing the newest {LIMIT} bookings.</p>}
          </div>
        )}
      </div>

      {openId && (
        <OrderDetail
          orderId={openId}
          onClose={() => setOpenId(null)}
          onChanged={(o) => setRows((prev) => prev.map((x) => (x.id === o.id ? o : x)))}
        />
      )}
    </div>
  );
};
