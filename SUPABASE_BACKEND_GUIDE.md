# ALLCURO Healthcare — Supabase Backend Integration Guide

This guide details how Supabase powers **Auth**, **PostgreSQL Database**, **Row-Level Security (RLS) Roles & Permissions**, and **Storage** for the entire ALLCURO ecosystem.

---

## 1. Quick Setup in Supabase Dashboard

1. Create a new project at [supabase.com](https://supabase.com).
2. Go to **SQL Editor** → **New Query**, paste [`supabase/schema.sql`](supabase/schema.sql) → **Run**. Then run the rest in this order (each is safe to re-run; after a change, re-run the changed file and the ones after it): `services.sql` → `marketplace.sql` → `coupons.sql` → `orders.sql` → `features.sql` → `centre_admissions.sql` → `account_deletion.sql` (optionally `seed_faqs.sql`).
   **Upgrading a project that ran the first `schema.sql`?** Run [`supabase/migrations/2026-12-01_roles_and_cleanup.sql`](supabase/migrations/2026-12-01_roles_and_cleanup.sql) once, then run all the files above in order. It switches `profiles.role` to the new roles and removes the unused first-draft tables (`nurses`, `home_care_centres`, `bookings`, `kyc_documents`, `compliance_alerts`, `payout_splits`) — any of them that still hold rows are kept as `legacy_<name>` instead.
3. Go to **Project Settings** $\rightarrow$ **API** to retrieve:
   - `Project URL`
   - `anon public key`
   - `service_role secret` (for backend/admin operations)
4. [`supabase/services.sql`](supabase/services.sql) creates the public services catalog (`service_categories`, `services`) and seeds 51 services across 8 categories. Anyone can read active rows without logging in; only admins can edit. Re-running it only adds services that are missing — admin edits are never overwritten.
5. [`supabase/marketplace.sql`](supabase/marketplace.sql) adds partner profiles and approval (`partners`, `partner_offerings`), the public views customers read (`partners_public`, `partner_offerings_public`), equipment/medicines/FAQs/site settings, discounts, storage policies for partner photos, and keeps each account's `profiles.role` / `kyc_status` in step with its partner profile. [`supabase/coupons.sql`](supabase/coupons.sql) adds coupons; [`supabase/orders.sql`](supabase/orders.sql) adds every booking and order (Cashfree payment, assignment, live GPS, OTP, visit report, ratings) — see [`supabase/BOOKING_FLOW.md`](supabase/BOOKING_FLOW.md). [`supabase/features.sql`](supabase/features.sql) adds saved addresses, earnings & payouts, SOS, notifications and centre inventory; [`supabase/centre_admissions.sql`](supabase/centre_admissions.sql) lets a centre read and answer its admissions; [`supabase/account_deletion.sql`](supabase/account_deletion.sql) backs "Delete my account" — see [`supabase/FEATURES_API.md`](supabase/FEATURES_API.md).
6. **Turn on phone sign-in.** Authentication → Sign In / Providers → **Phone** → enable, then connect an SMS provider (Twilio, MessageBird, Vonage or Textlocal). Customers and partners both sign in with an SMS code; nothing works until this is on. For testing without sending SMS, add numbers under **Test phone numbers & OTPs** on the same page.

### How a partner goes live
1. A nurse, doctor/physio or care centre signs up in the partner portal (`/partner` on the website) with their phone number. Their answers are saved to `public.partners` as they go.
2. They fill in their **Public profile** (photo, bio, skills, languages, services they offer; for centres: rooms, beds, photos) and press **Submit for approval**. Status → `under_review`.
3. In the admin panel, **Partners & Approvals** shows the queue. The admin reviews their details, sets **prices and discounts** (per service or custom shift rate; centres get a daily/monthly price), then **Approve & go live**, **Request changes** (with a note the partner sees), schedules a **site visit** (centres) or later **Suspend**s.
4. Only `approved` partners appear on the website and customer app (`partners_public` view). Partners can never set their own price, discount, rating, commission or approval: the `partners_guard`, `partners_commission_guard` and `partner_offerings_guard` triggers reset those fields unless the editor is an admin. Once submitted, a partner's type (`kind`), registration number, council and identity are locked too, until the admin requests changes (`rejected`).

### Everything the admin edits
| Admin section | Table(s) | Shown on |
|---|---|---|
| Partners & Approvals | `partners`, `partner_offerings` | Nurses / centres pages, service pages, booking |
| Services Catalog | `service_categories`, `services` (incl. `discount_percent`) | Home tiles, category & service pages |
| Equipment | `equipment` | /equipment |
| Medicines | `medicines` | /medicines |
| Site Content & FAQs | `site_settings`, `faqs` | Phone/WhatsApp/email, home headline, FAQ |
| Coupons & Discounts | `coupons`, `coupon_redemptions` | Checkout |
| Bookings & Orders, Live Shifts | `orders`, `order_events`, `partner_locations`, `sos_alerts` (RPCs `admin_assign_partner`, `admin_set_order_status`, `admin_update_sos`) | Customer bookings, partner visits |
| Payouts | `partner_earnings`, `partner_payouts`, `site_settings.payouts` (RPCs `admin_create_payout`, `admin_settle_payout`) | Partner earnings screens |

### Where each feature's data lives
| Feature | Stored in |
|---|---|
| Accounts & roles | `profiles` (`role`, `kyc_status`) |
| Partner sign-up, KYC (registration, Aadhaar last 4), documents, bank, skills, freelance / full-time (`employment_type`, `details.engagement`), freelance dates & times (`details.availability`), "Taking visits" (`is_available`) | `partners` (+ `details` jsonb); files in the `kyc-documents` bucket |
| Care centre rooms & beds, care staff, rental equipment | `centre_rooms`, `centre_staff`, `centre_equipment` (bed totals on `partners` update themselves) |
| Customer saved addresses | `customer_addresses` |
| Centre's answer to an admission | `orders.centre_response` (+ note, time) via `centre_respond_admission` |
| Deleted accounts | orders kept with `customer_id` null and `customer_deleted_at`; earnings/payouts kept with `partner_id` null |
| Partner earnings (after commission) & bank payouts | `partner_earnings` (created when an order completes), `partner_payouts` (admin); commission in `site_settings.payouts` or `partners.commission_percent` |
| SOS alerts | `sos_alerts` (raise_sos / admin_update_sos) |
| In-app notifications | `notifications` (written by triggers on orders, approvals, payouts, SOS) |
| Services & rates a partner offers (admin prices) | `partner_offerings` |
| Bookings & orders of all four types, Cashfree payment, coupon use | `orders`, `coupon_redemptions` |
| Assignment, trip, OTP, visit timer, vital-signs report, rating | `orders` (+ `order_otps`, `order_events`); live GPS in `partner_locations` |
| Partner rating shown to customers | `partners.rating` / `review_count`, recomputed from `orders.rating` |
| Prescriptions for Rx medicines | `prescriptions` bucket (path on `orders.item`) |
| Catalog & site copy | `service_categories`, `services`, `equipment`, `medicines`, `faqs`, `site_settings` |

Push notifications (FCM/APNs) are not set up yet — notifications are in-app (realtime) only.

---

## 2. User Roles & Permission Matrix

`profiles.role` says what an account is. Access is decided by row-level security on each table (own rows, assigned visits, or `is_admin()`), never by these labels — except `admin`.

| `profiles.role` | Who | How it is set |
|---|---|---|
| **`customer`** | Books visits, stays, rentals and medicines; sees own orders, OTP, live tracking, visit reports; rates completed bookings. | Every new sign-up. |
| **`nurse`**, **`doctor`**, **`physiotherapist`** | Partner apps / portal: KYC, profile, freelance dates or full-time roster, assigned visits (trip, GPS, OTP start, visit report, completion). | Automatically from the account's partner profile (`partners.kind`). |
| **`centre`** | Care centre: listing, rooms & beds, compliance, admissions. | Automatically from the partner profile. |
| **`admin`** | Everything: partner approval & pricing, catalog, coupons, orders, assignment, live map, reports, refunds. | By hand in the SQL editor only (see *Creating an admin*). Sign-up metadata can never make an admin. |

**Partner approval.** To submit for review a nurse / doctor / physiotherapist needs only their sign-up identity and bank details; documents (the registration certificate from sign-up is listed there), medical fitness, skills / availability and police verification are optional. The HPR / ABHA ID is no longer asked for. In the admin, a partner who isn't live yet (`incomplete`, `onboarding`, `under_review`, `site_visit_scheduled`, `rejected`) can be **deleted** — the Edge Function `partners` (`POST /partners/delete`, admins only) removes the partner row and every file they uploaded (kyc-documents `<uid>/<role>/…`, their profile and centre photos); their login stays. Live partners are **suspended** instead (`status = 'suspended'`), which keeps their bookings and payouts.

A partner can still book care as a customer with the same account. `profiles.kyc_status` mirrors the partner's approval: `approved` → `verified`, `under_review`, `site_visit_scheduled`, `rejected`/`suspended` → `flagged`, otherwise `incomplete`.

---

## 3. Storage Buckets

1. **`kyc-documents` (Private)**
   - Partner uploads: Aadhaar photos, nursing council / physiotherapy registration certificates, degree & HPR, medical fitness, centre licences (each partner writes only to their own `<user id>/` folder).
   - Access via time-limited Supabase signed URLs (`createSignedUrl`).
2. **`avatars` (Public)**
   - Profile photos for patients, nurses, and care centre managers.
3. **`centre-photos` (Public)**
   - 360 tour images, room photos, and amenities for care facilities.
4. **`equipment-images` (Public)**
   - Oxygen concentrators, hospital beds, wheelchairs, and ICU monitoring equipment catalog photos.
5. **`service-images` (Public)** — artwork for services and categories (admins upload).
6. **`prescriptions` (Private)** — customers upload Rx prescriptions into their own `<user id>/` folder at checkout; admins read all.

---

## 4. Environment Variables Setup

### In `allcuro_admin/.env`:
```env
SUPABASE_URL=https://<your-project-id>.supabase.co
SUPABASE_ANON_KEY=<your-anon-key>
```

### In `allcuro_web/.env` (copy `.env.example`):
```env
SUPABASE_URL=https://<your-project-id>.supabase.co
SUPABASE_ANON_KEY=<your-anon-key>
```
The website loads **all** of its content from Supabase — there is no bundled fallback any more, so without these keys the pages are empty.

### In `allcuro/` and `allcuro_partner/` (Flutter):
Both apps already depend on `supabase_flutter` and call `SupabaseConfig.init()` in `main()` (`lib/core/network/supabase_config.dart`). Keys are passed at build time, not stored in code:
```bash
cp supabase.example.json supabase.json   # fill in URL + anon key; supabase.json is git-ignored
flutter run --dart-define-from-file=supabase.json
```
Without the keys the apps run on their bundled demo data. The customer app loads the services catalog through `servicesCatalogProvider` (`lib/features/services/data/services_repository.dart`).

### Creating an admin
1. **Authentication → Users → Add user** (email + password).
2. In the SQL Editor (after `schema.sql` has been run):
   ```sql
   insert into public.profiles (id, role, full_name, email)
   select id, 'admin', 'Admin', email from auth.users where email = 'you@example.com'
   on conflict (id) do update set role = 'admin';
   ```
3. Sign in to the admin panel with that email and password.

---

## 5. Icons, Images & Assets

Category and service logos have one home per platform. The database stores URLs, never images.

| Asset | Where it lives | Why |
|---|---|---|
| Category and service logos (3D artwork) | **Storage `service-images`** → `service_categories.image_url`, `services.image_url`. Uploaded and replaced from the admin's **Services Catalog**. | One copy for the website and admin; editable without a release. |
| Source files for that artwork | Repo folder `supabase_icons/{categories,services}/`, uploaded with `upload_icons_to_supabase.py` | The customer app reads `service-images/<folder>/<key>.png` straight from Storage; nothing is bundled. |
| Small UI care icons (`icons/care/*.svg`) | **Bundled** in `allcuro_web/src/assets/` (website only) | Fallback while a logo loads on the website. |
| ALLCURO logo (green box with the wordmark) | **Bundled**: `allcuro_web/public/logo.svg`, `allcuro/assets/brand/logo.svg`, `allcuro_partner/assets/brand/logo.png` | Shown by the customer app while any Storage image loads or if it fails. |
| Logo, hero/marketing photos | **Bundled** in each project | Part of each site's design. |
| Nurse/patient photos | **Storage `avatars`** (public) → `profiles.avatar_url` | User-generated. |
| Centre photos, equipment photos | **Storage `centre-photos`, `equipment-images`** (public) | Uploaded by partners and admins. |
| KYC documents | **Storage `kyc-documents`** (private, signed URLs only) | Sensitive. Never public. |

**How each platform draws a logo**
- **Website and admin:** `image_url` from Supabase. Until it loads, or if it's empty, the website shows the tinted SVG care icon for the row's `icon` key.
- **Customer app:** `image_url` when set, else `service-images/services/<icon>.png` or `service-images/categories/<art>.png` from Storage. The ALLCURO logo shows while it loads, and stays if the image can't be fetched.

**Rules**
- **Changing a logo:** upload it in the admin; the website and the app pick it up on next load. Keep `supabase_icons/` in step when you replace a default file.
- **Formats:** WebP (or PNG) at 256×256, kept under ~60 KB. The `service-images` bucket rejects files over 512 KB.
- **Storage names:** the admin saves uploads as `services/<service-id>-<timestamp>.<ext>`. A new name per upload means caches never serve a stale image. The first, shared upload of the app's artwork lives under `…/bundled/`, and the admin never deletes those files because several services can point at one.
- **Never** put images in the database as base64, and never make `kyc-documents` public.
