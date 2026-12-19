import React, { useCallback, useEffect, useState } from 'react';
import { Mail, Pencil, Plus, RefreshCw, Save, Send, Star, Trash2, X } from 'lucide-react';
import {
  deleteEmailSender,
  loadEmailEvents,
  loadEmailLog,
  loadEmailSenders,
  loadEmailSettings,
  saveEmailSender,
  saveEmailSettings,
  sendTestEmail,
  updateEmailEvent,
  type EmailEvent,
  type EmailLogRow,
  type EmailSender,
  type EmailSenderInput,
  type EmailSettings,
} from '../lib/emails';

// Emails tab of Send Notifications: master switch, From addresses, which
// events are emailed (with their sender and optional Brevo template), a test
// email and the recent send log. Data: supabase/email.sql.

const GROUPS: { audience: EmailEvent['audience']; title: string; hint: string }[] = [
  { audience: 'customer', title: 'Customers', hint: 'Sent to the email on the customer’s profile.' },
  { audience: 'partner', title: 'Partners', hint: 'Sent to the partner’s email (or their profile email).' },
  { audience: 'admin', title: 'Admin team', hint: 'Sent to admins and team members with the matching section.' },
];

const when = (iso: string) =>
  new Date(iso).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });

const STATUS_CLASS: Record<EmailLogRow['status'], string> = {
  sent: 'status-verified',
  failed: 'status-flagged',
  skipped: 'status-pending',
};

const BLANK_SENDER: EmailSenderInput = { label: '', name: 'ALLCURO', email: '', reply_to: '', is_default: false };

type SettingsForm = Omit<EmailSettings, 'updated_at'>;

export const EmailSettingsView: React.FC = () => {
  const [settings, setSettings] = useState<EmailSettings | null>(null);
  const [form, setForm] = useState<SettingsForm | null>(null);
  const [senders, setSenders] = useState<EmailSender[]>([]);
  const [events, setEvents] = useState<EmailEvent[]>([]);
  const [templateDraft, setTemplateDraft] = useState<Record<string, string>>({});
  const [log, setLog] = useState<EmailLogRow[]>([]);
  const [editing, setEditing] = useState<{ id: string | null; v: EmailSenderInput } | null>(null);
  const [test, setTest] = useState({ to: '', senderId: '', templateId: '' });
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const load = useCallback(async () => {
    setError(null);
    try {
      const [s, snd, e, l] = await Promise.all([loadEmailSettings(), loadEmailSenders(), loadEmailEvents(), loadEmailLog()]);
      setSettings(s);
      setForm(s && { enabled: s.enabled, site_url: s.site_url, footer_note: s.footer_note });
      setSenders(snd);
      setEvents(e);
      setTemplateDraft({});
      setLog(l);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      setError(
        /email_settings|email_events|email_log|email_senders|footer_note/.test(msg)
          ? 'Email tables are missing or out of date. Run supabase/email.sql on the database (see EMAIL_SETUP.md).'
          : msg,
      );
    }
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
  }, [load]);

  const run = async (key: string, fn: () => Promise<void>, ok?: string) => {
    setBusy(key);
    setError(null);
    setNotice(null);
    try {
      await fn();
      if (ok) setNotice(ok);
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
    setBusy(null);
  };

  const patchEvent = (ev: EmailEvent, patch: Partial<Pick<EmailEvent, 'enabled' | 'sender_id' | 'brevo_template_id'>>) =>
    void run(`ev:${ev.event}`, async () => {
      await updateEmailEvent(ev.event, patch);
      setEvents((list) => list.map((x) => (x.event === ev.event ? { ...x, ...patch } : x)));
    });

  const commitTemplate = (ev: EmailEvent) => {
    const raw = templateDraft[ev.event];
    if (raw === undefined) return;
    const trimmed = raw.trim();
    const next = trimmed === '' ? null : Number(trimmed);
    if (next !== null && (!Number.isInteger(next) || next <= 0)) {
      setError('A Brevo template id is a whole number, e.g. 3 (leave empty for the built-in layout).');
      return;
    }
    setTemplateDraft((d) => {
      const rest = { ...d };
      delete rest[ev.event];
      return rest;
    });
    if (next !== ev.brevo_template_id) patchEvent(ev, { brevo_template_id: next });
  };

  const saveSettings = (e: React.FormEvent) => {
    e.preventDefault();
    if (!form) return;
    void run(
      'save',
      async () => {
        await saveEmailSettings(form);
        await load();
      },
      form.enabled ? 'Saved. Emails are on for the events switched on below.' : 'Saved. Emails are off.',
    );
  };

  const saveSender = (e: React.FormEvent) => {
    e.preventDefault();
    if (!editing) return;
    void run(
      'sender',
      async () => {
        await saveEmailSender(editing.id, editing.v);
        setEditing(null);
        setSenders(await loadEmailSenders());
      },
      'Sender saved. Make sure this address (or its domain) is verified in Brevo.',
    );
  };

  const removeSender = (s: EmailSender) => {
    const using = events.filter((e) => e.sender_id === s.id).length;
    const msg = using
      ? `Delete ${s.email}? ${using} event${using === 1 ? '' : 's'} using it will switch to the default sender.`
      : `Delete ${s.email}?`;
    if (!window.confirm(msg)) return;
    void run(`del:${s.id}`, async () => {
      await deleteEmailSender(s.id);
      await load();
    });
  };

  const makeDefault = (s: EmailSender) =>
    void run(`def:${s.id}`, async () => {
      await saveEmailSender(s.id, { label: s.label, name: s.name, email: s.email, reply_to: s.reply_to, is_default: true });
      setSenders(await loadEmailSenders());
    });

  const sendTest = (e: React.FormEvent) => {
    e.preventDefault();
    const templateId = test.templateId.trim() ? Number(test.templateId) : null;
    if (templateId !== null && (!Number.isInteger(templateId) || templateId <= 0)) {
      setError('A Brevo template id is a whole number, e.g. 3.');
      return;
    }
    void run(
      'test',
      async () => {
        await sendTestEmail(test.to.trim(), test.senderId || null, templateId);
        setLog(await loadEmailLog());
      },
      `Test email sent to ${test.to.trim()}. Check the inbox (and spam).`,
    );
  };

  if (!form) {
    return error ? <div className="catalog-notice is-error">{error}</div> : <div className="catalog-empty">Loading…</div>;
  }

  const changed =
    !!settings &&
    (form.enabled !== settings.enabled || form.site_url !== settings.site_url || form.footer_note !== settings.footer_note);
  const onCount = events.filter((e) => e.enabled).length;
  const defaultSender = senders.find((s) => s.is_default);
  const senderText = (s: EmailSender) => `${s.label} — ${s.name} <${s.email}>`;

  return (
    <>
      {error && <div className="catalog-notice is-error">{error}</div>}
      {notice && <div className="catalog-notice">{notice}</div>}

      {/* Master switch + general settings */}
      <form className="payouts-table-box" style={{ padding: 20 }} onSubmit={saveSettings}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 12, marginBottom: 16 }}>
          <Mail size={18} />
          <div style={{ flex: 1 }}>
            <div className="partner-name-bold">Email notifications</div>
            <div className="date-sub">
              {settings?.enabled
                ? `On — ${onCount} of ${events.length} events are sent automatically by email as well as in the app inbox.`
                : 'Off — nothing is emailed. The app inbox and pushes work as before.'}
            </div>
          </div>
          <label className="partner-switch">
            <input type="checkbox" checked={form.enabled} onChange={(e) => setForm({ ...form, enabled: e.target.checked })} />
            <span className="partner-switch-track" />
            <span className="partner-switch-text">{form.enabled ? 'On' : 'Off'}</span>
          </label>
        </div>
        <div className="catalog-form-grid">
          <label className="catalog-field">
            <span>Website (for the buttons in emails)</span>
            <input required value={form.site_url} onChange={(e) => setForm({ ...form, site_url: e.target.value })} />
          </label>
          <label className="catalog-field">
            <span>Footer line (company name and address, optional)</span>
            <input
              maxLength={300}
              value={form.footer_note}
              placeholder="ALLCURO Healthcare Pvt Ltd · Address, City, PIN"
              onChange={(e) => setForm({ ...form, footer_note: e.target.value })}
            />
          </label>
        </div>
        <div className="catalog-modal-actions">
          <button className="btn-sm-primary" disabled={busy === 'save' || !changed}>
            <Save size={14} /> {busy === 'save' ? 'Saving…' : 'Save'}
          </button>
        </div>
      </form>

      {/* Senders */}
      <div style={{ display: 'flex', alignItems: 'center', marginTop: 28 }}>
        <div style={{ flex: 1 }}>
          <h2 className="view-title" style={{ fontSize: 18 }}>Sender addresses</h2>
          <p className="view-subtitle">
            The “From” addresses. Each must be verified in Brevo (or be on a verified domain such as allcuro.com). The
            default is used for every event that doesn’t pick one.
          </p>
        </div>
        {!editing && (
          <button className="btn-sm-outline" onClick={() => setEditing({ id: null, v: { ...BLANK_SENDER } })}>
            <Plus size={13} /> Add sender
          </button>
        )}
      </div>

      {editing && (
        <form className="payouts-table-box" style={{ padding: 20, marginBottom: 12 }} onSubmit={saveSender}>
          <div className="catalog-form-grid">
            <label className="catalog-field">
              <span>Label (only you see it)</span>
              <input
                required
                maxLength={40}
                value={editing.v.label}
                placeholder="No-reply, Care desk, Partners…"
                onChange={(e) => setEditing({ ...editing, v: { ...editing.v, label: e.target.value } })}
              />
            </label>
            <label className="catalog-field">
              <span>Name shown in the inbox</span>
              <input
                required
                maxLength={70}
                value={editing.v.name}
                onChange={(e) => setEditing({ ...editing, v: { ...editing.v, name: e.target.value } })}
              />
            </label>
            <label className="catalog-field">
              <span>From address</span>
              <input
                required
                type="email"
                value={editing.v.email}
                placeholder="no-reply@allcuro.com"
                onChange={(e) => setEditing({ ...editing, v: { ...editing.v, email: e.target.value } })}
              />
            </label>
            <label className="catalog-field">
              <span>Replies go to (optional — e.g. care@ for a no-reply sender)</span>
              <input
                type="email"
                value={editing.v.reply_to}
                placeholder="care@allcuro.com"
                onChange={(e) => setEditing({ ...editing, v: { ...editing.v, reply_to: e.target.value } })}
              />
            </label>
          </div>
          <div className="catalog-modal-actions">
            <button type="button" className="btn-sm-outline" onClick={() => setEditing(null)}>
              <X size={13} /> Cancel
            </button>
            <button className="btn-sm-primary" disabled={busy === 'sender'}>
              <Save size={14} /> {busy === 'sender' ? 'Saving…' : 'Save sender'}
            </button>
          </div>
        </form>
      )}

      <div className="payouts-table-box">
        {senders.length === 0 ? (
          <div className="catalog-empty">No senders yet. Add one — nothing can be emailed without it.</div>
        ) : (
          <table className="custom-data-table">
            <thead>
              <tr>
                <th>Sender</th>
                <th>Replies go to</th>
                <th style={{ width: 230 }} />
              </tr>
            </thead>
            <tbody>
              {senders.map((s) => (
                <tr key={s.id}>
                  <td>
                    <div className="partner-name-bold">
                      {s.label}{' '}
                      {s.is_default && <span className="status-pill status-verified">Default</span>}
                    </div>
                    <div className="date-sub">
                      {s.name} &lt;{s.email}&gt;
                    </div>
                  </td>
                  <td className="date-sub">{s.reply_to || 'the sender'}</td>
                  <td style={{ textAlign: 'right', whiteSpace: 'nowrap' }}>
                    {!s.is_default && (
                      <button className="btn-sm-outline" disabled={busy === `def:${s.id}`} onClick={() => makeDefault(s)}>
                        <Star size={13} /> Make default
                      </button>
                    )}{' '}
                    <button
                      className="catalog-icon-btn"
                      aria-label="Edit sender"
                      onClick={() =>
                        setEditing({
                          id: s.id,
                          v: { label: s.label, name: s.name, email: s.email, reply_to: s.reply_to, is_default: s.is_default },
                        })
                      }
                    >
                      <Pencil size={14} />
                    </button>
                    {!s.is_default && (
                      <button
                        className="catalog-icon-btn"
                        aria-label="Delete sender"
                        disabled={busy === `del:${s.id}`}
                        onClick={() => removeSender(s)}
                      >
                        <Trash2 size={14} />
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>

      {/* Events */}
      <h2 className="view-title" style={{ fontSize: 18, marginTop: 28 }}>Which events send an email</h2>
      <p className="view-subtitle" style={{ marginBottom: 12 }}>
        These are sent automatically when the event happens. Every event always shows in the app inbox; switch one on to
        also email it. Template: leave empty for ALLCURO’s built-in design, or enter the id of a template you designed in
        Brevo (Campaigns → Templates).
      </p>
      {GROUPS.map((g) => {
        const rows = events.filter((e) => e.audience === g.audience);
        if (!rows.length) return null;
        return (
          <div className="payouts-table-box table-scroll" key={g.audience} style={{ marginBottom: 16 }}>
            <table className="custom-data-table">
              <thead>
                <tr>
                  <th>
                    {g.title} <span className="date-sub" style={{ fontWeight: 400 }}>· {g.hint}</span>
                  </th>
                  <th style={{ width: 230 }}>From</th>
                  <th style={{ width: 110 }}>Template</th>
                  <th style={{ width: 90 }}>Email</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((ev) => (
                  <tr key={ev.event}>
                    <td>
                      <div className="partner-name-bold">{ev.label}</div>
                      {ev.description && <div className="date-sub">{ev.description}</div>}
                    </td>
                    <td>
                      <select
                        value={ev.sender_id ?? ''}
                        disabled={busy === `ev:${ev.event}`}
                        onChange={(e) => patchEvent(ev, { sender_id: e.target.value || null })}
                        style={{ maxWidth: 220 }}
                      >
                        <option value="">Default{defaultSender ? ` (${defaultSender.email})` : ''}</option>
                        {senders
                          .filter((s) => !s.is_default)
                          .map((s) => (
                            <option key={s.id} value={s.id}>
                              {s.label} ({s.email})
                            </option>
                          ))}
                      </select>
                    </td>
                    <td>
                      <input
                        inputMode="numeric"
                        placeholder="Built-in"
                        style={{ width: 90 }}
                        value={templateDraft[ev.event] ?? (ev.brevo_template_id ? String(ev.brevo_template_id) : '')}
                        onChange={(e) => setTemplateDraft((d) => ({ ...d, [ev.event]: e.target.value }))}
                        onBlur={() => commitTemplate(ev)}
                        onKeyDown={(e) => {
                          if (e.key === 'Enter') (e.target as HTMLInputElement).blur();
                        }}
                      />
                    </td>
                    <td>
                      <label className="partner-switch">
                        <input
                          type="checkbox"
                          checked={ev.enabled}
                          disabled={busy === `ev:${ev.event}`}
                          onChange={() => patchEvent(ev, { enabled: !ev.enabled })}
                        />
                        <span className="partner-switch-track" />
                        <span className="partner-switch-text">{ev.enabled ? 'On' : 'Off'}</span>
                      </label>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        );
      })}

      {/* Test */}
      <h2 className="view-title" style={{ fontSize: 18, marginTop: 28 }}>Send a test email</h2>
      <form className="payouts-table-box" style={{ padding: 20 }} onSubmit={sendTest}>
        <div className="catalog-form-grid">
          <label className="catalog-field">
            <span>To (works even while emails are off)</span>
            <input
              required
              type="email"
              value={test.to}
              placeholder="you@example.com"
              onChange={(e) => setTest({ ...test, to: e.target.value })}
            />
          </label>
          <label className="catalog-field">
            <span>From</span>
            <select value={test.senderId} onChange={(e) => setTest({ ...test, senderId: e.target.value })}>
              {senders.map((s) => (
                <option key={s.id} value={s.is_default ? '' : s.id}>
                  {senderText(s)}
                </option>
              ))}
            </select>
          </label>
          <label className="catalog-field">
            <span>Brevo template id (optional)</span>
            <input
              inputMode="numeric"
              placeholder="Built-in design"
              value={test.templateId}
              onChange={(e) => setTest({ ...test, templateId: e.target.value })}
            />
          </label>
        </div>
        <div className="catalog-modal-actions">
          <button className="btn-sm-outline" disabled={busy === 'test'}>
            <Send size={13} /> {busy === 'test' ? 'Sending…' : 'Send test'}
          </button>
        </div>
      </form>

      {/* Log */}
      <div style={{ display: 'flex', alignItems: 'center', marginTop: 28 }}>
        <h2 className="view-title" style={{ fontSize: 18, flex: 1 }}>Recent emails</h2>
        <button className="btn-sm-outline" onClick={() => void run('log', async () => setLog(await loadEmailLog()))}>
          <RefreshCw size={13} /> Refresh
        </button>
      </div>
      <div className="payouts-table-box">
        {log.length === 0 ? (
          <div className="catalog-empty">No emails yet.</div>
        ) : (
          <table className="custom-data-table">
            <thead>
              <tr>
                <th>When</th>
                <th>To</th>
                <th>Subject</th>
                <th>Status</th>
              </tr>
            </thead>
            <tbody>
              {log.map((r) => (
                <tr key={r.id}>
                  <td className="date-sub nowrap">{when(r.created_at)}</td>
                  <td>{r.to_email || '—'}</td>
                  <td>
                    <div>{r.subject}</div>
                    <div className="date-sub">
                      {events.find((e) => e.event === r.event)?.label ?? r.event}
                      {r.error ? ` · ${r.error}` : ''}
                    </div>
                  </td>
                  <td>
                    <span className={`status-pill ${STATUS_CLASS[r.status]}`}>{r.status}</span>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </div>
    </>
  );
};
