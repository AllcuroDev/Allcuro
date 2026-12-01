import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { AlertTriangle, MapPinned, RefreshCw, Siren, UserPlus } from 'lucide-react';
import { supabase } from '../lib/supabase';
import {
  ACTIVE_VISIT_STATUSES,
  ORDER_SELECT,
  ago,
  channelName,
  debounce,
  fmtDateTime,
  fmtTime,
  kindTitle,
  type OrderRecord,
} from '../lib/orders';
import type { LatLng } from '../lib/googleMaps';
import { useOrderHomes, usePartnerLocations } from '../lib/useOrderMaps';
import { OpsMap, type MapPin } from './orders/OpsMap';
import { OrderBadge, OrderDetail } from './orders/OrderDetail';
import { EmptyState } from './EmptyState';

// Home visits happening now: assigned / on the way / arrived / in progress,
// on a live map (patient addresses + partners' GPS from partner_locations),
// plus paid visits still waiting for a partner. SOS alerts have no backend yet.

export const LiveOperationsView: React.FC = () => {
  const [rows, setRows] = useState<OrderRecord[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [openId, setOpenId] = useState<string | null>(null);
  const [now, setNow] = useState(() => Date.now());

  const load = useCallback(async () => {
    const { data, error: err } = await supabase
      .from('orders')
      .select(ORDER_SELECT)
      .eq('type', 'visit')
      .in('status', ['paid', ...ACTIVE_VISIT_STATUSES])
      .order('created_at', { ascending: true });
    setError(err?.message ?? null);
    setRows((data as OrderRecord[]) ?? []);
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
    const reload = debounce(() => void load());
    const ch = supabase
      .channel(channelName('admin-live-ops'))
      .on('postgres_changes', { event: '*', schema: 'public', table: 'orders' }, reload)
      .subscribe();
    const t = setInterval(() => setNow(Date.now()), 30000);
    return () => {
      reload.cancel();
      clearInterval(t);
      void supabase.removeChannel(ch);
    };
  }, [load]);

  const active = useMemo(() => (rows ?? []).filter((o) => ACTIVE_VISIT_STATUSES.includes(o.status)), [rows]);
  const waiting = useMemo(() => (rows ?? []).filter((o) => o.status === 'paid'), [rows]);
  const homes = useOrderHomes(active);
  const locations = usePartnerLocations(null);

  const { pins, lines } = useMemo(() => {
    const pins: MapPin[] = [];
    const lines: [LatLng, LatLng][] = [];
    for (const o of active) {
      const home = homes[o.id];
      const loc = locations[o.id];
      if (home) pins.push({ id: o.id, at: home, kind: 'home', title: `${o.code} — ${o.patient?.name || o.contact_name}` });
      if (loc) {
        const at = { lat: loc.lat, lng: loc.lng };
        pins.push({ id: o.id, at, kind: 'partner', title: `${o.partner?.display_name ?? 'Partner'} (${o.code})` });
        if (home) lines.push([at, home]);
      }
    }
    return { pins, lines };
  }, [active, homes, locations]);

  const overrun = (o: OrderRecord) => o.status === 'in_progress' && !!o.ends_at && Date.parse(o.ends_at) < now;

  return (
    <div className="live-ops-layout">
      <div className="view-header-row">
        <div>
          <h1 className="view-title">Live Shifts &amp; SOS</h1>
          <p className="view-subtitle">Home visits happening now, with partners’ live GPS. Updates in real time.</p>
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
          <span className="payout-metric-label">Active visits</span>
          <div className="payout-metric-val">{rows ? active.length : '—'}</div>
          <span className="payout-metric-sub">{active.filter((o) => o.status === 'in_progress').length} in progress</span>
        </div>
        <div className={`payout-metric-card ${waiting.length ? 'overview-metric is-attention' : ''}`}>
          <span className="payout-metric-label">Needs assignment</span>
          <div className="payout-metric-val">{rows ? waiting.length : '—'}</div>
          <span className="payout-metric-sub">Paid, no partner yet</span>
        </div>
        <div className="payout-metric-card">
          <span className="payout-metric-label">Sharing live GPS</span>
          <div className="payout-metric-val">{rows ? active.filter((o) => locations[o.id]).length : '—'}</div>
          <span className="payout-metric-sub">of {active.length} active</span>
        </div>
        <div className="payout-metric-card">
          <span className="payout-metric-label">Past booked time</span>
          <div className="payout-metric-val">{rows ? active.filter(overrun).length : '—'}</div>
          <span className="payout-metric-sub">In progress beyond ends_at</span>
        </div>
      </div>

      {rows && rows.length === 0 ? (
        <EmptyState icon={MapPinned} title="No live visits right now">
          Paid home visits appear here to assign, then stay on the map while the partner travels and the visit runs.
        </EmptyState>
      ) : (
        <div className="live-ops-grid">
          <div className="white-card-box">
            <div className="box-header-row">
              <div className="box-title-flex">
                <MapPinned size={16} className="title-icon" />
                <span className="box-title">Live map</span>
              </div>
              <span className="date-sub">🏠 patient · ● partner</span>
            </div>
            <OpsMap pins={pins} lines={lines} onPinClick={setOpenId} className="is-tall" />
          </div>

          <div className="white-card-box live-ops-list">
            {waiting.length > 0 && (
              <>
                <div className="box-header-row">
                  <div className="box-title-flex">
                    <UserPlus size={16} className="title-icon" />
                    <span className="box-title">Needs assignment ({waiting.length})</span>
                  </div>
                </div>
                <ul className="live-visit-list">
                  {waiting.map((o) => (
                    <li key={o.id}>
                      <button className="live-visit-item is-waiting" onClick={() => setOpenId(o.id)}>
                        <div>
                          <b>{o.code}</b> · {kindTitle(o)}
                          <div className="date-sub">
                            {o.patient?.name || o.contact_name} · {[o.locality, o.city].filter(Boolean).join(', ')}
                          </div>
                          <div className="date-sub">
                            {o.slot} · paid {ago(o.paid_at ?? o.created_at, now)}
                          </div>
                        </div>
                        <span className="btn-sm-primary">Assign</span>
                      </button>
                    </li>
                  ))}
                </ul>
              </>
            )}

            <div className="box-header-row live-ops-sub">
              <div className="box-title-flex">
                <span className="box-title">Active visits ({active.length})</span>
              </div>
            </div>
            {active.length === 0 ? (
              <p className="date-sub">No partner is on a visit right now.</p>
            ) : (
              <ul className="live-visit-list">
                {active.map((o) => {
                  const loc = locations[o.id];
                  return (
                    <li key={o.id}>
                      <button className="live-visit-item" onClick={() => setOpenId(o.id)}>
                        <div>
                          <b>{o.code}</b> · {o.partner?.display_name ?? 'Partner'} <OrderBadge order={o} />
                          <div className="date-sub">
                            {o.patient?.name || o.contact_name} · {[o.locality, o.city].filter(Boolean).join(', ')}
                          </div>
                          <div className="date-sub">
                            {o.status === 'in_progress'
                              ? `Started ${fmtTime(o.started_at)} · ends ${fmtTime(o.ends_at)}`
                              : `Assigned ${fmtDateTime(o.assigned_at)}`}
                            {' · '}
                            {loc ? `GPS ${ago(loc.updated_at, now)}` : 'no GPS yet'}
                          </div>
                          {overrun(o) && (
                            <div className="order-flag">
                              <AlertTriangle size={11} /> Past booked time ({ago(o.ends_at, now)})
                            </div>
                          )}
                        </div>
                      </button>
                    </li>
                  );
                })}
              </ul>
            )}
          </div>
        </div>
      )}

      <div className="overview-bookings">
        <EmptyState icon={Siren} title="SOS alerts aren’t connected yet">
          Emergency alerts from the partner and customer apps will appear here with one-tap call once that backend exists.
          Until then, use the phone numbers on each visit.
        </EmptyState>
      </div>

      {openId && <OrderDetail orderId={openId} onClose={() => setOpenId(null)} />}
    </div>
  );
};
