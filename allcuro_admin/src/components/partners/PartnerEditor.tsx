import React, { useEffect, useMemo, useState } from 'react';
import { Ban, CalendarClock, CheckCircle2, MessageSquareWarning, Plus, Trash2, X } from 'lucide-react';
import {
  supabase,
  type OfferingRecord,
  type PartnerRecord,
  type ServiceRecord,
} from '../../lib/supabase';
import { afterDiscount, inr } from '../../lib/catalog';
import { DELETE_PARTNER_CONFIRM, KIND_LABEL, STATUS_LABEL, canDeletePartner, deletePartner, fmtDate, statusClass } from '../../lib/partners';
import { asBank, loadCommissionPercent } from '../../lib/features';
import { setPartnerTester } from '../../lib/customers';
import { CentreInventory } from './CentreInventory';
import { WorkTypeTag } from './WorkTypeTag';
import { ImageField } from '../catalog/ImageField';

// One partner: review what they submitted, approve / request changes /
// suspend, edit anything on their public profile, and set their prices and
// discounts. Admin edits pass RLS and the partners_guard trigger because
// is_admin() is true.

type Tab = 'review' | 'profile' | 'pricing' | 'inventory';

const UNITS = ['per visit', 'per hour', 'per shift', 'per day', 'per month', 'per session'];

const list = (s: string) =>
  s
    .split(',')
    .map((x) => x.trim())
    .filter(Boolean);
const lines = (s: string) =>
  s
    .split('\n')
    .map((x) => x.trim())
    .filter(Boolean);

/** Columns the admin edits on the Profile and Pricing tabs. */
const EDITABLE = [
  'display_name',
  'photo_url',
  'headline',
  'bio',
  'city',
  'locality',
  'languages',
  'skills',
  'highlights',
  'qualification',
  'specialisations',
  'experience_years',
  'employment_type',
  'is_available',
  'kind',
  'centre_type',
  'year_established',
  'staff_ratio',
  'total_beds',
  'beds_available',
  'services_included',
  'room_types',
  'photos',
  'food_menu',
  'licence_no',
  'public_phone',
  'price_per_day',
  'price_per_month',
  'discount_percent',
  'rating',
  'review_count',
  'commission_percent',
] as const satisfies readonly (keyof PartnerRecord)[];

type DraftOffering = Omit<OfferingRecord, 'id'> & { id: string; isNew?: boolean };

interface Props {
  initial: PartnerRecord;
  onClose: () => void;
  onSaved: (p: PartnerRecord) => void;
  onDeleted: (id: string) => void;
}

export const PartnerEditor: React.FC<Props> = ({ initial, onClose, onSaved, onDeleted }) => {
  const [p, setP] = useState(initial);
  const [tab, setTab] = useState<Tab>(
    initial.status === 'under_review' || initial.status === 'site_visit_scheduled' ? 'review' : 'profile',
  );
  const [services, setServices] = useState<ServiceRecord[]>([]);
  const [offerings, setOfferings] = useState<DraftOffering[]>([]);
  const [removed, setRemoved] = useState<string[]>([]);
  const [note, setNote] = useState(initial.admin_note);
  const [visitAt, setVisitAt] = useState(initial.site_visit_at?.slice(0, 16) ?? '');
  const [addService, setAddService] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState<string | null>(null);
  const [defaultCommission, setDefaultCommission] = useState<number | null>(null);

  // Comma / line lists are edited as text and parsed on save.
  const [text, setText] = useState({
    languages: initial.languages.join(', '),
    skills: initial.skills.join(', '),
    specialisations: initial.specialisations.join(', '),
    highlights: initial.highlights.join('\n'),
    services_included: initial.services_included.join(', '),
    room_types: initial.room_types.join(', '),
  });

  const isCentre = p.kind === 'centre';

  useEffect(() => {
    void (async () => {
      const [svc, off] = await Promise.all([
        supabase.from('services').select('*').order('sort_order'),
        supabase.from('partner_offerings').select('*').eq('partner_id', initial.id).order('sort_order'),
      ]);
      setServices((svc.data as ServiceRecord[]) ?? []);
      setDefaultCommission(await loadCommissionPercent());
      setOfferings(((off.data as OfferingRecord[]) ?? []).map((o) => ({ ...o })));
    })();
  }, [initial.id]);

  const serviceById = useMemo(() => Object.fromEntries(services.map((s) => [s.id, s])), [services]);

  const set = <K extends keyof PartnerRecord>(k: K, v: PartnerRecord[K]) => setP((prev) => ({ ...prev, [k]: v }));
  const setOff = (id: string, patch: Partial<DraftOffering>) =>
    setOfferings((prev) => prev.map((o) => (o.id === id ? { ...o, ...patch } : o)));

  /** Test partner on/off (its own RPC: partners_guard keeps is_tester out of normal saves). */
  const toggleTester = async () => {
    const on = !p.is_tester;
    setBusy(true);
    setError(null);
    setSaved(null);
    try {
      await setPartnerTester(p.id, on);
      const next = { ...p, is_tester: on };
      setP(next);
      onSaved(next);
      setSaved(on ? 'Now a test partner' : 'Now a real partner');
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    }
    setBusy(false);
  };

  /** Saves profile + pricing; `extra` carries a status change. */
  const save = async (extra: Partial<PartnerRecord> = {}, message = 'Saved') => {
    setBusy(true);
    setError(null);
    setSaved(null);
    const patch: Record<string, unknown> = Object.fromEntries(EDITABLE.map((k) => [k, p[k]]));
    // Only send the commission override when it changed (older databases lack the column).
    if ((p.commission_percent ?? null) === (initial.commission_percent ?? null)) delete patch.commission_percent;
    Object.assign(patch, {
      languages: list(text.languages),
      skills: list(text.skills),
      specialisations: list(text.specialisations),
      highlights: lines(text.highlights),
      services_included: list(text.services_included),
      room_types: list(text.room_types),
      admin_note: note.trim(),
      ...extra,
    });
    const { data, error: err } = await supabase.from('partners').update(patch).eq('id', p.id).select().single();
    if (err) {
      setBusy(false);
      return setError(err.message);
    }

    // Offerings: delete removed, upsert the rest.
    if (removed.length) {
      const { error: delErr } = await supabase.from('partner_offerings').delete().in('id', removed);
      if (delErr) {
        setBusy(false);
        return setError(delErr.message);
      }
    }
    if (offerings.length) {
      const rows = offerings.map((o, i) => ({
        ...(o.isNew ? {} : { id: o.id }),
        partner_id: p.id,
        service_id: o.service_id,
        label: o.label,
        unit: o.unit,
        price: o.price,
        discount_percent: o.discount_percent,
        is_active: o.is_active,
        sort_order: i,
        sub_service_ids: o.sub_service_ids ?? [],
      }));
      const existing = rows.filter((r) => 'id' in r);
      const fresh = rows.filter((r) => !('id' in r));
      const results = await Promise.all([
        existing.length ? supabase.from('partner_offerings').upsert(existing) : null,
        fresh.length ? supabase.from('partner_offerings').insert(fresh) : null,
      ]);
      const offErr = results.find((r) => r?.error)?.error;
      if (offErr) {
        setBusy(false);
        return setError(offErr.message);
      }
      const { data: reload } = await supabase
        .from('partner_offerings')
        .select('*')
        .eq('partner_id', p.id)
        .order('sort_order');
      setOfferings(((reload as OfferingRecord[]) ?? []).map((o) => ({ ...o })));
    }
    setRemoved([]);
    setBusy(false);
    setP(data as PartnerRecord);
    setSaved(message);
    onSaved(data as PartnerRecord);
  };

  const approve = () => {
    const registry = (p.identity?.registry ?? null) as { autoVerified?: boolean } | null;
    if (
      !isCentre &&
      (!registry || registry.autoVerified === false) &&
      !window.confirm(
        "This partner's registration was not confirmed automatically with the council register. Approve only after checking it yourself. Continue?",
      )
    )
      return;
    const unpriced = isCentre
      ? p.price_per_day == null
      : offerings.length === 0 || offerings.some((o) => o.price == null && (!o.service_id || serviceById[o.service_id]?.price_from == null));
    if (unpriced && !window.confirm('Some prices are not set yet. Families will see "price on request" until you add them. Approve anyway?'))
      return;
    void save({ status: 'approved' }, 'Approved — now visible on the website and app');
  };

  const requestChanges = () => {
    if (!note.trim()) return setError('Write a note telling the partner what to fix — they see it in their portal.');
    void save({ status: 'rejected' }, 'Sent back to the partner with your note');
  };

  const suspend = () => {
    if (!window.confirm(`Suspend ${p.display_name}? They disappear from the website and app immediately.`)) return;
    void save({ status: 'suspended' }, 'Suspended');
  };

  const scheduleVisit = () => {
    if (!visitAt) return setError('Pick the site-visit date and time.');
    void save({ status: 'site_visit_scheduled', site_visit_at: new Date(visitAt).toISOString() }, 'Site visit scheduled');
  };

  /** Only before they go live; removes their uploaded documents too (Edge Function `partners`). */
  const remove = async () => {
    if (!window.confirm(DELETE_PARTNER_CONFIRM(p.display_name))) return;
    setBusy(true);
    setError(null);
    try {
      await deletePartner(p.id);
      onDeleted(p.id);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Could not delete this partner.');
      setBusy(false);
    }
  };

  const addOffering = (serviceId: string | null) => {
    const svc = serviceId ? serviceById[serviceId] : null;
    setOfferings((prev) => [
      ...prev,
      {
        id: `new-${Date.now()}`,
        isNew: true,
        partner_id: p.id,
        service_id: serviceId,
        label: svc ? '' : 'New rate',
        unit: isCentre ? 'per day' : 'per visit',
        price: null,
        discount_percent: null,
        is_active: true,
        sort_order: prev.length,
      },
    ]);
    setAddService('');
  };

  const field = (label: string, el: React.ReactNode, wide = false, hint?: string) => (
    <label className={`catalog-field ${wide ? 'is-wide' : ''}`}>
      <span>{label}</span>
      {el}
      {hint && <small>{hint}</small>}
    </label>
  );

  const str = (k: keyof PartnerRecord) => (
    <input value={String(p[k] ?? '')} onChange={(e) => set(k, e.target.value as never)} />
  );
  const num = (k: keyof PartnerRecord, allowNull = false) => (
    <input
      type="number"
      min={0}
      value={p[k] == null ? '' : String(p[k])}
      onChange={(e) => set(k, (e.target.value === '' && allowNull ? null : Number(e.target.value) || 0) as never)}
    />
  );
  const listField = (k: keyof typeof text, label: string, area = false) =>
    field(
      label,
      area ? (
        <textarea rows={3} value={text[k]} onChange={(e) => setText({ ...text, [k]: e.target.value })} />
      ) : (
        <input value={text[k]} onChange={(e) => setText({ ...text, [k]: e.target.value })} />
      ),
      true,
      area ? 'One per line' : 'Separate with commas',
    );

  const identity = p.identity ?? {};
  const bank = asBank(p.bank);

  return (
    <div className="catalog-modal-backdrop" onClick={onClose}>
      <div className="catalog-modal is-xl" onClick={(e) => e.stopPropagation()}>
        <div className="catalog-modal-head">
          <div>
            <h2>{p.display_name || 'Unnamed partner'}</h2>
            <WorkTypeTag partner={p} />
            <div className="date-sub">
              {KIND_LABEL[p.kind]} · {[p.locality, p.city].filter(Boolean).join(', ') || 'No city'} ·{' '}
              <span className={`catalog-status ${statusClass(p.status)}`}>{STATUS_LABEL[p.status]}</span>
              {p.allcuro_code && (
                <>
                  {' '}
                  · <span className="code-subaccount">{p.allcuro_code}</span>
                </>
              )}
            </div>
          </div>
          <button type="button" className="catalog-icon-btn" onClick={onClose} aria-label="Close">
            <X size={18} />
          </button>
        </div>

        <div className="catalog-tabs" role="tablist">
          {((isCentre ? ['review', 'profile', 'pricing', 'inventory'] : ['review', 'profile', 'pricing']) as Tab[]).map((t) => (
            <button
              key={t}
              role="tab"
              aria-selected={tab === t}
              className={`catalog-tab ${tab === t ? 'active' : ''}`}
              onClick={() => setTab(t)}
            >
              {t === 'review'
                ? 'Review & approval'
                : t === 'profile'
                  ? 'Public profile'
                  : t === 'pricing'
                    ? 'Prices & commission'
                    : 'Rooms, staff & equipment'}
            </button>
          ))}
        </div>

        {tab === 'review' && (
          <div className="partner-review">
            <div className="partner-review-grid">
              <section>
                <h3>Contact</h3>
                <dl className="partner-dl">
                  <dt>Phone</dt>
                  <dd>{p.phone || '—'}</dd>
                  <dt>Email</dt>
                  <dd>{p.email || '—'}</dd>
                  <dt>Address</dt>
                  <dd>{p.address || '—'}</dd>
                  <dt>Signed up</dt>
                  <dd>{fmtDate(p.created_at)}</dd>
                  <dt>Submitted</dt>
                  <dd>{fmtDate(p.submitted_at)}</dd>
                </dl>
              </section>
              <section>
                <h3>{isCentre ? 'Centre' : 'Registration'}</h3>
                <dl className="partner-dl">
                  {isCentre ? (
                    <>
                      <dt>Type</dt>
                      <dd>{p.centre_type || '—'}</dd>
                      <dt>Licence</dt>
                      <dd>{p.licence_no || '—'}</dd>
                      <dt>Established</dt>
                      <dd>{p.year_established ?? '—'}</dd>
                      <dt>Beds</dt>
                      <dd>
                        {p.beds_available} free of {p.total_beds}
                      </dd>
                    </>
                  ) : (
                    <>
                      <dt>Qualification</dt>
                      <dd>{p.qualification || '—'}</dd>
                      <dt>Reg. no.</dt>
                      <dd>{p.registration_number || '—'}</dd>
                      <dt>Council</dt>
                      <dd>{p.council || '—'}</dd>
                      <dt>Experience</dt>
                      <dd>{p.experience_years} yrs</dd>
                      <dt>Previous</dt>
                      <dd>{p.previous_employer || '—'}</dd>
                    </>
                  )}
                </dl>
              </section>
              {!isCentre && <AvailabilityWindows partnerId={p.id} details={p.details} city={p.city} />}
              {!isCentre && <RegistryCheck identity={identity} details={p.details} />}
              {!isCentre && <AadhaarKyc identity={identity} details={p.details} />}
              <section>
                <h3>Payout account</h3>
                <dl className="partner-dl">
                  {bank ? (
                    <>
                      <dt>Holder</dt>
                      <dd>{bank.holder ?? '—'}</dd>
                      <dt>Account</dt>
                      <dd>{bank.account ? `••••${bank.account.slice(-4)}` : '—'}</dd>
                      <dt>IFSC</dt>
                      <dd>{bank.ifsc ?? '—'}</dd>
                      {bank.bankName && (
                        <>
                          <dt>Bank</dt>
                          <dd>{bank.bankName}</dd>
                        </>
                      )}
                      {bank.upi && (
                        <>
                          <dt>UPI</dt>
                          <dd>{bank.upi}</dd>
                        </>
                      )}
                    </>
                  ) : (
                    <dd>Not added yet</dd>
                  )}
                </dl>
              </section>
              <section>
                <h3>Tester account</h3>
                <label className="partner-switch">
                  <input type="checkbox" checked={!!p.is_tester} disabled={busy} onChange={() => void toggleTester()} />
                  <span className="partner-switch-track" />
                  <span className="partner-switch-text">{p.is_tester ? 'Test partner' : 'Real partner'}</span>
                </label>
                <p className="date-sub" style={{ marginTop: 8 }}>
                  A test partner is shown only to tester customers and gets only their ₹1 test bookings, which never pay out.
                  Real customers never see them.
                </p>
              </section>
              <PartnerDocuments details={p.details} />
            </div>

            <label className="catalog-field is-wide">
              <span>Note to the partner</span>
              <textarea
                rows={3}
                value={note}
                placeholder="Required when requesting changes — e.g. 'Please upload a clearer photo and add your registration number.'"
                onChange={(e) => setNote(e.target.value)}
              />
              <small>Shown in their partner portal when you request changes or suspend.</small>
            </label>

            {isCentre && (
              <div className="partner-visit-row">
                {field('Site visit', <input type="datetime-local" value={visitAt} onChange={(e) => setVisitAt(e.target.value)} />)}
                <button type="button" className="btn-sm-outline" disabled={busy} onClick={scheduleVisit}>
                  <CalendarClock size={13} /> Schedule site visit
                </button>
              </div>
            )}

            <div className="partner-actions">
              {p.status !== 'approved' && (
                <button type="button" className="btn-sm-primary" disabled={busy} onClick={approve}>
                  <CheckCircle2 size={14} /> {p.status === 'suspended' ? 'Reinstate' : 'Approve & go live'}
                </button>
              )}
              {p.status !== 'rejected' && (
                <button type="button" className="btn-sm-outline" disabled={busy} onClick={requestChanges}>
                  <MessageSquareWarning size={14} /> Request changes
                </button>
              )}
              {p.status === 'approved' && (
                <button type="button" className="btn-sm-outline is-danger" disabled={busy} onClick={suspend}>
                  <Ban size={14} /> Suspend
                </button>
              )}
              {canDeletePartner(p.status) && (
                <button
                  type="button"
                  className="btn-sm-outline is-danger"
                  disabled={busy}
                  onClick={() => void remove()}
                  title="Delete this partner and all their uploaded documents"
                >
                  <Trash2 size={14} /> Delete
                </button>
              )}
            </div>
          </div>
        )}

        {tab === 'profile' && (
          <div className="catalog-form-grid">
            {!isCentre && (
              <ImageField
                label="Photo"
                hint="Square photo, under 2 MB."
                folder={`partners/${p.id}`}
                name="photo"
                bucket="avatars"
                maxKb={2048}
                value={p.photo_url}
                onChange={(url) => set('photo_url', url)}
                onBusy={setBusy}
              />
            )}
            {field('Name shown to families', str('display_name'))}
            {field(
              'Type',
              <select value={p.kind} onChange={(e) => set('kind', e.target.value as PartnerRecord['kind'])}>
                {Object.entries(KIND_LABEL).map(([k, v]) => (
                  <option key={k} value={k}>
                    {v}
                  </option>
                ))}
              </select>,
            )}
            {field(isCentre ? 'Centre type' : 'Title / qualification', isCentre ? str('centre_type') : str('headline'))}
            {!isCentre && field('Qualification', str('qualification'))}
            {field('Locality', str('locality'))}
            {field('City', str('city'))}
            {field('Bio', <textarea rows={3} value={p.bio} onChange={(e) => set('bio', e.target.value)} />, true)}
            {!isCentre && (
              <>
                {field('Experience (years)', num('experience_years'))}
                {field(
                  'Employment',
                  <select value={p.employment_type} onChange={(e) => set('employment_type', e.target.value)}>
                    {['Freelance', 'Full-time', 'Part-time', 'Live-in'].map((x) => (
                      <option key={x}>{x}</option>
                    ))}
                  </select>,
                )}
                {listField('languages', 'Languages')}
                {listField('skills', 'Skills (shown as tags)')}
                {listField('specialisations', 'Specialisations')}
                {listField('highlights', 'Highlights', true)}
              </>
            )}
            {isCentre && (
              <>
                {field('Year established', num('year_established', true))}
                {field('Staff ratio', str('staff_ratio'))}
                {field('Total beds', num('total_beds'))}
                {field('Beds available', num('beds_available'))}
                {field('Licence no.', str('licence_no'))}
                {field('Front-desk phone', str('public_phone'))}
                {listField('room_types', 'Room types')}
                {listField('services_included', 'Services included')}
                {field('Food menu', <textarea rows={2} value={p.food_menu} onChange={(e) => set('food_menu', e.target.value)} />, true)}
                <div className="catalog-field is-wide">
                  <span>Photos</span>
                  <div className="partner-photos">
                    {p.photos.map((url) => (
                      <figure key={url}>
                        <img src={url} alt="" />
                        <button type="button" className="btn-sm-outline" onClick={() => set('photos', p.photos.filter((x) => x !== url))}>
                          Remove
                        </button>
                      </figure>
                    ))}
                  </div>
                  <ImageField
                    label="Add a photo"
                    hint="Under 2 MB."
                    folder={`partners/${p.id}`}
                    name="photo"
                    bucket="centre-photos"
                    maxKb={2048}
                    value={null}
                    onChange={(url) => url && set('photos', [...p.photos, url])}
                    onBusy={setBusy}
                  />
                </div>
              </>
            )}
            {field('Rating (0–5)', <input type="number" step="0.1" min={0} max={5} value={p.rating ?? ''} onChange={(e) => set('rating', e.target.value === '' ? null : Number(e.target.value))} />, false, 'Leave empty to show "New"')}
            {field('Review count', num('review_count'))}
            <label className="catalog-check is-wide">
              <input type="checkbox" checked={p.is_available} onChange={(e) => set('is_available', e.target.checked)} />
              {isCentre ? 'Accepting admissions' : 'Available for bookings'}
            </label>
          </div>
        )}

        {tab === 'pricing' && (
          <div className="partner-pricing">
            <div className="catalog-form-grid partner-commission-row">
              {field(
                'ALLCURO commission %',
                <input
                  type="number"
                  min={0}
                  max={100}
                  step="0.5"
                  placeholder={defaultCommission == null ? 'Site default' : `Default (${defaultCommission}%)`}
                  value={p.commission_percent ?? ''}
                  onChange={(e) =>
                    set('commission_percent', e.target.value === '' ? null : Math.min(100, Math.max(0, Number(e.target.value) || 0)))
                  }
                />,
                false,
                'Empty = the site-wide default (Payouts Ledger). Applies to bookings completed after you save.',
              )}
            </div>
            {isCentre ? (
              <div className="catalog-form-grid">
                {field('Price per day (₹)', num('price_per_day', true))}
                {field('Price per month (₹)', num('price_per_month', true))}
                {field(
                  'Discount %',
                  <input
                    type="number"
                    min={0}
                    max={100}
                    step="0.5"
                    value={p.discount_percent}
                    onChange={(e) => set('discount_percent', Math.min(100, Math.max(0, Number(e.target.value) || 0)))}
                  />,
                  false,
                  `Families pay ${inr(afterDiscount(p.price_per_day, p.discount_percent))}/day`,
                )}
              </div>
            ) : (
              <>
                <p className="date-sub">
                  Services the partner offers and any shift rates. Leave price empty to use the catalog price; leave discount empty
                  to use the service’s discount.
                </p>
                <table className="custom-data-table">
                  <thead>
                    <tr>
                      <th>Service / rate</th>
                      <th>Unit</th>
                      <th>Price (₹)</th>
                      <th>Discount %</th>
                      <th>Families pay</th>
                      <th>Live</th>
                      <th />
                    </tr>
                  </thead>
                  <tbody>
                    {offerings.length === 0 && (
                      <tr>
                        <td colSpan={7} className="catalog-empty">
                          No services yet — add the ones this partner can do.
                        </td>
                      </tr>
                    )}
                    {offerings.map((o) => {
                      const svc = o.service_id ? serviceById[o.service_id] : null;
                      const basePrice = o.price ?? svc?.price_from ?? null;
                      const pct = o.discount_percent ?? svc?.discount_percent ?? 0;
                      return (
                        <tr key={o.id}>
                          <td>
                            {svc ? (
                              <>
                                <div className="partner-name-bold">{svc.name}</div>
                                {!!svc.sub_services?.length && (
                                  <div className="catalog-chips" aria-label="Areas of specialisation">
                                    {svc.sub_services.map((x) => {
                                      const ticked = o.sub_service_ids ?? [];
                                      const on = ticked.includes(x.id);
                                      return (
                                        <button
                                          key={x.id}
                                          type="button"
                                          className={`catalog-chip ${on ? 'active' : ''}`}
                                          aria-pressed={on}
                                          title={x.detail}
                                          onClick={() =>
                                            setOff(o.id, { sub_service_ids: on ? ticked.filter((t) => t !== x.id) : [...ticked, x.id] })
                                          }
                                        >
                                          {x.name}
                                        </button>
                                      );
                                    })}
                                  </div>
                                )}
                                {!!svc.sub_services?.length && !(o.sub_service_ids ?? []).length && (
                                  <small className="muted">No area ticked — shown for all areas</small>
                                )}
                                <input
                                  className="catalog-inline-input"
                                  placeholder="Custom label (optional)"
                                  value={o.label}
                                  onChange={(e) => setOff(o.id, { label: e.target.value })}
                                />
                              </>
                            ) : (
                              <input
                                className="catalog-inline-input"
                                value={o.label}
                                onChange={(e) => setOff(o.id, { label: e.target.value })}
                              />
                            )}
                          </td>
                          <td>
                            <select value={o.unit} onChange={(e) => setOff(o.id, { unit: e.target.value })}>
                              {[...new Set([...UNITS, o.unit])].map((u) => (
                                <option key={u}>{u}</option>
                              ))}
                            </select>
                          </td>
                          <td>
                            <input
                              className="catalog-inline-input is-num"
                              type="number"
                              min={0}
                              placeholder={svc?.price_from != null ? String(svc.price_from) : 'Required'}
                              value={o.price ?? ''}
                              onChange={(e) => setOff(o.id, { price: e.target.value === '' ? null : Number(e.target.value) })}
                            />
                          </td>
                          <td>
                            <input
                              className="catalog-inline-input is-num"
                              type="number"
                              min={0}
                              max={100}
                              step="0.5"
                              placeholder={svc ? String(svc.discount_percent ?? 0) : '0'}
                              value={o.discount_percent ?? ''}
                              onChange={(e) =>
                                setOff(o.id, {
                                  discount_percent: e.target.value === '' ? null : Math.min(100, Math.max(0, Number(e.target.value))),
                                })
                              }
                            />
                          </td>
                          <td className="txn-id-bold">{basePrice == null ? 'Not priced' : inr(afterDiscount(basePrice, pct))}</td>
                          <td>
                            <input type="checkbox" checked={o.is_active} onChange={(e) => setOff(o.id, { is_active: e.target.checked })} />
                          </td>
                          <td>
                            <button
                              type="button"
                              className="btn-sm-outline"
                              title="Remove"
                              onClick={() => {
                                if (!o.isNew) setRemoved((r) => [...r, o.id]);
                                setOfferings((prev) => prev.filter((x) => x.id !== o.id));
                              }}
                            >
                              <Trash2 size={13} />
                            </button>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
                <div className="partner-add-row">
                  <select value={addService} onChange={(e) => setAddService(e.target.value)}>
                    <option value="">Add a catalog service…</option>
                    {services
                      .filter((s) => !offerings.some((o) => o.service_id === s.id))
                      .map((s) => (
                        <option key={s.id} value={s.id}>
                          {s.name} ({s.category_id})
                        </option>
                      ))}
                  </select>
                  <button type="button" className="btn-sm-outline" disabled={!addService} onClick={() => addOffering(addService)}>
                    <Plus size={13} /> Add service
                  </button>
                  <button type="button" className="btn-sm-outline" onClick={() => addOffering(null)}>
                    <Plus size={13} /> Add custom rate (e.g. 12-hr shift)
                  </button>
                </div>
              </>
            )}
          </div>
        )}

        {tab === 'inventory' && isCentre && <CentreInventory partnerId={p.id} />}

        {error && <div className="catalog-notice is-error">{error}</div>}
        {saved && <div className="catalog-notice">{saved}</div>}

        <div className="catalog-modal-actions">
          <button type="button" className="btn-sm-outline" onClick={onClose}>
            Close
          </button>
          <button type="button" className="btn-sm-primary" disabled={busy} onClick={() => void save()}>
            {busy ? 'Saving…' : 'Save changes'}
          </button>
        </div>
      </div>
    </div>
  );
};

interface UploadedDoc {
  fileName?: string;
  path?: string | null;
  uploadedAt?: string;
}

/**
 * Where and when customers can see this partner: customers only see partners
 * in their own city, and freelancers only during the times they added
 * (public.partner_availability, set in the partner app / portal).
 */
const AvailabilityWindows: React.FC<{ partnerId: string; details: Record<string, unknown> | null; city: string }> = ({
  partnerId,
  details,
  city,
}) => {
  const [rows, setRows] = useState<{ starts_at: string; ends_at: string }[] | null>(null);
  const freelance = details?.engagement === 'freelance';
  useEffect(() => {
    if (!freelance) return;
    let live = true;
    void supabase
      .from('partner_availability')
      .select('starts_at, ends_at')
      .eq('partner_id', partnerId)
      .gt('ends_at', new Date().toISOString())
      .order('starts_at')
      .then(({ data }) => {
        if (live) setRows((data as { starts_at: string; ends_at: string }[]) ?? []);
      });
    return () => {
      live = false;
    };
  }, [partnerId, freelance]);
  const tz = 'Asia/Kolkata';
  const fmt = (iso: string) =>
    new Date(iso).toLocaleString('en-IN', { timeZone: tz, weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' });
  const time = (iso: string) => new Date(iso).toLocaleTimeString('en-IN', { timeZone: tz, hour: 'numeric', minute: '2-digit' });
  return (
    <section>
      <h3>Visibility &amp; availability</h3>
      {!city.trim() && <div className="catalog-notice is-error">No city set — not visible to any customer until a city is set.</div>}
      {!freelance ? (
        <p className="date-sub">Full-time: rostered by ALLCURO, shown to customers in {city.trim() || 'their city'} whenever taking bookings.</p>
      ) : rows === null ? (
        <p className="date-sub">Loading…</p>
      ) : rows.length === 0 ? (
        <p className="date-sub">Freelancer with no upcoming available times — customers can’t book them.</p>
      ) : (
        <ul className="partner-dl" style={{ margin: 0, paddingLeft: 18 }}>
          {rows.slice(0, 14).map((w) => (
            <li key={w.starts_at}>
              {fmt(w.starts_at)} – {time(w.ends_at)}
            </li>
          ))}
          {rows.length > 14 && <li className="date-sub">+{rows.length - 14} more</li>}
        </ul>
      )}
    </section>
  );
};

const DOC_LABELS: Record<string, string> = {
  aadhaar_front: 'Aadhaar (front)',
  aadhaar_back: 'Aadhaar (back)',
  nursing_registration_certificate: 'Nursing council certificate',
  physio_registration_certificate: 'Physiotherapy registration certificate',
  // No longer asked for; kept so files uploaded before the change still have a name.
  'nd-hpr': 'HPR / ABHA ID (old upload)',
  'nd-3': 'Degree / diploma',
  'nd-med': 'Medical fitness',
};

const docLabel = (id: string) => DOC_LABELS[id] ?? id.replace(/[-_]+/g, ' ').replace(/^\w/, (c) => c.toUpperCase());

const asDocs = (details: Record<string, unknown> | null): Record<string, UploadedDoc> => {
  const raw = details?.documents;
  return raw && typeof raw === 'object' && !Array.isArray(raw) ? (raw as Record<string, UploadedDoc>) : {};
};

interface RegistryInfo {
  source?: string;
  autoVerified?: boolean;
  checkedAt?: string;
  fields?: { label?: string; value?: string }[];
  verifyUrl?: string | null;
}

/** Registrations with no online register: checked by hand against the uploaded certificate.
 * Nurses without an NUID (State Nursing Council) and physiotherapists (certificate only). */
const CERTIFICATE_SOURCES: Record<string, { docId: string; badge: string }> = {
  'State Nursing Council': {
    docId: 'nursing_registration_certificate',
    badge: 'State Nursing Council registration — check the certificate by hand',
  },
  'Physiotherapy registration certificate': {
    docId: 'physio_registration_certificate',
    badge: 'Physiotherapist — check the registration certificate by hand',
  },
};

/** Opens a kyc-documents file through a short-lived signed URL. */
const CertificateLink: React.FC<{ path: string; fileName?: string }> = ({ path, fileName }) => {
  const [error, setError] = useState<string | null>(null);
  const open = async () => {
    setError(null);
    const { data, error: err } = await supabase.storage.from('kyc-documents').createSignedUrl(path, 300);
    if (err || !data) return setError(err?.message ?? 'Could not open the certificate');
    window.open(data.signedUrl, '_blank', 'noopener');
  };
  return (
    <p>
      <button type="button" className="link-like" onClick={open}>
        Open the registration certificate{fileName ? ` (${fileName})` : ''}
      </button>
      {error && <span className="date-sub"> · {error}</span>}
    </p>
  );
};

/** What the INC NRTS / NMC register returned when the partner verified (partners.identity.registry),
 * or — for State Council nurses and physiotherapists — what they entered plus their certificate. */
const RegistryCheck: React.FC<{ identity: Record<string, unknown>; details: Record<string, unknown> | null }> = ({ identity, details }) => {
  const r = (identity.registry ?? null) as RegistryInfo | null;
  const byCertificate = r?.source ? CERTIFICATE_SOURCES[r.source] : undefined;
  const certificate = byCertificate ? asDocs(details)[byCertificate.docId] : undefined;
  return (
    <section>
      <h3>Council register check</h3>
      {!r ? (
        <dl className="partner-dl">
          <dd>No register check on file — verify the registration by hand.</dd>
        </dl>
      ) : (
        <>
          <p className={`registry-badge ${r.autoVerified ? 'is-ok' : 'is-warn'}`}>
            {r.autoVerified
              ? `Verified with ${r.source ?? 'register'}`
              : byCertificate
                ? byCertificate.badge
                : `Not auto-verified — ${r.source ?? 'register'} was unavailable`}
            {r.checkedAt && <span className="date-sub"> · {fmtDate(r.checkedAt)}</span>}
          </p>
          <dl className="partner-dl">
            {(r.fields ?? []).map((f, i) => (
              <React.Fragment key={i}>
                <dt>{f.label}</dt>
                <dd>{f.value}</dd>
              </React.Fragment>
            ))}
          </dl>
          {r.verifyUrl && (
            <a className="link-like" href={r.verifyUrl} target="_blank" rel="noopener noreferrer">
              Open the official NRTS record
            </a>
          )}
          {byCertificate &&
            (certificate?.path ? (
              <CertificateLink path={certificate.path} fileName={certificate.fileName} />
            ) : (
              <p className="date-sub">No registration certificate uploaded.</p>
            ))}
        </>
      )}
    </section>
  );
};

/** Aadhaar last 4 + card photos (private kyc-documents bucket, shown via short-lived signed URLs). */
const AadhaarKyc: React.FC<{ identity: Record<string, unknown>; details: Record<string, unknown> | null }> = ({ identity, details }) => {
  const docs = asDocs(details);
  const photos = (['aadhaar_front', 'aadhaar_back'] as const).flatMap((id) => (docs[id]?.path ? [[id, docs[id].path!] as const] : []));
  const [urls, setUrls] = useState<Record<string, string>>({});
  const key = photos.map(([, path]) => path).join('|');

  useEffect(() => {
    let live = true;
    void Promise.all(
      photos.map(async ([id, path]) => {
        const { data } = await supabase.storage.from('kyc-documents').createSignedUrl(path, 600);
        return [id, data?.signedUrl ?? ''] as const;
      }),
    ).then((pairs) => live && setUrls(Object.fromEntries(pairs.filter(([, u]) => u))));
    return () => {
      live = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [key]);

  return (
    <section>
      <h3>Aadhaar KYC</h3>
      <dl className="partner-dl">
        <dt>Name</dt>
        <dd>{String(identity.fullName ?? '—')}</dd>
        <dt>DOB</dt>
        <dd>{String(identity.dob || '—')}</dd>
        <dt>Gender</dt>
        <dd>{String(identity.gender || '—')}</dd>
        <dt>Aadhaar</dt>
        <dd>{identity.aadhaarLast4 ? `XXXX XXXX ${String(identity.aadhaarLast4)}` : '—'}</dd>
      </dl>
      {photos.length === 0 ? (
        <p className="date-sub">No Aadhaar card photo uploaded.</p>
      ) : (
        <div className="kyc-photos">
          {photos.map(([id]) => (
            <a key={id} href={urls[id]} target="_blank" rel="noopener noreferrer" className="kyc-photo" title={`Open ${docLabel(id)}`}>
              {urls[id] ? <img src={urls[id]} alt={docLabel(id)} /> : <span className="date-sub">Loading…</span>}
              <span>{docLabel(id)}</span>
            </a>
          ))}
        </div>
      )}
      <p className="date-sub">Check the photo matches the name above and ends in the same 4 digits.</p>
    </section>
  );
};

/** Files the partner uploaded (partners.details.documents → private kyc-documents bucket). */
const PartnerDocuments: React.FC<{ details: Record<string, unknown> | null }> = ({ details }) => {
  const raw = details?.documents;
  const docs =
    raw && typeof raw === 'object' && !Array.isArray(raw) ? Object.entries(raw as Record<string, UploadedDoc>) : [];
  const [error, setError] = useState<string | null>(null);

  const open = async (path: string) => {
    setError(null);
    const { data, error: err } = await supabase.storage.from('kyc-documents').createSignedUrl(path, 300);
    if (err || !data) return setError(err?.message ?? 'Could not open the file');
    window.open(data.signedUrl, '_blank', 'noopener');
  };

  return (
    <section>
      <h3>Documents</h3>
      <dl className="partner-dl">
        {docs.length === 0 ? (
          <dd>None uploaded yet</dd>
        ) : (
          docs.map(([id, d]) => (
            <React.Fragment key={id}>
              <dt>{docLabel(id)}</dt>
              <dd>
                {d.path ? (
                  <button type="button" className="link-like" onClick={() => void open(d.path!)}>
                    {d.fileName || 'View file'}
                  </button>
                ) : (
                  d.fileName || '—'
                )}
                {d.uploadedAt && <span className="date-sub"> · {fmtDate(d.uploadedAt)}</span>}
              </dd>
            </React.Fragment>
          ))
        )}
      </dl>
      {error && <div className="catalog-notice is-error">{error}</div>}
    </section>
  );
};
