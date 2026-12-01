import React, { useState } from 'react';
import { BellRing, CheckCircle2, ExternalLink, Hand, MapPin, Phone, Siren } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { ago, fmtDateTime } from '../../lib/orders';
import { SOS_LABEL, mapsLink, sosTone, type SosAlert } from '../../lib/features';
import type { SosOrder, SosPartner } from '../../lib/useSos';

// SOS alerts from the customer and partner apps (public.sos_alerts), open
// first. Acknowledge / resolve go through admin_update_sos, which also
// notifies whoever raised it.

interface Props {
  alerts: SosAlert[] | null;
  orders: Record<string, SosOrder>;
  partners: Record<string, SosPartner>;
  error: string | null;
  now: number;
  focusId: string | null;
  onOpenOrder: (id: string) => void;
  onChanged: (a: SosAlert) => void;
}

const notifyState = () => (typeof Notification === 'undefined' ? 'unsupported' : Notification.permission);

export const SosPanel: React.FC<Props> = ({ alerts, orders, partners, error, now, focusId, onOpenOrder, onChanged }) => {
  const [showResolved, setShowResolved] = useState(false);
  const [perm, setPerm] = useState(notifyState);
  const all = alerts ?? [];
  const open = all.filter((a) => a.status === 'open');
  const active = all.filter((a) => a.status !== 'resolved');
  const resolved = all.filter((a) => a.status === 'resolved');
  const shown = showResolved ? all : active;

  return (
    <div className="sos-section">
      {open.length > 0 && (
        <div className="sos-banner" role="alert">
          <Siren size={22} />
          <div>
            <b>
              {open.length} open SOS alert{open.length === 1 ? '' : 's'}
            </b>
            <span> — call the person now, then acknowledge so they know help is coming.</span>
          </div>
        </div>
      )}

      <div className="white-card-box">
        <div className="box-header-row">
          <div className="box-title-flex">
            <Siren size={16} className="title-icon sos-icon" />
            <span className="box-title">
              SOS alerts ({active.length} active{resolved.length ? `, ${resolved.length} resolved` : ''})
            </span>
          </div>
          <div className="catalog-row-actions">
            {perm === 'default' && (
              <button
                className="btn-sm-outline"
                onClick={() => void Notification.requestPermission().then(() => setPerm(notifyState()))}
                title="Get a desktop notification when a new SOS comes in"
              >
                <BellRing size={13} /> Enable desktop alerts
              </button>
            )}
            {perm === 'denied' && <span className="date-sub">Desktop alerts blocked in this browser</span>}
            {resolved.length > 0 && (
              <button className="btn-sm-outline" onClick={() => setShowResolved((v) => !v)}>
                {showResolved ? 'Hide resolved' : 'Show resolved'}
              </button>
            )}
          </div>
        </div>

        {error && <div className="catalog-notice is-error">{error}</div>}
        {alerts === null ? (
          <p className="date-sub">Loading alerts…</p>
        ) : shown.length === 0 ? (
          <p className="date-sub">No active SOS alerts. New ones appear here instantly, with a sound and a banner.</p>
        ) : (
          <ul className="sos-list">
            {shown.map((a) => (
              <SosItem
                key={a.id}
                alert={a}
                order={a.order_id ? orders[a.order_id] : undefined}
                partner={a.partner_id ? partners[a.partner_id] : undefined}
                now={now}
                focused={focusId === a.id}
                onOpenOrder={onOpenOrder}
                onChanged={onChanged}
              />
            ))}
          </ul>
        )}
      </div>
    </div>
  );
};

const SosItem: React.FC<{
  alert: SosAlert;
  order?: SosOrder;
  partner?: SosPartner;
  now: number;
  focused: boolean;
  onOpenOrder: (id: string) => void;
  onChanged: (a: SosAlert) => void;
}> = ({ alert: a, order, partner, now, focused, onOpenOrder, onChanged }) => {
  const [resolving, setResolving] = useState(false);
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const update = async (status: 'acknowledged' | 'resolved') => {
    setBusy(true);
    setError(null);
    const { data, error: err } = await supabase.rpc('admin_update_sos', { p_alert: a.id, p_status: status, p_note: note.trim() });
    setBusy(false);
    if (err) return setError(err.message);
    setResolving(false);
    onChanged(data as SosAlert);
  };

  const who =
    a.raised_as === 'partner'
      ? { label: 'Partner', name: partner?.display_name ?? 'Partner', phone: partner?.phone }
      : { label: 'Customer', name: order?.contact_name || 'Customer', phone: order?.contact_phone };

  return (
    <li id={`sos-${a.id}`} className={`sos-item is-${a.status} ${focused ? 'is-focused' : ''}`}>
      <div className="sos-item-head">
        <span className={`order-badge tone-${sosTone(a.status)}`}>{SOS_LABEL[a.status]}</span>
        <span className="sos-who">
          {who.label}: <b>{who.name}</b>
        </span>
        {who.phone && (
          <a className="btn-sm-outline" href={`tel:${who.phone}`}>
            <Phone size={12} /> {who.phone}
          </a>
        )}
        <span className="date-sub sos-time" title={fmtDateTime(a.created_at)}>
          {ago(a.created_at, now)}
        </span>
      </div>

      {a.note && <p className="sos-note">“{a.note}”</p>}

      <div className="sos-meta">
        {a.order_id ? (
          <button className="link-like" onClick={() => onOpenOrder(a.order_id!)}>
            Booking <code>{order?.code ?? '…'}</code> <ExternalLink size={11} />
          </button>
        ) : (
          <span className="date-sub">No booking (raised by the partner)</span>
        )}
        {a.raised_as === 'customer' && partner && (
          <span className="date-sub">
            Partner on the visit: {partner.display_name}
            {partner.phone ? ` · ${partner.phone}` : ''}
          </span>
        )}
        {a.lat != null && a.lng != null ? (
          <a className="link-like" href={mapsLink(a.lat, a.lng)} target="_blank" rel="noopener noreferrer">
            <MapPin size={12} /> {a.lat.toFixed(5)}, {a.lng.toFixed(5)} — open in Google Maps
          </a>
        ) : (
          <span className="date-sub">
            No device location{order ? ` · booking address: ${[order.address, order.locality, order.city].filter(Boolean).join(', ')}` : ''}
          </span>
        )}
      </div>

      {a.status !== 'open' && (
        <div className="date-sub">
          {a.acknowledged_at && `Acknowledged ${fmtDateTime(a.acknowledged_at)}`}
          {a.resolved_at && ` · Resolved ${fmtDateTime(a.resolved_at)}`}
          {a.resolution_note && ` — ${a.resolution_note}`}
        </div>
      )}

      {a.status !== 'resolved' &&
        (resolving ? (
          <div className="sos-resolve">
            <textarea
              rows={2}
              value={note}
              onChange={(e) => setNote(e.target.value)}
              placeholder="What happened / what was done (sent to the person who raised it)"
              autoFocus
            />
            <div className="catalog-row-actions">
              <button className="btn-sm-outline" onClick={() => setResolving(false)} disabled={busy}>
                Cancel
              </button>
              <button className="btn-sm-primary" onClick={() => void update('resolved')} disabled={busy}>
                <CheckCircle2 size={13} /> {busy ? 'Saving…' : 'Resolve'}
              </button>
            </div>
          </div>
        ) : (
          <div className="catalog-row-actions sos-actions">
            {a.status === 'open' && (
              <button className="btn-sm-primary is-sos" onClick={() => void update('acknowledged')} disabled={busy}>
                <Hand size={13} /> {busy ? 'Saving…' : 'Acknowledge'}
              </button>
            )}
            <button className="btn-sm-outline" onClick={() => setResolving(true)} disabled={busy}>
              <CheckCircle2 size={13} /> Resolve…
            </button>
          </div>
        ))}
      {error && <div className="catalog-notice is-error">{error}</div>}
    </li>
  );
};
