-- ==============================================================================
-- ALLCURO — ORDERS: payment → assignment → live visit → OTP → report → timer
--
-- Run after schema.sql, services.sql, marketplace.sql and coupons.sql. Safe to
-- re-run.
--
--   orders             One row per checkout, for every booking type:
--                        visit      nurse / doctor / physiotherapist home visit
--                        centre     care-centre admission
--                        equipment  equipment rental
--                        medicine   medicine order
--   order_otps         The visit start OTP. Only the customer can read it
--                      (my_order_otp); the partner can only check it (start_visit).
--   order_events       Status history, shown in the admin panel and timelines.
--   partner_locations  The assigned partner's last GPS fix for a visit
--                      (realtime → customer's live map, admin map).
--
-- Who writes what:
--   * Orders are created and marked paid ONLY by the `payments` Edge Function
--     (service role): it prices the booking from the catalog itself and talks
--     to Cashfree. Clients never send an amount.
--   * The admin assigns partners and moves non-visit orders along.
--   * The assigned partner moves a visit en route → arrived, starts it with
--     the customer's OTP, fills the report and completes it — all through the
--     functions below, never by editing the row.
--
-- Visit lifecycle (orders.status):
--   awaiting_payment → paid → assigned → en_route → arrived → in_progress → completed
--                    ↘ payment_failed                 (admin) → cancelled
-- Centre / equipment / medicine: awaiting_payment → paid → confirmed → in_progress → completed
--   (centres: the centre accepts → confirmed, centre_admissions.sql; the admin
--   does the rest with admin_set_order_status; any open order → cancelled)
-- ==============================================================================

do $$
begin
  if to_regprocedure('public.is_admin()') is null then raise exception 'Run supabase/schema.sql first.'; end if;
  if to_regclass('public.partners') is null then raise exception 'Run supabase/marketplace.sql first.'; end if;
  if to_regclass('public.coupons') is null then raise exception 'Run supabase/coupons.sql first.'; end if;
end $$;

-- ------------------------------------------------------------------------------
-- 1. TABLES
-- ------------------------------------------------------------------------------
create table if not exists public.orders (
    id uuid primary key default gen_random_uuid(),
    code text not null unique,                  -- 'ALC-NUR-48213', shown to everyone
    customer_id uuid not null references auth.users(id) on delete cascade,
    type text not null check (type in ('visit', 'centre', 'equipment', 'medicine')),
    -- Visits only: which kind of partner can take it.
    visit_kind text check (visit_kind in ('nurse', 'doctor', 'physiotherapist')),
    title text not null,
    -- What was booked, as priced: service / offering / partner / room / plan /
    -- medicine lines… (see the payments function for each type's shape).
    item jsonb not null default '{}'::jsonb,
    slot text not null default '',              -- 'Instant', 'Today · Afternoon (02:00 PM – 08:00 PM)'…
    is_instant boolean not null default false,
    -- Visits: how long the partner stays. The timer runs from the OTP.
    duration_minutes integer check (duration_minutes is null or duration_minutes between 15 and 1440),

    patient jsonb not null default '{}'::jsonb, -- { name, age, gender, notes }
    contact_name text not null default '',
    contact_phone text not null default '',     -- the customer's sign-in number
    address text not null default '',
    locality text not null default '',
    city text not null default '',
    lat double precision,                        -- where the visit is, when the customer shared it
    lng double precision,

    -- Money (rupees). `lines` are the bill rows exactly as shown; they add up to `amount`.
    lines jsonb not null default '[]'::jsonb,
    subtotal numeric(10, 2) not null default 0,
    discount numeric(10, 2) not null default 0,
    amount numeric(10, 2) not null check (amount >= 1),
    coupon_id uuid references public.coupons(id) on delete set null,

    -- Cashfree
    payment_status text not null default 'pending' check (payment_status in ('pending', 'paid', 'failed', 'refunded')),
    cf_order_id text unique,
    cf_payment_session_id text,
    cf_payment_id text,
    payment_method text not null default '',
    paid_at timestamp with time zone,

    status text not null default 'awaiting_payment' check (status in (
      'awaiting_payment', 'payment_failed', 'paid', 'assigned', 'confirmed',
      'en_route', 'arrived', 'in_progress', 'completed', 'cancelled')),

    -- Visits: the partner the admin assigned.
    partner_id uuid references public.partners(id) on delete set null,
    assigned_at timestamp with time zone,
    en_route_at timestamp with time zone,
    arrived_at timestamp with time zone,
    started_at timestamp with time zone,         -- OTP accepted
    ends_at timestamp with time zone,            -- started_at + duration
    completed_at timestamp with time zone,
    -- Set when the partner finished before ends_at — flagged to the admin.
    early_finish_reason text,

    -- Visits: the vital signs & visit report (same shape in app and web).
    report jsonb,
    report_updated_at timestamp with time zone,

    rating smallint check (rating between 1 and 5),
    review text not null default '',
    admin_note text not null default '',
    cancel_reason text not null default '',

    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

create index if not exists orders_customer_idx on public.orders (customer_id, created_at desc);
create index if not exists orders_partner_idx on public.orders (partner_id, status);
create index if not exists orders_status_idx on public.orders (status, created_at desc);

-- A tester's booking (profiles.is_tester at checkout, set by the payments
-- function): charged ₹1, runs like any other order, goes only to a test
-- partner, never pays out, and is left out of the admin's revenue numbers.
alter table public.orders add column if not exists is_test boolean not null default false;

create table if not exists public.order_otps (
    order_id uuid primary key references public.orders(id) on delete cascade,
    otp text not null check (otp ~ '^\d{4}$'),
    failed_attempts smallint not null default 0,
    end_otp text check (end_otp ~ '^\d{4}$'),      -- set when the visit starts; finishes it
    end_failed_attempts smallint not null default 0,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null
);

alter table public.order_otps add column if not exists end_otp text check (end_otp ~ '^\d{4}$');
alter table public.order_otps add column if not exists end_failed_attempts smallint not null default 0;

create table if not exists public.order_events (
    id bigint generated always as identity primary key,
    order_id uuid not null references public.orders(id) on delete cascade,
    status text not null,
    actor text not null default 'system' check (actor in ('customer', 'partner', 'admin', 'system')),
    note text not null default '',
    created_at timestamp with time zone default timezone('utc'::text, now()) not null
);

create index if not exists order_events_order_idx on public.order_events (order_id, created_at);

create table if not exists public.partner_locations (
    order_id uuid primary key references public.orders(id) on delete cascade,
    partner_id uuid not null references public.partners(id) on delete cascade,
    lat double precision not null check (lat between -90 and 90),
    lng double precision not null check (lng between -180 and 180),
    heading double precision,
    accuracy double precision,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

-- ------------------------------------------------------------------------------
-- 2. HELPERS
-- ------------------------------------------------------------------------------

-- partners.id rows owned by the signed-in user (one per role).
create or replace function public.my_partner_ids()
returns setof uuid language sql stable security definer set search_path = public as $$
  select id from partners where user_id = auth.uid();
$$;
revoke all on function public.my_partner_ids() from public, anon;
grant execute on function public.my_partner_ids() to authenticated;

-- updated_at, and one order_events row per status change. The functions below
-- say who acted through the `allcuro.actor` setting.
create or replace function public.orders_track()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  who text := coalesce(nullif(current_setting('allcuro.actor', true), ''),
                       case when public.has_admin_section('orders') then 'admin' else 'system' end);
  why text := coalesce(current_setting('allcuro.note', true), '');
begin
  new.updated_at := timezone('utc'::text, now());
  if tg_op = 'INSERT' or new.status is distinct from old.status then
    insert into order_events (order_id, status, actor, note) values (new.id, new.status, who, why);
  end if;
  return new;
end $$;

drop trigger if exists orders_track_ins on public.orders;
create trigger orders_track_ins after insert on public.orders
  for each row execute procedure public.orders_track();
drop trigger if exists orders_track_upd on public.orders;
create trigger orders_track_upd before update on public.orders
  for each row execute procedure public.orders_track();

-- The AFTER INSERT trigger can't change NEW; that's fine — only the event matters there.

create or replace function public._act(p_actor text, p_note text default '')
returns void language plpgsql as $$
begin
  perform set_config('allcuro.actor', p_actor, true);
  perform set_config('allcuro.note', coalesce(p_note, ''), true);
end $$;

-- The visit (locked) for the signed-in partner, or an error.
create or replace function public._my_visit(p_order uuid)
returns public.orders language plpgsql security definer set search_path = public as $$
declare
  o orders;
begin
  select * into o from orders where id = p_order for update;
  if not found or o.type <> 'visit' or o.partner_id is null
     or o.partner_id not in (select my_partner_ids()) then
    raise exception 'This visit isn’t assigned to you.';
  end if;
  return o;
end $$;
revoke all on function public._my_visit(uuid) from public, anon, authenticated;

-- ------------------------------------------------------------------------------
-- 3. ROW LEVEL SECURITY
--    Customers read their own orders, partners the visits assigned to them,
--    admins everything. Nobody but the admin updates a row directly.
-- ------------------------------------------------------------------------------
alter table public.orders enable row level security;
alter table public.order_otps enable row level security;
alter table public.order_events enable row level security;
alter table public.partner_locations enable row level security;

drop policy if exists "Orders: customer, assigned partner, admin read" on public.orders;
create policy "Orders: customer, assigned partner, admin read"
  on public.orders for select to authenticated
  using (customer_id = auth.uid() or has_admin_section('orders', 'live_ops', 'payouts', 'centres_beds', 'analytics')
         or partner_id in (select my_partner_ids()));

drop policy if exists "Orders: admin edits" on public.orders;
create policy "Orders: admin edits"
  on public.orders for update to authenticated
  using (has_admin_section('orders')) with check (has_admin_section('orders'));

-- OTPs: admin only through the table; customers use my_order_otp().
drop policy if exists "OTPs: admin" on public.order_otps;
create policy "OTPs: admin" on public.order_otps for select to authenticated using (has_admin_section('orders'));

drop policy if exists "Order events: whoever can see the order" on public.order_events;
create policy "Order events: whoever can see the order"
  on public.order_events for select to authenticated
  using (exists (select 1 from orders o where o.id = order_id));

drop policy if exists "Locations: customer of the order, partner, admin" on public.partner_locations;
create policy "Locations: customer of the order, partner, admin"
  on public.partner_locations for select to authenticated
  using (has_admin_section('orders', 'live_ops') or partner_id in (select my_partner_ids())
         or exists (select 1 from orders o where o.id = order_id and o.customer_id = auth.uid()));

revoke all on public.orders, public.order_otps, public.order_events, public.partner_locations from anon;
grant select, update on public.orders to authenticated;
grant select on public.order_otps, public.order_events, public.partner_locations to authenticated;

-- Live updates for the customer tracker, partner app and admin panel (RLS applies).
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin
      alter publication supabase_realtime add table public.orders;
    exception when duplicate_object then null;
    end;
    begin
      alter publication supabase_realtime add table public.partner_locations;
    exception when duplicate_object then null;
    end;
  end if;
end $$;

-- ------------------------------------------------------------------------------
-- 4. CUSTOMER
-- ------------------------------------------------------------------------------

-- The OTP the customer reads out: the START code until the visit begins, then
-- the END code while it is in progress (the partner needs it to finish).
-- Clients label it from orders.status ('in_progress' = end OTP).
create or replace function public.my_order_otp(p_order uuid)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  o orders;
  code text;
begin
  select * into o from orders where id = p_order and customer_id = auth.uid();
  if not found then raise exception 'Booking not found.'; end if;
  if o.status = 'in_progress' then
    select end_otp into code from order_otps where order_id = p_order;
    return code;
  end if;
  if o.status not in ('paid', 'assigned', 'en_route', 'arrived') then return null; end if;
  select otp into code from order_otps where order_id = p_order;
  return code;
end $$;

create or replace function public.rate_order(p_order uuid, p_stars smallint, p_review text default '')
returns void language plpgsql security definer set search_path = public as $$
declare
  rated orders;
begin
  if p_stars not between 1 and 5 then raise exception 'Choose 1 to 5 stars.'; end if;
  update orders set rating = p_stars, review = left(coalesce(p_review, ''), 1000)
  where id = p_order and customer_id = auth.uid() and status = 'completed'
  returning * into rated;
  if not found then raise exception 'You can rate a booking once it is completed.'; end if;
  -- Visits: the partner's public rating is the average of their rated visits;
  -- centres: of their rated admissions.
  perform refresh_partner_rating(case when rated.type = 'centre'
                                      then nullif(rated.item->>'partnerId', '')::uuid
                                      else rated.partner_id end);
end $$;

-- partners.rating / review_count from the customers' ratings on orders. The
-- partner guard lets this through via allcuro.system (it isn't client-settable:
-- set_config isn't exposed through the API).
create or replace function public.refresh_partner_rating(p_partner uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  was text := coalesce(current_setting('allcuro.system', true), '');
begin
  if p_partner is null then return; end if;
  perform set_config('allcuro.system', 'on', true);
  update partners p set
    rating = r.avg_rating,
    review_count = r.n
  from (
    select round(avg(o.rating)::numeric, 2) as avg_rating, count(*)::int as n
    from orders o
    where o.rating is not null
      and (o.partner_id = p_partner or (o.type = 'centre' and o.item->>'partnerId' = p_partner::text))
  ) r
  where p.id = p_partner;
  perform set_config('allcuro.system', was, true);
end $$;

-- ------------------------------------------------------------------------------
-- 5. PARTNER (assigned visits only)
-- ------------------------------------------------------------------------------

-- assigned → en_route (left for the patient), en_route → arrived.
create or replace function public.partner_trip_update(p_order uuid, p_status text)
returns public.orders language plpgsql security definer set search_path = public as $$
declare
  o orders := _my_visit(p_order);
begin
  perform _act('partner');
  if p_status = 'en_route' and o.status = 'assigned' then
    update orders set status = 'en_route', en_route_at = now() where id = o.id returning * into o;
  elsif p_status = 'arrived' and o.status in ('assigned', 'en_route') then
    update orders set status = 'arrived', arrived_at = now(),
      en_route_at = coalesce(en_route_at, now()) where id = o.id returning * into o;
  elsif o.status = p_status then
    null; -- already there (double tap)
  else
    raise exception 'Can’t move this visit from % to %.', o.status, p_status;
  end if;
  return o;
end $$;

-- Live GPS while travelling and during the visit.
create or replace function public.update_partner_location(
  p_order uuid, p_lat double precision, p_lng double precision,
  p_heading double precision default null, p_accuracy double precision default null)
returns void language plpgsql security definer set search_path = public as $$
declare
  o orders := _my_visit(p_order);
begin
  if o.status not in ('assigned', 'en_route', 'arrived', 'in_progress') then return; end if;
  insert into partner_locations (order_id, partner_id, lat, lng, heading, accuracy, updated_at)
  values (o.id, o.partner_id, p_lat, p_lng, p_heading, p_accuracy, now())
  on conflict (order_id) do update
    set lat = excluded.lat, lng = excluded.lng, heading = excluded.heading,
        accuracy = excluded.accuracy, updated_at = excluded.updated_at, partner_id = excluded.partner_id;
end $$;

-- The customer reads the OTP out; a match starts the visit and its timer.
-- A wrong OTP returns the visit unchanged (status still assigned / en_route /
-- arrived) — clients show "Wrong OTP". Five wrong tries lock it (raises; the
-- admin unlocks by reassigning).
create or replace function public.start_visit(p_order uuid, p_otp text)
returns public.orders language plpgsql security definer set search_path = public as $$
declare
  o orders := _my_visit(p_order);
  t order_otps;
begin
  if o.status = 'in_progress' then return o; end if;
  if o.status not in ('assigned', 'en_route', 'arrived') then
    raise exception 'This visit can’t be started now.';
  end if;
  select * into t from order_otps where order_id = o.id for update;
  if not found then raise exception 'No OTP for this visit — contact ALLCURO support.'; end if;
  if t.failed_attempts >= 5 then
    raise exception 'Too many wrong OTPs. Contact ALLCURO support to unlock this visit.';
  end if;
  if trim(coalesce(p_otp, '')) <> t.otp then
    -- Not an exception: that would roll back the attempt count. The visit
    -- comes back unchanged (status not in_progress) = wrong OTP.
    update order_otps set failed_attempts = failed_attempts + 1 where order_id = o.id;
    return o;
  end if;
  perform _act('partner', 'OTP verified');
  update order_otps set end_otp = lpad((floor(random() * 9000) + 1000)::int::text, 4, '0'), end_failed_attempts = 0
  where order_id = o.id;
  update orders set
    status = 'in_progress',
    arrived_at = coalesce(arrived_at, now()),
    en_route_at = coalesce(en_route_at, now()),
    started_at = now(),
    ends_at = now() + make_interval(mins => coalesce(duration_minutes, 60))
  where id = o.id returning * into o;
  return o;
end $$;

-- Saves the visit report as the partner fills it in.
create or replace function public.save_visit_report(p_order uuid, p_report jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  o orders := _my_visit(p_order);
begin
  if o.status <> 'in_progress' then raise exception 'The report can be edited only during the visit.'; end if;
  if jsonb_typeof(p_report) <> 'object' or length(p_report::text) > 50000 then
    raise exception 'That report could not be saved.';
  end if;
  update orders set report = p_report, report_updated_at = now() where id = o.id;
end $$;

-- Older apps called complete_visit without the end OTP: tell them to update.
create or replace function public.complete_visit(p_order uuid, p_report jsonb, p_early_reason text default null)
returns public.orders language plpgsql security definer set search_path = public as $$
begin
  raise exception 'Update the ALLCURO Partner app: finishing a visit now needs the patient’s end OTP.';
end $$;

-- Finishes the visit with the END OTP the customer reads out (shown in their
-- app once the visit starts). A wrong OTP returns the visit unchanged (still
-- in_progress) — clients show "Wrong OTP"; five wrong tries lock it (raises;
-- ALLCURO support finishes it). Before the booked time is up a reason is
-- required; the admin sees it flagged.
create or replace function public.complete_visit(p_order uuid, p_report jsonb, p_early_reason text, p_end_otp text)
returns public.orders language plpgsql security definer set search_path = public as $$
declare
  o orders := _my_visit(p_order);
  t order_otps;
  early boolean;
begin
  if o.status = 'completed' then return o; end if;
  if o.status <> 'in_progress' then raise exception 'Start the visit with the patient’s OTP first.'; end if;
  select * into t from order_otps where order_id = o.id for update;
  if found and t.end_otp is not null then
    if t.end_failed_attempts >= 5 then
      raise exception 'Too many wrong end OTPs. Contact ALLCURO support to finish this visit.';
    end if;
    if trim(coalesce(p_end_otp, '')) <> t.end_otp then
      update order_otps set end_failed_attempts = end_failed_attempts + 1 where order_id = o.id;
      return o;
    end if;
  end if;
  if p_report is null or jsonb_typeof(p_report) <> 'object'
     or length(trim(coalesce(p_report->>'partnerSignature', ''))) < 2
     or length(trim(coalesce(p_report->>'patientSignature', ''))) < 2 then
    raise exception 'Complete the visit report, including both names, first.';
  end if;
  early := o.ends_at is not null and now() < o.ends_at;
  if early and length(trim(coalesce(p_early_reason, ''))) < 10 then
    raise exception 'The booked time isn’t over yet. Give a reason (at least 10 characters) to finish early.';
  end if;
  perform _act('partner', case when early then 'Finished early: ' || trim(p_early_reason) else '' end);
  update orders set
    status = 'completed', completed_at = now(), report = p_report, report_updated_at = now(),
    early_finish_reason = case when early then trim(p_early_reason) else null end
  where id = o.id returning * into o;
  delete from partner_locations where order_id = o.id;
  return o;
end $$;

-- ------------------------------------------------------------------------------
-- 6. ADMIN
-- ------------------------------------------------------------------------------

-- Assigns (or reassigns) an approved partner of the right kind to a paid visit
-- (a nurse visit also takes a caregiver).
-- Reassigning resets the trip and unlocks the OTP.
create or replace function public.admin_assign_partner(p_order uuid, p_partner uuid, p_note text default '')
returns public.orders language plpgsql security definer set search_path = public as $$
declare
  o orders;
  p partners;
begin
  if not has_admin_section('orders') then raise exception 'Admins only.'; end if;
  select * into o from orders where id = p_order for update;
  if not found or o.type <> 'visit' then raise exception 'Only home visits are assigned to partners.'; end if;
  if o.status not in ('paid', 'assigned', 'en_route', 'arrived') then
    raise exception 'This visit can’t be (re)assigned while it is %.', o.status;
  end if;
  select * into p from partners where id = p_partner;
  if not found or p.status <> 'approved' then raise exception 'Pick an approved partner.'; end if;
  if not p.is_active then raise exception 'This partner is turned off. Turn them on in Partners first.'; end if;
  -- Test bookings go only to test partners, real bookings only to real ones.
  if o.is_test and not p.is_tester then
    raise exception 'This is a test booking: assign a test partner (Partners → Tester account).';
  end if;
  if p.is_tester and not o.is_test then
    raise exception '% is a test partner and can''t take real bookings.', p.display_name;
  end if;
  -- Caregiver services are booked as nurse-kind visits, so a caregiver can
  -- take a nurse visit too.
  if p.kind <> o.visit_kind and not (o.visit_kind = 'nurse' and p.kind = 'caregiver') then
    raise exception 'This visit needs a %, not a %.', o.visit_kind, p.kind;
  end if;
  perform _act('admin', coalesce(nullif(p_note, ''), 'Assigned to ' || p.display_name));
  update orders set
    partner_id = p.id, assigned_at = now(), status = 'assigned',
    en_route_at = null, arrived_at = null
  where id = o.id returning * into o;
  update order_otps set failed_attempts = 0 where order_id = o.id;
  delete from partner_locations where order_id = o.id;
  return o;
end $$;

-- Moves any order to a status with a note (fulfilment of centre / equipment /
-- medicine orders, cancellations). Visits go through the partner functions,
-- but the admin can still cancel or close them.
create or replace function public.admin_set_order_status(p_order uuid, p_status text, p_note text default '')
returns public.orders language plpgsql security definer set search_path = public as $$
declare
  o orders;
begin
  if not has_admin_section('orders') then raise exception 'Admins only.'; end if;
  select * into o from orders where id = p_order for update;
  if not found then raise exception 'Order not found.'; end if;
  if o.status = p_status then return o; end if;
  if o.status in ('completed', 'cancelled') then
    raise exception 'This booking is already %.', o.status;
  end if;
  -- Visits move through admin_assign_partner and the partner's functions;
  -- the admin can only close (complete) or cancel them here.
  if o.type = 'visit' and p_status not in ('completed', 'cancelled') then
    raise exception 'Assign a partner to move a visit along; here a visit can only be completed or cancelled.';
  end if;
  if o.type <> 'visit' and p_status not in ('confirmed', 'in_progress', 'completed', 'cancelled') then
    raise exception 'Choose confirmed, in progress, completed or cancelled.';
  end if;
  if o.type = 'visit' and p_status = 'completed' and o.partner_id is null then
    raise exception 'Assign a partner before completing this visit.';
  end if;
  if o.payment_status <> 'paid' and p_status <> 'cancelled' then
    raise exception 'This order hasn’t been paid.';
  end if;
  perform _act('admin', p_note);
  update orders set
    status = p_status,
    cancel_reason = case when p_status = 'cancelled' then coalesce(p_note, '') else cancel_reason end,
    completed_at = case when p_status = 'completed' then coalesce(completed_at, now()) else completed_at end
  where id = o.id returning * into o;
  if p_status in ('completed', 'cancelled') then delete from partner_locations where order_id = o.id; end if;
  return o;
end $$;

-- ------------------------------------------------------------------------------
-- 7. PAYMENTS FUNCTION ONLY (service role)
-- ------------------------------------------------------------------------------

-- Marks an order paid once Cashfree confirms it. Idempotent: the redirect
-- check and the webhook may both call it. Creates the visit OTP and records
-- the coupon use.
create or replace function public.mark_order_paid(p_order uuid, p_cf_payment_id text, p_method text)
returns public.orders language plpgsql security definer set search_path = public as $$
declare
  o orders;
begin
  select * into o from orders where id = p_order for update;
  if not found then raise exception 'Order not found.'; end if;
  if o.payment_status = 'paid' then return o; end if;
  perform _act('system', 'Paid via Cashfree' || coalesce(' · ' || nullif(p_method, ''), ''));
  update orders set
    payment_status = 'paid', paid_at = now(), status = 'paid',
    cf_payment_id = p_cf_payment_id, payment_method = coalesce(p_method, '')
  where id = o.id returning * into o;
  if o.type = 'visit' then
    insert into order_otps (order_id, otp)
    values (o.id, lpad((floor(random() * 9000) + 1000)::int::text, 4, '0'))
    on conflict (order_id) do nothing;
  end if;
  if o.coupon_id is not null and o.discount > 0 then
    -- Serialise redemptions of the same coupon (two payments racing for its
    -- last use). The customer has paid, so the use is always recorded.
    perform 1 from coupons where id = o.coupon_id for update;
    insert into coupon_redemptions (coupon_id, user_id, booking_ref, order_amount, discount_amount)
    values (o.coupon_id, o.customer_id, o.code, o.subtotal, o.discount);
  end if;
  return o;
end $$;

create or replace function public.mark_order_payment_failed(p_order uuid, p_reason text default '')
returns void language plpgsql security definer set search_path = public as $$
begin
  perform _act('system', coalesce(p_reason, ''));
  update orders set payment_status = 'failed', status = 'payment_failed'
  where id = p_order and payment_status = 'pending';
end $$;

-- ------------------------------------------------------------------------------
-- 8. GRANTS
-- ------------------------------------------------------------------------------
revoke all on function public.my_order_otp(uuid) from public, anon;
revoke all on function public.rate_order(uuid, smallint, text) from public, anon;
revoke all on function public.refresh_partner_rating(uuid) from public, anon, authenticated;
revoke all on function public.partner_trip_update(uuid, text) from public, anon;
revoke all on function public.update_partner_location(uuid, double precision, double precision, double precision, double precision) from public, anon;
revoke all on function public.start_visit(uuid, text) from public, anon;
revoke all on function public.save_visit_report(uuid, jsonb) from public, anon;
revoke all on function public.complete_visit(uuid, jsonb, text) from public, anon;
revoke all on function public.complete_visit(uuid, jsonb, text, text) from public, anon;
revoke all on function public.admin_assign_partner(uuid, uuid, text) from public, anon;
revoke all on function public.admin_set_order_status(uuid, text, text) from public, anon;
revoke all on function public.mark_order_paid(uuid, text, text) from public, anon, authenticated;
revoke all on function public.mark_order_payment_failed(uuid, text) from public, anon, authenticated;
revoke all on function public._act(text, text) from public, anon, authenticated;

grant execute on function public.my_order_otp(uuid) to authenticated;
grant execute on function public.rate_order(uuid, smallint, text) to authenticated;
grant execute on function public.partner_trip_update(uuid, text) to authenticated;
grant execute on function public.update_partner_location(uuid, double precision, double precision, double precision, double precision) to authenticated;
grant execute on function public.start_visit(uuid, text) to authenticated;
grant execute on function public.save_visit_report(uuid, jsonb) to authenticated;
grant execute on function public.complete_visit(uuid, jsonb, text) to authenticated;
grant execute on function public.complete_visit(uuid, jsonb, text, text) to authenticated;
grant execute on function public.admin_assign_partner(uuid, uuid, text) to authenticated;
grant execute on function public.admin_set_order_status(uuid, text, text) to authenticated;
grant execute on function public.mark_order_paid(uuid, text, text) to service_role;
grant execute on function public.mark_order_payment_failed(uuid, text) to service_role;

-- ------------------------------------------------------------------------------
-- 9. PRESCRIPTIONS — private bucket for medicine orders with Rx items.
--    Customers upload into their own folder (<user id>/…) at checkout and can
--    read their own files; admins (pharmacist desk) read all.
-- ------------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('prescriptions', 'prescriptions', false, 10485760,
        array['image/png', 'image/jpeg', 'image/webp', 'image/heic', 'image/heif', 'application/pdf'])
on conflict (id) do nothing;

drop policy if exists "Customers upload own prescriptions" on storage.objects;
create policy "Customers upload own prescriptions"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'prescriptions' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Customers read own prescriptions, admins all" on storage.objects;
create policy "Customers read own prescriptions, admins all"
  on storage.objects for select to authenticated
  using (bucket_id = 'prescriptions' and ((storage.foldername(name))[1] = auth.uid()::text or has_admin_section('orders')));

-- ------------------------------------------------------------------------------
-- REVIEWS ON PARTNER PROFILES — stars, text and month only. No customer name,
-- phone or booking details.
-- ------------------------------------------------------------------------------
drop view if exists public.partner_reviews_public;
create view public.partner_reviews_public as
  select o.partner_id, o.rating, o.review, date_trunc('month', o.completed_at) as reviewed_month
  from public.orders o
  join public.partners p on p.id = o.partner_id and p.status = 'approved' and p.is_active
       and public.can_see_partner(p.is_tester)
  where o.type = 'visit' and o.status = 'completed' and o.rating is not null
  union all
  select p.id, o.rating, o.review, date_trunc('month', o.completed_at)
  from public.orders o
  join public.partners p on p.kind = 'centre' and p.status = 'approved' and p.is_active
       and p.id::text = o.item->>'partnerId' and public.can_see_partner(p.is_tester)
  where o.type = 'centre' and o.status = 'completed' and o.rating is not null;
grant select on public.partner_reviews_public to anon, authenticated;

-- ------------------------------------------------------------------------------
-- CONTACT PRIVACY — customers and partners never see each other's phone. The
-- payments function no longer stores orders.contact_phone (admins read the
-- customer's phone from profiles); clear what older bookings stored.
-- ------------------------------------------------------------------------------
update public.orders set contact_phone = '' where contact_phone <> '';
