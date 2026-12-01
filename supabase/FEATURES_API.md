# features.sql — client contract

Tables, functions and realtime for saved addresses, earnings & payouts, SOS,
notifications and care-centre inventory. Schema: `supabase/features.sql`.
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
  override `partners.commission_percent` (admin-only; null = site default). `commission_for(p_partner)` returns the effective %.

## notifications (all apps)
Columns: `id, user_id, audience ('customer'|'partner'|'admin'), kind ('order'|'visit'|'payment'|'account'|'sos'|'payout'|'general'),
title, body, order_id, link, read_at, created_at`. Read-only to clients (own rows).
`mark_notifications_read(p_ids uuid[] default null)` — null = all. Realtime: `postgres_changes` INSERT
filtered `user_id=eq.<uid>`. Show only rows whose `audience` matches the app (customer app/site →
'customer'; partner app/portal → 'partner'; admin panel → 'admin'). `link` is an in-app path for customer
rows ('/bookings/<order id>') and partner rows ('/nurse/visits/<order id>') — map it to each app's routes.

Written automatically for: payment confirmed, assigned, on the way, arrived, started, confirmed,
completed, cancelled (customer); new visit / reassigned / cancelled, approval / changes requested /
site visit / suspended, payout paid (partner); every SOS (admins); SOS acknowledged / resolved (raiser).

## sos_alerts
Columns: `id, order_id, raised_by, raised_as ('customer'|'partner'), partner_id, lat, lng, note,
status ('open'|'acknowledged'|'resolved'), acknowledged_by/at, resolved_by/at, resolution_note, created_at`.
- `raise_sos(p_order uuid default null, p_lat, p_lng, p_note text default '') → sos_alerts` — the booking's
  customer or assigned partner; a partner may also raise one without a booking. Send the device location
  when available. Still offer the phone call (112 / care desk) — SOS doesn't replace it.
- Raisers read their own alerts; admins all (realtime).
- Admin: `admin_update_sos(p_alert, p_status 'acknowledged'|'resolved', p_note text default '')`.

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
