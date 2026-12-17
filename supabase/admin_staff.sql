-- ==============================================================================
-- ALLCURO — SUB-ADMINS (admin panel "Team")
--
-- The full admin (profiles.role = 'admin') creates sub-admin logins in the
-- admin panel and ticks the sections each one may open. Accounts are created
-- by the Edge Function `admin-users` (service role); this file only holds the
-- rules. Run after account_deletion.sql (file 9). Safe to re-run.
--
-- Where the pieces live:
--   public.admin_staff, is_admin_staff(), has_admin_section(), admin_recipients()
--     → schema.sql, because the policies in every other file call them.
--   Each policy / admin function names the section that governs it, e.g.
--     orders RPCs → has_admin_section('orders'),
--     partner approval → has_admin_section('verification').
--   is_admin() still means FULL admin only (roles, profiles, this table).
--
-- Sections (same ids as the admin panel):
--   orders, verification, live_ops, centres_beds, payouts, compliance,
--   analytics, services, equipment, medicines, coupons, content, notifications,
--   customers
-- ==============================================================================

do $$
begin
  if to_regclass('public.admin_staff') is null or to_regprocedure('public.has_admin_section(text[])') is null then
    raise exception 'Re-run supabase/schema.sql first: it creates public.admin_staff and has_admin_section().';
  end if;
end $$;

-- updated_at, and only the full admin (or the service role / SQL editor) writes.
create or replace function public.admin_staff_touch()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.updated_at := timezone('utc'::text, now());
  return new;
end $$;

drop trigger if exists admin_staff_touch on public.admin_staff;
create trigger admin_staff_touch before update on public.admin_staff
  for each row execute procedure public.admin_staff_touch();

alter table public.admin_staff enable row level security;

drop policy if exists "Staff read own row, admin all" on public.admin_staff;
create policy "Staff read own row, admin all"
  on public.admin_staff for select to authenticated
  using (user_id = auth.uid() or is_admin());

drop policy if exists "Admin manages staff" on public.admin_staff;
create policy "Admin manages staff"
  on public.admin_staff for all to authenticated
  using (is_admin()) with check (is_admin());

revoke all on public.admin_staff from anon;
grant select, insert, update, delete on public.admin_staff to authenticated;

-- What the signed-in user may do in the admin panel:
--   { role: 'admin' | 'staff' | 'none', sections: [...], name }
-- Full admins get every section; an inactive sub-admin gets 'none'.
create or replace function public.my_admin_access()
returns jsonb language sql stable security definer set search_path = public as $$
  select case
    when public.is_admin() then jsonb_build_object(
      'role', 'admin', 'name', coalesce((select full_name from profiles where id = auth.uid()), ''),
      'sections', to_jsonb(array['orders', 'verification', 'live_ops', 'centres_beds', 'payouts', 'compliance',
                                 'analytics', 'services', 'equipment', 'medicines', 'coupons', 'content',
                                 'notifications', 'customers']))
    when exists (select 1 from admin_staff where user_id = auth.uid() and is_active) then (
      select jsonb_build_object('role', 'staff', 'name', s.full_name, 'sections', to_jsonb(s.sections))
      from admin_staff s where s.user_id = auth.uid())
    else jsonb_build_object('role', 'none', 'name', '', 'sections', '[]'::jsonb)
  end;
$$;

revoke all on function public.my_admin_access() from public, anon;
grant execute on function public.my_admin_access() to authenticated;
grant execute on function public.is_admin_staff() to authenticated;
grant execute on function public.has_admin_section(text[]) to authenticated;
