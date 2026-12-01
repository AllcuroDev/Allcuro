import React, { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { inr } from '../../lib/orders';
import {
  CONDITION_LABEL,
  EQUIPMENT_CATEGORY_LABEL,
  STAFF_ROLE_LABEL,
  type CentreEquipment,
  type CentreRoom,
  type CentreStaff,
} from '../../lib/features';

// Read-only view of what a care centre manages in its own app / portal:
// public.centre_rooms (beds), centre_staff and centre_equipment.

export const CentreInventory: React.FC<{ partnerId: string }> = ({ partnerId }) => {
  const [rooms, setRooms] = useState<CentreRoom[] | null>(null);
  const [staff, setStaff] = useState<CentreStaff[] | null>(null);
  const [equipment, setEquipment] = useState<CentreEquipment[] | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    void Promise.all([
      supabase.from('centre_rooms').select('*').eq('partner_id', partnerId).order('sort_order').order('room_number'),
      supabase.from('centre_staff').select('*').eq('partner_id', partnerId).order('name'),
      supabase.from('centre_equipment').select('*').eq('partner_id', partnerId).order('title'),
    ]).then(([r, s, e]) => {
      if (!live) return;
      setError(r.error?.message ?? s.error?.message ?? e.error?.message ?? null);
      setRooms((r.data as CentreRoom[]) ?? []);
      setStaff((s.data as CentreStaff[]) ?? []);
      setEquipment((e.data as CentreEquipment[]) ?? []);
    });
    return () => {
      live = false;
    };
  }, [partnerId]);

  if (!rooms || !staff || !equipment) return <div className="catalog-empty">Loading the centre’s rooms, staff and equipment…</div>;

  const beds = rooms.flatMap((r) => (Array.isArray(r.beds) ? r.beds : []));
  const occupied = beds.filter((b) => b.occupied).length;

  return (
    <div className="centre-inventory">
      <p className="date-sub">
        Managed by the centre in its partner app / portal — shown here read-only. Bed totals on the profile update automatically
        from these rooms.
      </p>
      {error && <div className="catalog-notice is-error">{error}</div>}

      <section>
        <h3>
          Rooms &amp; beds <span className="date-sub">· {occupied} occupied, {beds.length - occupied} free of {beds.length}</span>
        </h3>
        {rooms.length === 0 ? (
          <div className="catalog-empty">No rooms added yet.</div>
        ) : (
          <div className="table-scroll">
            <table className="custom-data-table">
              <thead>
                <tr>
                  <th>Room</th>
                  <th>Ward</th>
                  <th>Rate / day</th>
                  <th>Beds</th>
                  <th>Amenities</th>
                </tr>
              </thead>
              <tbody>
                {rooms.map((r) => {
                  const b = Array.isArray(r.beds) ? r.beds : [];
                  const occ = b.filter((x) => x.occupied).length;
                  return (
                    <tr key={r.id}>
                      <td className="partner-name-bold">{r.room_number || '—'}</td>
                      <td>{r.ward || '—'}</td>
                      <td>{inr(r.rate_per_day)}</td>
                      <td>
                        <div className="bed-chips">
                          {b.map((x, i) => (
                            <span key={x.id ?? i} className={`order-badge ${x.occupied ? 'tone-red' : 'tone-green'}`}>
                              {x.label || `Bed ${i + 1}`} · {x.occupied ? 'occupied' : 'free'}
                            </span>
                          ))}
                          {b.length === 0 && '—'}
                        </div>
                        {b.length > 0 && <div className="date-sub">{b.length - occ} free of {b.length}</div>}
                      </td>
                      <td className="date-sub">{r.amenities?.join(', ') || '—'}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section>
        <h3>
          Staff <span className="date-sub">· {staff.length}</span>
        </h3>
        {staff.length === 0 ? (
          <div className="catalog-empty">No staff added yet.</div>
        ) : (
          <div className="table-scroll">
            <table className="custom-data-table">
              <thead>
                <tr>
                  <th>Name</th>
                  <th>Role</th>
                  <th>Qualification</th>
                  <th>Experience</th>
                  <th>Ratio</th>
                  <th>Shift rate</th>
                  <th>Certificate</th>
                </tr>
              </thead>
              <tbody>
                {staff.map((s) => (
                  <tr key={s.id}>
                    <td className="partner-name-bold">{s.name || '—'}</td>
                    <td>{STAFF_ROLE_LABEL[s.role_type] ?? s.role_type}</td>
                    <td>{s.qualification || '—'}</td>
                    <td>{s.experience_years} yrs</td>
                    <td>{s.ratio || '—'}</td>
                    <td>{inr(s.shift_rate)}</td>
                    <td>
                      {s.is_certified ? (
                        <span className={`order-badge ${s.certificate_expiring ? 'tone-amber' : 'tone-green'}`}>
                          {s.certificate_expiring ? 'Expiring soon' : 'Certified'}
                        </span>
                      ) : (
                        <span className="order-badge tone-grey">Not certified</span>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section>
        <h3>
          Equipment <span className="date-sub">· {equipment.length}</span>
        </h3>
        {equipment.length === 0 ? (
          <div className="catalog-empty">No equipment added yet.</div>
        ) : (
          <div className="table-scroll">
            <table className="custom-data-table">
              <thead>
                <tr>
                  <th>Item</th>
                  <th>Category</th>
                  <th>Condition</th>
                  <th>Daily / monthly</th>
                  <th>Deposit</th>
                  <th>Stock</th>
                  <th>Available</th>
                </tr>
              </thead>
              <tbody>
                {equipment.map((e) => (
                  <tr key={e.id}>
                    <td>
                      <div className="partner-name-bold">{e.title || '—'}</div>
                      {e.specifications && <div className="date-sub">{e.specifications}</div>}
                    </td>
                    <td>{EQUIPMENT_CATEGORY_LABEL[e.category] ?? e.category}</td>
                    <td>{CONDITION_LABEL[e.condition] ?? e.condition}</td>
                    <td>
                      {inr(e.daily_rate)} / {inr(e.monthly_rate)}
                    </td>
                    <td>{inr(e.deposit_amount)}</td>
                    <td>{e.stock_quantity}</td>
                    <td>
                      <span className={`order-badge ${e.is_available ? 'tone-green' : 'tone-grey'}`}>{e.is_available ? 'Yes' : 'No'}</span>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  );
};
