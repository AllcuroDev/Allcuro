import React, { useCallback, useEffect, useMemo, useState } from 'react';
import { ChevronRight, ClipboardList, IndianRupee, Package, Pill, ReceiptText, RefreshCw, ShieldCheck, Users } from 'lucide-react';
import { supabase, type PartnerKind, type PartnerStatus } from '../lib/supabase';
import { KIND_LABEL } from '../lib/partners';
import type { NavSection } from '../types/admin';
import { EmptyState } from './EmptyState';
import {
  ACTIVE_VISIT_STATUSES,
  PAYMENT_LABEL,
  fmtDateTime,
  inr,
  kindTitle,
  paymentTone,
  type OrderRecord,
} from '../lib/orders';
import { OrderBadge, OrderDetail } from './orders/OrderDetail';
import { countOpenSos } from '../lib/features';
import type { OrdersQuick } from './orders/OrdersView';

// Real numbers only: partners from public.partners, catalogue counts from
// services / equipment / medicines, bookings and collections from public.orders,
// open SOS from sos_alerts and partner payouts owed from partner_earnings.

type PartnerRow = { kind: PartnerKind; status: PartnerStatus; is_available: boolean; total_beds: number; beds_available: number };
type Catalog = { live: number; total: number };
type OrderRow = Pick<
  OrderRecord,
  'id' | 'code' | 'type' | 'visit_kind' | 'title' | 'status' | 'payment_status' | 'amount' | 'created_at' | 'paid_at' | 'contact_name' | 'patient'
>;
const ORDER_COLS = 'id, code, type, visit_kind, title, status, payment_status, amount, created_at, paid_at, contact_name, patient';
const ORDER_LIMIT = 5000;

const KINDS: PartnerKind[] = ['nurse', 'doctor', 'physiotherapist', 'caregiver', 'centre'];

const GROUPS: { id: 'live' | 'review' | 'progress' | 'stopped'; label: string; statuses: PartnerStatus[] }[] = [
  { id: 'live', label: 'Live', statuses: ['approved'] },
  { id: 'review', label: 'Awaiting review', statuses: ['under_review', 'site_visit_scheduled'] },
  { id: 'progress', label: 'Signing up', statuses: ['incomplete', 'onboarding'] },
  { id: 'stopped', label: 'Changes req. / suspended', statuses: ['rejected', 'suspended'] },
];

async function countCatalog(table: 'services' | 'equipment' | 'medicines'): Promise<Catalog> {
  const [all, live] = await Promise.all([
    supabase.from(table).select('id', { count: 'exact', head: true }),
    supabase.from(table).select('id', { count: 'exact', head: true }).eq('is_active', true),
  ]);
  return { total: all.count ?? 0, live: live.count ?? 0 };
}

export const OverviewView: React.FC<{ onNavigate: (s: NavSection) => void; onOpenOrders: (q?: OrdersQuick) => void }> = ({
  onNavigate,
  onOpenOrders,
}) => {
  const [partners, setPartners] = useState<PartnerRow[] | null>(null);
  const [orders, setOrders] = useState<OrderRow[] | null>(null);
  const [ordersError, setOrdersError] = useState<string | null>(null);
  const [openId, setOpenId] = useState<string | null>(null);
  const [catalog, setCatalog] = useState<Record<'services' | 'equipment' | 'medicines', Catalog> | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [ops, setOps] = useState<{ openSos: number; owed: number; owedN: number } | null>(null);

  const load = useCallback(async () => {
    const [p, services, equipment, medicines, o, openSos, owed] = await Promise.all([
      // Test accounts (supabase/customers.sql) are left out of every figure here.
      supabase.from('partners').select('kind, status, is_available, total_beds, beds_available').eq('is_tester', false),
      countCatalog('services'),
      countCatalog('equipment'),
      countCatalog('medicines'),
      supabase.from('orders').select(ORDER_COLS).eq('is_test', false).order('created_at', { ascending: false }).limit(ORDER_LIMIT),
      countOpenSos(),
      supabase.from('partner_earnings').select('amount').eq('status', 'pending').limit(10000),
    ]);
    const owedRows = (owed.data as { amount: number }[] | null) ?? [];
    setOps({ openSos, owed: owedRows.reduce((n, r) => n + Number(r.amount), 0), owedN: owedRows.length });
    setOrdersError(o.error?.message ?? null);
    setOrders((o.data as OrderRow[]) ?? []);
    setError(p.error?.message ?? null);
    setPartners((p.data as PartnerRow[]) ?? []);
    setCatalog({ services, equipment, medicines });
  }, []);

  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect
    void load();
  }, [load]);

  const stats = useMemo(() => {
    const rows = partners ?? [];
    const grid = Object.fromEntries(KINDS.map((k) => [k, { live: 0, review: 0, progress: 0, stopped: 0 }])) as Record<
      PartnerKind,
      Record<(typeof GROUPS)[number]['id'], number>
    >;
    for (const r of rows) {
      const g = GROUPS.find((x) => x.statuses.includes(r.status));
      if (g && grid[r.kind]) grid[r.kind][g.id] += 1;
    }
    const live = rows.filter((r) => r.status === 'approved');
    const liveCentres = live.filter((r) => r.kind === 'centre');
    return {
      grid,
      total: rows.length,
      live: live.length,
      takingBookings: live.filter((r) => r.is_available).length,
      review: rows.filter((r) => r.status === 'under_review' || r.status === 'site_visit_scheduled').length,
      progress: rows.filter((r) => r.status === 'incomplete' || r.status === 'onboarding').length,
      liveCentres: liveCentres.length,
      beds: liveCentres.reduce((n, r) => n + r.total_beds, 0),
      freeBeds: liveCentres.reduce((n, r) => n + r.beds_available, 0),
    };
  }, [partners]);

  const bookings = useMemo(() => {
    const rows = orders ?? [];
    const today = new Date();
    today.setHours(0, 0, 0, 0);
    const month = new Date(today.getFullYear(), today.getMonth(), 1).getTime();
    const paid = rows.filter((r) => r.payment_status === 'paid');
    const placed = rows.filter((r) => r.payment_status === 'paid' || r.payment_status === 'refunded');
    return {
      today: placed.filter((r) => Date.parse(r.created_at) >= today.getTime()).length,
      todayPending: rows.filter((r) => r.status === 'awaiting_payment' && Date.parse(r.created_at) >= today.getTime()).length,
      revenue: paid.reduce((n, r) => n + Number(r.amount), 0),
      revenueMonth: paid.filter((r) => Date.parse(r.paid_at ?? r.created_at) >= month).reduce((n, r) => n + Number(r.amount), 0),
      paidCount: paid.length,
      needsAssignment: rows.filter((r) => r.type === 'visit' && r.status === 'paid').length,
      active: rows.filter((r) => r.type === 'visit' && ACTIVE_VISIT_STATUSES.includes(r.status)).length,
      inProgress: rows.filter((r) => r.type === 'visit' && r.status === 'in_progress').length,
      recent: placed.slice(0, 6),
      total: rows.length,
    };
  }, [orders]);

  const loading = partners === null;
  const oLoading = orders === null;
  const on = (v: number) => (oLoading ? '—' : v.toLocaleString('en-IN'));
  const n = (v: number) => (loading ? '—' : v.toLocaleString('en-IN'));

  return (
    <div className="overview-view-layout">
      <div className="view-header-row">
        <div>
          <h1 className="view-title">Marketplace Overview</h1>
          <p className="view-subtitle">Live numbers from Supabase — bookings, collections, partners and catalogue.</p>
        </div>
        <div className="catalog-header-actions">
          <button className="btn-sm-outline" onClick={() => void load()} title="Reload from Supabase">
            <RefreshCw size={13} /> Refresh
          </button>
        </div>
      </div>

      {error && <div className="catalog-notice is-error">{error}</div>}
      {ordersError && (
        <div className="catalog-notice is-error">
          Bookings: {ordersError} — run <code>supabase/orders.sql</code> if the orders table doesn’t exist yet.
        </div>
      )}

      <div className="payouts-metric-cards-grid">
        <button className="payout-metric-card overview-metric" onClick={() => onOpenOrders('all')}>
          <span className="payout-metric-label">Bookings today</span>
          <div className="payout-metric-val">{on(bookings.today)}</div>
          <span className="payout-metric-sub">
            {oLoading ? '—' : `${bookings.todayPending} checkout${bookings.todayPending === 1 ? '' : 's'} awaiting payment`}
          </span>
        </button>
        <button className="payout-metric-card overview-metric highlight-green" onClick={() => onNavigate('payouts')}>
          <span className="payout-metric-label">Paid revenue (all time)</span>
          <div className="payout-metric-val">{oLoading ? '—' : inr(bookings.revenue)}</div>
          <span className="payout-metric-sub">{oLoading ? '—' : `${inr(bookings.revenueMonth)} this month · ${bookings.paidCount} paid`}</span>
          {ops && ops.owedN > 0 && (
            <span className="payout-metric-sub">
              {inr(ops.owed)} owed to partners ({ops.owedN} earning{ops.owedN === 1 ? '' : 's'})
            </span>
          )}
        </button>
        <button
          className={`payout-metric-card overview-metric ${bookings.needsAssignment > 0 ? 'is-attention' : ''}`}
          onClick={() => onOpenOrders('needs_assignment')}
        >
          <span className="payout-metric-label">Visits needing a partner</span>
          <div className="payout-metric-val">{on(bookings.needsAssignment)}</div>
          <span className="payout-metric-sub">
            {bookings.needsAssignment > 0 ? 'Assign now' : 'All assigned'} <ChevronRight size={13} />
          </span>
        </button>
        <button
          className={`payout-metric-card overview-metric ${ops?.openSos ? 'is-attention' : ''}`}
          onClick={() => onNavigate('live_ops')}
        >
          <span className="payout-metric-label">Active visits</span>
          <div className="payout-metric-val">{on(bookings.active)}</div>
          <span className="payout-metric-sub">
            {on(bookings.inProgress)} in progress
            {ops?.openSos ? ` · ${ops.openSos} open SOS` : ''} <ChevronRight size={13} />
          </span>
        </button>
      </div>

      <div className="payouts-metric-cards-grid">
        <button className={`payout-metric-card overview-metric ${stats.review > 0 ? 'is-attention' : ''}`} onClick={() => onNavigate('verification')}>
          <span className="payout-metric-label">Awaiting your approval</span>
          <div className="payout-metric-val">{n(stats.review)}</div>
          <span className="payout-metric-sub">
            {stats.review > 0 ? 'Review now' : 'Nothing waiting'} <ChevronRight size={13} />
          </span>
        </button>
        <button className="payout-metric-card overview-metric highlight-green" onClick={() => onNavigate('verification')}>
          <span className="payout-metric-label">Live partners</span>
          <div className="payout-metric-val">{n(stats.live)}</div>
          <span className="payout-metric-sub">{n(stats.takingBookings)} taking bookings</span>
        </button>
        <button className="payout-metric-card overview-metric" onClick={() => onNavigate('verification')}>
          <span className="payout-metric-label">Still signing up</span>
          <div className="payout-metric-val">{n(stats.progress)}</div>
          <span className="payout-metric-sub">{n(stats.total)} registered in total</span>
        </button>
        <button className="payout-metric-card overview-metric" onClick={() => onNavigate('centres_beds')}>
          <span className="payout-metric-label">Beds free at live centres</span>
          <div className="payout-metric-val">{loading ? '—' : stats.beds > 0 ? `${stats.freeBeds} / ${stats.beds}` : '0'}</div>
          <span className="payout-metric-sub">
            {n(stats.liveCentres)} live centre{stats.liveCentres === 1 ? '' : 's'}
          </span>
        </button>
      </div>

      <div className="overview-two-col-grid">
        <div className="white-card-box">
          <div className="box-header-row">
            <div className="box-title-flex">
              <Users size={16} className="title-icon" />
              <span className="box-title">Partners by type</span>
            </div>
            <button className="btn-sm-outline" onClick={() => onNavigate('verification')}>
              <ShieldCheck size={13} /> Manage
            </button>
          </div>
          <div className="table-scroll">
            <table className="custom-data-table">
              <thead>
                <tr>
                  <th>Type</th>
                  {GROUPS.map((g) => (
                    <th key={g.id}>{g.label}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {KINDS.map((k) => (
                  <tr key={k}>
                    <td className="partner-name-bold">{KIND_LABEL[k]}s</td>
                    {GROUPS.map((g) => (
                      <td key={g.id} className={stats.grid[k][g.id] ? 'txn-id-bold' : 'date-sub'}>
                        {loading ? '—' : stats.grid[k][g.id]}
                      </td>
                    ))}
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          {!loading && stats.total === 0 && (
            <p className="date-sub overview-note">
              No partners yet — nurses, doctors, physios, caregivers and centres register from the partner portal or app.
            </p>
          )}
        </div>

        <div className="white-card-box">
          <div className="box-header-row">
            <div className="box-title-flex">
              <ClipboardList size={16} className="title-icon" />
              <span className="box-title">Catalogue on the website &amp; app</span>
            </div>
          </div>
          <div className="category-revenue-list">
            {(
              [
                ['services', 'Services', ClipboardList, 'cat-icon-badge purple-circle'],
                ['equipment', 'Equipment for rent', Package, 'cat-icon-badge blue-circle'],
                ['medicines', 'Medicines', Pill, 'cat-icon-badge green-circle'],
              ] as const
            ).map(([key, label, Icon, cls]) => (
              <button key={key} className="cat-row-item overview-cat-row" onClick={() => onNavigate(key)}>
                <div className={cls}>
                  <Icon size={15} />
                </div>
                <div className="cat-info">
                  <span className="cat-name">{label}</span>
                  <span className="cat-sub">
                    {catalog ? `${catalog[key].total - catalog[key].live} hidden` : '—'}
                  </span>
                </div>
                <span className="cat-val">{catalog ? `${catalog[key].live} live` : '—'}</span>
                <ChevronRight size={14} className="chevron" />
              </button>
            ))}
          </div>
        </div>
      </div>

      <div className="overview-bookings">
        {!oLoading && bookings.recent.length === 0 ? (
          <EmptyState icon={IndianRupee} title="No paid bookings yet">
            Paid home visits, admissions, rentals and medicine orders appear here and under Bookings &amp; Orders as soon as
            families check out.
          </EmptyState>
        ) : (
          <div className="white-card-box">
            <div className="box-header-row">
              <div className="box-title-flex">
                <ReceiptText size={16} className="title-icon" />
                <span className="box-title">Latest bookings</span>
              </div>
              <button className="btn-sm-outline" onClick={() => onOpenOrders('all')}>
                All bookings <ChevronRight size={13} />
              </button>
            </div>
            <div className="table-scroll">
              <table className="custom-data-table">
                <thead>
                  <tr>
                    <th>Booking</th>
                    <th>Patient</th>
                    <th>Amount</th>
                    <th>Status</th>
                    <th>Created</th>
                  </tr>
                </thead>
                <tbody>
                  {bookings.recent.map((o) => (
                    <tr key={o.id} className="orders-row" onClick={() => setOpenId(o.id)}>
                      <td>
                        <div className="partner-name-bold">
                          <code>{o.code}</code>
                        </div>
                        <div className="date-sub">
                          {kindTitle(o)} · {o.title}
                        </div>
                      </td>
                      <td>{o.patient?.name || o.contact_name || '—'}</td>
                      <td>
                        <div className="txn-id-bold">{inr(o.amount)}</div>
                        <span className={`order-badge tone-${paymentTone(o.payment_status)}`}>{PAYMENT_LABEL[o.payment_status]}</span>
                      </td>
                      <td>
                        <OrderBadge order={o} />
                      </td>
                      <td className="date-sub nowrap">{fmtDateTime(o.created_at)}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        )}
      </div>
      {openId && <OrderDetail orderId={openId} onClose={() => setOpenId(null)} />}
    </div>
  );
};
