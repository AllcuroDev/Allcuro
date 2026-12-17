-- ==============================================================================
-- ALLCURO — CORE SCHEMA: accounts (profiles), roles, admin check, equipment
--
-- Run order on a new project (SQL editor, each file in turn; every file is
-- re-runnable, so after any change just re-run the changed file and the ones
-- after it):
--   1. schema.sql             accounts, roles, is_admin(), equipment, buckets
--   2. services.sql           service categories + services catalog
--   3. marketplace.sql        partners + offerings (approval, admin pricing),
--                             public views, medicines, FAQs, site settings,
--                             storage policies
--   4. coupons.sql            coupons + automatic discounts
--   5. orders.sql             bookings: Cashfree payment → assignment → live
--                             visit → OTP → visit report → rating; prescriptions
--   6. features.sql           saved addresses, partner earnings & payouts, SOS,
--                             notifications, care-centre rooms / staff / equipment
--   7. centre_admissions.sql  centres read and answer their admissions
--   8. account_deletion.sql   "delete my account" (Edge Function `account`)
--   9. admin_staff.sql        sub-admin (Team) accounts: policies + my_admin_access()
--                             (table and has_admin_section() live here in schema.sql)
--  10. push.sql               push notifications (FCM tokens + trigger → `push` function)
--  11. admin_notifications.sql admin-sent notifications (announcements / offers)
--   (seed_faqs.sql            optional: starter FAQs when the table is empty)
-- A project that ran the FIRST schema (user_role enum, nurses / bookings…
-- tables) runs migrations/2026-12-01_roles_and_cleanup.sql once first, then
-- files 1–11 in order.
--
-- Where each feature's data lives:
--   accounts (customer / partner / admin) .... profiles
--   partner profile, KYC, documents, bank,
--     freelance availability .................. partners (+ details jsonb)
--   partner services & rates ................. partner_offerings
--   every booking & order, payment, visit,
--     OTP, live GPS, visit report, rating .... orders, order_otps,
--                                              order_events, partner_locations
--   catalog .................................. service_categories, services,
--                                              equipment, medicines
--   discounts ................................ coupons, coupon_redemptions
--   site copy ................................ faqs, site_settings
--   customer saved addresses ................. customer_addresses
--   partner earnings & bank payouts .......... partner_earnings, partner_payouts
--   SOS ...................................... sos_alerts
--   in-app notifications ..................... notifications
--   care centre rooms, staff, equipment ...... centre_rooms, centre_staff,
--                                              centre_equipment
-- ==============================================================================

create extension if not exists "uuid-ossp";

-- ------------------------------------------------------------------------------
-- 1. ACCOUNTS
-- ------------------------------------------------------------------------------
-- profiles.role — what the account is:
--   customer         books care (every new sign-up starts here)
--   nurse, doctor, physiotherapist, centre
--                    set automatically from the account's partner profile
--                    (marketplace.sql: partners → profiles sync)
--   admin            set by hand in the SQL editor only
-- A partner can still book care as a customer; the role is a label for the
-- admin panel and is never used to grant access except 'admin'.
-- profiles.kyc_status mirrors the partner's approval (partners.status).
do $$
begin
  if not exists (select 1 from pg_type where typname = 'kyc_status') then
    create type kyc_status as enum ('incomplete', 'under_review', 'site_visit_scheduled', 'verified', 'flagged');
  end if;
end $$;

create table if not exists public.profiles (
    id uuid references auth.users on delete cascade primary key,
    role text not null default 'customer'
      constraint profiles_role_check
      check (role in ('customer', 'nurse', 'doctor', 'physiotherapist', 'centre', 'admin')),
    full_name text not null,
    phone text unique,
    email text,
    avatar_url text,
    city text default 'Bengaluru',
    address text,
    emergency_contact text,
    kyc_status kyc_status default 'incomplete',
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

-- Admin-only account flags (admin panel → Customers; supabase/customers.sql):
--   is_tester  test account: every booking costs ₹1, it sees and is seen only by
--              other testers, and its orders never pay a partner (orders.is_test).
--   is_blocked can sign in but can't make new bookings (payments function).
--   admin_note internal note, never shown to the customer.
-- Users can't change these (profiles_flags_guard, marketplace.sql).
alter table public.profiles add column if not exists is_tester boolean not null default false;
alter table public.profiles add column if not exists is_blocked boolean not null default false;
alter table public.profiles add column if not exists admin_note text not null default '';

-- New auth user → customer profile. The role in sign-up metadata is never
-- trusted for 'admin' (anyone can set metadata); partner roles are filled in
-- when the partner profile is saved. marketplace.sql re-declares this.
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

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- Backfill profiles for users who signed up before this trigger existed.
insert into public.profiles (id, role, full_name, phone, email, avatar_url)
select u.id, 'customer', coalesce(nullif(u.raw_user_meta_data->>'full_name', ''), 'Member'),
       nullif('+' || regexp_replace(coalesce(u.phone, ''), '\D', '', 'g'), '+'), u.email, u.raw_user_meta_data->>'avatar_url'
from auth.users u
on conflict (id) do nothing;

-- Is the signed-in user an admin? Used by every admin policy and function.
create or replace function public.is_admin()
returns boolean as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$ language sql stable security definer set search_path = public;

-- Sub-admins ("staff"): accounts the full admin creates in the admin panel
-- (Team → Edge Function admin-users). Each one opens only the panel sections
-- ticked here, and every policy / admin function checks the same list through
-- has_admin_section(). is_admin() above stays FULL admin only. Defined here,
-- not in admin_staff.sql, because policies in every later file call these.
-- Policies, my_admin_access() and grants for this table: admin_staff.sql.
create table if not exists public.admin_staff (
    user_id uuid primary key references public.profiles(id) on delete cascade,
    email text not null default '',
    full_name text not null default '',
    sections text[] not null default '{}'
      check (sections <@ array['orders', 'verification', 'live_ops', 'centres_beds', 'payouts', 'compliance',
                               'analytics', 'services', 'equipment', 'medicines', 'coupons', 'content',
                               'notifications', 'customers']::text[]),
    is_active boolean not null default true,
    created_by uuid references public.profiles(id) on delete set null,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

-- Locked from the moment it exists (no policies = no client access); the
-- policies that let staff read their own row are added in admin_staff.sql.
alter table public.admin_staff enable row level security;
revoke all on public.admin_staff from anon;

-- Sections added after the table was first created: refresh the check.
alter table public.admin_staff drop constraint if exists admin_staff_sections_check;
alter table public.admin_staff add constraint admin_staff_sections_check
  check (sections <@ array['orders', 'verification', 'live_ops', 'centres_beds', 'payouts', 'compliance',
                           'analytics', 'services', 'equipment', 'medicines', 'coupons', 'content',
                           'notifications', 'customers']::text[]);

-- Any active sub-admin, whatever their sections.
create or replace function public.is_admin_staff()
returns boolean as $$
  select exists (select 1 from public.admin_staff where user_id = auth.uid() and is_active);
$$ language sql stable security definer set search_path = public;

-- Full admin, or an active sub-admin with at least one of these sections.
create or replace function public.has_admin_section(variadic p_sections text[])
returns boolean as $$
  select public.is_admin() or exists (
    select 1 from public.admin_staff
    where user_id = auth.uid() and is_active and sections && p_sections);
$$ language sql stable security definer set search_path = public;

-- Who gets an admin notification about a section: full admins + its staff.
create or replace function public.admin_recipients(p_section text)
returns setof uuid as $$
  select id from public.profiles where role = 'admin'
  union
  select user_id from public.admin_staff where is_active and p_section = any(sections);
$$ language sql stable security definer set search_path = public;
revoke execute on function public.admin_recipients(text) from public, anon, authenticated;

alter table public.profiles enable row level security;

-- Staff see profiles (names, phones) for the orders, partners, SOS and coupon
-- redemptions they handle — not catalog-only staff.
drop policy if exists "Users can view own profile or admin can view all" on public.profiles;
create policy "Users can view own profile or admin can view all"
  on public.profiles for select
  using (auth.uid() = id or has_admin_section('orders', 'verification', 'live_ops', 'centres_beds', 'payouts',
                                              'compliance', 'analytics', 'coupons', 'customers'));

drop policy if exists "Users can update own profile" on public.profiles;
create policy "Users can update own profile"
  on public.profiles for update using (auth.uid() = id) with check (auth.uid() = id);

-- Explicit table privileges (Supabase's default grants cover this too; RLS
-- above decides which rows). profiles_guard (marketplace.sql) keeps role and
-- kyc_status out of a user's reach.
grant select, insert, update on public.profiles to authenticated;

-- ------------------------------------------------------------------------------
-- 2. EQUIPMENT RENTAL CATALOG (marketplace.sql adds the admin-edited columns)
-- ------------------------------------------------------------------------------
create table if not exists public.equipment (
    id uuid default uuid_generate_v4() primary key,
    title text not null,
    category text not null,                       -- 'Mobility', 'Respiratory', …
    condition text not null default 'Brand New',  -- 'Brand New', 'Refurbished · Grade A'
    daily_rate numeric(10, 2) not null,
    monthly_rate numeric(10, 2) not null,
    deposit_amount numeric(10, 2) not null,
    stock_quantity integer default 10,
    photo_url text,
    specifications jsonb default '{}'::jsonb,
    is_available boolean default true,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null
);

alter table public.equipment enable row level security;

-- ------------------------------------------------------------------------------
-- 3. STORAGE BUCKETS (policies in marketplace.sql / orders.sql)
-- ------------------------------------------------------------------------------
insert into storage.buckets (id, name, public) values
  ('kyc-documents', 'kyc-documents', false),     -- partner KYC & registration certificates
  ('avatars', 'avatars', true),                  -- partner profile photos
  ('centre-photos', 'centre-photos', true),      -- care centre photos
  ('equipment-images', 'equipment-images', true) -- admin catalog images
on conflict (id) do nothing;
