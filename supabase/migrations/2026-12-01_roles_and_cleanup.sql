-- ==============================================================================
-- MIGRATION 2026-12-01 — account roles + remove the first-draft tables
--
-- For a project that already ran the original schema.sql. Run this ONCE in the
-- SQL editor, then run every file (they are re-runnable, in this order):
--   schema.sql → services.sql → marketplace.sql → coupons.sql → orders.sql →
--   features.sql → centre_admissions.sql → account_deletion.sql
-- (Running it again is harmless.)
--
-- 1. profiles.role: the `user_role` enum ('customer','nurse','centre','admin')
--    becomes text with a check that also allows 'doctor' and 'physiotherapist'.
--    (Text, not new enum values: Postgres can't use a new enum value in the
--    same transaction that adds it, and the SQL editor runs one transaction.)
--    marketplace.sql then keeps it in step with each partner profile.
-- 2. The first-draft tables nothing uses any more — nurses, home_care_centres,
--    bookings, kyc_documents, compliance_alerts (+ view), payout_splits — were
--    replaced by partners / orders / partners.details. Each is dropped when
--    empty; if it holds rows it is renamed legacy_<name> instead, so no data
--    is lost. Their enum types are dropped once nothing uses them.
-- ==============================================================================

-- 1. ROLES ------------------------------------------------------------------------
-- Policies that mention profiles.role must go before its type can change.
drop policy if exists "Users can create own profile" on public.profiles;

-- The old sign-up trigger casts to user_role; swap in a text version first.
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

do $$
begin
  if (select data_type from information_schema.columns
      where table_schema = 'public' and table_name = 'profiles' and column_name = 'role') = 'USER-DEFINED' then
    alter table public.profiles alter column role drop default;
    alter table public.profiles alter column role type text using role::text;
  end if;
end $$;

alter table public.profiles alter column role set default 'customer';
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('customer', 'nurse', 'doctor', 'physiotherapist', 'centre', 'admin'));

create or replace function public.is_admin()
returns boolean as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin');
$$ language sql stable security definer set search_path = public;

-- Recreated exactly as marketplace.sql defines it.
create policy "Users can create own profile"
  on public.profiles for insert to authenticated
  with check (auth.uid() = id and role = 'customer');

do $$
begin
  drop type if exists public.user_role;
exception when dependent_objects_still_exist then
  raise notice 'user_role is still used somewhere — left in place.';
end $$;

-- 2. FIRST-DRAFT TABLES ------------------------------------------------------------
drop view if exists public.compliance_alerts_with_days;

do $$
declare
  t text;
  n bigint;
begin
  -- Children before parents (payout_splits → bookings → nurses / centres).
  foreach t in array array['payout_splits', 'bookings', 'kyc_documents', 'compliance_alerts', 'nurses', 'home_care_centres'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    execute format('select count(*) from public.%I', t) into n;
    if n = 0 then
      execute format('drop table public.%I cascade', t);
      raise notice 'Dropped unused table %', t;
    else
      execute format('alter table public.%I rename to %I', t, 'legacy_' || t);
      raise notice 'Kept % rows of % as legacy_%', n, t, t;
    end if;
  end loop;
end $$;

do $$
declare
  ty text;
begin
  foreach ty in array array['booking_status', 'provider_type', 'payout_status', 'alert_severity'] loop
    begin
      execute format('drop type if exists public.%I', ty);
    exception when dependent_objects_still_exist then
      raise notice 'Type % is still used by a legacy_ table — left in place.', ty;
    end;
  end loop;
end $$;

-- Equipment: the column the old table had and the admin panel still reads.
alter table public.equipment add column if not exists is_available boolean default true;
