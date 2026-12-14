import React, { useEffect, useMemo, useState } from 'react';
import { MapPin, Search, Star, UserCheck } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { ACTIVE_VISIT_STATUSES, VISIT_KIND_LABEL, type OrderRecord } from '../../lib/orders';

// Picks an approved partner of the visit's kind (a nurse visit can also go to
// a caregiver — caregiver services are booked as nurse visits) and calls
// admin_assign_partner (also used to reassign — that resets the trip and the
// OTP lock server-side). A partner the customer booked from their profile
// (item.requestedPartnerId) is listed first.

type Candidate = {
  id: string;
  kind: string;
  display_name: string;
  city: string;
  locality: string;
  experience_years: number;
  employment_type: string;
  rating: number | null;
  review_count: number;
  is_available: boolean;
  phone: string;
  details: { availability?: Record<string, string[]> } | null;
};

// Freelancers' open dates & times (partners.details.availability, set in the
// partner app / portal). Full-time partners have no calendar — ALLCURO rosters them.
const SLOT_LABEL: Record<string, string> = { morning: 'Morning', afternoon: 'Afternoon', evening: 'Evening', night: 'Night' };
const isoToday = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

/** "Today: Morning, Evening" / "Next free Fri 5 Dec" / "No dates open" — null for full-time partners. */
function freeSummary(c: Candidate): { text: string; today: boolean } | null {
  if (c.employment_type?.toLowerCase() === 'full-time') return null;
  const today = isoToday();
  const raw = c.details?.availability ?? {};
  const dates = Object.keys(raw)
    .filter((d) => d >= today && Array.isArray(raw[d]) && raw[d].length > 0)
    .sort();
  if (!dates.length) return { text: 'No dates open', today: false };
  const slots = (d: string) => (raw[d].length >= 4 ? 'whole day' : raw[d].map((k) => SLOT_LABEL[k] ?? k).join(', '));
  if (dates[0] === today) return { text: `Free today: ${slots(today)}`, today: true };
  const label = new Date(`${dates[0]}T00:00:00`).toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short' });
  return { text: `Next free ${label}: ${slots(dates[0])}`, today: false };
}

type Sort = 'near' | 'free' | 'rating' | 'experience';

const norm = (s: string) => s.trim().toLowerCase();

interface Props {
  order: OrderRecord;
  onAssigned: (o: OrderRecord) => void;
}

export const AssignPartner: React.FC<Props> = ({ order, onAssigned }) => {
  const [rows, setRows] = useState<Candidate[] | null>(null);
  const [busyCount, setBusyCount] = useState<Record<string, number>>({});
  const [error, setError] = useState<string | null>(null);
  const [query, setQuery] = useState('');
  const [sort, setSort] = useState<Sort>('near');
  const [onlyAvailable, setOnlyAvailable] = useState(false);
  const [note, setNote] = useState('');
  const [saving, setSaving] = useState<string | null>(null);
  const requestedId = typeof order.item?.requestedPartnerId === 'string' ? order.item.requestedPartnerId : null;

  useEffect(() => {
    if (!order.visit_kind) return;
    let live = true;
    void (async () => {
      const [p, active] = await Promise.all([
        supabase
          .from('partners')
          .select('id, kind, display_name, city, locality, experience_years, employment_type, rating, review_count, is_available, phone, details')
          .eq('status', 'approved')
          .eq('is_active', true)
          .in('kind', order.visit_kind === 'nurse' ? ['nurse', 'caregiver'] : [order.visit_kind]),
        supabase.from('orders').select('partner_id').not('partner_id', 'is', null).in('status', ACTIVE_VISIT_STATUSES),
      ]);
      if (!live) return;
      setError(p.error?.message ?? active.error?.message ?? null);
      setRows((p.data as Candidate[]) ?? []);
      const counts: Record<string, number> = {};
      for (const r of (active.data as { partner_id: string }[]) ?? []) counts[r.partner_id] = (counts[r.partner_id] ?? 0) + 1;
      setBusyCount(counts);
    })();
    return () => {
      live = false;
    };
  }, [order.visit_kind]);

  const proximity = (c: Candidate) =>
    norm(c.city) && norm(c.city) === norm(order.city)
      ? norm(c.locality) && norm(c.locality) === norm(order.locality)
        ? 2
        : 1
      : 0;

  const list = useMemo(() => {
    const q = norm(query);
    const out = (rows ?? []).filter(
      (c) =>
        (!onlyAvailable || c.is_available) &&
        (!q || `${c.display_name} ${c.city} ${c.locality} ${c.phone}`.toLowerCase().includes(q)),
    );
    const busy = (c: Candidate) => busyCount[c.id] ?? 0;
    const asked = (c: Candidate) => Number(c.id === requestedId);
    const cmp: Record<Sort, (a: Candidate, b: Candidate) => number> = {
      near: (a, b) =>
        proximity(b) - proximity(a) ||
        Number(b.is_available) - Number(a.is_available) ||
        busy(a) - busy(b) ||
        (b.rating ?? 0) - (a.rating ?? 0),
      free: (a, b) => busy(a) - busy(b) || Number(b.is_available) - Number(a.is_available) || proximity(b) - proximity(a),
      rating: (a, b) => (b.rating ?? 0) - (a.rating ?? 0) || b.review_count - a.review_count,
      experience: (a, b) => b.experience_years - a.experience_years,
    };
    return out.sort((a, b) => asked(b) - asked(a) || cmp[sort](a, b));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [rows, busyCount, query, sort, onlyAvailable, order.city, order.locality, requestedId]);

  const assign = async (c: Candidate) => {
    const re = order.partner_id && order.partner_id !== c.id;
    if (re && !window.confirm(`Reassign ${order.code} to ${c.display_name}? The current partner's trip is reset.`)) return;
    setSaving(c.id);
    setError(null);
    const { data, error: err } = await supabase.rpc('admin_assign_partner', {
      p_order: order.id,
      p_partner: c.id,
      p_note: note.trim(),
    });
    setSaving(null);
    if (err) return setError(err.message);
    setNote('');
    onAssigned({ ...order, ...(data as OrderRecord) });
  };

  if (!order.visit_kind) return <p className="date-sub">This visit has no partner type.</p>;

  return (
    <div className="assign-box">
      <div className="catalog-toolbar">
        <div className="catalog-chips">
          {(
            [
              ['near', 'Same area first'],
              ['free', 'Least busy'],
              ['rating', 'Rating'],
              ['experience', 'Experience'],
            ] as [Sort, string][]
          ).map(([k, label]) => (
            <button key={k} className={`catalog-chip ${sort === k ? 'active' : ''}`} onClick={() => setSort(k)}>
              {label}
            </button>
          ))}
          <label className="catalog-check assign-only">
            <input type="checkbox" checked={onlyAvailable} onChange={(e) => setOnlyAvailable(e.target.checked)} />
            Taking bookings only
          </label>
        </div>
        <label className="catalog-search">
          <Search size={14} />
          <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder={`Search ${VISIT_KIND_LABEL[order.visit_kind].toLowerCase()}s`} />
        </label>
      </div>

      <label className="catalog-field">
        <span>Note for the timeline (optional)</span>
        <input value={note} onChange={(e) => setNote(e.target.value)} placeholder={`e.g. Closest available ${order.visit_kind}`} />
      </label>

      {error && <div className="catalog-notice is-error">{error}</div>}

      {rows === null ? (
        <div className="catalog-empty">Loading partners…</div>
      ) : list.length === 0 ? (
        <div className="catalog-empty">
          {rows.length ? 'Nobody matches.' : `No approved ${VISIT_KIND_LABEL[order.visit_kind].toLowerCase()}s yet.`}
        </div>
      ) : (
        <div className="table-scroll assign-table">
          <table className="custom-data-table">
            <thead>
              <tr>
                <th>Partner</th>
                <th>Area</th>
                <th>Experience</th>
                <th>Rating</th>
                <th>Status / free</th>
                <th>Active visits</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {list.map((c) => {
                const near = proximity(c);
                const current = order.partner_id === c.id;
                const busy = busyCount[c.id] ?? 0;
                return (
                  <tr key={c.id} className={current ? 'assign-current' : ''}>
                    <td>
                      <div className="partner-name-bold">{c.display_name || 'Unnamed'}</div>
                      <div className="date-sub">
                        {c.phone || '—'}
                        {c.kind === 'caregiver' && ' · Caregiver'}
                      </div>
                      {c.id === requestedId && <span className="order-badge tone-purple">Booked by the customer</span>}
                    </td>
                    <td>
                      <div>{[c.locality, c.city].filter(Boolean).join(', ') || '—'}</div>
                      {near > 0 && (
                        <span className="order-badge tone-green">
                          <MapPin size={11} /> {near === 2 ? 'Same locality' : 'Same city'}
                        </span>
                      )}
                    </td>
                    <td>
                      <div>{c.experience_years} yr</div>
                      <div className="date-sub">{c.employment_type || '—'}</div>
                    </td>
                    <td>
                      {c.rating != null ? (
                        <span className="partner-rating">
                          <Star size={12} /> {Number(c.rating).toFixed(1)}
                          <span className="date-sub"> ({c.review_count})</span>
                        </span>
                      ) : (
                        <span className="date-sub">New</span>
                      )}
                    </td>
                    <td>
                      <span className={`order-badge ${c.is_available ? 'tone-green' : 'tone-grey'}`}>
                        {c.is_available ? 'Available' : 'Paused'}
                      </span>
                      {(() => {
                        const free = freeSummary(c);
                        return free ? (
                          <div className={free.today ? 'txn-id-bold' : 'date-sub'}>{free.text}</div>
                        ) : (
                          <div className="date-sub">Rostered by ALLCURO</div>
                        );
                      })()}
                    </td>
                    <td className={busy ? 'txn-id-bold' : 'date-sub'}>{busy}</td>
                    <td>
                      {current ? (
                        <span className="order-badge tone-blue">
                          <UserCheck size={11} /> Assigned
                        </span>
                      ) : (
                        <button className="btn-sm-primary" disabled={saving !== null} onClick={() => void assign(c)}>
                          {saving === c.id ? 'Assigning…' : order.partner_id ? 'Reassign' : 'Assign'}
                        </button>
                      )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
};
