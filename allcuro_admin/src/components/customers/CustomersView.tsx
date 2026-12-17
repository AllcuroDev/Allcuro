import React, { useCallback, useEffect, useState } from 'react';
import { RefreshCw, Search } from 'lucide-react';
import { fmtDateTime, inr } from '../../lib/orders';
import { listCustomers, type CustomerFilter, type CustomerRow } from '../../lib/customers';
import { CustomerDetail } from './CustomerDetail';

// Every customer account (supabase/customers.sql → admin_customers), newest
// activity first. A row opens the customer: orders, addresses, a message to
// them, and the tester / blocked switches.

const FILTERS: { id: CustomerFilter; label: string }[] = [
  { id: 'all', label: 'All' },
  { id: 'booked', label: 'Have booked' },
  { id: 'never', label: 'Never booked' },
  { id: 'testers', label: 'Testers' },
  { id: 'blocked', label: 'Blocked' },
];

const dateOnly = (iso: string | null) =>
  iso ? new Date(iso).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }) : '—';

export const CustomersView: React.FC = () => {
  const [rows, setRows] = useState<CustomerRow[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [filter, setFilter] = useState<CustomerFilter>('all');
  const [query, setQuery] = useState('');
  const [openId, setOpenId] = useState<string | null>(null);

  const load = useCallback(async (q: string, f: CustomerFilter) => {
    try {
      setRows(await listCustomers(q, f));
      setError(null);
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    }
    setLoading(false);
  }, []);

  // Search runs on the server (name, phone, email or an order code); wait for typing to pause.
  useEffect(() => {
    const t = setTimeout(() => void load(query, filter), query ? 300 : 0);
    return () => clearTimeout(t);
  }, [load, query, filter]);

  const open = rows.find((r) => r.id === openId) ?? null;

  return (
    <div className="services-catalog-layout">
      <div className="view-header-row">
        <div>
          <h1 className="view-title">Customers</h1>
          <p className="view-subtitle">
            Everyone who signed up on the app or website. Open a customer for their orders, saved addresses, a message to
            them, and the tester and blocked switches.
          </p>
        </div>
        <div className="catalog-header-actions">
          <button className="btn-sm-outline" onClick={() => void load(query, filter)}>
            <RefreshCw size={13} /> Refresh
          </button>
        </div>
      </div>

      {error && (
        <div className="catalog-notice is-error">
          {error}
          {/admin_customers|function/i.test(error) && (
            <>
              {' '}
              — run <code>supabase/customers.sql</code> in the Supabase SQL editor.
            </>
          )}
        </div>
      )}

      <div className="payouts-table-box">
        <div className="catalog-toolbar">
          <div className="catalog-chips">
            {FILTERS.map((x) => (
              <button key={x.id} className={`catalog-chip ${filter === x.id ? 'active' : ''}`} onClick={() => setFilter(x.id)}>
                {x.label}
              </button>
            ))}
          </div>
          <div className="orders-filters">
            <label className="catalog-search">
              <Search size={14} />
              <input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Name, phone, email or order code" />
            </label>
          </div>
        </div>

        {loading ? (
          <div className="catalog-empty">Loading customers…</div>
        ) : rows.length === 0 ? (
          <div className="catalog-empty">{query || filter !== 'all' ? 'Nobody matches.' : 'No customers yet.'}</div>
        ) : (
          <div className="table-scroll">
            <table className="custom-data-table orders-table">
              <thead>
                <tr>
                  <th>Customer</th>
                  <th>Phone</th>
                  <th>City</th>
                  <th>Orders</th>
                  <th>Paid</th>
                  <th>Last booking</th>
                  <th>Joined</th>
                </tr>
              </thead>
              <tbody>
                {rows.map((c) => (
                  <tr key={c.id} className="orders-row" onClick={() => setOpenId(c.id)}>
                    <td>
                      <div className="partner-name-bold">
                        {c.full_name || '—'}{' '}
                        {c.is_tester && <span className="order-badge tone-amber">Tester</span>}{' '}
                        {c.is_blocked && <span className="order-badge tone-red">Blocked</span>}
                      </div>
                      {c.email && <div className="date-sub">{c.email}</div>}
                    </td>
                    <td>{c.phone || '—'}</td>
                    <td>{c.city || '—'}</td>
                    <td>
                      {c.orders_count}
                      {c.active_orders > 0 && <div className="date-sub">{c.active_orders} open</div>}
                    </td>
                    <td className="txn-id-bold">{inr(c.paid_total)}</td>
                    <td className="nowrap date-sub">{c.last_order_at ? fmtDateTime(c.last_order_at) : '—'}</td>
                    <td className="nowrap date-sub">{dateOnly(c.created_at)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            {rows.length >= 500 && <p className="date-sub overview-note">Showing 500. Search to find someone else.</p>}
          </div>
        )}
      </div>

      {open && (
        <CustomerDetail
          customer={open}
          onClose={() => setOpenId(null)}
          onChanged={(patch) => setRows((prev) => prev.map((r) => (r.id === open.id ? { ...r, ...patch } : r)))}
        />
      )}
    </div>
  );
};
