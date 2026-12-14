import { useState } from "react";
import { billTotal, type BillLine } from "../data/booking";
import { site } from "../data/site";
import {
  confirmPayment,
  createCheckout,
  openCashfreeCheckout,
  PaymentError,
  type CheckoutRequest,
} from "../lib/cashfree";
import { inr } from "../lib/format";
import {
  bookingsAvailable,
  NO_BACKEND,
  rememberOrder,
  type Order,
} from "../state/orders";
import { AlertIcon, CheckIcon, LockIcon, ShieldIcon } from "./Icons";
import { Link } from "./Link";
import { Bill, Screen, Spinner } from "./ui";

// Checkout: confirm → Cashfree's secure payment popup → confirm the result
// with the `payments` Edge Function → done. The function prices the booking
// itself; `lines` here is only the preview the page showed.

type Phase =
  "confirm" | "starting" | "checkout" | "verifying" | "done" | "failed";

interface Props {
  title: string;
  /** Bill preview as shown on the page (the server's amount is what's charged). */
  lines: BillLine[];
  /** Builds the request when the customer taps Pay (may upload / ask for location first). */
  request: () => CheckoutRequest | Promise<CheckoutRequest>;
  onClose: () => void;
  /** Called with the new order id once Cashfree reports it paid. */
  onPaid: (orderId: string) => void;
}

const message = (e: unknown) =>
  e instanceof PaymentError || e instanceof Error
    ? e.message
    : "Payment could not be started. Please try again.";

export function PaymentDialog({
  title,
  lines,
  request,
  onClose,
  onPaid,
}: Props) {
  const [phase, setPhase] = useState<Phase>("confirm");
  const [error, setError] = useState("");
  const [amount, setAmount] = useState(billTotal(lines));
  // Set once an order exists, so a failed check can still point to it.
  const [orderId, setOrderId] = useState<string | null>(null);

  const pay = async () => {
    setError("");
    setOrderId(null);
    setPhase("starting");
    let created: Awaited<ReturnType<typeof createCheckout>>;
    try {
      created = await createCheckout(await request());
    } catch (e) {
      setError(message(e));
      setPhase("failed");
      return;
    }
    setOrderId(created.orderId);
    setAmount(created.amount);
    // Cashfree's popup opens over the page; our screen steps aside meanwhile.
    setPhase("checkout");
    // Whatever the popup reports (even an error code), the payment may have
    // gone through — the server's check is the only source of truth.
    await openCashfreeCheckout(created);
    setPhase("verifying");
    try {
      const order = await confirmPayment(created.orderId);
      rememberOrder(order as unknown as Order);
      if (order.payment_status !== "paid") {
        setError(
          "Payment was not completed. No money was taken — you can try again.",
        );
        setPhase("failed");
        return;
      }
      setPhase("done");
      setTimeout(() => onPaid(created.orderId), 900);
    } catch (e) {
      setError(
        `${message(e)} If money was deducted, your booking will update on its own within a few minutes — check My Bookings.`,
      );
      setPhase("failed");
    }
  };

  const busy =
    phase === "starting" ||
    phase === "checkout" ||
    phase === "verifying" ||
    phase === "done";

  return (
    <Screen
      title="Checkout"
      subtitle={title}
      onClose={onClose}
      closable={!busy}
      hidden={phase === "checkout"}
    >
      <div className="pay-dialog">
        {phase === "confirm" && (
          <div>
            <span className="eyebrow">
              <LockIcon size={14} /> SECURE CHECKOUT
            </span>
            <h2 id="pay-title" className="login-title">
              Pay {inr(amount)}
            </h2>
            <p className="login-sub">{title}</p>

            <details className="pay-bill">
              <summary>View price breakdown</summary>
              <Bill lines={lines} />
            </details>

            {bookingsAvailable ? (
              <>
                <button
                  type="button"
                  className="btn btn-primary btn-lg btn-block"
                  onClick={() => void pay()}
                >
                  Pay {inr(amount)} securely
                </button>
                <p className="login-fine">
                  <ShieldIcon size={16} /> UPI, cards, net banking & wallets on
                  Cashfree’s secure page. The final amount is confirmed before
                  you pay.
                </p>
              </>
            ) : (
              <>
                <p className="form-error" role="alert">
                  {NO_BACKEND} Call {site.phoneDisplay} to book.
                </p>
                <a
                  className="btn btn-primary btn-lg btn-block"
                  href={site.phoneHref}
                >
                  Call {site.phoneDisplay}
                </a>
              </>
            )}
          </div>
        )}

        {phase === "failed" && (
          <div className="pay-status" role="alert">
            <span className="pay-status-icon is-failed">
              <AlertIcon size={34} />
            </span>
            <h2 id="pay-title" className="login-title">
              Payment not completed
            </h2>
            <p className="login-sub">{error}</p>
            <div className="row-actions pay-actions">
              {orderId && (
                <Link to={`/bookings/${orderId}`} className="btn btn-outline">
                  View booking
                </Link>
              )}
              <button
                type="button"
                className="btn btn-primary"
                onClick={() => setPhase("confirm")}
              >
                Try again
              </button>
            </div>
          </div>
        )}

        {busy && (
          <div className="pay-status" role="status">
            {phase === "done" ? (
              <>
                <span className="pay-status-icon is-done">
                  <CheckIcon size={34} />
                </span>
                <h2 id="pay-title" className="login-title">
                  {inr(amount)} paid
                </h2>
                <p className="login-sub">Opening your booking…</p>
              </>
            ) : (
              <>
                <span className="pay-status-icon">
                  <Spinner />
                </span>
                <h2 id="pay-title" className="login-title">
                  {phase === "starting"
                    ? "Starting secure payment…"
                    : "Confirming your payment…"}
                </h2>
                <p className="login-sub">Please don’t close this window.</p>
              </>
            )}
          </div>
        )}
      </div>
    </Screen>
  );
}
