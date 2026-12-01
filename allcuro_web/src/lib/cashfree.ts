import { functionsUrl, supabase, supabaseAnonKey } from './supabase'

// Checkout through Cashfree Payments. The `payments` Edge Function prices the
// booking from the catalog and creates the Cashfree order; the Cashfree JS SDK
// opens the payment popup; then we ask the function to confirm the result with
// Cashfree (the webhook does the same server-to-server, whichever is first).

export class PaymentError extends Error {}

/** What the customer chose — the function works out the price itself. */
export type CheckoutRequest =
  | ({ type: 'visit'; serviceId?: string; offeringId?: string } & Common)
  | ({ type: 'centre'; partnerId: string; roomType: string; days: number } & Common)
  | ({ type: 'equipment'; equipmentId: string; plan: 'week' | 'month' | 'quarter' } & Common)
  | ({ type: 'medicine'; items: { id: string; qty: number }[]; prescriptionPath?: string; prescriptionName?: string } & Common)

interface Common {
  slot?: string
  instant?: boolean
  patient?: { name: string; age?: number | string; gender?: string; notes?: string }
  contactName?: string
  address?: string
  locality?: string
  city?: string
  lat?: number | null
  lng?: number | null
  couponCode?: string
}

export interface CreatedCheckout {
  orderId: string
  code: string
  amount: number
  lines: { label: string; amount: number }[]
  paymentSessionId: string
  environment: 'sandbox' | 'production'
}

async function call<T>(route: string, body: unknown): Promise<T> {
  if (!supabase || !functionsUrl) throw new PaymentError('Online payments aren’t available in this build.')
  const { data } = await supabase.auth.getSession()
  const token = data.session?.access_token
  if (!token) throw new PaymentError('Please sign in to continue.')
  const res = await fetch(`${functionsUrl}/payments/${route}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}`, apikey: supabaseAnonKey },
    body: JSON.stringify(body),
  })
  const json = await res.json().catch(() => ({}))
  if (!res.ok) throw new PaymentError(json?.error ?? 'Payment could not be started. Please try again.')
  return json as T
}

export const createCheckout = (req: CheckoutRequest) => call<CreatedCheckout>('create', { ...req, returnUrl: `${location.origin}/bookings` })

/** Confirms with Cashfree and returns the order row (payment_status 'paid' on success). */
export const verifyCheckout = (orderId: string) => call<{ order: { id: string; code: string; payment_status: string; status: string } }>('verify', { orderId })

/* eslint-disable @typescript-eslint/no-explicit-any */
let sdk: Promise<any> | null = null
function loadSdk(): Promise<any> {
  const w = window as any
  if (w.Cashfree) return Promise.resolve(w.Cashfree)
  sdk ??= new Promise((resolve, reject) => {
    const s = document.createElement('script')
    s.src = 'https://sdk.cashfree.com/js/v3/cashfree.js'
    s.async = true
    s.onload = () => resolve(w.Cashfree)
    s.onerror = () => {
      sdk = null
      reject(new PaymentError('Could not load the payment page. Check your connection.'))
    }
    document.head.appendChild(s)
  })
  return sdk
}

/**
 * Opens Cashfree's checkout as a popup over the page and resolves once it
 * closes. Then call verifyCheckout — closing the popup doesn't mean it was paid.
 */
export async function openCashfreeCheckout(checkout: CreatedCheckout): Promise<void> {
  const Cashfree = await loadSdk()
  const cf = Cashfree({ mode: checkout.environment })
  const result = await cf.checkout({ paymentSessionId: checkout.paymentSessionId, redirectTarget: '_modal' })
  if (result?.error && result.error.code !== 'payment_aborted') throw new PaymentError(result.error.message ?? 'Payment failed.')
}

/** create → popup → verify. Resolves with the order once Cashfree reports it paid. */
export async function payWithCashfree(req: CheckoutRequest) {
  const checkout = await createCheckout(req)
  await openCashfreeCheckout(checkout)
  const { order } = await verifyCheckout(checkout.orderId)
  if (order.payment_status !== 'paid') throw new PaymentError('Payment was not completed. No money was taken — you can try again.')
  return { checkout, order }
}
