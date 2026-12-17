import React, { useCallback, useEffect, useState } from 'react';
import { Bell, ClipboardList, Phone, Send, UserCog, X } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { channelName, debounce, fmtDateTime, inr, kindTitle, PAYMENT_LABEL, paymentTone, type OrderRecord } from '../../lib/orders';
import {
  addressText,
  customerAddresses,
  customerOrders,
  updateCustomer,
  type CustomerAddress,
  type CustomerRow,
} from '../../lib/customers';
import { sendNotification } from '../../lib/broadcasts';
import { OrderBadge, OrderDetail } from '../orders/OrderDetail';

// One customer: their orders (open one for the full order page), a message to
// them (inbox + push), and the account switches. Tester and blocked are
// enforced server-side: see supabase/customers.sql.

type Tab = 'orders' | 'message' | 'account';

interface Props {
  customer: CustomerRow;
  onClose: () => void;
  onChanged: (patch: Partial<CustomerRow>) => void;
}

const errText = (e: unknown) => (e instanceof Error ? e.message : String(e));

export const CustomerDetail: React.FC<Props> = ({ customer: c, onClose, onChanged }) => {
  const [tab, setTab] = useState<Tab>('orders');
  const [orders, setOrders] = useState<OrderRecord[] | null>(null);
  const [addresses, setAddresses] = useState<CustomerAddress[]>([]);
  const [openOrder, setOpenOrder] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState(c.admin_note ?? '');
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [link, setLink] = useState('');

  const load = useCallback(async () => {
    try {
      const [o, a] = await Promise.all([customerOrders(c.id), customerAddresses(c.id)]);
      setOrders(o);
      setAddresses(a);
    } catch (e) {
      setError(errText(e));
      setOrders([]);
    }
  }, [c.id]);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
    const reload = debounce(() => void load());
    const ch = supabase
      .channel(channelName(`admin-customer-${c.id}`))
      .on('postgres_changes', { event: '*', schema: 'public', table: 'orders', filter: `customer_id=eq.${c.id}` }, reload)
      .subscribe();
    return () => {
      reload.cancel();
      void supabase.removeChannel(ch);
    };
  }, [c.id, load]);

  const run = async (work: () => Promise<void>, done: string) => {
    setBusy(true);
    setError(null);
    setNotice(null);
    try {
      await work();
      setNotice(done);
    } catch (e) {
      setError(errText(e));
    }
    setBusy(false);
  };

  const setTester = (on: boolean) =>
    run(async () => {
      await updateCustomer(c.id, { isTester: on });
      onChanged({ is_tester: on });
    }, on ? 'Tester on: their next bookings cost ₹1 and only test partners are shown to them.' : 'Tester off: a normal customer again.');

  const setBlocked = (on: boolean) =>
    run(async () => {
      await updateCustomer(c.id, { isBlocked: on });
      onChanged({ is_blocked: on });
    }, on ? 'Blocked: they can still sign in but can’t make new bookings.' : 'Unblocked: they can book again.');

  const saveNote = () =>
    run(async () => {
      await updateCustomer(c.id, { adminNote: note });
      onChanged({ admin_note: note.trim() });
    }, 'Note saved.');

  const send = (e: React.FormEvent) => {
    e.preventDefault();
    void run(async () => {
      await sendNotification({ target: 'user', userId: c.id, audience: 'customer', title: title.trim(), body: body.trim(), link: link.trim() });
      setTitle('');
      setBody('');
      setLink('');
    }, `Sent to ${c.full_name || 'the customer'}. It is in their inbox and pushed to their phone.`);
  };

  const tabs: { id: Tab; label: string; icon: React.ReactNode }[] = [
    { id: 'orders', label: `Orders${orders ? ` (${orders.length})` : ''}`, icon: <ClipboardList size={14} /> },
    { id: 'message', label: 'Send notification', icon: <Bell size={14} /> },
    { id: 'account', label: 'Account', icon: <UserCog size={14} /> },
  ];

  return (
    <div className="catalog-modal-backdrop" onClick={onClose}>
      <div className="catalog-modal is-xl order-modal" onClick={(e) => e.stopPropagation()}>
        <div className="catalog-modal-head">
          <div>
            <h2>
              {c.full_name || 'Customer'}{' '}
              {c.is_tester && <span className="order-badge tone-amber">Tester</span>}{' '}
              {c.is_blocked && <span className="order-badge tone-red">Blocked</span>}
            </h2>
            <div className="date-sub order-head-meta">
              {c.phone ? (
                <a className="partner-phone" href={`tel:${c.phone}`}>
                  <Phone size={11} /> {c.phone}
                </a>
              ) : (
                'No phone'
              )}
              {c.email && <> · {c.email}</>}
              {c.city && <> · {c.city}</>} · Joined {fmtDateTime(c.created_at)} · {c.orders_count} orders ·{' '}
              <strong>{inr(c.paid_total)}</strong> paid
            </div>
          </div>
          <button type="button" className="catalog-icon-btn" onClick={onClose} aria-label="Close">
            <X size={18} />
          </button>
        </div>

        {error && <div className="catalog-notice is-error">{error}</div>}
        {notice && <div className="catalog-notice order-ok">{notice}</div>}

        <div className="catalog-tabs" role="tablist">
          {tabs.map((t) => (
            <button key={t.id} className={`catalog-tab ${tab === t.id ? 'active' : ''}`} onClick={() => setTab(t.id)}>
              {t.icon} {t.label}
            </button>
          ))}
        </div>

        {tab === 'orders' &&
          (orders == null ? (
            <div className="catalog-empty">Loading orders…</div>
          ) : orders.length === 0 ? (
            <div className="catalog-empty">No bookings yet.</div>
          ) : (
            <div className="table-scroll">
              <table className="custom-data-table orders-table">
                <thead>
                  <tr>
                    <th>Booking</th>
                    <th>Slot</th>
                    <th>Amount</th>
                    <th>Status</th>
                    <th>Partner</th>
                    <th>Created</th>
                  </tr>
                </thead>
                <tbody>
                  {orders.map((o) => (
                    <tr key={o.id} className="orders-row" onClick={() => setOpenOrder(o.id)}>
                      <td>
                        <div className="partner-name-bold">
                          <code>{o.code}</code> {o.is_test && <span className="order-badge tone-amber">Test</span>}
                        </div>
                        <div className="date-sub">
                          {kindTitle(o)} · {o.title}
                        </div>
                      </td>
                      <td className="orders-slot">{o.slot || '—'}</td>
                      <td>
                        <div className="txn-id-bold">{inr(o.amount)}</div>
                        <span className={`order-badge tone-${paymentTone(o.payment_status)}`}>{PAYMENT_LABEL[o.payment_status]}</span>
                      </td>
                      <td>
                        <OrderBadge order={o} />
                      </td>
                      <td>
                        {o.partner?.display_name ??
                          (o.type === 'centre' && typeof o.item?.centreName === 'string' ? o.item.centreName : <span className="date-sub">—</span>)}
                      </td>
                      <td className="nowrap date-sub">{fmtDateTime(o.created_at)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          ))}

        {tab === 'message' && (
          <form onSubmit={send}>
            <p className="date-sub" style={{ margin: '4px 0 12px' }}>
              Goes to {c.full_name || 'this customer'} only: their inbox in the app and website, and a push to their phone.
            </p>
            <div className="catalog-form-grid">
              <label className="catalog-field is-wide">
                <span>Title ({title.length}/80)</span>
                <input required minLength={2} maxLength={80} value={title} onChange={(e) => setTitle(e.target.value)} placeholder="e.g. Your nurse visit is today" />
              </label>
              <label className="catalog-field is-wide">
                <span>Message ({body.length}/500)</span>
                <textarea rows={3} maxLength={500} value={body} onChange={(e) => setBody(e.target.value)} placeholder="Sister Reena will reach you at 10:00 AM. Keep the OTP ready." />
              </label>
              <label className="catalog-field is-wide">
                <span>Link (optional) — website page to open, e.g. /bookings. In the apps, tapping opens the inbox.</span>
                <input value={link} onChange={(e) => setLink(e.target.value)} placeholder="/bookings" />
              </label>
            </div>
            <div className="catalog-modal-actions">
              <button className="btn-sm-primary" disabled={busy || title.trim().length < 2}>
                <Send size={14} /> {busy ? 'Sending…' : 'Send notification'}
              </button>
            </div>
          </form>
        )}

        {tab === 'account' && (
          <div className="partner-review-grid">
            <section>
              <h3>Tester account</h3>
              <label className="partner-switch">
                <input type="checkbox" checked={c.is_tester} disabled={busy} onChange={() => void setTester(!c.is_tester)} />
                <span className="partner-switch-track" />
                <span className="partner-switch-text">{c.is_tester ? 'On' : 'Off'}</span>
              </label>
              <p className="date-sub" style={{ marginTop: 8 }}>
                For testing on the real app and website. Every booking costs ₹1 (a real Cashfree payment). They see only test
                partners, real customers never see them, and their orders never pay a partner or count in revenue.
              </p>
            </section>
            <section>
              <h3>Blocked</h3>
              <label className="partner-switch">
                <input type="checkbox" checked={c.is_blocked} disabled={busy} onChange={() => void setBlocked(!c.is_blocked)} />
                <span className="partner-switch-track" />
                <span className="partner-switch-text">{c.is_blocked ? 'Blocked' : 'Can book'}</span>
              </label>
              <p className="date-sub" style={{ marginTop: 8 }}>
                A blocked customer can still sign in and see their bookings, but checkout refuses new bookings. Open bookings
                are not cancelled.
              </p>
            </section>
            <section>
              <h3>Internal note</h3>
              <label className="catalog-field is-wide">
                <span>Only admins see this.</span>
                <textarea rows={3} maxLength={2000} value={note} onChange={(e) => setNote(e.target.value)} />
              </label>
              <div className="catalog-modal-actions">
                <button type="button" className="btn-sm-primary" disabled={busy || note.trim() === (c.admin_note ?? '').trim()} onClick={() => void saveNote()}>
                  Save note
                </button>
              </div>
            </section>
            <section>
              <h3>Saved addresses</h3>
              {addresses.length === 0 ? (
                <p className="date-sub">None saved.</p>
              ) : (
                <dl className="partner-dl">
                  {addresses.map((a) => (
                    <React.Fragment key={a.id}>
                      <dt>
                        {a.title || a.tag}
                        {a.is_default ? ' (default)' : ''}
                      </dt>
                      <dd>{addressText(a) || '—'}</dd>
                    </React.Fragment>
                  ))}
                </dl>
              )}
            </section>
          </div>
        )}
      </div>

      {openOrder && (
        <div onClick={(e) => e.stopPropagation()}>
          <OrderDetail
            orderId={openOrder}
            onClose={() => setOpenOrder(null)}
            onChanged={(o) => setOrders((prev) => (prev ?? []).map((x) => (x.id === o.id ? o : x)))}
          />
        </div>
      )}
    </div>
  );
};
