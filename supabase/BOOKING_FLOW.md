# Booking flow — backend contract

Payment (Cashfree) → admin assigns a partner → partner travels (live GPS on a
Google map) → partner enters the customer's OTP → visit report → visit runs for
the booked time → complete.

Schema: `supabase/orders.sql` (run after schema, services, marketplace, coupons).
Payments: `allcuro_backend/supabase/functions/payments/index.ts` (Edge Function).

## Setup (one-time, by the owner)

| Where | Key | Notes |
| --- | --- | --- |
| Supabase SQL editor | run `supabase/orders.sql` | tables, RLS, RPCs, realtime |
| Supabase function secrets | `CASHFREE_CLIENT_ID`, `CASHFREE_CLIENT_SECRET`, `CASHFREE_ENV` (`sandbox`/`production`), `ALLOWED_ORIGINS` | from `allcuro_backend/`: `supabase functions deploy payments --no-verify-jwt` |
| Cashfree dashboard → Webhooks | `https://<ref>.supabase.co/functions/v1/payments/webhook` | payment success/failed |
| Web (`allcuro_web/.env`, Vercel env) | `GOOGLE_MAPS_API_KEY` | Maps JavaScript API browser key |
| Admin (`allcuro_admin/.env`) | `VITE_GOOGLE_MAPS_API_KEY` (or the admin's existing env convention) | same browser key |
| Flutter apps | Google Maps SDK key in `android/app/src/main/AndroidManifest.xml` (`com.google.android.geo.API_KEY`) and `ios/Runner/AppDelegate.swift` (`GMSServices.provideAPIKey`) | read from a build-time define / gradle property, never commit a real key |

## Tables (all RLS-protected)

`orders` — one per checkout. Key columns:
- `id uuid`, `code` (`ALC-NUR-48213`), `customer_id`, `type` (`visit|centre|equipment|medicine`)
- `visit_kind` (`nurse|doctor|physiotherapist`, visits only), `title`, `item jsonb`, `slot`, `is_instant`
- `duration_minutes` (visits), `patient jsonb {name, age, gender, notes}`, `contact_name`, `contact_phone`
- `address`, `locality`, `city`, `lat`, `lng` (nullable — geocode `address` when null)
- `lines jsonb [{label, amount}]`, `subtotal`, `discount`, `amount`
- `payment_status` (`pending|paid|failed|refunded`), `payment_method`, `paid_at`, `cf_order_id`, `cf_payment_id`
- `status`: visits `awaiting_payment → paid → assigned → en_route → arrived → in_progress → completed`;
  others `awaiting_payment → paid → confirmed → in_progress → completed`; also `payment_failed`, `cancelled`
- `partner_id` (assigned), `assigned_at`, `en_route_at`, `arrived_at`, `started_at`, `ends_at`, `completed_at`, `early_finish_reason`
- `report jsonb` (visit report, same shape as `allcuro_web/src/partner/nurse/visitReport.ts` `VisitReport`: `vitals`, `services`, `conditions`, `notes`, `partnerSignature`, `partnerSignedAt`, `patientSignature`, `patientSignedAt`, `updatedAt`), `report_updated_at`
- `rating`, `review`, `admin_note`, `cancel_reason`, `created_at`, `updated_at`

Who reads `orders`: the customer (own), the assigned partner (`partner_id` ∈ their `partners` ids), admins (all).
Nobody inserts from a client. Only admins update directly; everyone else uses the RPCs.

`order_events` — `{order_id, status, actor (customer|partner|admin|system), note, created_at}`; status history.
`partner_locations` — `{order_id (pk), partner_id, lat, lng, heading, accuracy, updated_at}`; latest fix.
`order_otps` — not readable by clients (use `my_order_otp`).

Realtime: `orders` and `partner_locations` are in `supabase_realtime` (RLS applies). Subscribe with
`postgres_changes` filtered by `id=eq.<order>` / `order_id=eq.<order>` (or `partner_id=eq.<id>` for a partner's list,
`customer_id=eq.<uid>` for a customer's list).

## RPCs (`supabase.rpc(name, args)`)

Customer
- `my_order_otp(p_order uuid) → text|null` — the 4-digit start OTP, while status is paid/assigned/en_route/arrived.
- `rate_order(p_order, p_stars smallint, p_review text)` — after completion.

Partner (assigned visit only)
- `partner_trip_update(p_order, p_status 'en_route'|'arrived') → orders`
- `update_partner_location(p_order, p_lat, p_lng, p_heading?, p_accuracy?)` — send every ~10 s / 25 m while assigned…in_progress.
- `start_visit(p_order, p_otp text) → orders` — correct OTP ⇒ `in_progress`, `started_at`, `ends_at = started_at + duration`.
  **A wrong OTP does NOT raise**: it returns the row unchanged (status still not `in_progress`) — show "Wrong OTP, ask the patient for the code in their app".
  After 5 wrong tries it raises "Too many wrong OTPs…" (locked until the admin reassigns).
- `save_visit_report(p_order, p_report jsonb)` — autosave while `in_progress`.
- `complete_visit(p_order, p_report jsonb, p_early_reason text|null) → orders` — needs both signatures; before `ends_at` needs a reason ≥ 10 chars (flagged to admin).

Admin
- `admin_assign_partner(p_order, p_partner uuid, p_note text default '') → orders` — approved partner whose `kind` = `visit_kind`; works for paid/assigned/en_route/arrived (reassign resets trip + OTP lock).
- `admin_set_order_status(p_order, p_status, p_note) → orders` — fulfilment of centre/equipment/medicine, cancel, close.

## Payments function (`POST {SUPABASE_URL}/functions/v1/payments/<route>`, `Authorization: Bearer <user access token>`, `apikey: <anon>`)

- `create` body by type (server prices everything; never send amounts):
  - visit: `{type:'visit', serviceId? | offeringId?, slot, instant?, patient:{name, age, gender, notes}, address, locality, city, lat?, lng?, couponCode?}`
  - centre: `{type:'centre', partnerId, roomType, days: 7|15|30, patient, slot?}`
  - equipment: `{type:'equipment', equipmentId (id or slug), plan:'week'|'month'|'quarter', slot, address, locality, city, couponCode?}`
  - medicine: `{type:'medicine', items:[{id, qty}], prescriptionPath?, prescriptionName?, address, locality, city, slot?}`
  - → `{orderId, code, amount, lines, paymentSessionId, environment}`
- Open Cashfree checkout with `paymentSessionId` (web: JS SDK v3 `Cashfree({mode}).checkout({paymentSessionId, redirectTarget:'_modal'})`; Flutter: `flutter_cashfree_pg_sdk` `CFDropCheckoutPayment`/`CFWebCheckoutPayment`).
- `verify` `{orderId}` → `{order}` — call after the checkout closes; `order.payment_status === 'paid'` means success. The webhook also marks it paid.
- When no coupon code is sent, the best automatic discount is applied (visit/equipment), same as the apps show.

Web helpers already written: `allcuro_web/src/lib/cashfree.ts` (`payWithCashfree`, `createCheckout`, `verifyCheckout`),
`allcuro_web/src/lib/googleMaps.ts`, `allcuro_web/src/components/TrackingMap.tsx`.
