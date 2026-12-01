import React, { useEffect, useRef, useState } from 'react';
import { loadGoogleMaps, mapsConfigured, type GoogleMaps, type LatLng } from '../../lib/googleMaps';

// Google map for the admin: patient addresses (🏠) and partners' live GPS
// (green dots), with a line from each partner to their patient. Same approach
// as allcuro_web/src/components/TrackingMap.tsx, generalised to many visits
// for Live Shifts. Markers move in place when positions change (realtime).

export interface MapPin {
  id: string;
  at: LatLng;
  kind: 'home' | 'partner' | 'sos';
  title: string;
}

interface Props {
  pins: MapPin[];
  /** Straight lines, e.g. partner → patient. */
  lines?: [LatLng, LatLng][];
  onPinClick?: (id: string) => void;
  className?: string;
}

/* eslint-disable @typescript-eslint/no-explicit-any */
type MapState = { maps: GoogleMaps; map: any; markers: Map<string, any>; lines: any[]; fitKey: string };

export const OpsMap: React.FC<Props> = ({ pins, lines = [], onPinClick, className = '' }) => {
  const el = useRef<HTMLDivElement>(null);
  const state = useRef<MapState | null>(null);
  const clickRef = useRef(onPinClick);
  const [ready, setReady] = useState(false);
  const [error, setError] = useState<string | null>(
    mapsConfigured ? null : 'Map unavailable: add GOOGLE_MAPS_API_KEY to the admin’s .env and rebuild.',
  );

  useEffect(() => {
    clickRef.current = onPinClick;
  }, [onPinClick]);

  // Create the map once.
  useEffect(() => {
    if (!mapsConfigured) return;
    let live = true;
    loadGoogleMaps()
      .then((maps) => {
        if (!live || !el.current) return;
        const map = new maps.Map(el.current, {
          center: { lat: 12.9716, lng: 77.5946 },
          zoom: 11,
          disableDefaultUI: true,
          zoomControl: true,
          fullscreenControl: true,
          clickableIcons: false,
        });
        state.current = { maps, map, markers: new Map(), lines: [], fitKey: '' };
        setReady(true);
      })
      .catch((e: Error) => live && setError(e.message));
    return () => {
      live = false;
    };
  }, []);

  // Markers, lines, and a re-fit whenever the set of pins changes.
  useEffect(() => {
    const s = state.current;
    if (!ready || !s) return;
    const { maps, map } = s;
    const seen = new Set<string>();
    for (const p of pins) {
      const key = `${p.kind}:${p.id}`;
      seen.add(key);
      let m = s.markers.get(key);
      if (!m) {
        m =
          p.kind === 'home'
            ? new maps.Marker({ map, label: { text: '🏠', fontSize: '18px' } })
            : p.kind === 'sos'
              ? new maps.Marker({
                  map,
                  zIndex: 20,
                  label: { text: 'SOS', color: '#FFFFFF', fontSize: '10px', fontWeight: '800' },
                  icon: {
                    path: maps.SymbolPath.CIRCLE,
                    scale: 16,
                    fillColor: '#E11D48',
                    fillOpacity: 1,
                    strokeColor: '#fff',
                    strokeWeight: 3,
                  },
                })
              : new maps.Marker({
                map,
                zIndex: 10,
                icon: {
                  path: maps.SymbolPath.CIRCLE,
                  scale: 9,
                  fillColor: '#26593b',
                  fillOpacity: 1,
                  strokeColor: '#fff',
                  strokeWeight: 3,
                },
              });
        m.addListener('click', () => clickRef.current?.(p.id));
        s.markers.set(key, m);
      }
      m.setTitle(p.title);
      m.setPosition(p.at);
    }
    for (const [key, m] of s.markers) {
      if (!seen.has(key)) {
        m.setMap(null);
        s.markers.delete(key);
      }
    }
    s.lines.forEach((l) => l.setMap(null));
    s.lines = lines.map(
      (path) =>
        new maps.Polyline({ map, path, strokeColor: '#26593b', strokeOpacity: 0.55, strokeWeight: 4, geodesic: true }),
    );

    const fitKey = [...seen].sort().join('|');
    if (fitKey !== s.fitKey && pins.length) {
      s.fitKey = fitKey;
      if (pins.length === 1) {
        map.setCenter(pins[0].at);
        map.setZoom(15);
      } else {
        const b = new maps.LatLngBounds();
        pins.forEach((p) => b.extend(p.at));
        map.fitBounds(b, 56);
      }
    }
  }, [ready, pins, lines]);

  return (
    <div className={`ops-map ${className}`}>
      <div ref={el} className="ops-map-canvas" role="img" aria-label="Map of visits and partners" />
      {error && <p className="ops-map-error">{error}</p>}
      {!error && ready && pins.length === 0 && <p className="ops-map-error">No locations to show yet.</p>}
    </div>
  );
};
