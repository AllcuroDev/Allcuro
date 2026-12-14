import { useEffect } from "react";
import { Link } from "../components/Link";
import { PageHead, PageLoading } from "../components/ui";
import { site } from "../data/site";
import { useAuth } from "../state/auth";
import {
  bookingsAvailable,
  hasReceipt,
  useOrder,
  usePartner,
  type Order,
} from "../state/orders";
import { SignInPrompt } from "./AccountPages";
import { NotFound } from "./CategoryPage";
import "./receipt.css";

// Payment receipt for a paid booking (not a GST tax invoice): what was booked,
// the bill lines exactly as charged, and the Cashfree payment reference. The
// "Download PDF" button opens the browser's print dialog with print styles
// that show only the receipt, so "Save as PDF" gives a clean one-page file.

const money = (n: number) =>
  `${n < 0 ? "– " : ""}₹${Math.abs(n).toLocaleString("en-IN", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`;

const dateTime = (iso: string | null | undefined) =>
  iso
    ? new Date(iso).toLocaleString("en-IN", {
        day: "numeric",
        month: "short",
        year: "numeric",
        hour: "numeric",
        minute: "2-digit",
      })
    : "";

const TYPE_LABEL: Record<Order["type"], string> = {
  visit: "Home visit",
  centre: "Care centre admission",
  equipment: "Equipment rental",
  medicine: "Medicine order",
};

export function ReceiptPage({ id }: { id: string }) {
  const { isLoggedIn } = useAuth();
  if (!bookingsAvailable) return <NotFound />;
  if (!isLoggedIn) {
    return (
      <div className="container page page-narrow">
        <PageHead back={`/bookings/${id}`} title="Receipt" />
        <SignInPrompt reason="Sign in to view this receipt." />
      </div>
    );
  }
  return <ReceiptLoader id={id} />;
}

function ReceiptLoader({ id }: { id: string }) {
  const { order, notFound, error } = useOrder(id);
  if (order) {
    if (!hasReceipt(order)) {
      return (
        <div className="container page page-narrow">
          <PageHead
            back={`/bookings/${id}`}
            title="Receipt"
            subtitle={order.code}
          />
          <p className="muted">
            A receipt is available once the payment for this booking has gone
            through.
          </p>
        </div>
      );
    }
    return <Receipt order={order} />;
  }
  if (notFound) return <NotFound />;
  if (error)
    return (
      <div className="container page page-narrow">
        <PageHead back={`/bookings/${id}`} title="Receipt" />
        <p className="form-error">We couldn’t load this receipt. {error}</p>
      </div>
    );
  return <PageLoading />;
}

function Receipt({ order: o }: { order: Order }) {
  const partner = usePartner(o.type === "visit" ? o.partner_id : null);
  const provider =
    o.type === "visit"
      ? partner?.display_name || ""
      : o.type === "centre"
        ? String(o.item?.centreName ?? "")
        : "";
  const lines =
    Array.isArray(o.lines) && o.lines.length
      ? o.lines.map((l) => ({ label: l.label, amount: Number(l.amount) }))
      : [{ label: o.title, amount: Number(o.amount) }];
  const refunded = o.payment_status === "refunded";
  const coupon =
    typeof o.item?.couponTitle === "string" ? o.item.couponTitle : "";

  // The browser offers the document title as the PDF's file name.
  useEffect(() => {
    const before = () => {
      document.title = `ALLCURO-Receipt-${o.code}`;
    };
    const after = () => {
      document.title = `Receipt ${o.code} — ALLCURO`;
    };
    after();
    window.addEventListener("beforeprint", before);
    window.addEventListener("afterprint", after);
    return () => {
      window.removeEventListener("beforeprint", before);
      window.removeEventListener("afterprint", after);
    };
  }, [o.code]);

  const details: [string, string][] = [
    ["Booking", o.code],
    ["Type", TYPE_LABEL[o.type] ?? o.type],
    ["Service", o.title],
    ...(provider
      ? ([[o.type === "centre" ? "Care centre" : "Professional", provider]] as [
          string,
          string,
        ][])
      : []),
    ...(o.slot ? ([["Scheduled", o.slot]] as [string, string][]) : []),
    ...(o.completed_at
      ? ([["Completed on", dateTime(o.completed_at)]] as [string, string][])
      : []),
    ...(o.patient?.name
      ? ([["Patient", o.patient.name]] as [string, string][])
      : []),
    [
      "Billed to",
      [o.contact_name, o.contact_phone].filter(Boolean).join(" · ") || "—",
    ],
    ...(o.address ? ([["Address", o.address]] as [string, string][]) : []),
  ];

  const payment: [string, string][] = [
    ["Paid on", dateTime(o.paid_at)],
    [
      "Method",
      o.payment_method
        ? `Cashfree · ${o.payment_method.replace(/_/g, " ")}`
        : "Cashfree",
    ],
    ...(o.cf_payment_id
      ? ([["Payment ID", o.cf_payment_id]] as [string, string][])
      : []),
    ...(o.cf_order_id
      ? ([["Payment reference", o.cf_order_id]] as [string, string][])
      : []),
    ...(coupon ? ([["Coupon", coupon]] as [string, string][]) : []),
  ];

  return (
    <div className="container page page-narrow">
      <div className="receipt-actions">
        <PageHead
          back={`/bookings/${o.id}`}
          title="Payment receipt"
          subtitle={o.code}
        />
        <div className="row-actions">
          <button
            type="button"
            className="btn btn-primary"
            onClick={() => window.print()}
          >
            Download PDF
          </button>
          <Link to={`/bookings/${o.id}`} className="btn btn-outline">
            Back to booking
          </Link>
        </div>
        <p className="muted small">
          Choose “Save as PDF” as the printer to download the receipt.
        </p>
      </div>

      <article
        className="receipt-doc"
        aria-label={`Payment receipt for booking ${o.code}`}
      >
        <header className="receipt-head">
          <div>
            <strong className="receipt-brand">{site.brand}</strong>
            <span>{site.tagline}</span>
            {site.address && <span>{site.address}</span>}
            <span>
              {[site.phoneDisplay, site.email].filter(Boolean).join(" · ")}
            </span>
            <span>allcuro.com</span>
          </div>
          <div className="receipt-title">
            <h2>Payment Receipt</h2>
            <span>Receipt no. {o.code}</span>
            <span>{dateTime(o.paid_at)}</span>
            {refunded && <span className="receipt-stamp">REFUNDED</span>}
            {!refunded && o.status === "cancelled" && (
              <span className="receipt-stamp is-warn">BOOKING CANCELLED</span>
            )}
          </div>
        </header>

        <dl className="receipt-grid">
          {details.map(([k, v]) => (
            <div key={k}>
              <dt>{k}</dt>
              <dd>{v}</dd>
            </div>
          ))}
        </dl>

        <table className="receipt-lines">
          <thead>
            <tr>
              <th scope="col">Description</th>
              <th scope="col">Amount</th>
            </tr>
          </thead>
          <tbody>
            {lines.map((l, i) => (
              <tr
                key={`${l.label}-${i}`}
                className={l.amount < 0 ? "is-discount" : ""}
              >
                <td>{l.label}</td>
                <td>{money(l.amount)}</td>
              </tr>
            ))}
          </tbody>
          <tfoot>
            {Number(o.discount) > 0 && (
              <tr>
                <td>Total discount</td>
                <td>{money(-Number(o.discount))}</td>
              </tr>
            )}
            <tr className="receipt-total">
              <td>{refunded ? "Amount paid (refunded)" : "Amount paid"}</td>
              <td>{money(Number(o.amount))}</td>
            </tr>
          </tfoot>
        </table>

        <dl className="receipt-grid">
          {payment.map(([k, v]) => (
            <div key={k}>
              <dt>{k}</dt>
              <dd>{v}</dd>
            </div>
          ))}
        </dl>

        <footer className="receipt-foot">
          {refunded
            ? "This payment has been refunded to the original payment method."
            : o.status === "cancelled"
              ? "This booking was cancelled. Any refund goes back to the original payment method."
              : "Thank you for choosing ALLCURO."}{" "}
          This is a computer-generated payment receipt and needs no signature.
          It is not a tax invoice.
        </footer>
      </article>
    </div>
  );
}
