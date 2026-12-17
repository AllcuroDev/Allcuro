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
  details: { engagement?: string } | null;
  is_tester: boolean;
};

type Window = { partner_id: string; starts_at: string; ends_at: string };

const TZ = 'Asia/Kolkata';
const istDay = (iso: string | Date) =>
  new Intl.DateTimeFormat('en-CA', { timeZone: TZ, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(iso));
const istTime = (iso: string) => new Date(iso).toLocaleTimeString('en-IN', { timeZone: TZ, hour: 'numeric', minute: '2-digit' });
const windowText = (w: Window) => {
  const day = istDay(w.starts_at);
  const label =
    day === istDay(new Date())
      ? 'Today'
      : new Date(w.starts_at).toLocaleDateString('en-IN', { timeZone: TZ, weekday: 'short', day: 'numeric', month: 'short' });
  return `${label} ${istTime(w.starts_at)} – ${istTime(w.ends_at)}`;
};

/** Freelancers set availability windows (public.partner_availability); full-time partners are rostered by ALLCURO. */
const isFreelance = (c: Candidate) => c.details?.engagement === 'freelance';

/**
 * Whether a freelancer is free at the visit time, else their next window.
 * null for full-time partners (no calendar).
 */
function freeSummary(c: Candidate, windows: Window[], at: Date): { text: string; ok: boolean } | null {
  if (!isFreelance(c)) return null;
  const t = at.getTime();
  const mine = windows.filter((w) => w.partner_id === c.id).sort((a, b) => a.starts_at.localeCompare(b.starts_at));
  const covering = mine.find((w) => new Date(w.starts_at).getTime() <= t && new Date(w.ends_at).getTime() > t);
  if (covering) return { text: `Free at visit time (${windowText(covering)})`, ok: true };
  const next = mine.find((w) => new Date(w.ends_at).getTime() > Date.now());
  return next ? { text: `Not free then · next: ${windowText(next)}`, ok: false } : { text: 'No available times added', ok: false };
}

/** When the visit is for: the customer's picked time when the booking stored it, else now (instant / unknown). */
function visitTime(order: OrderRecord): Date {
  const raw = (order.item as Record<string, unknown> | null)?.slotAt;
  const d = typeof raw === 'string' ? new Date(raw) : null;
  return d && !Number.isNaN(d.getTime()) ? d : new Date();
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
  const [windows, setWindows] = useState<Window[]>([]);
  const [cityKeys, setCityKeys] = useState<Record<string, string>>({});
  const at = useMemo(() => visitTime(order), [order]);
  const requestedId = typeof order.item?.requestedPartnerId === 'string' ? order.item.requestedPartnerId : null;

  useEffect(() => {
    if (!order.visit_kind) return;
    let live = true;
    void (async () => {
      const [p, active] = await Promise.all([
        supabase
          .from('partners')
          .select('id, kind, display_name, city, locality, experience_years, employment_type, rating, review_count, is_available, phone, details, is_tester')
          .eq('status', 'approved')
          .eq('is_active', true)
          // Test bookings go only to test partners, real ones only to real partners (admin_assign_partner checks too).
          .eq('is_tester', order.is_test === true)
          .in('kind', order.visit_kind === 'nurse' ? ['nurse', 'caregiver'] : [order.visit_kind]),
        supabase.from('orders').select('partner_id').not('partner_id', 'is', null).in('status', ACTIVE_VISIT_STATUSES),
      ]);
      if (!live) return;
      const cands = (p.data as Candidate[]) ?? [];
      // Availability windows + city keys (public.city_key, the same matching customers get).
      const cities = [...new Set([order.city ?? '', ...cands.map((c) => c.city ?? '')].map((c) => c.trim()).filter(Boolean))];
      const [w, ...keys] = await Promise.all([
        cands.length
          ? supabase
              .from('partner_availability')
              .select('partner_id, starts_at, ends_at')
              .in('partner_id', cands.map((c) => c.id))
              .gt('ends_at', new Date().toISOString())
          : Promise.resolve({ data: [], error: null }),
        ...cities.map((c) => supabase.rpc('city_key', { p_city: c })),
      ]);
      if (!live) return;
      setWindows((w.data as Window[]) ?? []);
      setCityKeys(Object.fromEntries(cities.map((c, i) => [c, String(keys[i]?.data ?? '')])));
      setError(p.error?.message ?? active.error?.message ?? w.error?.message ?? null);
      setRows(cands);
      const counts: Record<string, number> = {};
      for (const r of (active.data as { partner_id: string }[]) ?? []) counts[r.partner_id] = (counts[r.partner_id] ?? 0) + 1;
      setBusyCount(counts);
    })();
    return () => {
      live = false;
    };
  }, [order.visit_kind, order.city, order.is_test]);

  const keyOf = (city: string | null | undefined) => cityKeys[(city ?? '').trim()] ?? norm(city ?? '');
  const sameCity = (c: Candidate) => Boolean(keyOf(c.city)) && keyOf(c.city) === keyOf(order.city);
  const proximity = (c: Candidate) =>
    sameCity(c) ? (norm(c.locality) && norm(c.locality) === norm(order.locality ?? '') ? 2 : 1) : 0;
  const freeAt = (c: Candidate) => {
    const f = freeSummary(c, windows, at);
    return f == null ? c.is_available : f.ok && c.is_available;
  };

  const list = useMemo(() => {
    const q = norm(query);
    const out = (rows ?? []).filter(
      (c) =>
        (!onlyAvailable || freeAt(c)) &&
        (!q || `${c.display_name} ${c.city} ${c.locality} ${c.phone}`.toLowerCase().includes(q)),
    );
    const busy = (c: Candidate) => busyCount[c.id] ?? 0;
    const asked = (c: Candidate) => Number(c.id === requestedId);
    const cmp: Record<Sort, (a: Candidate, b: Candidate) => number> = {
      near: (a, b) =>
        proximity(b) - proximity(a) ||
        Number(freeAt(b)) - Number(freeAt(a)) ||
        busy(a) - busy(b) ||
        (b.rating ?? 0) - (a.rating ?? 0),
      free: (a, b) => busy(a) - busy(b) || Number(b.is_available) - Number(a.is_available) || proximity(b) - proximity(a),
      rating: (a, b) => (b.rating ?? 0) - (a.rating ?? 0) || b.review_count - a.review_count,
      experience: (a, b) => b.experience_years - a.experience_years,
    };
    return out.sort((a, b) => asked(b) - asked(a) || cmp[sort](a, b));
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [rows, busyCount, query, sort, onlyAvailable, order.city, order.locality, requestedId, windows, cityKeys, at]);

  const assign = async (c: Candidate) => {
    const re = order.partner_id && order.partner_id !== c.id;
    const warnings = [
      !sameCity(c) && `${c.display_name} is not in the visit's city (${order.city || 'unknown'}).`,
      freeSummary(c, windows, at)?.ok === false && `${c.display_name} hasn't said they're free at the visit time.`,
      !c.is_available && `${c.display_name} has paused taking visits.`,
    ].filter(Boolean);
    if (warnings.length && !window.confirm(`${warnings.join('\n')}\n\nAssign anyway?`)) return;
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
              ['near', 'Same city & free first'],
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
            Free at visit time only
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
          {rows.length
            ? 'Nobody matches.'
            : order.is_test
              ? `Test booking: no test ${VISIT_KIND_LABEL[order.visit_kind].toLowerCase()}s are approved and turned on. In Partners & Approvals, open a test partner, turn on Tester account and make sure their On switch is on.`
              : `No approved ${VISIT_KIND_LABEL[order.visit_kind].toLowerCase()}s that are turned on. Test partners are hidden from real bookings.`}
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
                      {near > 0 ? (
                        <span className="order-badge tone-green">
                          <MapPin size={11} /> {near === 2 ? 'Same locality' : 'Same city'}
                        </span>
                      ) : (
                        <span className="order-badge tone-grey">{c.city?.trim() ? 'Other city' : 'No city set'}</span>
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
                        const free = freeSummary(c, windows, at);
                        return free ? (
                          <div className={free.ok ? 'txn-id-bold' : 'date-sub'}>{free.text}</div>
                        ) : (
                          <div className="date-sub">Full-time · rostered by ALLCURO</div>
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
