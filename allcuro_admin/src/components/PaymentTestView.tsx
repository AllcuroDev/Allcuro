import React, { useEffect, useState } from 'react';
import { CreditCard, RefreshCw } from 'lucide-react';
import { createTestOrder, openCheckout, testInfo, testOrderStatus, type TestInfo, type TestStatus } from '../lib/paymentTest';

// Payment test (full admin only): pays a small amount through the real
// Cashfree checkout without creating a booking, then shows what Cashfree
// recorded. Proves the keys, the checkout popup and the payment methods work.

const STATUS_TONE: Record<string, string> = { PAID: 'is-live', ACTIVE: 'is-hidden', EXPIRED: 'is-hidden', TERMINATED: 'is-hidden' };

export const PaymentTestView: React.FC = () => {
  const [info, setInfo] = useState<TestInfo | null>(null);
  const [amount, setAmount] = useState(1);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [status, setStatus] = useState<TestStatus | null>(null);
  const [checkoutNote, setCheckoutNote] = useState<string | null>(null);

  useEffect(() => {
    testInfo()
      .then(setInfo)
      .catch((e) => setError(e instanceof Error ? e.message : String(e)));
  }, []);

  const run = async () => {
    setBusy(true);
    setError(null);
    setStatus(null);
    setCheckoutNote(null);
    try {
      const order = await createTestOrder(amount);
      const note = await openCheckout(order);
      setCheckoutNote(note);
      setStatus(await testOrderStatus(order.cfOrderId));
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    }
    setBusy(false);
  };

  const recheck = async () => {
    if (!status) return;
    setBusy(true);
    try {
      setStatus(await testOrderStatus(status.cfOrderId));
    } catch (e) {
      setError(e instanceof Error ? e.message : String(e));
    }
    setBusy(false);
  };

  const live = info?.environment === 'production';

  return (
    <div className="services-catalog-layout">
      <div className="view-header-row">
        <div>
          <h1 className="view-title">Payment test</h1>
          <p className="view-subtitle">
            Pays a small amount through the same Cashfree checkout customers use, without creating a booking, and shows
            what Cashfree recorded.
          </p>
        </div>
      </div>

      {error && <div className="catalog-notice is-error">{error}</div>}

      <div className="payouts-table-box" style={{ padding: 20 }}>
        {!info ? (
          <div className="catalog-empty">Checking the payment setup…</div>
        ) : !info.configured ? (
          <div className="catalog-notice is-error">
            Cashfree keys are missing. Set CASHFREE_CLIENT_ID and CASHFREE_CLIENT_SECRET as Supabase secrets.
          </div>
        ) : (
          <>
            <div className={`catalog-notice ${live ? 'is-error' : ''}`}>
              {live ? (
                <>
                  <b>LIVE mode.</b> This charges a real card / UPI account. Refund it afterwards from the Cashfree dashboard
                  if you want the money back.
                </>
              ) : (
                <>
                  <b>Sandbox (test) mode.</b> No real money moves. Use Cashfree’s test details, e.g. UPI{' '}
                  <code>testsuccess@gocash</code> (or <code>testfailure@gocash</code> to try a failure), or test card{' '}
                  <code>4111 1111 1111 1111</code>, any future expiry, CVV <code>123</code>, OTP <code>111000</code>.
                </>
              )}
            </div>
            <div className="catalog-form-grid" style={{ marginTop: 12 }}>
              <label className="catalog-field">
                <span>Amount (₹1–₹100)</span>
                <input
                  type="number"
                  min={1}
                  max={100}
                  value={amount}
                  onChange={(e) => setAmount(Math.min(100, Math.max(1, Math.round(Number(e.target.value) || 1))))}
                />
              </label>
            </div>
            <div className="catalog-modal-actions">
              <button className="btn-sm-primary" disabled={busy} onClick={() => void run()}>
                <CreditCard size={14} /> {busy ? 'Waiting for checkout…' : `Pay ₹${amount} with Cashfree`}
              </button>
            </div>
          </>
        )}
      </div>

      {status && (
        <div className="payouts-table-box" style={{ padding: 20, marginTop: 20 }}>
          <div className="view-header-row">
            <div>
              <h2 className="view-title" style={{ fontSize: 18 }}>
                Result:{' '}
                <span className={`catalog-status ${STATUS_TONE[status.orderStatus] ?? ''}`}>
                  {status.orderStatus === 'PAID' ? 'Payment received ✓' : status.orderStatus === 'ACTIVE' ? 'Not paid' : status.orderStatus}
                </span>
              </h2>
              <p className="view-subtitle">
                Cashfree order {status.cfOrderId} · ₹{status.amount} · {status.environment}
                {checkoutNote ? ` · checkout said: ${checkoutNote}` : ''}
              </p>
            </div>
            <button className="btn-sm-outline" disabled={busy} onClick={() => void recheck()}>
              <RefreshCw size={13} /> Check again
            </button>
          </div>
          {status.payments.length === 0 ? (
            <div className="catalog-empty">No payment attempts were made in the checkout.</div>
          ) : (
            <table className="custom-data-table">
              <thead>
                <tr>
                  <th>Attempt</th>
                  <th>Method</th>
                  <th>Status</th>
                  <th>Message</th>
                </tr>
              </thead>
              <tbody>
                {status.payments.map((p) => (
                  <tr key={p.id}>
                    <td className="date-sub">
                      {p.id}
                      {p.time ? ` · ${new Date(p.time).toLocaleTimeString('en-IN')}` : ''}
                    </td>
                    <td>{p.method || '—'}</td>
                    <td>
                      <span className={`catalog-status ${p.status === 'SUCCESS' ? 'is-live' : 'is-hidden'}`}>{p.status}</span>
                    </td>
                    <td className="date-sub">{p.message || '—'}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      )}
    </div>
  );
};
