import React, { useState } from 'react';
import { X } from 'lucide-react';
import { supabase, type ServiceCategoryRecord, type ServiceRecord, type SubServiceRecord } from '../../lib/supabase';
import { priceFrom, removeCatalogImage, slugify } from '../../lib/catalog';
import { ImageField } from './ImageField';

const BADGES = ['', 'Popular', 'Value', 'Advanced', 'High Skill'];

interface ServiceEditorProps {
  initial: ServiceRecord;
  isNew: boolean;
  categories: ServiceCategoryRecord[];
  takenIds: string[];
  /** All services, to show which one already holds each Quick Book position. */
  allServices?: ServiceRecord[];
  onClose: () => void;
  onSaved: (s: ServiceRecord) => void;
}

export const ServiceEditor: React.FC<ServiceEditorProps> = ({
  initial,
  isNew,
  categories,
  takenIds,
  allServices = [],
  onClose,
  onSaved,
}) => {
  const [s, setS] = useState(initial);
  const [subs, setSubs] = useState<SubServiceRecord[]>(initial.sub_services ?? []);
  const setSub = (i: number, patch: Partial<SubServiceRecord>) =>
    setSubs((prev) => prev.map((x, j) => (j === i ? { ...x, ...patch } : x)));
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const set = <K extends keyof ServiceRecord>(key: K, value: ServiceRecord[K]) =>
    setS((prev) => ({ ...prev, [key]: value }));

  // Existing IDs stay fixed: the website, apps and bookings link to them.
  const id = isNew ? slugify(s.name) : s.id;
  const idTaken = isNew && takenIds.includes(id);

  const save = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!id || idTaken) return;
    setBusy(true);
    // A Quick Book position belongs to one service: free it on whoever had it.
    const rank = s.quick_book_rank ?? null;
    const holder = rank != null ? allServices.find((x) => x.id !== id && x.quick_book_rank === rank) : undefined;
    if (holder) {
      const { error: freeErr } = await supabase.from('services').update({ quick_book_rank: null }).eq('id', holder.id);
      if (freeErr) {
        setBusy(false);
        return setError(freeErr.message);
      }
    }
    const row: ServiceRecord = {
      ...s,
      quick_book_rank: rank,
      id,
      price_from: priceFrom(s.price),
      extra_category_ids: s.extra_category_ids.filter((c) => c !== s.category_id),
      // Unnamed rows are dropped; ids come from the name and stay fixed once saved (bookings keep them).
      sub_services: subs
        .filter((x) => x.name.trim())
        .map((x) => ({ id: x.id || slugify(x.name), name: x.name.trim(), detail: x.detail.trim() })),
    };
    const { data, error: err } = await supabase.from('services').upsert(row).select().single();
    setBusy(false);
    if (err) return setError(err.message);
    if (initial.image_url !== s.image_url) void removeCatalogImage(initial.image_url);
    onSaved(data as ServiceRecord);
  };

  type TextKey = Exclude<
    keyof ServiceRecord,
    'price_from' | 'discount_percent' | 'image_url' | 'sort_order' | 'quick_book_rank' | 'is_active' | 'extra_category_ids' | 'sub_services'
  >;

  const text = (key: TextKey, label: string, placeholder = '') => (
    <label className="catalog-field">
      <span>{label}</span>
      <input value={s[key]} placeholder={placeholder} onChange={(e) => set(key, e.target.value)} />
    </label>
  );

  const area = (key: TextKey, label: string, placeholder = '') => (
    <label className="catalog-field is-wide">
      <span>{label}</span>
      <textarea
        rows={2}
        value={s[key]}
        placeholder={placeholder}
        onChange={(e) => set(key, e.target.value)}
      />
    </label>
  );

  return (
    <div className="catalog-modal-backdrop" onClick={onClose}>
      <form className="catalog-modal" onClick={(e) => e.stopPropagation()} onSubmit={save}>
        <div className="catalog-modal-head">
          <h2>{isNew ? 'Add service' : `Edit ${initial.name}`}</h2>
          <button type="button" className="catalog-icon-btn" onClick={onClose} aria-label="Close">
            <X size={18} />
          </button>
        </div>

        <div className="catalog-form-grid">
          <ImageField
            label="Logo"
            hint="Square PNG/WebP, 256×256, under 512 KB. Overrides the icon key."
            folder="services"
            name={id}
            value={s.image_url}
            onChange={(url) => set('image_url', url)}
            onBusy={setBusy}
          />
          <label className="catalog-field">
            <span>Name</span>
            <input required value={s.name} onChange={(e) => set('name', e.target.value)} />
            <small className={idTaken ? 'is-error' : ''}>
              ID: <code>{id || '—'}</code>
              {idTaken ? ' is already used' : !isNew && ' (fixed — bookings link to it)'}
            </small>
          </label>
          <label className="catalog-field">
            <span>Category</span>
            <select value={s.category_id} onChange={(e) => set('category_id', e.target.value)}>
              {categories.filter((c) => !c.href).map((c) => (
                <option key={c.id} value={c.id}>
                  {c.label}
                </option>
              ))}
            </select>
          </label>
          <div className="catalog-field is-wide">
            <span>Also show in</span>
            <div className="catalog-chips">
              {categories
                .filter((c) => c.id !== s.category_id && !c.href)
                .map((c) => {
                  const on = s.extra_category_ids.includes(c.id);
                  return (
                    <button
                      key={c.id}
                      type="button"
                      className={`catalog-chip ${on ? 'active' : ''}`}
                      aria-pressed={on}
                      onClick={() =>
                        set(
                          'extra_category_ids',
                          on ? s.extra_category_ids.filter((x) => x !== c.id) : [...s.extra_category_ids, c.id],
                        )
                      }
                    >
                      {c.label}
                    </button>
                  );
                })}
            </div>
            <small>The service stays in its main category and is also listed in these.</small>
          </div>
          {text('subcategory', 'Subcategory', 'Personal Care')}
          {text('professional', 'Professional', 'Nurse')}
          <label className="catalog-field">
            <span>Price (as shown)</span>
            <input
              required
              value={s.price}
              placeholder="₹699 or ₹699–999 or ₹999+"
              onChange={(e) => set('price', e.target.value)}
            />
            <small>Sorts as ₹{priceFrom(s.price) ?? '—'}</small>
          </label>
          <label className="catalog-field">
            <span>Discount %</span>
            <input
              type="number"
              min={0}
              max={100}
              step="0.5"
              value={s.discount_percent ?? 0}
              onChange={(e) => set('discount_percent', Math.min(100, Math.max(0, Number(e.target.value) || 0)))}
            />
            <small>
              Customers pay ₹{priceFrom(s.price) != null ? Math.round((priceFrom(s.price) ?? 0) * (1 - (s.discount_percent ?? 0) / 100)) : '—'}
              {' '}from
            </small>
          </label>
          {text('duration', 'Duration', '30–45 min')}
          <div className="catalog-field is-wide">
            <span>Sub-services</span>
            {subs.map((x, i) => (
              <div key={i} className="catalog-sub-row">
                <input
                  value={x.name}
                  placeholder="Obstetrician"
                  aria-label="Sub-service name"
                  onChange={(e) => setSub(i, { name: e.target.value })}
                />
                <input
                  value={x.detail}
                  placeholder="Pregnancy Care, Prenatal/Postnatal & Delivery"
                  aria-label="What it covers"
                  onChange={(e) => setSub(i, { detail: e.target.value })}
                />
                <button
                  type="button"
                  className="catalog-icon-btn"
                  aria-label="Remove sub-service"
                  onClick={() => setSubs((prev) => prev.filter((_, j) => j !== i))}
                >
                  <X size={16} />
                </button>
              </div>
            ))}
            <button
              type="button"
              className="btn-sm-outline catalog-sub-add"
              onClick={() => setSubs((prev) => [...prev, { id: '', name: '', detail: '' }])}
            >
              + Add sub-service
            </button>
            <small>Customers pick one while booking. Same price as this service.</small>
          </div>
          {area('description', 'Description')}
          {area('includes', 'Includes', 'Separate items with ;')}
          {area('not_included', 'Not included', 'Separate items with ;')}
          {text('notes', 'Notes', 'Materials extra')}
          <label className="catalog-field">
            <span>Badge</span>
            <select value={s.badge} onChange={(e) => set('badge', e.target.value)}>
              {BADGES.map((b) => (
                <option key={b} value={b}>
                  {b || 'None'}
                </option>
              ))}
            </select>
          </label>
          {text('icon', 'Icon key', 'bath, injection, vitals…')}
          <label className="catalog-field">
            <span>Sort order</span>
            <input
              type="number"
              value={s.sort_order}
              onChange={(e) => set('sort_order', Number(e.target.value))}
            />
          </label>
          <label className="catalog-field">
            <span>Quick Book Nurse</span>
            <select
              value={s.quick_book_rank ?? ''}
              onChange={(e) => set('quick_book_rank', e.target.value ? Number(e.target.value) : null)}
            >
              <option value="">Not in top five</option>
              {[1, 2, 3, 4, 5].map((n) => {
                const holder = allServices.find((x) => x.id !== s.id && x.quick_book_rank === n);
                return (
                  <option key={n} value={n}>
                    Position {n}
                    {holder ? ` (replaces ${holder.name})` : ''}
                  </option>
                );
              })}
            </select>
            <small>Top five shown first when booking a nurse</small>
          </label>
          <label className="catalog-check is-wide">
            <input
              type="checkbox"
              checked={s.is_active}
              onChange={(e) => set('is_active', e.target.checked)}
            />
            Live on the website and apps
          </label>
        </div>

        {error && <div className="catalog-notice is-error">{error}</div>}

        <div className="catalog-modal-actions">
          <button type="button" className="btn-sm-outline" onClick={onClose}>
            Cancel
          </button>
          <button className="btn-sm-primary" disabled={busy || !id || idTaken}>
            {busy ? 'Saving…' : 'Save service'}
          </button>
        </div>
      </form>
    </div>
  );
};
