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
--   (seed_faqs.sql            optional: starter FAQs when the table is empty)
-- A project that ran the FIRST schema (user_role enum, nurses / bookings…
-- tables) runs migrations/2026-12-01_roles_and_cleanup.sql once first, then
-- files 1–8 in order.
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
    nullif(new.phone, ''),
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
       nullif(u.phone, ''), u.email, u.raw_user_meta_data->>'avatar_url'
from auth.users u
on conflict (id) do nothing;

-- Is the signed-in user an admin? Used by every admin policy and function.
create or replace function public.is_admin()
returns boolean as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$ language sql stable security definer set search_path = public;

alter table public.profiles enable row level security;

drop policy if exists "Users can view own profile or admin can view all" on public.profiles;
create policy "Users can view own profile or admin can view all"
  on public.profiles for select using (auth.uid() = id or is_admin());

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
