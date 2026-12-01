import { useEffect, useState } from 'react';
import { supabase } from './supabase';
import { geocode, mapsConfigured, type LatLng } from './googleMaps';
import { channelName, type OrderRecord, type PartnerLocation } from './orders';

/**
 * Where each order's visit is: its saved lat/lng, else the address geocoded
 * (cached per page load). Keyed by order id; missing = unknown / still looking.
 */
export function useOrderHomes(orders: Pick<OrderRecord, 'id' | 'lat' | 'lng' | 'address' | 'locality' | 'city'>[]) {
  const [geocoded, setGeocoded] = useState<Record<string, LatLng | null>>({});

  const needs = orders
    .filter((o) => (o.lat == null || o.lng == null) && o.address)
    .map((o) => ({ id: o.id, q: [o.address, o.locality, o.city].filter(Boolean).join(', ') }));
  const needsKey = needs.map((n) => `${n.id}=${n.q}`).join('|');

  useEffect(() => {
    if (!mapsConfigured || !needsKey) return;
    let live = true;
    for (const part of needsKey.split('|')) {
      const i = part.indexOf('=');
      const id = part.slice(0, i);
      void geocode(part.slice(i + 1)).then((at) => live && setGeocoded((prev) => ({ ...prev, [id]: at })));
    }
    return () => {
      live = false;
    };
  }, [needsKey]);

  const homes: Record<string, LatLng | null> = {};
  for (const o of orders) {
    homes[o.id] = o.lat != null && o.lng != null ? { lat: o.lat, lng: o.lng } : (geocoded[o.id] ?? null);
  }
  return homes;
}

/**
 * Latest partner GPS fixes (public.partner_locations), live. Pass one order id
 * for a single visit, or null for every active visit (admin sees all rows).
 */
export function usePartnerLocations(orderId: string | null) {
  const [locations, setLocations] = useState<Record<string, PartnerLocation>>({});

  useEffect(() => {
    let live = true;
    const q = supabase.from('partner_locations').select('*');
    void (orderId ? q.eq('order_id', orderId) : q).then(({ data }) => {
      if (!live) return;
      setLocations(Object.fromEntries(((data as PartnerLocation[]) ?? []).map((l) => [l.order_id, l])));
    });
    const ch = supabase
      .channel(channelName(`admin-locations-${orderId ?? 'all'}`))
      .on(
        'postgres_changes',
        {
          event: '*',
          schema: 'public',
          table: 'partner_locations',
          ...(orderId ? { filter: `order_id=eq.${orderId}` } : {}),
        },
        (payload) => {
          if (payload.eventType === 'DELETE') {
            const gone = (payload.old as Partial<PartnerLocation>).order_id;
            if (gone) setLocations((prev) => Object.fromEntries(Object.entries(prev).filter(([k]) => k !== gone)));
          } else {
            const row = payload.new as PartnerLocation;
            setLocations((prev) => ({ ...prev, [row.order_id]: row }));
          }
        },
      )
      .subscribe();
    return () => {
      live = false;
      void supabase.removeChannel(ch);
    };
  }, [orderId]);

  return locations;
}
