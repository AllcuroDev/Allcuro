-- ==============================================================================
-- ALLCURO — CUSTOMERS PANEL + TEST ACCOUNTS
-- Run after admin_notifications.sql (file 12). Safe to re-run.
--
-- Admin panel → Customers (section 'customers'): every customer with their
-- orders, saved addresses, a message to them, and three account switches:
--   tester   profiles.is_tester — see "Testing" below
--   blocked  profiles.is_blocked — can sign in, can't book (payments function)
--   note     profiles.admin_note — internal, never shown to the customer
--
-- Testing (no separate environment; testers use the real app and website):
--   • A tester customer pays ₹1 for any booking (payments function adds a
--     "Test account price" line; Cashfree charges a real ₹1). The order is
--     marked orders.is_test.
--   • Test partners (partners.is_tester) are listed only to tester customers,
--     and testers see only test partners (can_see_partner, marketplace.sql).
--     admin_assign_partner pairs test bookings with test partners only.
--   • Test orders run the whole flow (OTPs, live location, notifications,
--     visit report, SOS) but never create partner earnings, so no payout.
--   • The admin's revenue figures (Overview, analytics, payouts ledger) leave
--     test orders out.
--
-- Columns live with their tables: profiles flags in schema.sql, partners.is_tester
-- in marketplace.sql, orders.is_test in orders.sql. Guards: profiles_flags_guard
-- and partners_guard (marketplace.sql).
-- ==============================================================================

do $$
begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'orders' and column_name = 'is_test') then
    raise exception 'Re-run schema.sql, marketplace.sql, orders.sql and features.sql first (they add the tester columns).';
  end if;
end $$;

-- ------------------------------------------------------------------------------
-- Read access for staff with the Customers section (added to the existing
-- policies, which stay as they are).
-- ------------------------------------------------------------------------------
drop policy if exists "Orders: customers staff read" on public.orders;
create policy "Orders: customers staff read"
  on public.orders for select to authenticated
  using (has_admin_section('customers'));

drop policy if exists "Addresses: customers staff read" on public.customer_addresses;
create policy "Addresses: customers staff read"
  on public.customer_addresses for select to authenticated
  using (has_admin_section('customers'));

drop policy if exists "Order events: customers staff read" on public.order_events;
create policy "Order events: customers staff read"
  on public.order_events for select to authenticated
  using (has_admin_section('customers'));

-- ------------------------------------------------------------------------------
-- The customer list: every customer account (not partners, not admin staff)
-- with their booking totals. p_filter: all | testers | blocked | booked | never.
-- Paid totals and order counts leave out unpaid checkouts.
-- ------------------------------------------------------------------------------
drop function if exists public.admin_customers(text, text, integer);
create or replace function public.admin_customers(p_query text default '', p_filter text default 'all', p_limit integer default 500)
returns table (
  id uuid, full_name text, phone text, email text, city text, avatar_url text,
  created_at timestamp with time zone, is_tester boolean, is_blocked boolean, admin_note text,
  orders_count integer, paid_total numeric, last_order_at timestamp with time zone, active_orders integer)
language plpgsql stable security definer set search_path = public as $$
declare
  q text := '%' || lower(trim(coalesce(p_query, ''))) || '%';
  d text := regexp_replace(coalesce(p_query, ''), '\D', '', 'g');
begin
  if not has_admin_section('customers') then raise exception 'Admins only.'; end if;
  return query
    with stats as (
      select o.customer_id,
             count(*) filter (where o.payment_status in ('paid', 'refunded'))::integer as n,
             coalesce(sum(o.amount) filter (where o.payment_status = 'paid'), 0)::numeric as paid,
             max(o.created_at) as last_at,
             count(*) filter (where o.payment_status = 'paid'
                              and o.status not in ('completed', 'cancelled'))::integer as active
      from orders o
      where o.customer_id is not null
      group by o.customer_id
    )
    select p.id, p.full_name, p.phone, p.email, p.city, p.avatar_url, p.created_at,
           p.is_tester, p.is_blocked, p.admin_note,
           coalesce(s.n, 0), coalesce(s.paid, 0), s.last_at, coalesce(s.active, 0)
    from profiles p
    left join stats s on s.customer_id = p.id
    where p.role = 'customer'
      and not exists (select 1 from admin_staff a where a.user_id = p.id)
      and not exists (select 1 from partners pa where pa.user_id = p.id)
      and (trim(coalesce(p_query, '')) = ''
           or lower(coalesce(p.full_name, '')) like q
           or lower(coalesce(p.email, '')) like q
           or (length(d) >= 3 and regexp_replace(coalesce(p.phone, ''), '\D', '', 'g') like '%' || d || '%')
           or exists (select 1 from orders o where o.customer_id = p.id and lower(o.code) like q))
      and case coalesce(p_filter, 'all')
            when 'testers' then p.is_tester
            when 'blocked' then p.is_blocked
            when 'booked' then coalesce(s.n, 0) > 0
            when 'never' then coalesce(s.n, 0) = 0
            else true
          end
    order by coalesce(s.last_at, p.created_at) desc
    limit greatest(1, least(coalesce(p_limit, 500), 2000));
end $$;

revoke all on function public.admin_customers(text, text, integer) from public, anon;
grant execute on function public.admin_customers(text, text, integer) to authenticated;

-- ------------------------------------------------------------------------------
-- Change a customer's switches. Pass null to leave one as it is.
-- ------------------------------------------------------------------------------
drop function if exists public.admin_update_customer(uuid, boolean, boolean, text);
create or replace function public.admin_update_customer(
  p_user uuid, p_is_tester boolean default null, p_is_blocked boolean default null, p_admin_note text default null)
returns public.profiles language plpgsql security definer set search_path = public as $$
declare
  r profiles;
begin
  if not has_admin_section('customers') then raise exception 'Admins only.'; end if;
  select * into r from profiles where id = p_user;
  if not found then raise exception 'Customer not found.'; end if;
  if r.role = 'admin' or exists (select 1 from admin_staff a where a.user_id = p_user) then
    raise exception 'Admin accounts can''t be changed here.';
  end if;
  if p_admin_note is not null and length(p_admin_note) > 2000 then
    raise exception 'The note can be at most 2000 characters.';
  end if;
  update profiles set
    is_tester = coalesce(p_is_tester, is_tester),
    is_blocked = coalesce(p_is_blocked, is_blocked),
    admin_note = coalesce(trim(p_admin_note), admin_note)
  where id = p_user
  returning * into r;
  return r;
end $$;

revoke all on function public.admin_update_customer(uuid, boolean, boolean, text) from public, anon;
grant execute on function public.admin_update_customer(uuid, boolean, boolean, text) to authenticated;

-- ------------------------------------------------------------------------------
-- Make a partner a test partner (or a real one again). Staff with Partners &
-- Approvals or Customers. A partner busy on a visit of the other kind can't
-- switch until it ends.
-- ------------------------------------------------------------------------------
drop function if exists public.admin_set_partner_tester(uuid, boolean);
create or replace function public.admin_set_partner_tester(p_partner uuid, p_on boolean)
returns public.partners language plpgsql security definer set search_path = public as $$
declare
  p partners;
begin
  if not has_admin_section('verification', 'customers') then raise exception 'Admins only.'; end if;
  select * into p from partners where id = p_partner;
  if not found then raise exception 'Partner not found.'; end if;
  if p.is_tester is not distinct from p_on then return p; end if;
  if exists (select 1 from orders o
             where o.partner_id = p.id and o.is_test is distinct from p_on
               and o.status in ('assigned', 'en_route', 'arrived', 'in_progress')) then
    raise exception '% has an open visit. Switch after it ends, or reassign it first.', p.display_name;
  end if;
  -- partners_guard keeps is_tester for anyone but the database itself.
  perform set_config('allcuro.system', 'on', true);
  update partners set is_tester = coalesce(p_on, false) where id = p.id returning * into p;
  perform set_config('allcuro.system', '', true);
  return p;
end $$;

revoke all on function public.admin_set_partner_tester(uuid, boolean) from public, anon;
grant execute on function public.admin_set_partner_tester(uuid, boolean) to authenticated;
