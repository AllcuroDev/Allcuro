import React, { useCallback, useEffect, useState } from 'react';
import { KeyRound, Pencil, Plus, RefreshCw, Trash2, UserCheck, UserX, X } from 'lucide-react';
import { STAFF_SECTIONS, type StaffSection } from '../types/admin';
import { createStaff, deleteStaff, listStaff, setStaffPassword, updateStaff, type StaffMember } from '../lib/team';

// Team: sub-admin logins made by the full admin. Each member signs in on the
// normal admin login and opens only the sections ticked here; the database
// enforces the same list (public.has_admin_section, supabase/admin_staff.sql).

const sectionLabel = (id: string) => STAFF_SECTIONS.find((s) => s.id === id)?.label ?? id;

const when = (iso: string | null) =>
  iso ? new Date(iso).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }) : 'Never';

type Editing = { member: StaffMember | null };

export const TeamView: React.FC = () => {
  const [rows, setRows] = useState<StaffMember[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [editing, setEditing] = useState<Editing | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      setRows(await listStaff());
      setError(null);
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
  }, [load]);

  const act = async (m: StaffMember, fn: () => Promise<unknown>, done: string) => {
    setBusyId(m.user_id);
    setError(null);
    setNotice(null);
    try {
      await fn();
      setNotice(done);
      await load();
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    }
    setBusyId(null);
  };

  const toggleActive = (m: StaffMember) =>
    act(
      m,
      () => updateStaff(m.user_id, { isActive: !m.is_active }),
      m.is_active ? `${m.full_name} is disabled and signed out.` : `${m.full_name} can sign in again.`,
    );

  const resetPassword = (m: StaffMember) => {
    const pw = window.prompt(`New password for ${m.full_name} (${m.email}) — at least 8 characters:`);
    if (pw == null) return;
    if (pw.length < 8) return setError('The password needs at least 8 characters.');
    void act(m, () => setStaffPassword(m.user_id, pw), `Password changed for ${m.full_name}. Share it with them privately.`);
  };

  const remove = (m: StaffMember) => {
    if (!window.confirm(`Remove ${m.full_name} (${m.email}) from the team?\n\nTheir admin panel login is deleted. This can't be undone.`)) return;
    void act(m, () => deleteStaff(m.user_id), `${m.full_name} was removed from the team.`);
  };

  return (
    <div className="services-catalog-layout">
      <div className="view-header-row">
        <div>
          <h1 className="view-title">Team</h1>
          <p className="view-subtitle">
            Sub-admin logins for your teams. Each person signs in here with their email and password and sees only the sections you tick.
          </p>
        </div>
        <div className="catalog-header-actions">
          <button className="btn-sm-outline" onClick={() => void load()}>
            <RefreshCw size={13} /> Refresh
          </button>
          <button className="btn-sm-primary" onClick={() => setEditing({ member: null })}>
            <Plus size={14} /> Add team member
          </button>
        </div>
      </div>

      {error && <div className="catalog-notice is-error">{error}</div>}
      {notice && <div className="catalog-notice">{notice}</div>}

      <div className="payouts-table-box">
        {loading ? (
          <div className="catalog-empty">Loading team…</div>
        ) : rows.length === 0 ? (
          <div className="catalog-empty">No team members yet. Add one to give someone access to part of the panel.</div>
        ) : (
          <table className="custom-data-table">
            <thead>
              <tr>
                <th>Name</th>
                <th>Sections</th>
                <th>Last sign-in</th>
                <th>Status</th>
                <th />
              </tr>
            </thead>
            <tbody>
              {rows.map((m) => (
                <tr key={m.user_id} className={m.is_active ? '' : 'catalog-row-hidden'}>
                  <td>
                    <div className="partner-name-bold">{m.full_name || '—'}</div>
                    <div className="date-sub">{m.email}</div>
                  </td>
                  <td>
                    <div className="date-sub">{m.sections.map(sectionLabel).join(', ') || 'None'}</div>
                  </td>
                  <td className="date-sub">{when(m.last_sign_in_at)}</td>
                  <td>
                    <span className={`catalog-status ${m.is_active ? 'is-live' : 'is-hidden'}`}>
                      {m.is_active ? 'Active' : 'Disabled'}
                    </span>
                  </td>
                  <td>
                    <div className="catalog-row-actions">
                      <button className="catalog-icon-btn" title="Edit name & sections" disabled={busyId === m.user_id} onClick={() => setEditing({ member: m })}>
                        <Pencil size={14} />
                      </button>
                      <button className="catalog-icon-btn" title="Set a new password" disabled={busyId === m.user_id} onClick={() => resetPassword(m)}>
                        <KeyRound size={14} />
                      </button>
                      <button
                        className="catalog-icon-btn"
                        title={m.is_active ? 'Disable (signs them out)' : 'Enable'}
                        disabled={busyId === m.user_id}
                        onClick={() => void toggleActive(m)}
                      >
                        {m.is_active ? <UserX size={14} /> : <UserCheck size={14} />}
                      </button>
                      <button className="catalog-icon-btn" title="Remove" disabled={busyId === m.user_id} onClick={() => remove(m)}>
                        <Trash2 size={14} />
                      </button>
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>

      {editing && (
        <MemberEditor
          member={editing.member}
          onClose={() => setEditing(null)}
          onSaved={(msg) => {
            setEditing(null);
            setNotice(msg);
            void load();
          }}
        />
      )}
    </div>
  );
};

const MemberEditor: React.FC<{
  member: StaffMember | null;
  onClose: () => void;
  onSaved: (message: string) => void;
}> = ({ member, onClose, onSaved }) => {
  const isNew = member == null;
  const [fullName, setFullName] = useState(member?.full_name ?? '');
  const [email, setEmail] = useState(member?.email ?? '');
  const [password, setPassword] = useState('');
  const [sections, setSections] = useState<StaffSection[]>(member?.sections ?? []);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const toggle = (id: StaffSection) =>
    setSections((prev) => (prev.includes(id) ? prev.filter((s) => s !== id) : [...prev, id]));

  const save = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!sections.length) return setError('Tick at least one section.');
    if (isNew && password.length < 8) return setError('The password needs at least 8 characters.');
    setBusy(true);
    setError(null);
    try {
      if (isNew) {
        await createStaff({ email: email.trim(), password, fullName: fullName.trim(), sections });
        onSaved(`${fullName.trim()} can now sign in with ${email.trim()} and the password you set. Share it with them privately.`);
      } else {
        await updateStaff(member.user_id, { fullName: fullName.trim(), sections });
        onSaved(`Saved ${fullName.trim()}. New sections apply the next time they load the panel.`);
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
      setBusy(false);
    }
  };

  return (
    <div className="catalog-modal-backdrop" onClick={onClose}>
      <form className="catalog-modal" onClick={(e) => e.stopPropagation()} onSubmit={save}>
        <div className="catalog-modal-head">
          <h2>{isNew ? 'Add team member' : `Edit ${member.full_name}`}</h2>
          <button type="button" className="catalog-icon-btn" onClick={onClose} aria-label="Close">
            <X size={16} />
          </button>
        </div>
        <div className="catalog-form-grid">
          <label className="catalog-field">
            <span>Name</span>
            <input required value={fullName} onChange={(e) => setFullName(e.target.value)} />
          </label>
          <label className="catalog-field">
            <span>Email (their login)</span>
            <input type="email" required disabled={!isNew} value={email} onChange={(e) => setEmail(e.target.value)} />
          </label>
          {isNew && (
            <label className="catalog-field is-wide">
              <span>Password (at least 8 characters)</span>
              <input
                type="text"
                required
                minLength={8}
                autoComplete="new-password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
              />
            </label>
          )}
          <div className="catalog-field is-wide">
            <span>Sections they can open</span>
            <div className="team-section-grid">
              {STAFF_SECTIONS.map((s) => (
                <label key={s.id} className={`team-section-option ${sections.includes(s.id) ? 'is-on' : ''}`}>
                  <input type="checkbox" checked={sections.includes(s.id)} onChange={() => toggle(s.id)} />
                  <span>
                    <b>{s.label}</b>
                    <small>{s.hint}</small>
                  </span>
                </label>
              ))}
            </div>
          </div>
        </div>
        {error && <div className="catalog-notice is-error">{error}</div>}
        <div className="catalog-modal-actions">
          <button type="button" className="btn-sm-outline" onClick={onClose}>
            Cancel
          </button>
          <button className="btn-sm-primary" disabled={busy}>
            {busy ? 'Saving…' : isNew ? 'Create login' : 'Save'}
          </button>
        </div>
      </form>
    </div>
  );
};
