import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Bell, CheckCheck, Siren } from 'lucide-react';
import { supabase } from '../lib/supabase';
import { ago, channelName } from '../lib/orders';
import type { NotificationRecord } from '../lib/features';

// The admin's inbox (public.notifications, audience 'admin' — every SOS, for
// now). Live via a realtime INSERT filtered to this user; read state through
// mark_notifications_read.

interface Props {
  userId: string;
  onOpen: (n: NotificationRecord) => void;
}

export const NotificationBell: React.FC<Props> = ({ userId, onOpen }) => {
  const [items, setItems] = useState<NotificationRecord[]>([]);
  const [open, setOpen] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [now, setNow] = useState(() => Date.now());
  const wrap = useRef<HTMLDivElement>(null);

  const load = useCallback(async () => {
    const { data, error: err } = await supabase
      .from('notifications')
      .select('*')
      .eq('user_id', userId)
      .eq('audience', 'admin')
      .order('created_at', { ascending: false })
      .limit(50);
    setError(err?.message ?? null);
    setItems((data as NotificationRecord[]) ?? []);
  }, [userId]);

  useEffect(() => {
    if (!userId) return;
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
    const ch = supabase
      .channel(channelName('admin-notifications'))
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'notifications', filter: `user_id=eq.${userId}` }, (p) => {
        const n = p.new as NotificationRecord;
        if (n.audience !== 'admin') return;
        setItems((prev) => [n, ...prev.filter((x) => x.id !== n.id)].slice(0, 50));
      })
      .subscribe();
    return () => {
      void supabase.removeChannel(ch);
    };
  }, [userId, load]);

  // Close on outside click / Escape.
  useEffect(() => {
    if (!open) return;
    const click = (e: MouseEvent) => {
      if (wrap.current && !wrap.current.contains(e.target as Node)) setOpen(false);
    };
    const key = (e: KeyboardEvent) => e.key === 'Escape' && setOpen(false);
    document.addEventListener('mousedown', click);
    document.addEventListener('keydown', key);
    return () => {
      document.removeEventListener('mousedown', click);
      document.removeEventListener('keydown', key);
    };
  }, [open]);

  const unread = items.filter((n) => !n.read_at);

  const markRead = async (ids: string[]) => {
    if (!ids.length) return;
    const stamp = new Date().toISOString();
    setItems((prev) => prev.map((n) => (ids.includes(n.id) && !n.read_at ? { ...n, read_at: stamp } : n)));
    const { error: err } = await supabase.rpc('mark_notifications_read', { p_ids: ids });
    if (err) {
      setError(err.message);
      void load();
    }
  };

  return (
    <div className="notif-wrap" ref={wrap}>
      <button
        className={`icon-action-btn notif-btn ${unread.length ? 'has-unread' : ''}`}
        title={unread.length ? `${unread.length} unread notification${unread.length === 1 ? '' : 's'}` : 'Notifications'}
        aria-label="Notifications"
        aria-expanded={open}
        onClick={() => {
          setNow(Date.now());
          setOpen((v) => !v);
        }}
      >
        <Bell size={16} />
        {unread.length > 0 && <span className="notif-count">{unread.length > 99 ? '99+' : unread.length}</span>}
      </button>

      {open && (
        <div className="notif-panel" role="dialog" aria-label="Notifications">
          <div className="notif-panel-head">
            <b>Notifications</b>
            <button className="link-like" disabled={!unread.length} onClick={() => void markRead(unread.map((n) => n.id))}>
              <CheckCheck size={13} /> Mark all read
            </button>
          </div>
          {error && <div className="catalog-notice is-error">{error}</div>}
          {items.length === 0 ? (
            <p className="notif-empty">Nothing yet. SOS alerts and other admin notices land here.</p>
          ) : (
            <ul className="notif-list">
              {items.map((n) => (
                <li key={n.id}>
                  <button
                    className={`notif-item ${n.read_at ? '' : 'is-unread'} ${n.kind === 'sos' ? 'is-sos' : ''}`}
                    onClick={() => {
                      void markRead([n.id]);
                      setOpen(false);
                      onOpen(n);
                    }}
                  >
                    {n.kind === 'sos' && <Siren size={14} className="notif-kind" />}
                    <div>
                      <div className="notif-title">{n.title}</div>
                      {n.body && <div className="notif-body">{n.body}</div>}
                      <div className="date-sub">{ago(n.created_at, now)}</div>
                    </div>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  );
};
