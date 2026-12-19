import React, { useCallback, useEffect, useState } from 'react';
import { Mail, RefreshCw, Save, Send } from 'lucide-react';
import {
  loadEmailEvents,
  loadEmailLog,
  loadEmailSettings,
  saveEmailSettings,
  sendTestEmail,
  setEmailEvent,
  type EmailEvent,
  type EmailLogRow,
  type EmailSettings,
} from '../lib/emails';

// Emails tab of Send Notifications: which events are also emailed (Brevo),
// the sender, a test email and the recent send log. Data: supabase/email.sql.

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

export const EmailSettingsView: React.FC = () => {
  const [settings, setSettings] = useState<EmailSettings | null>(null);
  const [form, setForm] = useState<Omit<EmailSettings, 'updated_at'> | null>(null);
  const [events, setEvents] = useState<EmailEvent[]>([]);
  const [log, setLog] = useState<EmailLogRow[]>([]);
  const [testTo, setTestTo] = useState('');
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const load = useCallback(async () => {
    setError(null);
    try {
      const [s, e, l] = await Promise.all([loadEmailSettings(), loadEmailEvents(), loadEmailLog()]);
      setSettings(s);
      setForm(
        s && {
          enabled: s.enabled,
          sender_name: s.sender_name,
          sender_email: s.sender_email,
          reply_to: s.reply_to,
          site_url: s.site_url,
        },
      );
      setEvents(e);
      setLog(l);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      setError(
        /email_settings|email_events|email_log/.test(msg)
          ? 'Email tables are missing. Run supabase/email.sql on the database (see EMAIL_SETUP.md).'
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

  const save = (e: React.FormEvent) => {
    e.preventDefault();
    if (!form) return;
    void run(
      'save',
      async () => {
        await saveEmailSettings(form);
        await load();
      },
      form.enabled ? 'Saved. Emails are on for the events ticked below.' : 'Saved. Emails are off.',
    );
  };

  const toggleEvent = (ev: EmailEvent) =>
    void run(`ev:${ev.event}`, async () => {
      await setEmailEvent(ev.event, !ev.enabled);
      setEvents((list) => list.map((x) => (x.event === ev.event ? { ...x, enabled: !ev.enabled } : x)));
    });

  const test = (e: React.FormEvent) => {
    e.preventDefault();
    void run(
      'test',
      async () => {
        await sendTestEmail(testTo.trim());
        setLog(await loadEmailLog());
      },
      `Test email sent to ${testTo.trim()}. Check the inbox (and spam).`,
    );
  };

  if (!form) {
    return (
      <>
        {error ? <div className="catalog-notice is-error">{error}</div> : <div className="catalog-empty">Loading…</div>}
      </>
    );
  }

  const changed =
    !!settings &&
    (form.enabled !== settings.enabled ||
      form.sender_name !== settings.sender_name ||
      form.sender_email !== settings.sender_email ||
      form.reply_to !== settings.reply_to ||
      form.site_url !== settings.site_url);
  const onCount = events.filter((e) => e.enabled).length;

  return (
    <>
      {error && <div className="catalog-notice is-error">{error}</div>}
      {notice && <div className="catalog-notice">{notice}</div>}

      <form className="payouts-table-box" style={{ padding: 20 }} onSubmit={save}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 12, marginBottom: 16 }}>
          <Mail size={18} />
          <div style={{ flex: 1 }}>
            <div className="partner-name-bold">Email notifications</div>
            <div className="date-sub">
              {settings?.enabled
                ? `On — ${onCount} of ${events.length} events are emailed as well as shown in the app inbox.`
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
            <span>Sender name</span>
            <input required maxLength={70} value={form.sender_name} onChange={(e) => setForm({ ...form, sender_name: e.target.value })} />
          </label>
          <label className="catalog-field">
            <span>Sender email — must be a verified sender in Brevo</span>
            <input
              required
              type="email"
              value={form.sender_email}
              onChange={(e) => setForm({ ...form, sender_email: e.target.value })}
            />
          </label>
          <label className="catalog-field">
            <span>Reply-to (optional)</span>
            <input type="email" value={form.reply_to} placeholder="care@allcuro.com" onChange={(e) => setForm({ ...form, reply_to: e.target.value })} />
          </label>
          <label className="catalog-field">
            <span>Website (for the buttons in emails)</span>
            <input required value={form.site_url} onChange={(e) => setForm({ ...form, site_url: e.target.value })} />
          </label>
        </div>
        <div className="catalog-modal-actions">
          <button className="btn-sm-primary" disabled={busy === 'save' || !changed}>
            <Save size={14} /> {busy === 'save' ? 'Saving…' : 'Save'}
          </button>
        </div>
      </form>

      <h2 className="view-title" style={{ fontSize: 18, marginTop: 28 }}>Which events send an email</h2>
      <p className="view-subtitle" style={{ marginBottom: 12 }}>
        Every event below always shows in the app inbox. Switch one on to also email it.
      </p>
      {GROUPS.map((g) => {
        const rows = events.filter((e) => e.audience === g.audience);
        if (!rows.length) return null;
        return (
          <div className="payouts-table-box" key={g.audience} style={{ marginBottom: 16 }}>
            <table className="custom-data-table">
              <thead>
                <tr>
                  <th>
                    {g.title} <span className="date-sub" style={{ fontWeight: 400 }}>· {g.hint}</span>
                  </th>
                  <th style={{ width: 110 }}>Email</th>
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
                      <label className="partner-switch">
                        <input
                          type="checkbox"
                          checked={ev.enabled}
                          disabled={busy === `ev:${ev.event}`}
                          onChange={() => toggleEvent(ev)}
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

      <h2 className="view-title" style={{ fontSize: 18, marginTop: 28 }}>Send a test email</h2>
      <form className="payouts-table-box" style={{ padding: 20, display: 'flex', gap: 8, alignItems: 'flex-end' }} onSubmit={test}>
        <label className="catalog-field" style={{ flex: 1 }}>
          <span>To (uses the saved sender, even while emails are off)</span>
          <input required type="email" value={testTo} placeholder="you@example.com" onChange={(e) => setTestTo(e.target.value)} />
        </label>
        <button className="btn-sm-outline" disabled={busy === 'test'}>
          <Send size={13} /> {busy === 'test' ? 'Sending…' : 'Send test'}
        </button>
      </form>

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
