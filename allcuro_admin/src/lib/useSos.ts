import { useCallback, useEffect, useState } from 'react';
import { supabase } from './supabase';
import { channelName, withCustomerPhones } from './orders';
import type { SosAlert, SosStatus } from './features';

/** Booking + partner context shown next to an alert. */
export interface SosOrder {
  id: string;
  code: string;
  customer_id: string | null;
  contact_name: string;
  contact_phone: string;
  address: string;
  locality: string;
  city: string;
}
export interface SosPartner {
  id: string;
  display_name: string;
  phone: string;
  kind: string;
}

const RANK: Record<SosStatus, number> = { open: 0, acknowledged: 1, resolved: 2 };
export const sortSos = (xs: SosAlert[]) =>
  [...xs].sort((a, b) => RANK[a.status] - RANK[b.status] || Date.parse(b.created_at) - Date.parse(a.created_at));

/**
 * public.sos_alerts for the admin, live (INSERT / UPDATE), open first, with
 * each alert's booking and partner looked up.
 */
export function useSosAlerts(limit = 200) {
  const [alerts, setAlerts] = useState<SosAlert[] | null>(null);
  const [orders, setOrders] = useState<Record<string, SosOrder>>({});
  const [partners, setPartners] = useState<Record<string, SosPartner>>({});
  const [error, setError] = useState<string | null>(null);

  const lookup = useCallback(async (xs: SosAlert[]) => {
    const orderIds = [...new Set(xs.map((a) => a.order_id).filter((x): x is string => !!x))];
    const partnerIds = [...new Set(xs.map((a) => a.partner_id).filter((x): x is string => !!x))];
    const [o, p] = await Promise.all([
      orderIds.length
        ? supabase.from('orders').select('id, code, customer_id, contact_name, contact_phone, address, locality, city').in('id', orderIds)
        : null,
      partnerIds.length ? supabase.from('partners').select('id, display_name, phone, kind').in('id', partnerIds) : null,
    ]);
    const withPhones = o?.data ? await withCustomerPhones(o.data as SosOrder[]) : null;
    if (withPhones) setOrders((prev) => ({ ...prev, ...Object.fromEntries(withPhones.map((x) => [x.id, x])) }));
    if (p?.data) setPartners((prev) => ({ ...prev, ...Object.fromEntries((p.data as SosPartner[]).map((x) => [x.id, x])) }));
  }, []);

  const load = useCallback(async () => {
    const { data, error: err } = await supabase
      .from('sos_alerts')
      .select('*')
      .order('created_at', { ascending: false })
      .limit(limit);
    setError(err ? `${err.message} — run supabase/features.sql if sos_alerts doesn’t exist yet.` : null);
    const xs = (data as SosAlert[]) ?? [];
    setAlerts(sortSos(xs));
    void lookup(xs);
  }, [limit, lookup]);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
    const upsert = (row: SosAlert) => {
      setAlerts((prev) => sortSos([row, ...(prev ?? []).filter((a) => a.id !== row.id)]));
      void lookup([row]);
    };
    const ch = supabase
      .channel(channelName('admin-sos'))
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'sos_alerts' }, (p) => upsert(p.new as SosAlert))
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'sos_alerts' }, (p) => upsert(p.new as SosAlert))
      .subscribe();
    return () => {
      void supabase.removeChannel(ch);
    };
  }, [load, lookup]);

  /** Replace one alert locally (after an RPC returns it). */
  const patch = useCallback((row: SosAlert) => setAlerts((prev) => sortSos((prev ?? []).map((a) => (a.id === row.id ? row : a)))), []);

  return { alerts, orders, partners, error, reload: load, patch };
}
