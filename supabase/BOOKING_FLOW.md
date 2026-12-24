# Booking flow — backend contract

Customer picks a service (+ sub-service) and a professional → payment (Cashfree) → the chosen
professional is assigned automatically (or, for "Any available professional", the admin assigns) → partner travels (live GPS on a
Google map) → partner enters the customer's OTP → visit report → visit runs for
the booked time → complete.

Schema: `supabase/orders.sql`. Run order for the whole backend (every file is re-runnable):
`schema.sql → services.sql → marketplace.sql → coupons.sql → orders.sql → features.sql → centre_admissions.sql → account_deletion.sql → admin_staff.sql → push.sql → admin_notifications.sql → customers.sql → email.sql → booking_v2.sql`
(+ optional `seed_faqs.sql`). A project on the very first schema runs `migrations/2026-12-01_roles_and_cleanup.sql` once first.
Payments: `allcuro_backend/supabase/functions/payments/index.ts` (Edge Function).

## Setup (one-time, by the owner)

| Where | Key | Notes |
| --- | --- | --- |
| Supabase SQL editor | run the SQL files in the order above | tables, RLS, RPCs, realtime |
| Supabase function secrets | `CASHFREE_CLIENT_ID`, `CASHFREE_CLIENT_SECRET`, `CASHFREE_ENV` (`sandbox`/`production`), `ALLOWED_ORIGINS` | from `allcuro_backend/`: `supabase functions deploy payments --no-verify-jwt` |
| Cashfree dashboard → Webhooks | `https://<ref>.supabase.co/functions/v1/payments/webhook` | payment success/failed |
| Web (`allcuro_web/.env`, Vercel env) | `GOOGLE_MAPS_API_KEY` | Maps JavaScript API browser key |
| Admin (`allcuro_admin/.env`) | `VITE_GOOGLE_MAPS_API_KEY` (or the admin's existing env convention) | same browser key |
| Flutter apps | Google Maps SDK key in `android/app/src/main/AndroidManifest.xml` (`com.google.android.geo.API_KEY`) and `ios/Runner/AppDelegate.swift` (`GMSServices.provideAPIKey`) | read from a build-time define / gradle property, never commit a real key |

## Test accounts (`customers.sql`)

Admin panel → Customers → Account → Tester, and Partners → a partner → Tester account.
- A tester customer's checkout is priced as usual, then a `Test account price` line brings it to **₹1** (real Cashfree payment; no coupon is used up). The order gets `orders.is_test = true`.
- `partners_public`, `partner_offerings_public`, `partner_availability_public` and `partner_reviews_public` show test partners only to testers, and testers only test partners (`can_see_partner`). Signed-out visitors see real partners. The payments function refuses a partner on the other side.
- `admin_assign_partner` pairs test bookings with test partners only.
- Test orders run the full flow but create no `partner_earnings` row, so nothing is paid out. The admin's Overview, Cities & Demand and Payouts ledger leave test data out.
- `profiles.is_blocked`: the payments function refuses new bookings (403).
- The apps' own review screen still shows the normal price before payment; the Cashfree page, the booking and the receipt show ₹1.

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
- `coupon_id` (redemption recorded by `mark_order_paid`)
- centres (`centre_admissions.sql`): `centre_response` (`accepted|declined|waitlisted`), `centre_response_note`, `centre_response_at`
- `customer_deleted_at` (`account_deletion.sql`): set when the customer deleted their account; `customer_id` is then null and contact/address/patient are scrubbed

`item` per type (set by the payments function): visit `{serviceId, category, professional, duration}` or `{offeringId, serviceId, requestedPartnerId, requestedPartnerName, unit}` + `couponTitle`; centre `{partnerId, centreName, roomType, days, perDay, deposit}`; equipment `{equipmentId, slug, plan, planLabel, days, rent, deposit, couponTitle}`; medicine `{items:[{id,name,pack,qty,price,mrp,rx}], prescriptionPath, prescriptionName}`.

Who reads `orders`: the customer (own), the assigned partner (`partner_id` ∈ their `partners` ids), the booked centre (`type = 'centre'` and `item->>'partnerId'` ∈ their `partners` ids), admins (all).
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
- `rate_order(p_order, p_stars smallint, p_review text default '')` — after completion; can be changed later. Recomputes the partner's (visit) or centre's (admission) public `rating` / `review_count`.

Partner (assigned visit only)
- `partner_trip_update(p_order, p_status 'en_route'|'arrived') → orders`
- `update_partner_location(p_order, p_lat, p_lng, p_heading?, p_accuracy?)` — send every ~10 s / 25 m while assigned…in_progress.
- `start_visit(p_order, p_otp text) → orders` — correct OTP ⇒ `in_progress`, `started_at`, `ends_at = started_at + duration`.
  **A wrong OTP does NOT raise**: it returns the row unchanged (status still not `in_progress`) — show "Wrong OTP, ask the patient for the code in their app".
  After 5 wrong tries it raises "Too many wrong OTPs…" (locked until the admin reassigns).
- `save_visit_report(p_order, p_report jsonb)` — autosave while `in_progress`.
- `complete_visit(p_order, p_report jsonb, p_early_reason text|null) → orders` — needs both signatures; before `ends_at` needs a reason ≥ 10 chars (flagged to admin).

Admin
- `admin_assign_partner(p_order, p_partner uuid, p_note text default '') → orders` — approved partner whose `kind` = `visit_kind` (a `nurse` visit also accepts a `caregiver`); works for paid/assigned/en_route/arrived (reassign resets trip + OTP lock). The customer's pick, if any, is `item.requestedPartnerId`.
- `admin_set_order_status(p_order, p_status, p_note default '') → orders`:
  - centre / equipment / medicine: `confirmed`, `in_progress`, `completed`, `cancelled` (paid orders; an unpaid one can only be cancelled);
  - visits: only `completed` (needs an assigned partner — closes a visit the partner couldn't) or `cancelled`; everything else goes through `admin_assign_partner` and the partner RPCs;
  - a `completed` or `cancelled` order can't be changed (same status again is a no-op). Cancelling notes `cancel_reason`; mark the refund with `payment_status = 'refunded'` (direct admin update) after refunding in Cashfree.
- Admins also update `orders.admin_note` and `payment_status = 'refunded'` directly (RLS: admin-only update).

Centre (the booked centre's partner account)
- `centre_respond_admission(p_order, p_response 'accepted'|'declined'|'waitlisted', p_note default '') → orders` — see FEATURES_API.md.

Payments Edge Function only (service role)
- `mark_order_paid(p_order, p_cf_payment_id, p_method) → orders` — idempotent; sets `paid`, creates the visit OTP, records the coupon redemption.
  `booking_v2.sql`: a visit with `item.requestedPartnerId` (the customer chose them) then goes straight to `assigned`
  (same checks as `admin_assign_partner`); if that partner can't take it any more it stays `paid` with an event note for the admin.
- `mark_order_payment_failed(p_order, p_reason default '')` — only while `payment_status = 'pending'`.

Triggers: every status change → `order_events` (actor from the RPC) and `notifications` (customer; assigned/reassigned/cancelled partner; centre on a new or cancelled admission); `completed` + paid → a `partner_earnings` row (visit: assigned partner; centre: the booked centre; equipment/medicine: none).

## Payments function (`POST {SUPABASE_URL}/functions/v1/payments/<route>`, `Authorization: Bearer <user access token>`, `apikey: <anon>`)

- `create` body by type (server prices everything; never send amounts):
  - visit: `{type:'visit', serviceId? | offeringId?, partnerId?, subServiceId?, slot, slotAt, instant?, patient:{name, age, gender, notes}, address, locality, city, lat?, lng?, couponCode?}`
    - `offeringId`: the chosen professional's own rate; `serviceId + partnerId`: a chosen professional at the catalog price;
      `serviceId` alone: "Any available professional" (admin assigns). A chosen professional must be the right kind, in the
      visit's city and free then (`partner_free_for`: availability + no overlapping visit, 30 min travel gap) — else 400.
    - `subServiceId`: one of `services.sub_services[].id`; stored as `item.subService {id, name}` and added to the title.
  - centre: `{type:'centre', partnerId, roomType, days: 7|15|30, patient, slot?}`
  - equipment: `{type:'equipment', equipmentId (id or slug), plan:'week'|'month'|'quarter', slot, address, locality, city, couponCode?}`
  - medicine: `{type:'medicine', items:[{id, qty}], prescriptionPath?, prescriptionName?, address, locality, city, slot?}`
  - → `{orderId, code, amount, lines, paymentSessionId, environment}`
- Open Cashfree checkout with `paymentSessionId` (web: JS SDK v3 `Cashfree({mode}).checkout({paymentSessionId, redirectTarget:'_modal'})`; Flutter: `flutter_cashfree_pg_sdk` `CFDropCheckoutPayment`/`CFWebCheckoutPayment`).
- `verify` `{orderId}` → `{order}` — call after the checkout closes; `order.payment_status === 'paid'` means success. The webhook also marks it paid.
- When no coupon code is sent, the best automatic discount is applied (visit/equipment), same as the apps show.

Web helpers already written: `allcuro_web/src/lib/cashfree.ts` (`payWithCashfree`, `createCheckout`, `verifyCheckout`),
`allcuro_web/src/lib/googleMaps.ts`, `allcuro_web/src/components/TrackingMap.tsx`.

## Choosing a professional & sub-services (`booking_v2.sql`)

- `services.sub_services jsonb` — `[{id, name, detail}]`, edited in Admin → Services. Same price as the service.
- `partners_free_at(p_ids uuid[], p_at timestamptz, p_minutes int) → setof uuid` (anon/authenticated): which of these partners are free
- `partner_open_slots(p_partner uuid, p_from timestamptz, p_to timestamptz, p_step int = 30, p_minutes int = 60) → setof timestamptz` (anon/authenticated; booking_v2.sql §6): the start times in a range (at most a day, only 30+ min ahead) when the partner is free (`partner_free_for`). Feeds the slot picker on web and app: service → professional → slot → Continue → login → one checkout page.
  then. The booking pages use it for "On another visit now" and before leaving the time step.
- `partner_free_for(p_partner, p_at, p_minutes, p_except?)` (service role): the same check for one partner; the payments function uses it.
- Customer booking: web `/book-nurse` is one step per page (service → professional → date & time → patient → address → review & pay,
  `?step=`); the app's booking screen has the same sections on one screen.

### Doctors' services & areas of specialisation (`booking_v2.sql` §5)

- `partner_offerings.sub_service_ids text[]` — the areas (sub-service ids) a partner ticked under that service; empty = all
  (profiles from before this column). Also in `partner_offerings_public`.
- `partner_set_services(p_partner uuid, p_services jsonb [{serviceId, subIds}]) → setof partner_offerings` — the partner
  (or a verification admin) saves their whole service list in one go: adds, updates ticks, removes unpicked catalog
  services; custom shift rates and admin prices are kept; unknown ids are dropped.
- Doctors pick Doctor Care services + areas at sign-up (web `ClinicianSignupPage`, app `ClinicianQualificationStep`) and in
  Public profile; `partners.specialisations` is set to the ticked area names (tags families see).
- Customer booking lists a doctor for a sub-service only if they ticked it; the payments function refuses otherwise.
- Admin → Partners → a partner → services table: area chips per service.
