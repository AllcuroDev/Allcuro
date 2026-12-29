import React, { useCallback, useEffect, useState } from 'react';
import { MessageCircle, Pencil, RefreshCw, Save, Send, Upload, X } from 'lucide-react';
import {
  loadWhatsAppConnection,
  loadWhatsAppEvents,
  loadWhatsAppLog,
  loadWhatsAppSettings,
  saveWhatsAppSettings,
  sendTestWhatsApp,
  submitWhatsAppTemplates,
  syncWhatsAppTemplates,
  updateWhatsAppEvent,
  type WhatsAppConnection,
  type WhatsAppEvent,
  type WhatsAppLogRow,
  type WhatsAppSettings,
} from '../lib/whatsapp';

// WhatsApp tab of Send Notifications: master switch, which events go out on
// WhatsApp, each message's text and Meta approval, a test message and the log.
// Data: supabase/whatsapp.sql. Sending + Meta calls: Edge Function `whatsapp`.

const GROUPS: { audience: WhatsAppEvent['audience']; title: string; hint: string }[] = [
  { audience: 'customer', title: 'Customers', hint: 'Sent to the login number of customers who turned on WhatsApp updates.' },
  { audience: 'partner', title: 'Partners', hint: 'Sent to the login number of partners who turned on WhatsApp updates.' },
  { audience: 'admin', title: 'Admin team', hint: 'Sent to the team numbers above.' },
];

const when = (iso: string) =>
  new Date(iso).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });

const LOG_CLASS: Record<WhatsAppLogRow['status'], string> = {
  sending: 'status-pending',
  sent: 'status-pending',
  delivered: 'status-verified',
  read: 'status-verified',
  failed: 'status-flagged',
};

const waiting = (s: string) => s === 'PENDING' || s === 'IN_APPEAL';
const edited = (ev: WhatsAppEvent) => !!ev.submitted && ev.submitted.body !== ev.body;
/** Not with Meta yet, turned down, or changed since. */
const needsSubmit = (ev: WhatsAppEvent) => edited(ev) || !(ev.meta_status === 'APPROVED' || waiting(ev.meta_status));

function metaState(ev: WhatsAppEvent): { text: string; cls: string; note?: string } {
  if (edited(ev)) {
    return { text: 'Text changed', cls: 'status-pending', note: ev.live ? 'The approved text is used until you submit the new one and Meta approves it.' : 'Submit it again.' };
  }
  if (ev.meta_status === 'APPROVED') return { text: 'Approved', cls: 'status-verified' };
  if (waiting(ev.meta_status)) return { text: 'In review', cls: 'status-pending', note: ev.live ? 'The previous text is used until then.' : undefined };
  if (ev.meta_status === 'NOT_SUBMITTED') return { text: 'Not submitted', cls: 'status-pending' };
  const text = ev.meta_status.replace(/_/g, ' ').toLowerCase();
  return { text: text[0].toUpperCase() + text.slice(1), cls: 'status-flagged', note: ev.meta_reason || 'Edit the text and submit it again.' };
}

const message = (err: unknown) => (err instanceof Error ? err.message : String(err));

export const WhatsAppSettingsView: React.FC = () => {
  const [settings, setSettings] = useState<WhatsAppSettings | null>(null);
  const [enabled, setEnabled] = useState(false);
  const [team, setTeam] = useState('');
  const [events, setEvents] = useState<WhatsAppEvent[]>([]);
  const [log, setLog] = useState<WhatsAppLogRow[]>([]);
  const [connection, setConnection] = useState<WhatsAppConnection | null>(null);
  const [connectionError, setConnectionError] = useState<string | null>(null);
  const [editing, setEditing] = useState<{ event: string; body: string } | null>(null);
  const [test, setTest] = useState({ to: '', event: '' });
  const [busy, setBusy] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const load = useCallback(async () => {
    setError(null);
    try {
      const [s, e, l] = await Promise.all([loadWhatsAppSettings(), loadWhatsAppEvents(), loadWhatsAppLog()]);
      setSettings(s);
      setEnabled(s?.enabled ?? false);
      setTeam((s?.team_numbers ?? []).join(', '));
      setEvents(e);
      setLog(l);
    } catch (err) {
      const msg = message(err);
      setError(
        /whatsapp_(settings|events|log)/.test(msg)
          ? 'WhatsApp tables are missing. Run supabase/whatsapp.sql on the database (see WHATSAPP_SETUP.md).'
          : msg,
      );
    }
    try {
      setConnection(await loadWhatsAppConnection());
      setConnectionError(null);
    } catch (err) {
      setConnectionError(message(err));
    }
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
  }, [load]);

  const run = async (key: string, fn: () => Promise<string | void>) => {
    setBusy(key);
    setError(null);
    setNotice(null);
    try {
      const ok = await fn();
      if (ok) setNotice(ok);
    } catch (err) {
      setError(message(err));
    }
    setBusy(null);
  };

  const save = (e: React.FormEvent) => {
    e.preventDefault();
    void run('save', async () => {
      await saveWhatsAppSettings({ enabled, team_numbers: team.split(/[,;\n]/).map((n) => n.trim()).filter(Boolean) });
      await load();
      return enabled ? 'Saved. WhatsApp is on for the events switched on below that Meta has approved.' : 'Saved. WhatsApp is off.';
    });
  };

  const toggle = (ev: WhatsAppEvent) =>
    void run(`ev:${ev.event}`, async () => {
      await updateWhatsAppEvent(ev.event, { enabled: !ev.enabled });
      setEvents((list) => list.map((x) => (x.event === ev.event ? { ...x, enabled: !ev.enabled } : x)));
    });

  const saveText = (e: React.FormEvent) => {
    e.preventDefault();
    if (!editing) return;
    void run('text', async () => {
      await updateWhatsAppEvent(editing.event, { body: editing.body });
      setEditing(null);
      setEvents(await loadWhatsAppEvents());
      return 'Text saved. Submit it to Meta for approval to start using it.';
    });
  };

  const submit = (list: WhatsAppEvent[]) => {
    const msg =
      list.length === 1
        ? `Send “${list[0].label}” to Meta for approval?`
        : `Send ${list.length} message texts to Meta for approval? Meta usually answers within a day.`;
    if (!window.confirm(msg)) return;
    void run('submit', async () => {
      const { results } = await submitWhatsAppTemplates(list.map((e) => e.event));
      setEvents(await loadWhatsAppEvents());
      const failed = results.filter((r) => !r.ok);
      if (failed.length) {
        const label = (id: string) => events.find((x) => x.event === id)?.label ?? id;
        throw new Error(
          `${results.length - failed.length} submitted, ${failed.length} not accepted — ${failed.map((f) => `${label(f.event)}: ${f.error}`).join('; ')}`,
        );
      }
      return `${results.length} submitted. Press “Refresh status” later to see Meta’s answer.`;
    });
  };

  const sync = () =>
    void run('sync', async () => {
      await syncWhatsAppTemplates();
      setEvents(await loadWhatsAppEvents());
      return 'Approval status is up to date.';
    });

  const sendTest = (e: React.FormEvent) => {
    e.preventDefault();
    void run('test', async () => {
      try {
        await sendTestWhatsApp(test.to.trim(), test.event);
      } finally {
        setLog(await loadWhatsAppLog());
      }
      return `Test handed to WhatsApp for ${test.to.trim()}. The log below shows when it is delivered.`;
    });
  };

  if (!settings) {
    return error ? <div className="catalog-notice is-error">{error}</div> : <div className="catalog-empty">Loading…</div>;
  }

  const missing = connection
    ? ([
        [connection.token, 'access token'],
        [connection.phone_number_id, 'phone number ID'],
        [connection.waba_id, 'business account ID'],
        [connection.app_secret, 'app secret'],
        [connection.verify_token, 'webhook verify token'],
      ] as const)
        .filter(([ok]) => !ok)
        .map(([, label]) => label)
    : [];
  const canCallMeta = !!connection?.token && !!connection.waba_id;
  const toSubmit = events.filter(needsSubmit);
  const sending = events.filter((e) => e.enabled && e.live).length;
  const changed = enabled !== settings.enabled || team !== settings.team_numbers.join(', ');
  const approved = events.filter((e) => e.live);

  return (
    <>
      {error && <div className="catalog-notice is-error">{error}</div>}
      {notice && <div className="catalog-notice">{notice}</div>}
      {connectionError && <div className="catalog-notice is-error">Couldn’t check the WhatsApp connection: {connectionError}</div>}
      {missing.length > 0 && (
        <div className="catalog-notice is-error">
          Not fully connected to Meta yet. Still missing: {missing.join(', ')}. Follow WHATSAPP_SETUP.md. Webhook address for Meta:{' '}
          <code>{connection?.webhook_url}</code>
        </div>
      )}

      <form className="payouts-table-box" style={{ padding: 20 }} onSubmit={save}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 12, marginBottom: 16 }}>
          <MessageCircle size={18} />
          <div style={{ flex: 1 }}>
            <div className="partner-name-bold">WhatsApp notifications</div>
            <div className="date-sub">
              {settings.enabled
                ? `On — ${sending} approved event${sending === 1 ? ' is' : 's are'} sent on WhatsApp to people who agreed to it.`
                : 'Off — nothing is sent on WhatsApp. The app inbox, pushes and emails work as before.'}
            </div>
          </div>
          <label className="partner-switch">
            <input type="checkbox" checked={enabled} onChange={(e) => setEnabled(e.target.checked)} />
            <span className="partner-switch-track" />
            <span className="partner-switch-text">{enabled ? 'On' : 'Off'}</span>
          </label>
        </div>
        <label className="catalog-field">
          <span>Team numbers for admin alerts (optional, separate with commas)</span>
          <input value={team} placeholder="98765 43210, 98765 43211" onChange={(e) => setTeam(e.target.value)} />
        </label>
        <div className="catalog-modal-actions">
          <button className="btn-sm-primary" disabled={busy === 'save' || !changed}>
            <Save size={14} /> {busy === 'save' ? 'Saving…' : 'Save'}
          </button>
        </div>
      </form>

      <div style={{ display: 'flex', alignItems: 'center', gap: 8, flexWrap: 'wrap', marginTop: 28, marginBottom: 12 }}>
        <div style={{ flex: 1, minWidth: 260 }}>
          <h2 className="view-title" style={{ fontSize: 18 }}>Which events send a WhatsApp message</h2>
          <p className="view-subtitle">
            An event is sent when its switch is on <b>and</b> Meta has approved its text. Meta charges per message; offers and
            announcements (marketing) cost more than booking updates.
          </p>
        </div>
        <button className="btn-sm-outline" disabled={!canCallMeta || busy === 'sync'} onClick={sync}>
          <RefreshCw size={13} /> {busy === 'sync' ? 'Checking…' : 'Refresh status'}
        </button>
        <button className="btn-sm-primary" disabled={!canCallMeta || !toSubmit.length || busy === 'submit'} onClick={() => submit(toSubmit)}>
          <Upload size={13} /> {busy === 'submit' ? 'Submitting…' : `Submit to Meta (${toSubmit.length})`}
        </button>
      </div>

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
                  <th style={{ width: 210 }}>Meta approval</th>
                  <th style={{ width: 90 }}>WhatsApp</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((ev) => {
                  const st = metaState(ev);
                  const open = editing?.event === ev.event ? editing : null;
                  const category = ev.meta_category || ev.category;
                  return (
                    <tr key={ev.event}>
                      <td>
                        <div className="partner-name-bold" style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                          {ev.label}
                          <button
                            type="button"
                            className="catalog-icon-btn"
                            aria-label={`Edit the text of ${ev.label}`}
                            onClick={() => setEditing(open ? null : { event: ev.event, body: ev.body })}
                          >
                            {open ? <X size={14} /> : <Pencil size={14} />}
                          </button>
                        </div>
                        {ev.description && <div className="date-sub">{ev.description}</div>}
                        {open ? (
                          <form onSubmit={saveText} style={{ marginTop: 8 }}>
                            <label className="catalog-field">
                              <span>Message text · you can use {ev.vars.map((v) => `{{${v}}}`).join(' ')}</span>
                              <textarea
                                rows={7}
                                maxLength={900}
                                required
                                value={open.body}
                                onChange={(e) => setEditing({ event: ev.event, body: e.target.value })}
                              />
                            </label>
                            <div className="catalog-modal-actions">
                              <button type="button" className="btn-sm-outline" onClick={() => setEditing(null)}>
                                Cancel
                              </button>
                              <button className="btn-sm-primary" disabled={busy === 'text' || open.body.trim() === ev.body}>
                                <Save size={14} /> {busy === 'text' ? 'Saving…' : 'Save text'}
                              </button>
                            </div>
                          </form>
                        ) : (
                          <div className="date-sub" style={{ whiteSpace: 'pre-wrap', marginTop: 6 }}>
                            {ev.body}
                            {ev.button_label ? `\n[ ${ev.button_label} ]` : ''}
                          </div>
                        )}
                      </td>
                      <td>
                        <span className={`status-pill ${st.cls}`}>{st.text}</span>
                        <div className="date-sub">
                          {category === 'MARKETING' ? 'Marketing' : 'Booking / account update'}
                          {category !== ev.category && ' (changed by Meta)'}
                        </div>
                        {st.note && <div className="date-sub">{st.note}</div>}
                        {needsSubmit(ev) && !open && (
                          <button
                            className="btn-sm-outline"
                            style={{ marginTop: 6 }}
                            disabled={!canCallMeta || busy === 'submit'}
                            onClick={() => submit([ev])}
                          >
                            <Upload size={13} /> Submit
                          </button>
                        )}
                      </td>
                      <td>
                        <label className="partner-switch">
                          <input type="checkbox" checked={ev.enabled} disabled={busy === `ev:${ev.event}`} onChange={() => toggle(ev)} />
                          <span className="partner-switch-track" />
                          <span className="partner-switch-text">{ev.enabled ? 'On' : 'Off'}</span>
                        </label>
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        );
      })}

      <h2 className="view-title" style={{ fontSize: 18, marginTop: 28 }}>Send a test message</h2>
      <form className="payouts-table-box" style={{ padding: 20 }} onSubmit={sendTest}>
        <div className="catalog-form-grid">
          <label className="catalog-field">
            <span>WhatsApp number (works even while WhatsApp is off)</span>
            <input required inputMode="tel" value={test.to} placeholder="98765 43210" onChange={(e) => setTest({ ...test, to: e.target.value })} />
          </label>
          <label className="catalog-field">
            <span>Message</span>
            <select value={test.event} onChange={(e) => setTest({ ...test, event: e.target.value })}>
              <option value="">Meta’s “Hello World” (checks the connection)</option>
              {approved.map((e) => (
                <option key={e.event} value={e.event}>
                  {e.label} (sample details)
                </option>
              ))}
            </select>
          </label>
        </div>
        <div className="catalog-modal-actions">
          <button className="btn-sm-outline" disabled={busy === 'test' || !connection?.token || !connection.phone_number_id}>
            <Send size={13} /> {busy === 'test' ? 'Sending…' : 'Send test'}
          </button>
        </div>
      </form>

      <div style={{ display: 'flex', alignItems: 'center', marginTop: 28 }}>
        <h2 className="view-title" style={{ fontSize: 18, flex: 1 }}>Recent WhatsApp messages</h2>
        <button className="btn-sm-outline" onClick={() => void run('log', async () => setLog(await loadWhatsAppLog()))}>
          <RefreshCw size={13} /> Refresh
        </button>
      </div>
      <div className="payouts-table-box table-scroll">
        {log.length === 0 ? (
          <div className="catalog-empty">No WhatsApp messages yet.</div>
        ) : (
          <table className="custom-data-table">
            <thead>
              <tr>
                <th>When</th>
                <th>To</th>
                <th>Event</th>
                <th>Status</th>
              </tr>
            </thead>
            <tbody>
              {log.map((r) => (
                <tr key={r.id}>
                  <td className="date-sub nowrap">{when(r.created_at)}</td>
                  <td>+{r.to_phone}</td>
                  <td>
                    <div>{r.event === 'test' ? 'Test message' : (events.find((e) => e.event === r.event)?.label ?? r.event)}</div>
                    {r.error && <div className="date-sub">{r.error}</div>}
                  </td>
                  <td>
                    <span className={`status-pill ${LOG_CLASS[r.status]}`}>{r.status}</span>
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
