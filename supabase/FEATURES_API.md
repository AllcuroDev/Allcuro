# features.sql — client contract

Tables, functions and realtime for saved addresses, earnings & payouts, SOS,
notifications and care-centre inventory. Schema: `supabase/features.sql`
(run after orders.sql; then `centre_admissions.sql` and `account_deletion.sql`).
All tables are RLS-protected; clients never send amounts or statuses they
don't own.

## customer_addresses (customer apps)
Columns: `id, user_id, tag ('home'|'work'|'parents'|'other'), title, house_no,
address_line, landmark, locality, city, pincode, lat, lng, is_default, created_at, updated_at`.
Customers select/insert/update/delete their own rows (`user_id = auth.uid()`).
Setting `is_default = true` clears the others automatically. Load on sign-in;
the default (or newest) is the current address; keep a local cache for speed.

## partner_earnings / partner_payouts (partner apps read, admin manages)
- `partner_earnings`: `id, partner_id, order_id, order_code, title, gross, commission_percent,
  commission, amount, status ('pending'|'processing'|'paid'|'on_hold'), payout_id, earned_at`.
  Created by the database when an order completes (visit: assigned partner; centre stay: the centre).
- `partner_payouts`: `id, partner_id, amount, earnings_count, period_start, period_end, method,
  reference (UTR), status ('processing'|'paid'|'failed'), note, created_at, paid_at`.
- Partners read their own rows (`partner_id` ∈ their partners ids). Realtime on both.
- Admin RPCs: `admin_create_payout(p_partner uuid, p_reference text default '', p_note text default '')`
  (bundles all pending earnings → 'processing'), `admin_settle_payout(p_payout uuid, p_status 'paid'|'failed', p_reference text default null)`.
- Commission: `site_settings` key `payouts` → `{ "commissionPercent": 20 }` (admin edits), per-partner
  override `partners.commission_percent` (admin-only; null = site default). The rate is fixed on each earning row
  (`commission_percent`) when the order completes. (`commission_for()` is internal — not callable from the apps.)
- A failed payout puts its earnings back to `pending`; a payout can be settled once. Paid → the partner gets a
  `payout` notification. When a partner's profile is deleted the earning / payout rows stay with `partner_id = null`.

## notifications (all apps)
Columns: `id, user_id, audience ('customer'|'partner'|'admin'), kind ('order'|'visit'|'payment'|'account'|'sos'|'payout'|'general'),
title, body, order_id, link, read_at, created_at`. Read-only to clients (own rows).
`mark_notifications_read(p_ids uuid[] default null)` — null = all. Realtime: `postgres_changes` INSERT
filtered `user_id=eq.<uid>`. Show only rows whose `audience` matches the app (customer app/site →
'customer'; partner app/portal → 'partner'; admin panel → 'admin'). `link` is an in-app path for customer
rows ('/bookings/<order id>') and partner rows ('/nurse/visits/<order id>') — map it to each app's routes.

Written automatically for: payment confirmed, assigned, on the way, arrived, started, confirmed,
completed, cancelled (customer); new visit / reassigned / cancelled, approval / changes requested /
site visit / suspended, payout paid, new / cancelled centre admission (partner); every SOS and every centre
decline / waitlist (admins); SOS acknowledged / resolved (raiser).

## sos_alerts
Columns: `id, order_id, raised_by, raised_as ('customer'|'partner'), partner_id, lat, lng, note,
status ('open'|'acknowledged'|'resolved'), acknowledged_by/at, resolved_by/at, resolution_note, created_at`.
- `raise_sos(p_order uuid default null, p_lat, p_lng, p_note text default '') → sos_alerts` — the booking's
  customer or assigned partner; a partner may also raise one without a booking. Send the device location
  when available. Still offer the phone call (112 / care desk) — SOS doesn't replace it.
- Raisers read their own alerts; admins all (realtime).
- Admin: `admin_update_sos(p_alert, p_status 'acknowledged'|'resolved', p_note text default '')`. Resolved is
  final (later calls return the alert unchanged); the raiser is notified on each change.
- A customer can only raise an SOS on one of their bookings (`p_order` required).

## centre_rooms / centre_staff / centre_equipment (centre partner app + portal; admin read)
- `centre_rooms`: `id, partner_id, ward, room_number, rate_per_day, amenities text[], beds jsonb [{id,label,occupied}], sort_order`.
- `centre_staff`: `id, partner_id, name, role_type ('gnmNurse'|'anmNurse'|'bscNursing'|'criticalCareNurse'|'careAttendant'|'physiotherapist'),
  qualification, experience_years, ratio, shift_rate, is_certified, certificate_expiring`.
- `centre_equipment`: `id, partner_id, title, category ('respiratory'|'mobility'|'hospitalBeds'|'icuMonitoring'|'physiotherapy'),
  condition ('brandNew'|'refurbishedGradeA'|'refurbishedGradeB'), daily_rate, monthly_rate, deposit_amount, stock_quantity, specifications, is_available`.
- The centre (its partners row) manages its own rows; admins all. `partners.total_beds` / `beds_available`
  update automatically from `centre_rooms.beds`. Rows the web portal had saved in `partners.details.rooms/staff/equipment`
  were copied into these tables once — stop writing those details keys.

## Coupons
`coupons.applies_to` may contain `nurse`, `doctor`, `physiotherapist`, `centre`, `equipment`, `medicine`
(empty = everything). The payments function checks a home visit against its own kind.
The apps never call `redeem_coupon` (it is not executable by signed-in users): `validate_coupon` /
`best_auto_discount` preview the discount and `mark_order_paid` records the use once the payment is confirmed.

## Centre admissions (`supabase/centre_admissions.sql`, run after features.sql)

- A centre reads its own admissions: `orders` where `type = 'centre'` and `item->>'partnerId'` is its partners.id (RLS). Its `order_events` follow.
- New columns: `orders.centre_response` (`accepted` | `declined` | `waitlisted`), `centre_response_note`, `centre_response_at`.
- `rpc('centre_respond_admission', { p_order, p_response, p_note })` — only for paid orders with status `paid`/`confirmed`. `accepted` → status `confirmed` (customer notified). `declined` needs a non-blank note; `declined`/`waitlisted` keep the status, log an order_events row (actor `partner`) and notify the admins to follow up / refund.
- After `confirmed` the admin moves the admission on with `admin_set_order_status` (`in_progress` = admitted, `completed` = discharged → the centre's earning).
- The centre gets a notification (`audience 'partner'`, link `/centre/requests`) when an admission is paid and when a paid / confirmed / in-progress admission is cancelled.
- Clients (partner app `CentreService`, web portal `partner/centre/admissions.ts`) list the open admissions as: `type = 'centre'`, `item->>partnerId = <centre>`, `payment_status = 'paid'`, `status = 'paid'`, `centre_response` not `declined` (waitlisted ones stay, marked). "Admitted this month" = `centre_response = 'accepted'` and `centre_response_at` ≥ the 1st. Decline asks for a reason; waitlist takes an optional note.
- Customers see a waitlisted / declined answer on their paid admission (web My Bookings, app order detail); the admin's Orders view shows the response, note and time, with a "Centre declined / waitlisted" quick filter for follow-up and refunds.
- Bookability: a centre is booked online only with an admin-set `price_per_day` while `partners.is_available` (the centre's "Accepting new placements") is true — the apps hide "Check Availability" otherwise and the payments function refuses.

## Partner profile rules (`marketplace.sql` partners_guard)

- A partner can't set `status` beyond `under_review` (or resubmit from `rejected`), nor `price_per_day/month`,
  `discount_percent`, `rating`, `review_count`, `allcuro_code`, `admin_note`, `site_visit_at`, `commission_percent`,
  `user_id`, `role` — such changes are silently dropped.
- Once submitted (`under_review`, `site_visit_scheduled`, `approved`, `suspended`) `kind`, `registration_number`,
  `council` and `identity` are locked for the partner too; a `rejected` profile is editable again. Admins can edit all.
- New partner rows get a database-generated `id` (a client-sent id is ignored).

## Delete my account (`supabase/account_deletion.sql`)

- Apps: `rpc('my_account_deletion_blockers') → text[]` — reasons the account can't be deleted yet (empty = OK):
  active bookings, visits/admissions in progress, unanswered admissions, unpaid earnings, an open SOS, admin accounts.
- The `account` Edge Function (service role) calls `account_deletion_blockers(uid)` and `prepare_account_deletion(uid)`
  (both service-role only), removes the user's Storage files and deletes the auth user. Orders and earnings/payouts
  are kept, detached and scrubbed (`orders.customer_deleted_at`).
