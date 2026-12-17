import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  Ban,
  CheckCircle2,
  ClipboardList,
  Copy,
  ExternalLink,
  FileText,
  MapPinned,
  Phone,
  Star,
  UserPlus,
  X,
} from 'lucide-react';
import { supabase } from '../../lib/supabase';
import {
  ACTIVE_VISIT_STATUSES,
  ASSIGNABLE_STATUSES,
  CENTRE_RESPONSE_LABEL,
  ORDER_SELECT,
  withCustomerPhones,
  PAYMENT_LABEL,
  ago,
  canCancel,
  centreResponseTone,
  channelName,
  copyText,
  fmtDateTime,
  inr,
  kindTitle,
  minutesBetween,
  minutesLabel,
  nextFulfilmentStep,
  paymentTone,
  statusLabel,
  statusTone,
  type OrderEvent,
  type OrderRecord,
} from '../../lib/orders';
import { useOrderHomes, usePartnerLocations } from '../../lib/useOrderMaps';
import { AssignPartner } from './AssignPartner';
import { OpsMap, type MapPin } from './OpsMap';
import { VisitReportView } from './VisitReportView';

// One booking: everything about it, its status history, and the admin's
// actions — assign / reassign a partner (visits), move centre / equipment /
// medicine orders along, cancel, and the internal note.

type Tab = 'details' | 'assign' | 'map' | 'report';

const ACTOR_LABEL: Record<OrderEvent['actor'], string> = {
  customer: 'Customer',
  partner: 'Partner',
  admin: 'Admin',
  system: 'System',
};

/** item jsonb, shown as nested key / value rows. */
const JsonView: React.FC<{ value: unknown }> = ({ value }) => {
  if (value == null || value === '') return <span className="date-sub">—</span>;
  if (Array.isArray(value)) {
    if (value.length === 0) return <span className="date-sub">—</span>;
    return (
      <ol className="order-json-list">
        {value.map((v, i) => (
          <li key={i}>
            <JsonView value={v} />
          </li>
        ))}
      </ol>
    );
  }
  if (typeof value === 'object') {
    const entries = Object.entries(value as Record<string, unknown>);
    if (!entries.length) return <span className="date-sub">—</span>;
    return (
      <dl className="partner-dl order-json">
        {entries.map(([k, v]) => (
          <React.Fragment key={k}>
            <dt>{k.replace(/([a-z])([A-Z])/g, '$1 $2').replace(/_/g, ' ')}</dt>
            <dd>
              <JsonView value={v} />
            </dd>
          </React.Fragment>
        ))}
      </dl>
    );
  }
  return <>{String(value)}</>;
};

export const OrderBadge: React.FC<{ order: Pick<OrderRecord, 'type' | 'status'>; history?: boolean }> = ({ order, history }) => (
  <span className={`order-badge tone-${history && order.status === 'paid' ? 'green' : statusTone(order.type, order.status)}`}>
    {statusLabel(order.type, order.status, history)}
  </span>
);

const Copyable: React.FC<{ text: string | null }> = ({ text }) =>
  text ? (
    <span className="order-copy">
      <code>{text}</code>
      <button className="catalog-icon-btn" title="Copy" onClick={() => copyText(text)}>
        <Copy size={12} />
      </button>
    </span>
  ) : (
    <span className="date-sub">—</span>
  );

interface Props {
  orderId: string;
  onClose: () => void;
  /** Lets lists update without waiting for realtime. */
  onChanged?: (o: OrderRecord) => void;
}

export const OrderDetail: React.FC<Props> = ({ orderId, onClose, onChanged }) => {
  const [order, setOrder] = useState<OrderRecord | null>(null);
  const [events, setEvents] = useState<OrderEvent[]>([]);
  const [tab, setTab] = useState<Tab>('details');
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [note, setNote] = useState('');
  const [noteDirty, setNoteDirty] = useState(false);
  const dirtyRef = useRef(false);
  const [stepNote, setStepNote] = useState('');
  const [cancelOpen, setCancelOpen] = useState(false);
  const [cancelReason, setCancelReason] = useState('');
  const [now, setNow] = useState(() => Date.now());

  const load = useCallback(async () => {
    const [o, ev] = await Promise.all([
      supabase.from('orders').select(ORDER_SELECT).eq('id', orderId).single(),
      supabase.from('order_events').select('*').eq('order_id', orderId).order('created_at', { ascending: true }),
    ]);
    if (o.error) setError(o.error.message);
    if (o.data) {
      const [row] = await withCustomerPhones([o.data as OrderRecord]);
      setOrder(row);
      onChanged?.(row);
      if (!dirtyRef.current) setNote(row.admin_note);
    }
    setEvents((ev.data as OrderEvent[]) ?? []);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [orderId]);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
    const ch = supabase
      .channel(channelName(`admin-order-${orderId}`))
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'orders', filter: `id=eq.${orderId}` }, () => void load())
      .subscribe();
    const t = setInterval(() => setNow(Date.now()), 30000);
    return () => {
      clearInterval(t);
      void supabase.removeChannel(ch);
    };
  }, [orderId, load]);

  const isVisit = order?.type === 'visit';
  const isActiveVisit = isVisit && !!order && ACTIVE_VISIT_STATUSES.includes(order.status);
  const locations = usePartnerLocations(isVisit ? orderId : null);
  const homeOrders = useMemo(() => (order && isVisit ? [order] : []), [order, isVisit]);
  const homes = useOrderHomes(homeOrders);

  const rpc = async (status: string, msg: string, p_note: string) => {
    if (!order) return;
    setBusy(true);
    setError(null);
    setNotice(null);
    const { error: err } = await supabase.rpc('admin_set_order_status', { p_order: order.id, p_status: status, p_note });
    setBusy(false);
    if (err) return setError(err.message);
    setNotice(msg);
    setStepNote('');
    await load();
  };

  const saveNote = async () => {
    if (!order) return;
    setBusy(true);
    const { error: err } = await supabase.from('orders').update({ admin_note: note.trim() }).eq('id', order.id);
    setBusy(false);
    if (err) return setError(err.message);
    dirtyRef.current = false;
    setNoteDirty(false);
    setNotice('Note saved');
    await load();
  };

  const markRefunded = async () => {
    if (!order || !window.confirm(`Mark ${order.code} as refunded? Do this only after the refund is issued in Cashfree.`)) return;
    setBusy(true);
    const { error: err } = await supabase.from('orders').update({ payment_status: 'refunded' }).eq('id', order.id);
    setBusy(false);
    if (err) return setError(err.message);
    setNotice('Marked refunded');
    await load();
  };

  if (!order) {
    return (
      <div className="catalog-modal-backdrop" onClick={onClose}>
        <div className="catalog-modal is-xl" onClick={(e) => e.stopPropagation()}>
          <div className="catalog-modal-head">
            <h2>Booking</h2>
            <button className="catalog-icon-btn" onClick={onClose} aria-label="Close">
              <X size={18} />
            </button>
          </div>
          {error ? <div className="catalog-notice is-error">{error}</div> : <div className="catalog-empty">Loading…</div>}
        </div>
      </div>
    );
  }

  const p = order.patient ?? {};
  const next = nextFulfilmentStep(order);
  const actual = minutesBetween(order.started_at, order.completed_at);
  const overrun = order.status === 'in_progress' && order.ends_at && Date.parse(order.ends_at) < now;
  const loc = locations[order.id] ?? null;
  const home = homes[order.id] ?? null;
  const pins: MapPin[] = [];
  if (home) pins.push({ id: order.id, at: home, kind: 'home', title: `Patient — ${p.name || order.contact_name}` });
  if (loc) pins.push({ id: order.id, at: { lat: loc.lat, lng: loc.lng }, kind: 'partner', title: order.partner?.display_name ?? 'Partner' });
  const lines: [{ lat: number; lng: number }, { lat: number; lng: number }][] =
    home && loc ? [[{ lat: loc.lat, lng: loc.lng }, home]] : [];
  const mapsLink = home
    ? `https://www.google.com/maps/search/?api=1&query=${home.lat},${home.lng}`
    : `https://www.google.com/maps/search/?api=1&query=${encodeURIComponent([order.address, order.locality, order.city].filter(Boolean).join(', '))}`;

  const tabs: { id: Tab; label: string; icon: React.ReactNode; show: boolean }[] = [
    { id: 'details', label: 'Details', icon: <ClipboardList size={14} />, show: true },
    {
      id: 'assign',
      label: order.partner_id ? 'Reassign partner' : 'Assign partner',
      icon: <UserPlus size={14} />,
      show: isVisit && ASSIGNABLE_STATUSES.includes(order.status),
    },
    { id: 'map', label: 'Live map', icon: <MapPinned size={14} />, show: isVisit },
    { id: 'report', label: 'Visit report', icon: <FileText size={14} />, show: isVisit },
  ];
  const current = tabs.find((t) => t.id === tab && t.show) ? tab : 'details';

  return (
    <div className="catalog-modal-backdrop" onClick={onClose}>
      <div className="catalog-modal is-xl order-modal" onClick={(e) => e.stopPropagation()}>
        <div className="catalog-modal-head">
          <div>
            <h2>
              {order.code} · {order.title}
            </h2>
            <div className="date-sub order-head-meta">
              {kindTitle(order)} · Booked {fmtDateTime(order.created_at)} · <OrderBadge order={order} />{' '}
              {order.is_test && (
                <>
                  <span className="order-badge tone-amber" title="Tester booking: ₹1, test partners only, no partner payout">
                    Test booking
                  </span>{' '}
                </>
              )}
              <span className={`order-badge tone-${paymentTone(order.payment_status)}`}>{PAYMENT_LABEL[order.payment_status]}</span>{' '}
              <strong>{inr(order.amount)}</strong>
            </div>
          </div>
          <button type="button" className="catalog-icon-btn" onClick={onClose} aria-label="Close">
            <X size={18} />
          </button>
        </div>

        {order.early_finish_reason && (
          <div className="order-alert">
            <AlertTriangle size={16} />
            <div>
              <b>Finished early</b>
              {order.ends_at && order.completed_at && (
                <> — {minutesLabel(minutesBetween(order.completed_at, order.ends_at))} before the booked time</>
              )}
              <div>“{order.early_finish_reason}”</div>
            </div>
          </div>
        )}
        {overrun && (
          <div className="order-alert is-amber">
            <AlertTriangle size={16} />
            <div>Booked time ended {ago(order.ends_at, now)} — the visit is still open.</div>
          </div>
        )}
        {order.type === 'centre' && (order.status === 'paid' || order.status === 'confirmed') && (order.centre_response === 'declined' || order.centre_response === 'waitlisted') && (
          <div className={`order-alert ${order.centre_response === 'waitlisted' ? 'is-amber' : ''}`}>
            <AlertTriangle size={16} />
            <div>
              <b>{CENTRE_RESPONSE_LABEL[order.centre_response]}</b> — {fmtDateTime(order.centre_response_at)}
              {order.centre_response_note && <div>“{order.centre_response_note}”</div>}
              <div>
                {order.centre_response === 'declined'
                  ? 'Call the family to rebook another centre, or cancel and refund the payment.'
                  : 'The family is waiting for a bed. Follow up with the centre and the family.'}
              </div>
            </div>
          </div>
        )}
        {order.status === 'cancelled' && (
          <div className="order-alert is-grey">
            <Ban size={16} />
            <div>
              <b>Cancelled</b>
              {order.cancel_reason && <> — {order.cancel_reason}</>}
              {order.payment_status === 'paid' && (
                <div className="order-refund-row">
                  Refund not marked yet. Issue it in the Cashfree dashboard for order <Copyable text={order.cf_order_id} />, then{' '}
                  <button className="link-like" disabled={busy} onClick={() => void markRefunded()}>
                    mark refunded
                  </button>
                  .
                </div>
              )}
            </div>
          </div>
        )}
        {error && <div className="catalog-notice is-error">{error}</div>}
        {notice && <div className="catalog-notice order-ok">{notice}</div>}

        <div className="catalog-tabs" role="tablist">
          {tabs
            .filter((t) => t.show)
            .map((t) => (
              <button key={t.id} className={`catalog-tab ${current === t.id ? 'active' : ''}`} onClick={() => setTab(t.id)}>
                {t.icon} {t.label}
              </button>
            ))}
        </div>

        {current === 'details' && (
          <div className="order-detail-layout">
            <div className="partner-review-grid">
              <section>
                <h3>Customer</h3>
                <dl className="partner-dl">
                  <dt>Name</dt>
                  <dd>{order.contact_name || '—'}</dd>
                  <dt>Phone</dt>
                  <dd>
                    {order.contact_phone ? (
                      <a className="partner-phone" href={`tel:${order.contact_phone}`}>
                        <Phone size={11} /> {order.contact_phone}
                      </a>
                    ) : (
                      '—'
                    )}
                  </dd>
                </dl>
              </section>
              <section>
                <h3>Patient</h3>
                <dl className="partner-dl">
                  <dt>Name</dt>
                  <dd>{p.name || '—'}</dd>
                  <dt>Age / gender</dt>
                  <dd>{[p.age, p.gender].filter(Boolean).join(' / ') || '—'}</dd>
                  <dt>Notes</dt>
                  <dd>{p.notes || '—'}</dd>
                </dl>
              </section>
              <section>
                <h3>Address</h3>
                <dl className="partner-dl">
                  <dt>Address</dt>
                  <dd>{order.address || '—'}</dd>
                  <dt>Area</dt>
                  <dd>{[order.locality, order.city].filter(Boolean).join(', ') || '—'}</dd>
                  <dt>Lat / lng</dt>
                  <dd>
                    {order.lat != null && order.lng != null ? `${order.lat.toFixed(5)}, ${order.lng.toFixed(5)}` : 'Not shared'}{' '}
                    {(order.address || home) && (
                      <a className="link-like" href={mapsLink} target="_blank" rel="noreferrer">
                        Open map <ExternalLink size={10} />
                      </a>
                    )}
                  </dd>
                </dl>
              </section>
              <section>
                <h3>Booking</h3>
                <dl className="partner-dl">
                  <dt>Type</dt>
                  <dd>{kindTitle(order)}</dd>
                  <dt>Slot</dt>
                  <dd>
                    {order.slot || '—'}
                    {order.is_instant && <span className="catalog-badge">Instant</span>}
                  </dd>
                  {isVisit && (
                    <>
                      <dt>Duration</dt>
                      <dd>{minutesLabel(order.duration_minutes)}</dd>
                    </>
                  )}
                  {order.type === 'centre' && (
                    <>
                      <dt>Centre response</dt>
                      <dd>
                        {order.centre_response ? (
                          <>
                            <span className={`order-badge tone-${centreResponseTone(order.centre_response)}`}>
                              {CENTRE_RESPONSE_LABEL[order.centre_response]}
                            </span>{' '}
                            <span className="date-sub">{fmtDateTime(order.centre_response_at)}</span>
                            {order.centre_response_note && <div>“{order.centre_response_note}”</div>}
                          </>
                        ) : order.payment_status === 'paid' ? (
                          <span className="date-sub">Waiting for the centre</span>
                        ) : (
                          '—'
                        )}
                      </dd>
                    </>
                  )}
                  <dt>Updated</dt>
                  <dd>{fmtDateTime(order.updated_at)}</dd>
                </dl>
              </section>
            </div>

            <div className="partner-review-grid">
              <section>
                <h3>What was booked</h3>
                <JsonView value={order.item} />
              </section>
              <section>
                <h3>Bill</h3>
                <table className="order-bill">
                  <tbody>
                    {(order.lines ?? []).map((l, i) => (
                      <tr key={i}>
                        <td>{l.label}</td>
                        <td>{inr(l.amount)}</td>
                      </tr>
                    ))}
                    <tr className="is-sub">
                      <td>Subtotal</td>
                      <td>{inr(order.subtotal)}</td>
                    </tr>
                    {Number(order.discount) > 0 && (
                      <tr className="is-sub">
                        <td>Discount</td>
                        <td>− {inr(order.discount)}</td>
                      </tr>
                    )}
                    <tr className="is-total">
                      <td>Total</td>
                      <td>{inr(order.amount)}</td>
                    </tr>
                  </tbody>
                </table>
              </section>
              <section>
                <h3>Payment (Cashfree)</h3>
                <dl className="partner-dl">
                  <dt>Status</dt>
                  <dd>
                    <span className={`order-badge tone-${paymentTone(order.payment_status)}`}>{PAYMENT_LABEL[order.payment_status]}</span>
                  </dd>
                  <dt>Method</dt>
                  <dd>{order.payment_method || '—'}</dd>
                  <dt>Paid at</dt>
                  <dd>{fmtDateTime(order.paid_at)}</dd>
                  <dt>CF order</dt>
                  <dd>
                    <Copyable text={order.cf_order_id} />
                  </dd>
                  <dt>CF payment</dt>
                  <dd>
                    <Copyable text={order.cf_payment_id} />
                  </dd>
                </dl>
              </section>
            </div>

            <div className="partner-review-grid">
              {isVisit && (
                <section>
                  <h3>Visit</h3>
                  <dl className="partner-dl">
                    <dt>Partner</dt>
                    <dd>
                      {order.partner ? (
                        <>
                          <b>{order.partner.display_name}</b>
                          {order.partner.phone && (
                            <div>
                              <a className="partner-phone" href={`tel:${order.partner.phone}`}>
                                {order.partner.phone}
                              </a>
                            </div>
                          )}
                        </>
                      ) : (
                        <span className="order-badge tone-amber">Not assigned</span>
                      )}
                    </dd>
                    <dt>Assigned</dt>
                    <dd>{fmtDateTime(order.assigned_at)}</dd>
                    <dt>On the way</dt>
                    <dd>{fmtDateTime(order.en_route_at)}</dd>
                    <dt>Arrived</dt>
                    <dd>{fmtDateTime(order.arrived_at)}</dd>
                    <dt>Started (OTP)</dt>
                    <dd>{fmtDateTime(order.started_at)}</dd>
                    <dt>Booked end</dt>
                    <dd>{fmtDateTime(order.ends_at)}</dd>
                    <dt>Completed</dt>
                    <dd>{fmtDateTime(order.completed_at)}</dd>
                    <dt>Duration</dt>
                    <dd>
                      {minutesLabel(order.duration_minutes)} booked
                      {actual != null && <> · {minutesLabel(actual)} actual</>}
                    </dd>
                    {order.early_finish_reason && (
                      <>
                        <dt>Early finish</dt>
                        <dd className="order-early">{order.early_finish_reason}</dd>
                      </>
                    )}
                  </dl>
                </section>
              )}
              <section>
                <h3>Status history</h3>
                {events.length === 0 ? (
                  <p className="date-sub">No events.</p>
                ) : (
                  <ol className="order-timeline">
                    {events.map((e) => (
                      <li key={e.id}>
                        <div>
                          <OrderBadge order={{ type: order.type, status: e.status as OrderRecord['status'] }} history />{' '}
                          <span className="date-sub">
                            {ACTOR_LABEL[e.actor] ?? e.actor} · {fmtDateTime(e.created_at)}
                          </span>
                        </div>
                        {e.note && <div className="order-timeline-note">{e.note}</div>}
                      </li>
                    ))}
                  </ol>
                )}
              </section>
              <section>
                <h3>Feedback</h3>
                {order.rating ? (
                  <>
                    <span className="partner-rating">
                      {Array.from({ length: order.rating }, (_, i) => (
                        <Star key={i} size={13} />
                      ))}{' '}
                      {order.rating}/5
                    </span>
                    <p className="order-review">{order.review || <span className="date-sub">No written review.</span>}</p>
                  </>
                ) : (
                  <p className="date-sub">{order.status === 'completed' ? 'Not rated yet.' : 'Customers rate after completion.'}</p>
                )}
              </section>
            </div>

            <div className="partner-review-grid">
              <section>
                <h3>Actions</h3>
                <div className="order-actions">
                  {next && (
                    <div className="order-action-row">
                      <input
                        className="catalog-inline-input"
                        placeholder="Note (optional)"
                        value={stepNote}
                        onChange={(e) => setStepNote(e.target.value)}
                      />
                      <button
                        className="btn-sm-primary"
                        disabled={busy}
                        onClick={() => void rpc(next, `Marked ${statusLabel(order.type, next).toLowerCase()}`, stepNote.trim())}
                      >
                        <CheckCircle2 size={13} /> Mark {statusLabel(order.type, next).toLowerCase()}
                      </button>
                    </div>
                  )}
                  {isVisit && order.status === 'paid' && (
                    <button className="btn-sm-primary" onClick={() => setTab('assign')}>
                      <UserPlus size={13} /> Assign a {order.visit_kind ?? 'partner'}
                    </button>
                  )}
                  {isVisit && order.status === 'in_progress' && (
                    <button
                      className="btn-sm-outline"
                      disabled={busy}
                      onClick={() => {
                        const why = window.prompt('Close this visit as completed? Reason for the timeline:');
                        if (why != null) void rpc('completed', 'Visit closed by admin', why.trim() || 'Closed by admin');
                      }}
                    >
                      <CheckCircle2 size={13} /> Close visit as completed
                    </button>
                  )}
                  {canCancel(order.status) && !cancelOpen && (
                    <button className="btn-sm-outline is-danger" onClick={() => setCancelOpen(true)}>
                      <Ban size={13} /> Cancel booking
                    </button>
                  )}
                  {!canCancel(order.status) && <p className="date-sub">This booking is closed.</p>}
                  {cancelOpen && (
                    <div className="order-cancel">
                      <label className="catalog-field">
                        <span>Reason (shown in the timeline)</span>
                        <textarea rows={2} value={cancelReason} onChange={(e) => setCancelReason(e.target.value)} />
                      </label>
                      {order.payment_status === 'paid' && (
                        <p className="date-sub">
                          Cancelling doesn’t refund the customer. Issue the refund of {inr(order.amount)} in the Cashfree dashboard
                          for order <Copyable text={order.cf_order_id} />, then mark it refunded here.
                        </p>
                      )}
                      <div className="order-action-row">
                        <button className="btn-sm-outline" onClick={() => setCancelOpen(false)}>
                          Keep booking
                        </button>
                        <button
                          className="btn-sm-primary order-danger"
                          disabled={busy || cancelReason.trim().length < 3}
                          onClick={() => {
                            void rpc('cancelled', 'Booking cancelled', cancelReason.trim()).then(() => setCancelOpen(false));
                          }}
                        >
                          <Ban size={13} /> Cancel {order.code}
                        </button>
                      </div>
                    </div>
                  )}
                </div>
              </section>
              <section>
                <h3>Admin note (internal)</h3>
                <textarea
                  className="catalog-inline-input order-note"
                  rows={3}
                  value={note}
                  onChange={(e) => {
                    setNote(e.target.value);
                    dirtyRef.current = true;
                    setNoteDirty(true);
                  }}
                  placeholder="Only admins see this"
                />
                <div className="order-action-row">
                  <button className="btn-sm-primary" disabled={busy || !noteDirty} onClick={() => void saveNote()}>
                    Save note
                  </button>
                </div>
              </section>
            </div>
          </div>
        )}

        {current === 'assign' && (
          <AssignPartner
            order={order}
            onAssigned={() => {
              setNotice('Partner assigned — they see the visit in their app now.');
              setTab('details');
              void load();
            }}
          />
        )}

        {current === 'map' && (
          <div className="order-map-wrap">
            <div className="order-map-meta">
              <span>
                🏠 {home ? (order.lat != null ? 'Patient location (shared)' : 'Patient address (geocoded)') : 'Patient location unknown'}
              </span>
              <span>
                <span className="ops-dot" />{' '}
                {loc
                  ? `${order.partner?.display_name ?? 'Partner'} · updated ${ago(loc.updated_at, now)} (${fmtDateTime(loc.updated_at)})`
                  : isActiveVisit
                    ? 'No GPS from the partner yet'
                    : 'Live location is only shared while a visit is active'}
              </span>
            </div>
            <OpsMap pins={pins} lines={lines} className="is-tall" />
          </div>
        )}

        {current === 'report' && <VisitReportView order={order} />}
      </div>
    </div>
  );
};
