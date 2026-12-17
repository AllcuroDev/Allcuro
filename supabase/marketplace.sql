-- ==============================================================================
-- ALLCURO — MARKETPLACE: partners, approval, admin pricing, and editable content
--
-- Run after schema.sql and services.sql. Safe to re-run.
--
--   partners            One profile per partner account and role (nurse,
--                       doctor/physio, centre…). Written by the partner from the
--                       partner portal/app; only an admin can approve it.
--   partner_offerings   What a partner offers (catalog services or shift/room
--                       rates). Partners pick services; ONLY admins set price
--                       and discount.
--   partners_public,    What customers see: approved partners only, without
--   partner_offerings_public  private fields (bank, Aadhaar, documents).
--   equipment           Rental catalog (extends the table from schema.sql).
--   medicines           Order Medicines catalog.
--   faqs, site_settings Website/app copy and contact details.
--
-- Prices and discounts on services, equipment, medicines and partners are
-- admin-only: triggers below reset them if anyone else tries to change them.
-- ==============================================================================

do $$
begin
  if to_regprocedure('public.is_admin()') is null or to_regclass('public.services') is null then
    raise exception 'Run supabase/schema.sql and supabase/services.sql first.';
  end if;
end $$;

-- ------------------------------------------------------------------------------
-- 0. Phone sign-in: keep profiles.phone in "+91…" form and let a user insert
--    their own profile row if the auth trigger missed it.
-- ------------------------------------------------------------------------------
drop policy if exists "Users can create own profile" on public.profiles;
create policy "Users can create own profile"
  on public.profiles for insert
  to authenticated
  with check (auth.uid() = id and role = 'customer');

-- SECURITY: the first sign-up trigger trusted `role` from the sign-up
-- metadata, which any client can set — so anyone could sign up as 'admin'.
-- New accounts are customers (or a partner role if they ask); the partner
-- sync below keeps it right; admins are only ever made by hand in the SQL
-- editor (see SUPABASE_BACKEND_GUIDE.md).
create or replace function public.handle_new_user()
returns trigger as $$
declare
  requested text := new.raw_user_meta_data->>'role';
begin
  insert into public.profiles (id, role, full_name, phone, email, avatar_url)
  values (
    new.id,
    case when requested in ('nurse', 'doctor', 'physiotherapist', 'centre') then requested else 'customer' end,
    coalesce(nullif(new.raw_user_meta_data->>'full_name', ''), 'Member'),
    nullif('+' || regexp_replace(coalesce(new.phone, ''), '\D', '', 'g'), '+'),
    new.email,
    new.raw_user_meta_data->>'avatar_url'
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer set search_path = public;

-- A user may edit their profile but never their own role or KYC status.
-- Allowed: admins, the database itself (SQL editor / service role — no user
-- JWT, so auth.uid() is null; this is how the first admin is created), and
-- the partner → profile sync below (allcuro.system).
create or replace function public.profiles_guard()
returns trigger as $$
begin
  if auth.uid() is not null and not public.is_admin()
     and coalesce(current_setting('allcuro.system', true), '') <> 'on' then
    new.role := old.role;
    new.kyc_status := old.kyc_status;
  end if;
  new.updated_at := timezone('utc'::text, now());
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists profiles_guard on public.profiles;
create trigger profiles_guard before update on public.profiles
  for each row execute procedure public.profiles_guard();

-- Tester / blocked / admin note (schema.sql) are set only by staff with the
-- Customers section (admin_update_customer), the database itself, or the
-- service role. A user can't give their own profile any of them.
create or replace function public.profiles_flags_guard()
returns trigger as $$
begin
  if auth.uid() is not null and not public.has_admin_section('customers')
     and coalesce(current_setting('allcuro.system', true), '') <> 'on' then
    if tg_op = 'INSERT' then
      new.is_tester := false;
      new.is_blocked := false;
      new.admin_note := '';
    else
      new.is_tester := old.is_tester;
      new.is_blocked := old.is_blocked;
      new.admin_note := old.admin_note;
    end if;
  end if;
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists profiles_flags_guard on public.profiles;
create trigger profiles_flags_guard before insert or update on public.profiles
  for each row execute procedure public.profiles_flags_guard();

drop policy if exists "Admins can update any profile" on public.profiles;
create policy "Admins can update any profile"
  on public.profiles for update
  to authenticated
  using (is_admin());

-- ------------------------------------------------------------------------------
-- 1. PARTNERS
-- ------------------------------------------------------------------------------
-- status lifecycle:
--   incomplete → onboarding → under_review → (site_visit_scheduled) → approved
--                                         ↘ rejected (partner fixes & resubmits)
--   approved → suspended (admin)
-- Partners can only move themselves up to under_review. Everything after that
-- is the admin's call.
create table if not exists public.partners (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references public.profiles(id) on delete cascade,
    role text not null check (role in ('nurse', 'clinician', 'centre')),
    -- What customers browse by: 'nurse', 'doctor', 'physiotherapist',
    -- 'caregiver', 'centre'.
    kind text not null default 'nurse'
      check (kind in ('nurse', 'doctor', 'physiotherapist', 'caregiver', 'centre')),
    slug text unique,                       -- URL segment, e.g. 'priya-sharma-3f2a'
    status text not null default 'incomplete'
      check (status in ('incomplete', 'onboarding', 'under_review', 'site_visit_scheduled',
                        'approved', 'rejected', 'suspended')),

    -- Public profile ------------------------------------------------------------
    display_name text not null default '',
    photo_url text,
    headline text not null default '',      -- e.g. 'B.Sc Nursing', 'Rehab & recovery'
    bio text not null default '',
    city text not null default '',
    locality text not null default '',
    languages text[] not null default '{}',
    skills text[] not null default '{}',    -- tags shown on cards and used for filters
    highlights text[] not null default '{}',
    qualification text not null default '',
    specialisations text[] not null default '{}',
    experience_years integer not null default 0,
    employment_type text not null default 'Full-time',
    is_available boolean not null default true,

    -- Centre-only public fields --------------------------------------------------
    centre_type text not null default '',
    year_established integer,
    staff_ratio text not null default '',
    total_beds integer not null default 0,
    beds_available integer not null default 0,
    services_included text[] not null default '{}',
    room_types text[] not null default '{}',
    photos text[] not null default '{}',
    food_menu text not null default '',
    licence_no text not null default '',
    public_phone text not null default '',

    -- Admin-only: price, discount, ratings, review notes -------------------------
    price_per_day numeric(10, 2),          -- centres: admin-set daily package
    price_per_month numeric(10, 2),
    discount_percent numeric(5, 2) not null default 0 check (discount_percent between 0 and 100),
    rating numeric(3, 2),
    review_count integer not null default 0,
    allcuro_code text unique,              -- 'AC-N-10428', issued on approval
    admin_note text not null default '',   -- shown to the partner when rejected
    is_active boolean not null default true, -- admin's on/off switch: off hides an approved partner
    site_visit_at timestamp with time zone,
    reviewed_by uuid references public.profiles(id),
    reviewed_at timestamp with time zone,

    -- Private: owner + admin only (never in partners_public) ---------------------
    phone text not null default '',
    email text not null default '',
    address text not null default '',
    registration_number text not null default '',
    council text not null default '',
    previous_employer text not null default '',
    identity jsonb not null default '{}'::jsonb, -- dob, gender, aadhaar last 4…
    bank jsonb,                                  -- holder, account, ifsc, upi…
    details jsonb not null default '{}'::jsonb,  -- other wizard answers

    submitted_at timestamp with time zone,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null,
    unique (user_id, role)
);

-- Columns added after the first release of this table (no-ops on a fresh run).
alter table public.partners add column if not exists is_active boolean not null default true;
-- Test partner (admin-only, supabase/customers.sql): shown only to tester
-- customers, gets only test bookings, and those never pay out.
alter table public.partners add column if not exists is_tester boolean not null default false;

create index if not exists partners_status_idx on public.partners (status, kind);

-- Guard: what a partner may change on their own row.
create or replace function public.partners_guard()
returns trigger as $$
declare
  prefix text;
begin
  -- Slug for the public URL, set once.
  if new.slug is null or new.slug = '' then
    new.slug := trim(both '-' from regexp_replace(lower(coalesce(nullif(new.display_name, ''), new.kind)), '[^a-z0-9]+', '-', 'g'))
                || '-' || substr(replace(new.id::text, '-', ''), 1, 4);
  end if;
  new.updated_at := timezone('utc'::text, now());

  -- Database jobs (ratings recomputed from orders) set allcuro.system; the SQL
  -- editor / service role has no user JWT (auth.uid() is null). Both are trusted.
  if coalesce(current_setting('allcuro.system', true), '') = 'on' or auth.uid() is null then
    return new;
  end if;

  if public.has_admin_section('verification') then
    if tg_op = 'UPDATE' and new.status is distinct from old.status then
      new.reviewed_by := auth.uid();
      new.reviewed_at := timezone('utc'::text, now());
    end if;
  else
    if tg_op = 'INSERT' then
      new.user_id := auth.uid();
      -- The database picks the id: a centre admission names its centre by id
      -- (orders.item->>'partnerId'), so a reused id must never be claimable.
      new.id := gen_random_uuid();
      new.slug := null;
      if new.status not in ('incomplete', 'onboarding', 'under_review') then
        new.status := 'incomplete';
      end if;
      new.price_per_day := null;
      new.price_per_month := null;
      new.discount_percent := 0;
      new.rating := null;
      new.review_count := 0;
      new.allcuro_code := null;
      new.admin_note := '';
      new.is_active := true;
      new.is_tester := false;
      new.site_visit_at := null;
      new.reviewed_by := null;
      new.reviewed_at := null;
      new.slug := trim(both '-' from regexp_replace(lower(coalesce(nullif(new.display_name, ''), new.kind)), '[^a-z0-9]+', '-', 'g'))
                  || '-' || substr(replace(new.id::text, '-', ''), 1, 4);
    else
      new.user_id := old.user_id;
      new.role := old.role;
      new.price_per_day := old.price_per_day;
      new.price_per_month := old.price_per_month;
      new.discount_percent := old.discount_percent;
      new.rating := old.rating;
      new.review_count := old.review_count;
      new.allcuro_code := old.allcuro_code;
      new.admin_note := old.admin_note;
      new.is_active := old.is_active;
      new.is_tester := old.is_tester;
      new.site_visit_at := old.site_visit_at;
      new.reviewed_by := old.reviewed_by;
      new.reviewed_at := old.reviewed_at;
      -- What customers browse by (and what admin_assign_partner matches) is
      -- fixed once the profile is submitted; only an admin changes it then.
      -- So are the credentials the admin verified (registration, council,
      -- identity). A rejected profile stays editable for resubmission.
      if old.status in ('under_review', 'site_visit_scheduled', 'approved', 'suspended') then
        new.kind := old.kind;
        new.registration_number := old.registration_number;
        new.council := old.council;
        new.identity := old.identity;
      end if;
      -- Partners may only move forward through sign-up, or resubmit after a
      -- rejection. Approval, site visits and suspension are the admin's.
      if new.status is distinct from old.status then
        if not (
          (old.status in ('incomplete', 'onboarding') and new.status in ('incomplete', 'onboarding', 'under_review'))
          or (old.status = 'rejected' and new.status in ('onboarding', 'under_review'))
        ) then
          new.status := old.status;
        end if;
      end if;
    end if;
  end if;

  if new.status = 'under_review' and (tg_op = 'INSERT' or old.status is distinct from 'under_review') then
    new.submitted_at := timezone('utc'::text, now());
  end if;
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists partners_guard on public.partners;
create trigger partners_guard before insert or update on public.partners
  for each row execute procedure public.partners_guard();

-- Issue a partner code ('AC-N-10001') the first time an admin approves.
create sequence if not exists public.partner_code_seq start 10001;

create or replace function public.partners_issue_code()
returns trigger as $$
begin
  if new.status = 'approved' and new.allcuro_code is null then
    new.allcuro_code := 'AC-' ||
      case new.kind when 'nurse' then 'N' when 'doctor' then 'DR' when 'physiotherapist' then 'PT'
                    when 'caregiver' then 'CG' else 'C' end
      || '-' || nextval('public.partner_code_seq');
  end if;
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists partners_issue_code on public.partners;
create trigger partners_issue_code before insert or update of status on public.partners
  for each row execute procedure public.partners_issue_code();

-- Keep the account's profile in step with its partner profile:
--   profiles.role       → the partner's kind (nurse / doctor / physiotherapist /
--                         centre); never overwrites 'admin'
--   profiles.kyc_status → from the approval status
-- With several partner rows (e.g. nurse + centre) the latest saved one wins.
create or replace function public.partners_sync_profile()
returns trigger as $$
declare
  was text := coalesce(current_setting('allcuro.system', true), '');
begin
  perform set_config('allcuro.system', 'on', true);
  update public.profiles p set
    role = case
      when p.role = 'admin' then 'admin'
      when new.kind in ('nurse', 'doctor', 'physiotherapist', 'centre') then new.kind
      else p.role
    end,
    kyc_status = (case new.status
      when 'approved' then 'verified'
      when 'under_review' then 'under_review'
      when 'site_visit_scheduled' then 'site_visit_scheduled'
      when 'rejected' then 'flagged'
      when 'suspended' then 'flagged'
      else 'incomplete'
    end)::kyc_status,
    updated_at = timezone('utc'::text, now())
  where p.id = new.user_id;
  perform set_config('allcuro.system', was, true);
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists partners_sync_profile on public.partners;
create trigger partners_sync_profile after insert or update of kind, status on public.partners
  for each row execute procedure public.partners_sync_profile();

-- ONE phone number per account: the number the person signed in with
-- (auth.users.phone). profiles.phone and partners.phone are copies the
-- database fills in "+91…" form — apps never write them (a value they send is
-- replaced), so they can't drift apart or be blanked by a stale app session.
-- An account without a login phone (email sign-in) keeps what it saved.
create or replace function public.e164(p text)
returns text as $$
  select case when coalesce(regexp_replace(p, '\D', '', 'g'), '') = '' then null
              else '+' || regexp_replace(p, '\D', '', 'g') end;
$$ language sql immutable;

create or replace function public.login_phone(p_user uuid)
returns text as $$
  select public.e164(u.phone) from auth.users u where u.id = p_user;
$$ language sql stable security definer set search_path = public;
revoke execute on function public.login_phone(uuid) from public, anon, authenticated;

create or replace function public.partners_phone_sync()
returns trigger as $$
begin
  new.phone := coalesce(public.login_phone(new.user_id), public.e164(new.phone), '');
  return new;
end;
$$ language plpgsql security definer set search_path = public;

-- Named to fire after partners_guard (which fixes user_id on insert).
drop trigger if exists partners_phone_sync on public.partners;
create trigger partners_phone_sync before insert or update on public.partners
  for each row execute procedure public.partners_phone_sync();

create or replace function public.profiles_phone_sync()
returns trigger as $$
begin
  new.phone := coalesce(public.login_phone(new.id), public.e164(new.phone));
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists profiles_phone_sync on public.profiles;
create trigger profiles_phone_sync before insert or update on public.profiles
  for each row execute procedure public.profiles_phone_sync();

-- The person changes their login number → both copies follow.
create or replace function public.handle_user_phone_change()
returns trigger as $$
declare
  was text := coalesce(current_setting('allcuro.system', true), '');
begin
  perform set_config('allcuro.system', 'on', true);
  update public.profiles set phone = public.e164(new.phone) where id = new.id;
  update public.partners set phone = coalesce(public.e164(new.phone), '') where user_id = new.id;
  perform set_config('allcuro.system', was, true);
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists on_auth_user_phone_changed on auth.users;
create trigger on_auth_user_phone_changed
  after update of phone on auth.users
  for each row when (old.phone is distinct from new.phone)
  execute procedure public.handle_user_phone_change();

-- Bring existing rows in line. Re-runnable.
do $$
begin
  perform set_config('allcuro.system', 'on', true);
  update public.profiles p set phone = public.login_phone(p.id)
   where public.login_phone(p.id) is not null and p.phone is distinct from public.login_phone(p.id);
  update public.partners p set phone = public.login_phone(p.user_id)
   where public.login_phone(p.user_id) is not null and p.phone is distinct from public.login_phone(p.user_id);
  perform set_config('allcuro.system', '', true);
end $$;

-- Bring existing accounts in line (latest partner row per account). Re-runnable.
do $$
begin
  perform set_config('allcuro.system', 'on', true);
  update public.profiles p set
    role = case when p.role = 'admin' then 'admin' else latest.kind end,
    kyc_status = (case latest.status
      when 'approved' then 'verified'
      when 'under_review' then 'under_review'
      when 'site_visit_scheduled' then 'site_visit_scheduled'
      when 'rejected' then 'flagged'
      when 'suspended' then 'flagged'
      else 'incomplete'
    end)::kyc_status
  from (
    select distinct on (user_id) user_id, kind, status
    from public.partners
    where kind in ('nurse', 'doctor', 'physiotherapist', 'centre')
    order by user_id, updated_at desc
  ) latest
  where p.id = latest.user_id;
  perform set_config('allcuro.system', '', true);
end $$;

alter table public.partners enable row level security;

drop policy if exists "Partners read own rows, admins read all" on public.partners;
create policy "Partners read own rows, admins read all"
  on public.partners for select
  to authenticated
  -- Staff sections that work with partners (assigning, SOS, beds, payouts…).
  using (user_id = auth.uid() or has_admin_section('verification', 'orders', 'live_ops', 'centres_beds',
                                                   'payouts', 'compliance', 'analytics'));

drop policy if exists "Partners create own row" on public.partners;
create policy "Partners create own row"
  on public.partners for insert
  to authenticated
  with check (user_id = auth.uid() or has_admin_section('verification'));

drop policy if exists "Partners update own row, admins any" on public.partners;
create policy "Partners update own row, admins any"
  on public.partners for update
  to authenticated
  using (user_id = auth.uid() or has_admin_section('verification'));

drop policy if exists "Admins delete partners" on public.partners;
create policy "Admins delete partners"
  on public.partners for delete
  to authenticated
  using (has_admin_section('verification'));

grant select, insert, update on public.partners to authenticated;
grant delete on public.partners to authenticated;

-- ------------------------------------------------------------------------------
-- 2. PARTNER OFFERINGS — services and rates. Partner picks; admin prices.
-- ------------------------------------------------------------------------------
create table if not exists public.partner_offerings (
    id uuid primary key default gen_random_uuid(),
    partner_id uuid not null references public.partners(id) on delete cascade,
    service_id text references public.services(id) on delete cascade, -- null for a custom rate
    label text not null default '',            -- 'Day Shift (12 hrs)'; defaults to the service name
    unit text not null default 'per visit',    -- 'per visit', 'per shift', 'per day', 'per month'
    price numeric(10, 2),                      -- admin-only. null → the service's catalog price
    discount_percent numeric(5, 2),            -- admin-only. null → the service's discount
    is_active boolean not null default true,
    sort_order integer not null default 0,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null,
    check (service_id is not null or label <> '')
);

create unique index if not exists partner_offerings_service_uniq
  on public.partner_offerings (partner_id, service_id) where service_id is not null;

create or replace function public.partner_offerings_guard()
returns trigger as $$
begin
  new.updated_at := timezone('utc'::text, now());
  -- Admins, database jobs and the SQL editor / service role (no user JWT) price.
  if not public.has_admin_section('verification') and auth.uid() is not null
     and coalesce(current_setting('allcuro.system', true), '') <> 'on' then
    if tg_op = 'INSERT' then
      new.price := null;
      new.discount_percent := null;
    else
      new.partner_id := old.partner_id;
      new.price := old.price;
      new.discount_percent := old.discount_percent;
    end if;
  end if;
  return new;
end;
$$ language plpgsql security definer set search_path = public;

drop trigger if exists partner_offerings_guard on public.partner_offerings;
create trigger partner_offerings_guard before insert or update on public.partner_offerings
  for each row execute procedure public.partner_offerings_guard();

alter table public.partner_offerings enable row level security;

drop policy if exists "Partner reads own offerings, admin all" on public.partner_offerings;
create policy "Partner reads own offerings, admin all"
  on public.partner_offerings for select
  to authenticated
  using (has_admin_section('verification', 'orders') or partner_id in (select id from public.partners where user_id = auth.uid()));

drop policy if exists "Partner manages own offerings, admin all" on public.partner_offerings;
create policy "Partner manages own offerings, admin all"
  on public.partner_offerings for all
  to authenticated
  using (has_admin_section('verification') or partner_id in (select id from public.partners where user_id = auth.uid()))
  with check (has_admin_section('verification') or partner_id in (select id from public.partners where user_id = auth.uid()));

grant select, insert, update, delete on public.partner_offerings to authenticated;

-- ------------------------------------------------------------------------------
-- 3. SERVICE DISCOUNTS (admin-only, like the price itself)
-- ------------------------------------------------------------------------------
alter table public.services add column if not exists discount_percent numeric(5, 2) not null default 0;

-- Quick Book Nurse: the admin picks up to five services shown first, in this
-- order (1 = first). null = only under "Other services".
alter table public.services add column if not exists quick_book_rank smallint
    check (quick_book_rank between 1 and 5);

-- ------------------------------------------------------------------------------
-- 4. PUBLIC VIEWS — what customers (anon) can read. Approved partners only.
--    These run as the view owner, so they bypass partners' RLS on purpose and
--    expose only the columns listed here.
-- ------------------------------------------------------------------------------
-- ------------------------------------------------------------------------------
-- CITY MATCHING — customers only see partners in their own city. city_key()
-- normalises spellings ("BENGALURU URBAN", "Bangalore" → 'bengaluru') so the
-- apps, the website and the payments function all compare the same key.
-- ------------------------------------------------------------------------------
create or replace function public.city_key(p_city text)
returns text language sql immutable set search_path = public as $$
  select case k
    when 'bangalore' then 'bengaluru'
    when 'gurgaon' then 'gurugram'
    when 'newdelhi' then 'delhi'
    when 'delhincr' then 'delhi'
    when 'bombay' then 'mumbai'
    when 'calcutta' then 'kolkata'
    when 'madras' then 'chennai'
    when 'poona' then 'pune'
    when 'mysore' then 'mysuru'
    when 'trivandrum' then 'thiruvananthapuram'
    when 'cochin' then 'kochi'
    when 'ernakulam' then 'kochi'
    when 'baroda' then 'vadodara'
    when 'gauhati' then 'guwahati'
    when 'secunderabad' then 'hyderabad'
    when 'navimumbai' then 'mumbai'
    when 'thane' then 'mumbai'
    else k end
  from (
    select regexp_replace(
             regexp_replace(lower(split_part(coalesce(p_city, ''), ',', 1)),
                            '\m(urban|rural|district|city|metropolitan|region|nct of|nct)\M', '', 'g'),
             '[^a-z]', '', 'g') as k
  ) x;
$$;
grant execute on function public.city_key(text) to anon, authenticated;

-- ------------------------------------------------------------------------------
-- AVAILABILITY — freelance partners say when they can take visits ("today
-- 12:00–21:00"). Customers only see a freelancer when a window covers the time
-- they book for; full-time partners are rostered by ALLCURO and always shown
-- (unless their duty switch, is_available, is off).
-- ------------------------------------------------------------------------------
create table if not exists public.partner_availability (
    id uuid primary key default gen_random_uuid(),
    partner_id uuid not null references public.partners(id) on delete cascade,
    starts_at timestamp with time zone not null,
    ends_at timestamp with time zone not null,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    check (ends_at > starts_at and ends_at - starts_at <= interval '24 hours')
);
create index if not exists partner_availability_idx on public.partner_availability (partner_id, ends_at);

alter table public.partner_availability enable row level security;
revoke all on public.partner_availability from anon;
drop policy if exists "Availability: own or staff" on public.partner_availability;
create policy "Availability: own or staff"
  on public.partner_availability for all to authenticated
  using (partner_id in (select id from public.partners where user_id = auth.uid())
         or has_admin_section('orders', 'verification'))
  with check (partner_id in (select id from public.partners where user_id = auth.uid())
              or has_admin_section('verification'));
grant select, insert, update, delete on public.partner_availability to authenticated;

-- Freelancer = details.engagement 'freelance' (set at sign-up).
create or replace function public.partner_is_freelance(p public.partners)
returns boolean language sql stable as $$
  select coalesce(p.details->>'engagement', '') = 'freelance';
$$;

-- Can this partner take a visit at p_at? Duty switch on, and for freelancers a
-- window covering p_at.
create or replace function public.partner_available_at(p_partner uuid, p_at timestamp with time zone default now())
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((
    select p.is_available and (not partner_is_freelance(p) or exists (
      select 1 from partner_availability a
      where a.partner_id = p.id and a.starts_at <= p_at and a.ends_at > p_at))
    from partners p where p.id = p_partner), false);
$$;
grant execute on function public.partner_available_at(uuid, timestamp with time zone) to anon, authenticated;

-- One-time copy of the old planner (details.availability: date → morning /
-- afternoon / evening / night) into windows, for partners with none yet.
insert into public.partner_availability (partner_id, starts_at, ends_at)
select p.id,
       (d.key::date + case slot when 'morning' then time '08:00' when 'afternoon' then time '12:00'
                                when 'evening' then time '16:00' else time '20:00' end) at time zone 'Asia/Kolkata',
       (d.key::date + case slot when 'morning' then time '12:00' when 'afternoon' then time '16:00'
                                when 'evening' then time '20:00' else time '20:00' end
                    + case slot when 'night' then interval '12 hours' else interval '0' end) at time zone 'Asia/Kolkata'
from public.partners p
cross join lateral jsonb_each(case when jsonb_typeof(p.details->'availability') = 'object'
                                   then p.details->'availability' else '{}'::jsonb end) d
cross join lateral jsonb_array_elements_text(case when jsonb_typeof(d.value) = 'array' then d.value else '[]'::jsonb end) slot
where d.key ~ '^\d{4}-\d{2}-\d{2}$'
  and d.key::date >= (now() at time zone 'Asia/Kolkata')::date
  and slot in ('morning', 'afternoon', 'evening', 'night')
  and not exists (select 1 from public.partner_availability x where x.partner_id = p.id);

drop view if exists public.partner_offerings_public;
drop view if exists public.partners_public;

-- Testing: a test partner (partners.is_tester) is listed only to tester
-- customers (profiles.is_tester), and a tester customer sees only test
-- partners, so real families never see test accounts and a test booking never
-- reaches a real partner. Signed-out visitors see real partners. Admin staff
-- and the service role (payments function) see everyone.
create or replace function public.can_see_partner(p_is_tester boolean)
returns boolean language sql stable security definer set search_path = public as $$
  select case
    when coalesce(auth.role(), '') = 'service_role' then true
    when public.is_admin() or public.is_admin_staff() then true
    else coalesce(p_is_tester, false) = coalesce((select is_tester from profiles where id = auth.uid()), false)
  end;
$$;
grant execute on function public.can_see_partner(boolean) to anon, authenticated;

create view public.partners_public as
  select
    p.id, p.slug, p.kind, p.role, p.allcuro_code,
    p.display_name, p.photo_url, p.headline, p.bio, p.city, p.locality,
    p.languages, p.skills, p.highlights, p.qualification, p.specialisations,
    p.experience_years, p.employment_type, p.is_available,
    p.centre_type, p.year_established, p.staff_ratio, p.total_beds, p.beds_available,
    p.services_included, p.room_types, p.photos, p.food_menu, p.licence_no,
    -- Contact details are never shown to customers (they call ALLCURO); the
    -- column stays, empty, so older app versions that select it keep working.
    ''::text as public_phone,
    p.price_per_day, p.price_per_month, p.discount_percent,
    p.rating, p.review_count, p.reviewed_at as approved_at,
    public.city_key(p.city) as city_key,
    public.partner_is_freelance(p) as is_freelance
  from public.partners p
  where p.status = 'approved' and p.is_active and public.can_see_partner(p.is_tester);

create view public.partner_offerings_public as
  select
    o.id, o.partner_id, o.service_id,
    coalesce(nullif(o.label, ''), s.name) as label,
    o.unit,
    coalesce(o.price, s.price_from) as price,
    coalesce(o.discount_percent, s.discount_percent, 0) as discount_percent,
    round(coalesce(o.price, s.price_from) * (1 - coalesce(o.discount_percent, s.discount_percent, 0) / 100)) as final_price,
    o.sort_order
  from public.partner_offerings o
  join public.partners p on p.id = o.partner_id and p.status = 'approved' and p.is_active
       and public.can_see_partner(p.is_tester)
  left join public.services s on s.id = o.service_id
  where o.is_active and (s.id is null or s.is_active)
    and coalesce(o.price, s.price_from) is not null;

grant select on public.partners_public, public.partner_offerings_public to anon, authenticated;

-- Upcoming availability windows of listed partners, for "Available today
-- 12:00–21:00" on profiles and for filtering by booking time.
drop view if exists public.partner_availability_public;
create view public.partner_availability_public as
  select a.partner_id, a.starts_at, a.ends_at
  from public.partner_availability a
  join public.partners p on p.id = a.partner_id and p.status = 'approved' and p.is_active
       and public.can_see_partner(p.is_tester)
  where a.ends_at > now();
grant select on public.partner_availability_public to anon, authenticated;

-- ------------------------------------------------------------------------------
-- 5. EQUIPMENT — extend schema.sql's table so the admin can edit everything.
-- ------------------------------------------------------------------------------
alter table public.equipment add column if not exists slug text;
alter table public.equipment add column if not exists description text not null default '';
alter table public.equipment add column if not exists features text[] not null default '{}';
alter table public.equipment add column if not exists discount_percent numeric(5, 2) not null default 0;
alter table public.equipment add column if not exists available_pincodes text not null default '';
alter table public.equipment add column if not exists sort_order integer not null default 0;
alter table public.equipment add column if not exists is_active boolean not null default true;
alter table public.equipment add column if not exists updated_at timestamp with time zone default timezone('utc'::text, now());
create unique index if not exists equipment_slug_uniq on public.equipment (slug);

drop trigger if exists equipment_touch on public.equipment;
create trigger equipment_touch before update on public.equipment
  for each row execute procedure public.touch_updated_at();

drop policy if exists "Public can view equipment catalog" on public.equipment;
drop policy if exists "Anyone can view active equipment" on public.equipment;
create policy "Anyone can view active equipment"
  on public.equipment for select
  to anon, authenticated
  using (is_active or has_admin_section('equipment'));

drop policy if exists "Admins manage equipment" on public.equipment;
create policy "Admins manage equipment"
  on public.equipment for all
  to authenticated
  using (has_admin_section('equipment'))
  with check (has_admin_section('equipment'));

grant select on public.equipment to anon, authenticated;
grant insert, update, delete on public.equipment to authenticated;

insert into public.equipment
  (slug, title, category, condition, daily_rate, monthly_rate, deposit_amount, stock_quantity, description, available_pincodes, sort_order)
select * from (values
  ('wheelchair', 'Foldable wheelchair', 'Mobility', 'Refurbished · Grade A', 120, 1800, 2000, 10,
   'Lightweight foldable wheelchair with brakes and removable footrests. Sanitised before every delivery.', '560076', 1),
  ('oxygen', 'Oxygen concentrator 5L', 'Respiratory', 'New', 450, 8500, 10000, 6,
   '5 L/min oxygen concentrator with purity indicator. Setup and a usage demo included on delivery.', '560076', 2),
  ('bed', 'Electric hospital bed', 'Hospital furniture', 'Refurbished · Grade A', 380, 6900, 8000, 4,
   'Three-function electric bed with side rails and mattress. Installed by our technician.', '560076', 3)
) as v(slug, title, category, condition, daily_rate, monthly_rate, deposit_amount, stock_quantity, description, available_pincodes, sort_order)
where not exists (select 1 from public.equipment e where e.slug = v.slug);

-- Older rows created before slugs existed.
update public.equipment
set slug = trim(both '-' from regexp_replace(lower(title), '[^a-z0-9]+', '-', 'g')) || '-' || substr(replace(id::text, '-', ''), 1, 4)
where slug is null;

-- ------------------------------------------------------------------------------
-- 6. MEDICINES
-- ------------------------------------------------------------------------------
create table if not exists public.medicines (
    id text primary key,                   -- slug, e.g. 'paracetamol-650'
    name text not null,
    pack text not null default '',
    category text not null default '',
    mrp numeric(10, 2) not null,
    price numeric(10, 2) not null,         -- selling price after discount
    rx boolean not null default false,     -- prescription required
    image_url text,
    sort_order integer not null default 0,
    is_active boolean not null default true,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null,
    check (price <= mrp)
);

drop trigger if exists medicines_touch on public.medicines;
create trigger medicines_touch before update on public.medicines
  for each row execute procedure public.touch_updated_at();

alter table public.medicines enable row level security;
drop policy if exists "Anyone can view active medicines" on public.medicines;
create policy "Anyone can view active medicines"
  on public.medicines for select to anon, authenticated using (is_active or has_admin_section('medicines'));
drop policy if exists "Admins manage medicines" on public.medicines;
create policy "Admins manage medicines"
  on public.medicines for all to authenticated using (has_admin_section('medicines')) with check (has_admin_section('medicines'));
grant select on public.medicines to anon, authenticated;
grant insert, update, delete on public.medicines to authenticated;

insert into public.medicines (id, name, pack, mrp, price, rx, category, sort_order) values
  ('paracetamol-650', 'Paracetamol 650 mg Tablet', 'Strip of 15 tablets', 34, 30, false, 'Fever & Pain', 1),
  ('ibuprofen-400', 'Ibuprofen 400 mg Tablet', 'Strip of 15 tablets', 42, 36, false, 'Fever & Pain', 2),
  ('cetirizine-10', 'Cetirizine 10 mg Tablet', 'Strip of 10 tablets', 22, 19, false, 'Cold & Allergy', 3),
  ('cough-syrup', 'Ambroxol Cough Syrup', 'Bottle of 100 ml', 115, 98, false, 'Cold & Allergy', 4),
  ('ors-orange', 'ORS Electrolyte Powder (Orange)', 'Pack of 5 sachets', 110, 99, false, 'Stomach Care', 5),
  ('antacid-gel', 'Antacid Gel (Mint)', 'Bottle of 170 ml', 129, 110, false, 'Stomach Care', 6),
  ('pantoprazole-40', 'Pantoprazole 40 mg Tablet', 'Strip of 15 tablets', 155, 132, true, 'Stomach Care', 7),
  ('metformin-500', 'Metformin 500 mg SR Tablet', 'Strip of 20 tablets', 48, 41, true, 'Diabetes & Thyroid', 8),
  ('glimepiride-1', 'Glimepiride 1 mg Tablet', 'Strip of 10 tablets', 92, 78, true, 'Diabetes & Thyroid', 9),
  ('thyroxine-50', 'Thyroxine 50 mcg Tablet', 'Bottle of 100 tablets', 180, 153, true, 'Diabetes & Thyroid', 10),
  ('amlodipine-5', 'Amlodipine 5 mg Tablet', 'Strip of 15 tablets', 64, 55, true, 'BP & Heart', 11),
  ('telmisartan-40', 'Telmisartan 40 mg Tablet', 'Strip of 15 tablets', 118, 99, true, 'BP & Heart', 12),
  ('atorvastatin-10', 'Atorvastatin 10 mg Tablet', 'Strip of 15 tablets', 140, 119, true, 'BP & Heart', 13),
  ('amoxicillin-500', 'Amoxicillin 500 mg Capsule', 'Strip of 10 capsules', 98, 84, true, 'Antibiotics', 14),
  ('azithromycin-500', 'Azithromycin 500 mg Tablet', 'Strip of 3 tablets', 119, 101, true, 'Antibiotics', 15),
  ('vitamin-d3', 'Vitamin D3 60,000 IU Capsule', 'Strip of 4 capsules', 136, 115, false, 'Vitamins', 16),
  ('calcium-d3', 'Calcium + Vitamin D3 Tablet', 'Strip of 15 tablets', 125, 106, false, 'Vitamins', 17),
  ('multivitamin', 'Multivitamin Tablet', 'Bottle of 30 tablets', 320, 272, false, 'Vitamins', 18)
on conflict (id) do nothing;

-- ------------------------------------------------------------------------------
-- 7. FAQS + SITE SETTINGS
-- ------------------------------------------------------------------------------
create table if not exists public.faqs (
    id uuid primary key default gen_random_uuid(),
    question text not null,
    answer text not null,
    sort_order integer not null default 0,
    is_active boolean not null default true,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null
);

alter table public.faqs enable row level security;
drop policy if exists "Anyone can view active faqs" on public.faqs;
create policy "Anyone can view active faqs"
  on public.faqs for select to anon, authenticated using (is_active or has_admin_section('content'));

-- Starter FAQs (only when the table is empty — see seed_faqs.sql).
insert into public.faqs (question, answer, sort_order)
select q, a, n
from (values
  (1, 'Can I book a nurse for just 30 minutes?',
      'Yes. For procedures like injections, wound dressing or catheter care, you can book a 30 or 45-minute visit without paying for a full shift.'),
  (2, 'How quickly can someone reach my home?',
      'Our verified clinicians are spread across the city. For urgent needs, an available clinician can usually reach your door within 45 to 60 minutes.'),
  (3, 'Are caregivers different from registered nurses?',
      'Yes. Registered nurses hold B.Sc or GNM qualifications and handle clinical care such as injections and post-operative care. Caregivers help with daily living — bathing, feeding, moving around and companionship.'),
  (4, 'Are the prices final?',
      'The price shown is the starting visit charge. Medicines, dressing materials and lab charges are extra where mentioned, and you see the full breakdown before you pay.'),
  (5, 'Can I reschedule or ask for a different person?',
      'Yes. You can reschedule or request a replacement through our 24/7 care desk with no penalty.')
) as v(n, q, a)
where not exists (select 1 from public.faqs);
drop policy if exists "Admins manage faqs" on public.faqs;
create policy "Admins manage faqs"
  on public.faqs for all to authenticated using (has_admin_section('content')) with check (has_admin_section('content'));
grant select on public.faqs to anon, authenticated;
grant insert, update, delete on public.faqs to authenticated;


create table if not exists public.site_settings (
    key text primary key,                  -- 'contact', 'home'
    value jsonb not null default '{}'::jsonb,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

drop trigger if exists site_settings_touch on public.site_settings;
create trigger site_settings_touch before update on public.site_settings
  for each row execute procedure public.touch_updated_at();

alter table public.site_settings enable row level security;
drop policy if exists "Anyone can view site settings" on public.site_settings;
create policy "Anyone can view site settings"
  on public.site_settings for select to anon, authenticated using (true);
drop policy if exists "Admins manage site settings" on public.site_settings;
create policy "Admins manage site settings"
  on public.site_settings for all to authenticated
  -- The payouts team sets the default commission (key 'payouts'); the rest is site content.
  using (has_admin_section('content') or (key = 'payouts' and has_admin_section('payouts')))
  with check (has_admin_section('content') or (key = 'payouts' and has_admin_section('payouts')));
grant select on public.site_settings to anon, authenticated;
grant insert, update, delete on public.site_settings to authenticated;

insert into public.site_settings (key, value) values
  ('contact', '{"phoneDisplay": "+91 80 4120 5500", "phone": "+918041205500", "whatsapp": "918041205500", "email": "care@allcuro.com"}'),
  ('home', '{"headline": "Healthcare", "highlight": "at your doorstep", "tilesTitle": "What are you looking for?"}')
on conflict (key) do nothing;

-- ------------------------------------------------------------------------------
-- 8. STORAGE — partner photos, equipment and medicine images
-- ------------------------------------------------------------------------------
insert into storage.buckets (id, name, public) values
  ('avatars', 'avatars', true),
  ('centre-photos', 'centre-photos', true),
  ('equipment-images', 'equipment-images', true),
  ('kyc-documents', 'kyc-documents', false)
on conflict (id) do nothing;

-- Users upload into a folder named after their user id: avatars/<uid>/photo.jpg
drop policy if exists "Users upload own avatars" on storage.objects;
create policy "Users upload own avatars"
  on storage.objects for insert to authenticated
  with check (bucket_id in ('avatars', 'centre-photos') and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Users replace own avatars" on storage.objects;
create policy "Users replace own avatars"
  on storage.objects for update to authenticated
  using (bucket_id in ('avatars', 'centre-photos') and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Users delete own avatars" on storage.objects;
create policy "Users delete own avatars"
  on storage.objects for delete to authenticated
  using (bucket_id in ('avatars', 'centre-photos') and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "Users manage own KYC files" on storage.objects;
create policy "Users manage own KYC files"
  on storage.objects for all to authenticated
  using (bucket_id = 'kyc-documents' and ((storage.foldername(name))[1] = auth.uid()::text
                                         or public.has_admin_section('verification')))
  with check (bucket_id = 'kyc-documents' and ((storage.foldername(name))[1] = auth.uid()::text
                                             or public.has_admin_section('verification')));

drop policy if exists "Compliance staff read KYC files" on storage.objects;
create policy "Compliance staff read KYC files"
  on storage.objects for select to authenticated
  using (bucket_id = 'kyc-documents' and public.has_admin_section('compliance'));

drop policy if exists "Admins manage catalog images" on storage.objects;
create policy "Admins manage catalog images"
  on storage.objects for all to authenticated
  using ((bucket_id = 'equipment-images' and public.has_admin_section('equipment'))
         or (bucket_id in ('avatars', 'centre-photos') and public.has_admin_section('verification')))
  with check ((bucket_id = 'equipment-images' and public.has_admin_section('equipment'))
              or (bucket_id in ('avatars', 'centre-photos') and public.has_admin_section('verification')));
