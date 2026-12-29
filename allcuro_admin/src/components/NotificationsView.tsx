import React, { useCallback, useEffect, useState } from 'react';
import { RefreshCw, Search, Send, X } from 'lucide-react';
import {
  findRecipients,
  recentBroadcasts,
  sendNotification,
  type Broadcast,
  type BroadcastTarget,
  type PartnerKind,
  type Recipient,
} from '../lib/broadcasts';
import { EmailSettingsView } from './EmailSettingsView';
import { WhatsAppSettingsView } from './WhatsAppSettingsView';

// Send Notifications: announcements, offers and reminders to one person, every
// customer or every partner. Each goes to the in-app inbox and as a push
// (supabase/admin_notifications.sql → notifications → push trigger).

const KIND_LABEL: Record<PartnerKind, string> = {
  nurse: 'Nurses',
  doctor: 'Doctors',
  physiotherapist: 'Physiotherapists',
  caregiver: 'Caregivers',
  centre: 'Care centres',
};

const when = (iso: string) =>
  new Date(iso).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });

const targetLabel = (b: Broadcast) =>
  b.target === 'all_customers'
    ? 'All customers'
    : b.target === 'all_partners'
      ? b.partner_kind
        ? `All ${KIND_LABEL[b.partner_kind as PartnerKind] ?? b.partner_kind}`
        : 'All partners'
      : `One ${b.audience}`;

export const NotificationsView: React.FC = () => {
  const [tab, setTab] = useState<'send' | 'emails' | 'whatsapp'>('send');
  const [target, setTarget] = useState<BroadcastTarget>('all_customers');
  const [partnerKind, setPartnerKind] = useState<PartnerKind | ''>('');
  const [query, setQuery] = useState('');
  const [results, setResults] = useState<Recipient[]>([]);
  const [searching, setSearching] = useState(false);
  const [person, setPerson] = useState<Recipient | null>(null);
  const [audience, setAudience] = useState<'customer' | 'partner'>('customer');
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [link, setLink] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [history, setHistory] = useState<Broadcast[]>([]);

  const loadHistory = useCallback(async () => {
    try {
      setHistory(await recentBroadcasts());
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    }
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void loadHistory();
  }, [loadHistory]);

  const search = async (e: React.FormEvent) => {
    e.preventDefault();
    if (query.trim().length < 2) return;
    setSearching(true);
    setError(null);
    try {
      setResults(await findRecipients(query.trim()));
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
    setSearching(false);
  };

  const pick = (r: Recipient) => {
    setPerson(r);
    setAudience(r.partner_kind ? 'partner' : 'customer');
    setResults([]);
  };

  const who =
    target === 'all_customers'
      ? 'every customer'
      : target === 'all_partners'
        ? partnerKind
          ? `all ${KIND_LABEL[partnerKind].toLowerCase()}`
          : 'every partner'
        : person
          ? `${person.partner_name || person.full_name} (${audience} app)`
          : '';

  const send = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setNotice(null);
    if (target === 'user' && !person) return setError('Search for and pick the person to send it to.');
    if (title.trim().length < 2) return setError('Add a title.');
    if (target !== 'user' && !window.confirm(`Send "${title.trim()}" to ${who}? This can't be undone.`)) return;
    setBusy(true);
    try {
      const n = await sendNotification({
        target,
        title: title.trim(),
        body: body.trim(),
        link: link.trim(),
        userId: person?.user_id ?? null,
        audience,
        partnerKind: target === 'all_partners' && partnerKind ? partnerKind : null,
      });
      setNotice(n === 0 ? 'Nobody matched, so nothing was sent.' : `Sent to ${n} ${n === 1 ? 'person' : 'people'}.`);
      setTitle('');
      setBody('');
      setLink('');
      void loadHistory();
    } catch (err) {
      setError(err instanceof Error ? err.message : String(err));
    }
    setBusy(false);
  };

  return (
    <div className="services-catalog-layout">
      <div className="view-header-row">
        <div>
          <h1 className="view-title">Send Notifications</h1>
          <p className="view-subtitle">
            Announcements, offers and reminders. They appear in the app / website inbox and arrive as a push on phones and
            browsers that allowed notifications. The Emails and WhatsApp tabs pick which events are also sent there.
          </p>
        </div>
        {tab === 'send' && (
          <div className="catalog-header-actions">
            <button className="btn-sm-outline" onClick={() => void loadHistory()}>
              <RefreshCw size={13} /> Refresh
            </button>
          </div>
        )}
      </div>

      <div className="catalog-tabs" role="tablist">
        {(
          [
            ['send', 'Send'],
            ['emails', 'Emails'],
            ['whatsapp', 'WhatsApp'],
          ] as const
        ).map(([id, label]) => (
          <button
            key={id}
            role="tab"
            aria-selected={tab === id}
            className={`catalog-tab ${tab === id ? 'active' : ''}`}
            onClick={() => setTab(id)}
          >
            {label}
          </button>
        ))}
      </div>

      {tab === 'emails' ? (
        <EmailSettingsView />
      ) : tab === 'whatsapp' ? (
        <WhatsAppSettingsView />
      ) : (
        <>

          {error && <div className="catalog-notice is-error">{error}</div>}
          {notice && <div className="catalog-notice">{notice}</div>}

          <form className="payouts-table-box" style={{ padding: 20 }} onSubmit={send}>
            <div className="catalog-form-grid">
              <label className="catalog-field">
                <span>Send to</span>
                <select
                  value={target}
                  onChange={(e) => {
                    setTarget(e.target.value as BroadcastTarget);
                    setPerson(null);
                  }}
                >
                  <option value="all_customers">All customers</option>
                  <option value="all_partners">All partners</option>
                  <option value="user">One person</option>
                </select>
              </label>

              {target === 'all_partners' && (
                <label className="catalog-field">
                  <span>Partner type</span>
                  <select value={partnerKind} onChange={(e) => setPartnerKind(e.target.value as PartnerKind | '')}>
                    <option value="">Every type</option>
                    {(Object.keys(KIND_LABEL) as PartnerKind[]).map((k) => (
                      <option key={k} value={k}>
                        {KIND_LABEL[k]}
                      </option>
                    ))}
                  </select>
                </label>
              )}

              {target === 'user' && (
                <div className="catalog-field is-wide">
                  <span>Person</span>
                  {person ? (
                    <div className="catalog-notice" style={{ display: 'flex', alignItems: 'center', gap: 12, margin: 0 }}>
                      <div style={{ flex: 1 }}>
                        <b>{person.partner_name || person.full_name}</b>{' '}
                        <span className="date-sub">
                          {[person.phone, person.email, person.partner_kind ?? person.role].filter(Boolean).join(' · ')}
                        </span>
                      </div>
                      <select value={audience} onChange={(e) => setAudience(e.target.value as 'customer' | 'partner')}>
                        <option value="customer">Customer app</option>
                        <option value="partner">Partner app</option>
                      </select>
                      <button type="button" className="catalog-icon-btn" onClick={() => setPerson(null)} aria-label="Change person">
                        <X size={14} />
                      </button>
                    </div>
                  ) : (
                    <>
                      <div style={{ display: 'flex', gap: 8 }}>
                        <input
                          placeholder="Name, phone or email"
                          value={query}
                          onChange={(e) => setQuery(e.target.value)}
                          onKeyDown={(e) => {
                            if (e.key === 'Enter') void search(e);
                          }}
                        />
                        <button type="button" className="btn-sm-outline" disabled={searching} onClick={(e) => void search(e)}>
                          <Search size={13} /> {searching ? 'Searching…' : 'Search'}
                        </button>
                      </div>
                      {results.length > 0 && (
                        <div className="team-section-grid" style={{ marginTop: 8 }}>
                          {results.map((r) => (
                            <button type="button" key={r.user_id} className="team-section-option" onClick={() => pick(r)}>
                              <span>
                                <b>{r.partner_name || r.full_name || '—'}</b>
                                <small>{[r.phone, r.email, r.partner_kind ?? r.role].filter(Boolean).join(' · ')}</small>
                              </span>
                            </button>
                          ))}
                        </div>
                      )}
                    </>
                  )}
                </div>
              )}

              <label className="catalog-field is-wide">
                <span>Title ({title.length}/80)</span>
                <input required maxLength={80} value={title} onChange={(e) => setTitle(e.target.value)} placeholder="e.g. 20% off doctor visits this week" />
              </label>
              <label className="catalog-field is-wide">
                <span>Message ({body.length}/500)</span>
                <textarea rows={3} maxLength={500} value={body} onChange={(e) => setBody(e.target.value)} placeholder="Use code DOC20 at checkout. Valid till Sunday." />
              </label>
              <label className="catalog-field is-wide">
                <span>Link (optional) — website page to open, e.g. /services/doctor-care. In the apps, tapping opens the inbox.</span>
                <input value={link} onChange={(e) => setLink(e.target.value)} placeholder="/services/doctor-care" />
              </label>
            </div>
            <div className="catalog-modal-actions">
              <button className="btn-sm-primary" disabled={busy}>
                <Send size={14} /> {busy ? 'Sending…' : 'Send notification'}
              </button>
            </div>
          </form>

          <h2 className="view-title" style={{ fontSize: 18, marginTop: 28 }}>Recently sent</h2>
          <div className="payouts-table-box">
            {history.length === 0 ? (
              <div className="catalog-empty">Nothing sent yet.</div>
            ) : (
              <table className="custom-data-table">
                <thead>
                  <tr>
                    <th>Sent</th>
                    <th>To</th>
                    <th>Message</th>
                    <th>Reached</th>
                  </tr>
                </thead>
                <tbody>
                  {history.map((b) => (
                    <tr key={b.id}>
                      <td className="date-sub nowrap">{when(b.created_at)}</td>
                      <td>{targetLabel(b)}</td>
                      <td>
                        <div className="partner-name-bold">{b.title}</div>
                        {b.body && <div className="date-sub">{b.body}</div>}
                      </td>
                      <td>{b.recipients}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          </div>
        </>
      )}
    </div>
  );
};
