-- ==============================================================================
-- ALLCURO — FEATURES: saved addresses, partner earnings & payouts, SOS alerts,
-- notifications, care-centre rooms / staff / equipment
--
-- Run after orders.sql (order: schema → services → marketplace → coupons →
-- orders → features). Safe to re-run.
--
--   customer_addresses   A customer's saved care addresses (app + web).
--   partner_earnings     One row per completed visit / centre stay: what the
--                        partner earns after ALLCURO's commission. Created
--                        automatically when an order completes.
--   partner_payouts      A bank transfer to a partner covering pending
--                        earnings. Created and settled by the admin.
--   sos_alerts           Emergency raised by a customer or partner during a
--                        visit; the admin acknowledges and resolves it.
--   notifications        In-app inbox per account; written by triggers on
--                        orders, partner approval, payouts and SOS.
--   centre_rooms,        A care centre's rooms & beds, care staff and rental
--   centre_staff,        equipment. Bed totals on partners update themselves.
--   centre_equipment
--
-- Commission: site_settings 'payouts' → { "commissionPercent": 20 } for
-- everyone, or partners.commission_percent for one partner (admin-only).
-- ==============================================================================

do $$
begin
  if to_regclass('public.orders') is null then raise exception 'Run supabase/orders.sql first.'; end if;
end $$;

-- ------------------------------------------------------------------------------
-- 1. CUSTOMER SAVED ADDRESSES
-- ------------------------------------------------------------------------------
create table if not exists public.customer_addresses (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    tag text not null default 'home' check (tag in ('home', 'work', 'parents', 'other')),
    title text not null default 'Home',          -- 'Home', "Parents' Home", …
    house_no text not null default '',
    address_line text not null,                   -- street / building
    landmark text not null default '',
    locality text not null default '',
    city text not null default '',
    pincode text not null default '',
    lat double precision check (lat is null or lat between -90 and 90),
    lng double precision check (lng is null or lng between -180 and 180),
    is_default boolean not null default false,    -- the address bookings start with
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

create index if not exists customer_addresses_user_idx on public.customer_addresses (user_id, created_at);
create unique index if not exists customer_addresses_one_default
  on public.customer_addresses (user_id) where is_default;

-- One default per customer: making one default clears the others.
create or replace function public.customer_addresses_touch()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := timezone('utc'::text, now());
  if new.is_default then
    update customer_addresses set is_default = false
    where user_id = new.user_id and id <> new.id and is_default;
  end if;
  return new;
end $$;

drop trigger if exists customer_addresses_touch on public.customer_addresses;
create trigger customer_addresses_touch before insert or update on public.customer_addresses
  for each row execute procedure public.customer_addresses_touch();

alter table public.customer_addresses enable row level security;
drop policy if exists "Customers manage own addresses" on public.customer_addresses;
create policy "Customers manage own addresses"
  on public.customer_addresses for all to authenticated
  using (user_id = auth.uid() or has_admin_section('orders'))
  with check (user_id = auth.uid() or has_admin_section('orders'));
revoke all on public.customer_addresses from anon;
grant select, insert, update, delete on public.customer_addresses to authenticated;

-- ------------------------------------------------------------------------------
-- 2. PARTNER EARNINGS & PAYOUTS
-- ------------------------------------------------------------------------------
alter table public.partners add column if not exists commission_percent numeric(5, 2)
  check (commission_percent is null or commission_percent between 0 and 100);

insert into public.site_settings (key, value)
values ('payouts', '{"commissionPercent": 20}')
on conflict (key) do nothing;

create table if not exists public.partner_payouts (
    id uuid primary key default gen_random_uuid(),
    partner_id uuid not null references public.partners(id) on delete cascade,
    amount numeric(10, 2) not null check (amount >= 0),
    earnings_count integer not null default 0,
    period_start timestamp with time zone,
    period_end timestamp with time zone,
    method text not null default 'bank_transfer',
    reference text not null default '',          -- bank UTR / transfer id
    status text not null default 'processing' check (status in ('processing', 'paid', 'failed')),
    note text not null default '',
    created_by uuid references auth.users(id),
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    paid_at timestamp with time zone
);

create table if not exists public.partner_earnings (
    id uuid primary key default gen_random_uuid(),
    partner_id uuid not null references public.partners(id) on delete cascade,
    order_id uuid not null unique references public.orders(id) on delete cascade,
    order_code text not null default '',
    title text not null default '',
    gross numeric(10, 2) not null,                -- service value of the order (before ALLCURO fee & GST)
    commission_percent numeric(5, 2) not null,
    commission numeric(10, 2) not null,
    amount numeric(10, 2) not null,               -- what the partner receives
    status text not null default 'pending' check (status in ('pending', 'processing', 'paid', 'on_hold')),
    payout_id uuid references public.partner_payouts(id) on delete set null,
    earned_at timestamp with time zone default timezone('utc'::text, now()) not null
);

create index if not exists partner_earnings_partner_idx on public.partner_earnings (partner_id, earned_at desc);
create index if not exists partner_payouts_partner_idx on public.partner_payouts (partner_id, created_at desc);

-- Commission for a partner: their own rate, else the site-wide one, else 20%.
create or replace function public.commission_for(p_partner uuid)
returns numeric language sql stable security definer set search_path = public as $$
  select coalesce(
    (select commission_percent from partners where id = p_partner),
    (select (value->>'commissionPercent')::numeric from site_settings where key = 'payouts'),
    20);
$$;
-- Internal (earnings trigger). Not callable from the apps: it would show any
-- partner's commission to any signed-in user.
revoke all on function public.commission_for(uuid) from public, anon, authenticated;

-- A completed visit (assigned partner) or centre stay (the booked centre)
-- earns the partner its service value minus commission. Once per order.
create or replace function public.orders_record_earning()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  pid uuid;
  pct numeric;
  gross numeric;
begin
  if new.status <> 'completed' or old.status = 'completed' or new.payment_status <> 'paid' then
    return new;
  end if;
  -- Test bookings (orders.is_test) never earn: nothing to pay out.
  if new.is_test then return new; end if;
  pid := case
    when new.type = 'visit' then new.partner_id
    when new.type = 'centre' then nullif(new.item->>'partnerId', '')::uuid
  end;
  if pid is null then return new; end if;
  pct := commission_for(pid);
  gross := greatest(0, new.subtotal);
  insert into partner_earnings (partner_id, order_id, order_code, title, gross, commission_percent, commission, amount)
  values (pid, new.id, new.code, new.title, gross, pct, round(gross * pct / 100, 2), gross - round(gross * pct / 100, 2))
  on conflict (order_id) do nothing;
  return new;
end $$;

drop trigger if exists orders_record_earning on public.orders;
create trigger orders_record_earning after update of status on public.orders
  for each row execute procedure public.orders_record_earning();

-- Admin: bundle a partner's pending earnings into one payout (status processing).
create or replace function public.admin_create_payout(p_partner uuid, p_reference text default '', p_note text default '')
returns public.partner_payouts language plpgsql security definer set search_path = public as $$
declare
  po partner_payouts;
  total numeric;
  n integer;
  first_at timestamptz;
  last_at timestamptz;
begin
  if not has_admin_section('payouts') then raise exception 'Admins only.'; end if;
  select coalesce(sum(amount), 0), count(*), min(earned_at), max(earned_at)
    into total, n, first_at, last_at
  from partner_earnings where partner_id = p_partner and status = 'pending';
  if n = 0 then raise exception 'This partner has no pending earnings.'; end if;
  insert into partner_payouts (partner_id, amount, earnings_count, period_start, period_end, reference, note, created_by)
  values (p_partner, total, n, first_at, last_at, coalesce(p_reference, ''), coalesce(p_note, ''), auth.uid())
  returning * into po;
  update partner_earnings set status = 'processing', payout_id = po.id
  where partner_id = p_partner and status = 'pending';
  return po;
end $$;

-- Admin: the transfer went through (paid) or bounced (failed → earnings pending again).
create or replace function public.admin_settle_payout(p_payout uuid, p_status text, p_reference text default null)
returns public.partner_payouts language plpgsql security definer set search_path = public as $$
declare
  po partner_payouts;
begin
  if not has_admin_section('payouts') then raise exception 'Admins only.'; end if;
  if p_status not in ('paid', 'failed') then raise exception 'Status must be paid or failed.'; end if;
  update partner_payouts set
    status = p_status,
    reference = coalesce(nullif(p_reference, ''), reference),
    paid_at = case when p_status = 'paid' then now() else null end
  where id = p_payout and status = 'processing'
  returning * into po;
  if not found then raise exception 'Only a processing payout can be settled.'; end if;
  if p_status = 'paid' then
    update partner_earnings set status = 'paid' where payout_id = po.id;
  else
    update partner_earnings set status = 'pending', payout_id = null where payout_id = po.id;
  end if;
  return po;
end $$;

alter table public.partner_earnings enable row level security;
alter table public.partner_payouts enable row level security;

drop policy if exists "Earnings: own partner rows, admin all" on public.partner_earnings;
create policy "Earnings: own partner rows, admin all"
  on public.partner_earnings for select to authenticated
  using (has_admin_section('payouts', 'analytics') or partner_id in (select my_partner_ids()));
drop policy if exists "Earnings: admin edits" on public.partner_earnings;
create policy "Earnings: admin edits"
  on public.partner_earnings for update to authenticated using (has_admin_section('payouts')) with check (has_admin_section('payouts'));

drop policy if exists "Payouts: own partner rows, admin all" on public.partner_payouts;
create policy "Payouts: own partner rows, admin all"
  on public.partner_payouts for select to authenticated
  using (has_admin_section('payouts') or partner_id in (select my_partner_ids()));
drop policy if exists "Payouts: admin edits" on public.partner_payouts;
create policy "Payouts: admin edits"
  on public.partner_payouts for update to authenticated using (has_admin_section('payouts')) with check (has_admin_section('payouts'));

revoke all on public.partner_earnings, public.partner_payouts from anon;
grant select, update on public.partner_earnings, public.partner_payouts to authenticated;

-- The partner guard (marketplace.sql) keeps commission_percent admin-only.
create or replace function public.partners_commission_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not has_admin_section('verification', 'payouts') and auth.uid() is not null
     and coalesce(current_setting('allcuro.system', true), '') <> 'on' then
    new.commission_percent := case when tg_op = 'INSERT' then null else old.commission_percent end;
  end if;
  return new;
end $$;
drop trigger if exists partners_commission_guard on public.partners;
create trigger partners_commission_guard before insert or update on public.partners
  for each row execute procedure public.partners_commission_guard();

-- ------------------------------------------------------------------------------
-- 3. NOTIFICATIONS
-- ------------------------------------------------------------------------------
create table if not exists public.notifications (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    audience text not null default 'customer' check (audience in ('customer', 'partner', 'admin')),
    kind text not null default 'general'
      check (kind in ('order', 'visit', 'payment', 'account', 'sos', 'payout', 'general')),
    title text not null,
    body text not null default '',
    order_id uuid references public.orders(id) on delete cascade,
    link text not null default '',               -- in-app path, e.g. '/bookings/<id>'
    event text not null default '',              -- what happened, e.g. 'booking_paid' (email settings: supabase/email.sql)
    read_at timestamp with time zone,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null
);
alter table public.notifications add column if not exists event text not null default '';

create index if not exists notifications_user_idx on public.notifications (user_id, created_at desc);
create index if not exists notifications_unread_idx on public.notifications (user_id) where read_at is null;

-- p_event names what happened ('booking_paid', 'payout_paid', …); the admin
-- picks which events also go out by email (supabase/email.sql).
drop function if exists public.notify(uuid, text, text, text, text, uuid, text);
create or replace function public.notify(
  p_user uuid, p_audience text, p_kind text, p_title text, p_body text default '',
  p_order uuid default null, p_link text default '', p_event text default '')
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_user is null then return; end if;
  insert into notifications (user_id, audience, kind, title, body, order_id, link, event)
  values (p_user, p_audience, p_kind, p_title, coalesce(p_body, ''), p_order, coalesce(p_link, ''), coalesce(p_event, ''));
end $$;
revoke all on function public.notify(uuid, text, text, text, text, uuid, text, text) from public, anon, authenticated;

-- Marks the signed-in user's notifications read (all, or just these ids).
create or replace function public.mark_notifications_read(p_ids uuid[] default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  n integer;
begin
  update notifications set read_at = now()
  where user_id = auth.uid() and read_at is null and (p_ids is null or id = any (p_ids));
  get diagnostics n = row_count;
  return n;
end $$;

alter table public.notifications enable row level security;
drop policy if exists "Notifications: own" on public.notifications;
create policy "Notifications: own"
  on public.notifications for select to authenticated using (user_id = auth.uid());
revoke all on public.notifications from anon;
grant select on public.notifications to authenticated;

-- Order status → the customer's and the partner's inbox.
create or replace function public.orders_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  who text := case new.visit_kind when 'doctor' then 'doctor' when 'physiotherapist' then 'physiotherapist' else 'nurse' end;
  partner_user uuid;
  old_partner_user uuid;
  partner_name text;
  link text := '/bookings/' || new.id;
begin
  if tg_op = 'UPDATE' and new.status is not distinct from old.status
     and new.partner_id is not distinct from old.partner_id then
    return new;
  end if;
  select user_id, display_name into partner_user, partner_name from partners where id = new.partner_id;

  -- Customer
  case new.status
    when 'paid' then
      perform notify(new.customer_id, 'customer', 'payment', 'Booking confirmed · ' || new.code,
        case when new.type = 'visit' then 'Payment received. We are assigning your ' || who || '.'
             else 'Payment received. ' || new.title end, new.id, link, p_event => 'booking_paid');
    when 'assigned' then
      perform notify(new.customer_id, 'customer', 'visit', coalesce(partner_name, 'Your ' || who) || ' is assigned',
        new.title || ' · keep your OTP ready for when they arrive.', new.id, link, p_event => 'partner_assigned');
    when 'en_route' then
      perform notify(new.customer_id, 'customer', 'visit', coalesce(partner_name, 'Your ' || who) || ' is on the way',
        'Track them live on the map.', new.id, link, p_event => 'partner_on_the_way');
    when 'arrived' then
      perform notify(new.customer_id, 'customer', 'visit', coalesce(partner_name, 'Your ' || who) || ' has arrived',
        'Share your 4-digit OTP to start the visit.', new.id, link, p_event => 'partner_arrived');
    when 'in_progress' then
      perform notify(new.customer_id, 'customer', 'visit',
        case when new.type = 'visit' then 'Visit started' else 'Order in progress' end, new.title, new.id, link, p_event => 'visit_started');
    when 'confirmed' then
      perform notify(new.customer_id, 'customer', 'order', 'Order confirmed · ' || new.code, new.title, new.id, link, p_event => 'order_confirmed');
    when 'completed' then
      -- Visits have their own event: that email carries the report + bill PDFs.
      if new.type = 'visit' then
        perform notify(new.customer_id, 'customer', 'order',
          case when new.report is not null then 'Visit completed — view the report' else 'Visit completed' end,
          'Tell us how it went: rate your booking.', new.id, link, p_event => 'visit_completed');
        if new.report is not null then
          perform notify(partner_user, 'partner', 'visit', 'Visit completed · ' || new.code,
            'The visit report is saved. You can open it any time from this visit.', new.id,
            '/nurse/visits/' || new.id, p_event => 'visit_completed_partner');
        end if;
      else
        perform notify(new.customer_id, 'customer', 'order', 'Order completed',
          'Tell us how it went: rate your booking.', new.id, link, p_event => 'booking_completed');
      end if;
    when 'cancelled' then
      perform notify(new.customer_id, 'customer', 'order', 'Booking cancelled · ' || new.code,
        coalesce(nullif(new.cancel_reason, ''), 'Our care desk will contact you about the refund.'), new.id, link, p_event => 'booking_cancelled');
    else null;
  end case;

  -- Partner: newly assigned / taken off / cancelled.
  if tg_op = 'UPDATE' and new.partner_id is distinct from old.partner_id then
    if new.partner_id is not null then
      perform notify(partner_user, 'partner', 'visit', 'New visit assigned · ' || new.code,
        new.title || coalesce(' · ' || nullif(new.slot, ''), ''), new.id, '/nurse/visits/' || new.id, p_event => 'visit_assigned');
    end if;
    if old.partner_id is not null then
      select user_id into old_partner_user from partners where id = old.partner_id;
      perform notify(old_partner_user, 'partner', 'visit', 'Visit reassigned · ' || new.code,
        'ALLCURO moved this visit to another partner.', null, '', p_event => 'visit_reassigned');
    end if;
  elsif new.status = 'cancelled' and new.partner_id is not null then
    perform notify(partner_user, 'partner', 'visit', 'Visit cancelled · ' || new.code,
      coalesce(nullif(new.cancel_reason, ''), new.title), new.id, '/nurse/visits/' || new.id, p_event => 'visit_cancelled');
  end if;
  return new;
end $$;

drop trigger if exists orders_notify on public.orders;
create trigger orders_notify after update of status, partner_id on public.orders
  for each row execute procedure public.orders_notify();

-- Partner approval → the partner's inbox.
create or replace function public.partners_notify()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  -- Admin's on/off switch, while the partner stays approved.
  if new.is_active is distinct from old.is_active and new.status = 'approved' and new.status is not distinct from old.status then
    if new.is_active then
      perform notify(new.user_id, 'partner', 'account', 'Your profile is active again',
        'Families can find and book you on ALLCURO again.', null, '', p_event => 'profile_reactivated');
    else
      perform notify(new.user_id, 'partner', 'account', 'Your profile was turned off by ALLCURO',
        coalesce(nullif(new.admin_note, ''), 'You won''t get new bookings for now. Contact the ALLCURO care desk.'), null, '', p_event => 'profile_turned_off');
    end if;
    return new;
  end if;
  if new.status is not distinct from old.status then return new; end if;
  case new.status
    when 'approved' then
      perform notify(new.user_id, 'partner', 'account', 'You are verified and live on ALLCURO',
        'Your profile is visible to families. Code ' || coalesce(new.allcuro_code, '') || '.', null, '', p_event => 'partner_approved');
    when 'rejected' then
      perform notify(new.user_id, 'partner', 'account', 'Changes requested on your profile',
        coalesce(nullif(new.admin_note, ''), 'Open your profile to see what to fix.'), null, '', p_event => 'partner_changes_requested');
    when 'site_visit_scheduled' then
      perform notify(new.user_id, 'partner', 'account', 'Site visit scheduled',
        'ALLCURO will visit your centre' || coalesce(' on ' || to_char(new.site_visit_at at time zone 'Asia/Kolkata', 'DD Mon, HH12:MI AM'), '') || '.', null, '', p_event => 'site_visit_scheduled');
    when 'suspended' then
      perform notify(new.user_id, 'partner', 'account', 'Your profile is paused',
        coalesce(nullif(new.admin_note, ''), 'Contact the ALLCURO care desk.'), null, '', p_event => 'partner_suspended');
    else null;
  end case;
  return new;
end $$;

drop trigger if exists partners_notify on public.partners;
create trigger partners_notify after update of status, is_active on public.partners
  for each row execute procedure public.partners_notify();

-- PROFILE UPDATED ---------------------------------------------------------------
-- Tells people their details changed (inbox + the profile_updated /
-- partner_profile_updated emails). One notification per 10 minutes and title,
-- so a run of quick edits doesn't send several.
create or replace function public.notify_profile_change(
  p_user uuid, p_audience text, p_title text, p_body text, p_event text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from notifications where user_id = p_user and event = p_event and title = p_title
             and created_at > now() - interval '10 minutes') then
    return;
  end if;
  perform notify(p_user, p_audience, 'account', p_title, p_body, null,
    case when p_audience = 'customer' then '/profile' else '' end, p_event => p_event);
end $$;
revoke all on function public.notify_profile_change(uuid, text, text, text, text) from public, anon, authenticated;

-- Customer edits their own details (not first-time setup, not server jobs).
create or replace function public.profiles_notify_update()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  changed text[] := '{}';
begin
  if auth.uid() is distinct from new.id or coalesce(old.full_name, '') in ('', 'Member')
     or new.role = 'admin' or exists (select 1 from admin_staff where user_id = new.id) then
    return new;
  end if;
  if new.full_name is distinct from old.full_name then changed := changed || 'name'::text; end if;
  if coalesce(new.email, '') <> coalesce(old.email, '') then changed := changed || 'email'::text; end if;
  if coalesce(new.city, '') <> coalesce(old.city, '') then changed := changed || 'care location'::text; end if;
  if coalesce(new.emergency_contact, '') <> coalesce(old.emergency_contact, '') then
    changed := changed || 'emergency contact'::text;
  end if;
  if array_length(changed, 1) is null then return new; end if;
  perform notify_profile_change(new.id, 'customer', 'Your profile was updated',
    'Changed: ' || array_to_string(changed, ', ') || '. If this wasn''t you, contact the ALLCURO care desk.',
    'profile_updated');
  return new;
end $$;
revoke all on function public.profiles_notify_update() from public, anon, authenticated;
drop trigger if exists profiles_notify_update on public.profiles;
create trigger profiles_notify_update after update of full_name, email, city, emergency_contact on public.profiles
  for each row execute procedure public.profiles_notify_update();

-- Approved partner's public profile or bank details changed, by them or by an
-- ALLCURO admin. Duty switch, beds, prices and ratings don't count.
create or replace function public.partners_notify_update()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  who text := case when auth.uid() = new.user_id then 'You' else 'ALLCURO' end;
  -- [the columns families see, plus the partner's own contact email]
  cols text[] := array['display_name', 'photo_url', 'headline', 'bio', 'city', 'locality', 'languages', 'skills',
    'highlights', 'qualification', 'specialisations', 'experience_years', 'employment_type', 'centre_type',
    'staff_ratio', 'services_included', 'room_types', 'photos', 'food_menu', 'licence_no', 'email'];
begin
  if auth.uid() is null or coalesce(current_setting('allcuro.system', true), '') = 'on'
     or old.status <> 'approved' or new.status <> 'approved' then
    return new;
  end if;
  if exists (select 1 from unnest(cols) c where to_jsonb(new)->c is distinct from to_jsonb(old)->c) then
    perform notify_profile_change(new.user_id, 'partner', 'Your public profile was updated',
      who || ' updated your public profile. If something looks wrong, contact the ALLCURO care desk.',
      'partner_profile_updated');
  end if;
  if new.bank is distinct from old.bank then
    perform notify_profile_change(new.user_id, 'partner', 'Your bank details were updated',
      who || ' changed the bank details used for your payouts. If this wasn''t expected, contact the ALLCURO care desk right away.',
      'partner_profile_updated');
  end if;
  return new;
end $$;
revoke all on function public.partners_notify_update() from public, anon, authenticated;
drop trigger if exists partners_notify_update on public.partners;
create trigger partners_notify_update after update on public.partners
  for each row execute procedure public.partners_notify_update();

-- Payout paid → the partner's inbox.
create or replace function public.payouts_notify()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'paid' and old.status is distinct from 'paid' then
    perform notify((select user_id from partners where id = new.partner_id), 'partner', 'payout',
      '₹' || trim(to_char(new.amount, 'FM99,99,99,990.00')) || ' paid to your bank',
      new.earnings_count || ' visit' || case when new.earnings_count = 1 then '' else 's' end
        || coalesce(' · Ref ' || nullif(new.reference, ''), ''), null, '', p_event => 'payout_paid');
  end if;
  return new;
end $$;

drop trigger if exists payouts_notify on public.partner_payouts;
create trigger payouts_notify after update of status on public.partner_payouts
  for each row execute procedure public.payouts_notify();

-- ------------------------------------------------------------------------------
-- 4. SOS ALERTS
-- ------------------------------------------------------------------------------
create table if not exists public.sos_alerts (
    id uuid primary key default gen_random_uuid(),
    order_id uuid references public.orders(id) on delete set null,
    raised_by uuid not null references auth.users(id) on delete cascade,
    raised_as text not null check (raised_as in ('customer', 'partner')),
    partner_id uuid references public.partners(id) on delete set null,
    lat double precision,
    lng double precision,
    note text not null default '',
    status text not null default 'open' check (status in ('open', 'acknowledged', 'resolved')),
    acknowledged_by uuid references auth.users(id),
    acknowledged_at timestamp with time zone,
    resolved_by uuid references auth.users(id),
    resolved_at timestamp with time zone,
    resolution_note text not null default '',
    created_at timestamp with time zone default timezone('utc'::text, now()) not null
);

create index if not exists sos_alerts_status_idx on public.sos_alerts (status, created_at desc);

-- Raise an SOS. With an order: its customer or its assigned partner. Without
-- one: any partner (e.g. on the way, before a visit is open).
create or replace function public.raise_sos(
  p_order uuid default null, p_lat double precision default null,
  p_lng double precision default null, p_note text default '')
returns public.sos_alerts language plpgsql security definer set search_path = public as $$
declare
  o orders;
  me uuid := auth.uid();
  my_partner uuid;
  as_who text;
  a sos_alerts;
  adm record;
begin
  if me is null then raise exception 'Please sign in.'; end if;
  if p_order is not null then
    select * into o from orders where id = p_order;
    if not found then raise exception 'Booking not found.'; end if;
    if o.customer_id = me then
      as_who := 'customer';
    elsif o.partner_id in (select my_partner_ids()) then
      as_who := 'partner';
      my_partner := o.partner_id;
    else
      raise exception 'This booking isn’t yours.';
    end if;
  else
    select id into my_partner from partners where user_id = me order by updated_at desc limit 1;
    if my_partner is null then raise exception 'Only partners can raise an SOS without a booking.'; end if;
    as_who := 'partner';
  end if;
  insert into sos_alerts (order_id, raised_by, raised_as, partner_id, lat, lng, note)
  values (p_order, me, as_who, coalesce(my_partner, o.partner_id),
          case when p_lat between -90 and 90 then p_lat end,
          case when p_lng between -180 and 180 then p_lng end,
          left(coalesce(p_note, ''), 1000))
  returning * into a;
  -- Every admin gets it in their inbox too (the panel also listens live).
  for adm in select id from admin_recipients('live_ops') as id loop
    perform notify(adm.id, 'admin', 'sos', 'SOS from a ' || as_who || coalesce(' · ' || o.code, ''),
      coalesce(nullif(a.note, ''), 'Call them now.'), p_order, '', p_event => 'sos_raised');
  end loop;
  return a;
end $$;

-- Admin: acknowledge / resolve.
create or replace function public.admin_update_sos(p_alert uuid, p_status text, p_note text default '')
returns public.sos_alerts language plpgsql security definer set search_path = public as $$
declare
  a sos_alerts;
begin
  if not has_admin_section('live_ops') then raise exception 'Admins only.'; end if;
  if p_status not in ('acknowledged', 'resolved') then raise exception 'Status must be acknowledged or resolved.'; end if;
  select * into a from sos_alerts where id = p_alert for update;
  if not found then raise exception 'Alert not found.'; end if;
  -- Resolved is final; acknowledging twice changes nothing.
  if a.status = 'resolved' or a.status = p_status then return a; end if;
  update sos_alerts set
    status = p_status,
    acknowledged_by = coalesce(acknowledged_by, auth.uid()),
    acknowledged_at = coalesce(acknowledged_at, now()),
    resolved_by = case when p_status = 'resolved' then auth.uid() else resolved_by end,
    resolved_at = case when p_status = 'resolved' then now() else resolved_at end,
    resolution_note = case when p_status = 'resolved' then coalesce(p_note, '') else resolution_note end
  where id = p_alert
  returning * into a;
  if not found then raise exception 'Alert not found.'; end if;
  perform notify(a.raised_by, a.raised_as, 'sos',
    case when p_status = 'resolved' then 'Your SOS is resolved' else 'ALLCURO is on it' end,
    case when p_status = 'resolved' then coalesce(nullif(p_note, ''), 'Reach the care desk any time if you need more help.')
         else 'Our emergency desk has your alert and is calling you.' end, a.order_id, '', p_event => 'sos_update');
  return a;
end $$;

alter table public.sos_alerts enable row level security;
drop policy if exists "SOS: own alerts, admin all" on public.sos_alerts;
create policy "SOS: own alerts, admin all"
  on public.sos_alerts for select to authenticated using (raised_by = auth.uid() or has_admin_section('live_ops'));
revoke all on public.sos_alerts from anon;
grant select on public.sos_alerts to authenticated;

-- ------------------------------------------------------------------------------
-- 5. CARE CENTRE ROOMS, STAFF, EQUIPMENT
-- ------------------------------------------------------------------------------
create table if not exists public.centre_rooms (
    id uuid primary key default gen_random_uuid(),
    partner_id uuid not null references public.partners(id) on delete cascade,
    ward text not null default '',
    room_number text not null default '',
    rate_per_day numeric(10, 2) not null default 0,   -- the centre's own rate (admin sets the customer price)
    amenities text[] not null default '{}',
    beds jsonb not null default '[]'::jsonb,           -- [{ id, label, occupied }]
    sort_order integer not null default 0,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null,
    check (jsonb_typeof(beds) = 'array')
);

create table if not exists public.centre_staff (
    id uuid primary key default gen_random_uuid(),
    partner_id uuid not null references public.partners(id) on delete cascade,
    name text not null,
    role_type text not null default 'careAttendant'
      check (role_type in ('gnmNurse', 'anmNurse', 'bscNursing', 'criticalCareNurse', 'careAttendant', 'physiotherapist')),
    qualification text not null default '',
    experience_years integer not null default 0 check (experience_years >= 0),
    ratio text not null default '',                    -- staff : patients, e.g. '1:4'
    shift_rate numeric(10, 2) not null default 0,
    is_certified boolean not null default false,
    certificate_expiring boolean not null default false,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

create table if not exists public.centre_equipment (
    id uuid primary key default gen_random_uuid(),
    partner_id uuid not null references public.partners(id) on delete cascade,
    title text not null,
    category text not null default 'mobility'
      check (category in ('respiratory', 'mobility', 'hospitalBeds', 'icuMonitoring', 'physiotherapy')),
    condition text not null default 'brandNew'
      check (condition in ('brandNew', 'refurbishedGradeA', 'refurbishedGradeB')),
    daily_rate numeric(10, 2) not null default 0,
    monthly_rate numeric(10, 2) not null default 0,
    deposit_amount numeric(10, 2) not null default 0,
    stock_quantity integer not null default 1 check (stock_quantity >= 0),
    specifications text not null default '',
    is_available boolean not null default true,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

create index if not exists centre_rooms_partner_idx on public.centre_rooms (partner_id, sort_order);
create index if not exists centre_staff_partner_idx on public.centre_staff (partner_id);
create index if not exists centre_equipment_partner_idx on public.centre_equipment (partner_id);

drop trigger if exists centre_rooms_touch on public.centre_rooms;
create trigger centre_rooms_touch before update on public.centre_rooms
  for each row execute procedure public.touch_updated_at();
drop trigger if exists centre_staff_touch on public.centre_staff;
create trigger centre_staff_touch before update on public.centre_staff
  for each row execute procedure public.touch_updated_at();
drop trigger if exists centre_equipment_touch on public.centre_equipment;
create trigger centre_equipment_touch before update on public.centre_equipment
  for each row execute procedure public.touch_updated_at();

-- partners.total_beds / beds_available follow the rooms (shown to customers).
create or replace function public.centre_refresh_beds(p_partner uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  total integer;
  free integer;
  was text := coalesce(current_setting('allcuro.system', true), '');
begin
  select coalesce(sum(jsonb_array_length(beds)), 0),
         coalesce(sum((select count(*) from jsonb_array_elements(beds) b where coalesce((b->>'occupied')::boolean, false) = false)), 0)
    into total, free
  from centre_rooms where partner_id = p_partner;
  perform set_config('allcuro.system', 'on', true);
  update partners set total_beds = total, beds_available = free where id = p_partner;
  perform set_config('allcuro.system', was, true);
end $$;
revoke all on function public.centre_refresh_beds(uuid) from public, anon, authenticated;

create or replace function public.centre_rooms_changed()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform centre_refresh_beds(coalesce(new.partner_id, old.partner_id));
  if tg_op = 'UPDATE' and new.partner_id is distinct from old.partner_id then
    perform centre_refresh_beds(old.partner_id);
  end if;
  return null;
end $$;

drop trigger if exists centre_rooms_changed on public.centre_rooms;
create trigger centre_rooms_changed after insert or update or delete on public.centre_rooms
  for each row execute procedure public.centre_rooms_changed();

-- Owner (the centre's own partner rows) manages; admins see and edit all.
do $$
declare
  t text;
begin
  foreach t in array array['centre_rooms', 'centre_staff', 'centre_equipment'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists "Centre owner manages, admin all" on public.%I', t);
    execute format($p$create policy "Centre owner manages, admin all" on public.%I for all to authenticated
      using (has_admin_section('centres_beds', 'verification') or partner_id in (select my_partner_ids()))
      with check (has_admin_section('centres_beds', 'verification') or partner_id in (select my_partner_ids()))$p$, t);
    execute format('revoke all on public.%I from anon', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
end $$;

-- Rooms / staff / equipment saved by the web portal in partners.details before
-- these tables existed: copied in once (only for centres with no rows yet).
do $$
declare
  p record;
  r jsonb;
  i integer;
begin
  for p in select id, details from partners where role = 'centre' loop
    if jsonb_typeof(p.details->'rooms') = 'array' and not exists (select 1 from centre_rooms where partner_id = p.id) then
      i := 0;
      for r in select * from jsonb_array_elements(p.details->'rooms') loop
        insert into centre_rooms (partner_id, ward, room_number, rate_per_day, amenities, beds, sort_order)
        values (p.id, coalesce(r->>'ward', ''), coalesce(r->>'roomNumber', ''),
                coalesce((r->>'rate')::numeric, (r->>'ratePerDay')::numeric, 0),
                coalesce(array(select jsonb_array_elements_text(r->'amenities')), '{}'),
                case when jsonb_typeof(r->'beds') = 'array' then r->'beds' else '[]'::jsonb end, i);
        i := i + 1;
      end loop;
    end if;
    if jsonb_typeof(p.details->'staff') = 'array' and not exists (select 1 from centre_staff where partner_id = p.id) then
      insert into centre_staff (partner_id, name, role_type, qualification, experience_years, ratio, shift_rate, is_certified, certificate_expiring)
      select p.id, coalesce(s->>'name', 'Staff'),
             case when s->>'roleType' in ('gnmNurse', 'anmNurse', 'bscNursing', 'criticalCareNurse', 'careAttendant', 'physiotherapist')
                  then s->>'roleType' else 'careAttendant' end,
             coalesce(s->>'qualification', ''), coalesce((s->>'experienceYears')::int, 0), coalesce(s->>'ratio', ''),
             coalesce((s->>'shiftRate')::numeric, 0), coalesce((s->>'isCertified')::boolean, false),
             coalesce((s->>'certificateExpiring')::boolean, false)
      from jsonb_array_elements(p.details->'staff') s;
    end if;
    if jsonb_typeof(p.details->'equipment') = 'array' and not exists (select 1 from centre_equipment where partner_id = p.id) then
      insert into centre_equipment (partner_id, title, category, condition, daily_rate, monthly_rate, deposit_amount, stock_quantity, specifications, is_available)
      select p.id, coalesce(e->>'title', 'Equipment'),
             case when e->>'category' in ('respiratory', 'mobility', 'hospitalBeds', 'icuMonitoring', 'physiotherapy') then e->>'category' else 'mobility' end,
             case when e->>'condition' in ('brandNew', 'refurbishedGradeA', 'refurbishedGradeB') then e->>'condition' else 'brandNew' end,
             coalesce((e->>'dailyRate')::numeric, 0), coalesce((e->>'monthlyRate')::numeric, 0),
             coalesce((e->>'depositAmount')::numeric, 0), coalesce((e->>'stockQuantity')::int, 1),
             coalesce(e->>'specifications', ''), coalesce((e->>'isAvailable')::boolean, true)
      from jsonb_array_elements(p.details->'equipment') e;
    end if;
  end loop;
end $$;

-- ------------------------------------------------------------------------------
-- 6. COUPONS FOR EVERY VISIT TYPE
-- ------------------------------------------------------------------------------
-- coupons.applies_to may now also hold 'doctor' and 'physiotherapist'; the
-- payments function checks a home visit against its own kind (nurse / doctor
-- / physiotherapist). Existing 'nurse' coupons keep applying to nurse visits.
alter table public.coupons drop constraint if exists coupons_applies_to_check;
alter table public.coupons add constraint coupons_applies_to_check
  check (applies_to <@ array['nurse', 'doctor', 'physiotherapist', 'centre', 'equipment', 'medicine']::text[]) not valid;

-- ------------------------------------------------------------------------------
-- 7. REALTIME + GRANTS
-- ------------------------------------------------------------------------------
do $$
declare
  t text;
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    foreach t in array array['notifications', 'sos_alerts', 'partner_earnings', 'partner_payouts'] loop
      begin
        execute format('alter publication supabase_realtime add table public.%I', t);
      exception when duplicate_object then null;
      end;
    end loop;
  end if;
end $$;

revoke all on function public.mark_notifications_read(uuid[]) from public, anon;
revoke all on function public.raise_sos(uuid, double precision, double precision, text) from public, anon;
revoke all on function public.admin_update_sos(uuid, text, text) from public, anon;
revoke all on function public.admin_create_payout(uuid, text, text) from public, anon;
revoke all on function public.admin_settle_payout(uuid, text, text) from public, anon;
grant execute on function public.mark_notifications_read(uuid[]) to authenticated;
grant execute on function public.raise_sos(uuid, double precision, double precision, text) to authenticated;
grant execute on function public.admin_update_sos(uuid, text, text) to authenticated;
grant execute on function public.admin_create_payout(uuid, text, text) to authenticated;
grant execute on function public.admin_settle_payout(uuid, text, text) to authenticated;
