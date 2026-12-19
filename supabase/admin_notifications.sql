-- ==============================================================================
-- ALLCURO — ADMIN-SENT NOTIFICATIONS (announcements, offers, reminders)
-- Run after push.sql (file 11). Safe to re-run.
--
-- The admin panel's "Send Notifications" page calls admin_send_notification().
-- It writes one row per recipient into public.notifications, so each person
-- sees it in their in-app inbox AND gets a push (push.sql's trigger), exactly
-- like the automatic booking / payout notifications.
--
-- Who may send: the full admin, or a sub-admin with the 'notifications' section.
-- Every send is logged in public.admin_broadcasts.
-- ==============================================================================

create table if not exists public.admin_broadcasts (
    id uuid primary key default gen_random_uuid(),
    created_by uuid references public.profiles(id) on delete set null,
    target text not null check (target in ('user', 'all_customers', 'all_partners')),
    audience text not null check (audience in ('customer', 'partner')),
    partner_kind text,                    -- all_partners only: null = every kind
    user_id uuid references auth.users(id) on delete set null, -- target = 'user'
    title text not null,
    body text not null default '',
    link text not null default '',
    recipients integer not null default 0,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null
);

create index if not exists admin_broadcasts_created_idx on public.admin_broadcasts (created_at desc);

alter table public.admin_broadcasts enable row level security;
revoke all on public.admin_broadcasts from anon;
drop policy if exists "Broadcasts: notification staff read" on public.admin_broadcasts;
create policy "Broadcasts: notification staff read"
  on public.admin_broadcasts for select to authenticated
  using (has_admin_section('notifications'));
grant select on public.admin_broadcasts to authenticated;
-- Rows are written only by admin_send_notification (security definer).

-- People the sender can pick for a one-person message: name / phone / email
-- search over customers and partners (not admin staff).
create or replace function public.admin_find_recipients(p_query text)
returns table (user_id uuid, full_name text, phone text, email text, role text, partner_name text, partner_kind text)
language plpgsql stable security definer set search_path = public as $$
declare
  q text := '%' || lower(trim(coalesce(p_query, ''))) || '%';
begin
  if not has_admin_section('notifications') then raise exception 'Admins only.'; end if;
  if length(trim(coalesce(p_query, ''))) < 2 then return; end if;
  return query
    select p.id, p.full_name, p.phone, p.email, p.role,
           (select pa.display_name from partners pa where pa.user_id = p.id order by pa.created_at limit 1),
           (select pa.kind from partners pa where pa.user_id = p.id order by pa.created_at limit 1)
    from profiles p
    where p.role <> 'admin'
      and not exists (select 1 from admin_staff s where s.user_id = p.id)
      and (lower(coalesce(p.full_name, '')) like q or lower(coalesce(p.phone, '')) like q
           or lower(coalesce(p.email, '')) like q
           or exists (select 1 from partners pa where pa.user_id = p.id and lower(pa.display_name) like q))
    order by p.full_name
    limit 20;
end $$;

revoke all on function public.admin_find_recipients(text) from public, anon;
grant execute on function public.admin_find_recipients(text) to authenticated;

-- Sends a notification. Returns how many people it went to.
--   p_target 'user'          → p_user, shown in the app given by p_audience
--            'all_customers' → every customer account
--            'all_partners'  → every partner not suspended (optionally one kind)
-- p_link: an in-app path ('/services/…') or an https:// URL; '' for none.
create or replace function public.admin_send_notification(
  p_target text, p_title text, p_body text default '', p_link text default '',
  p_user uuid default null, p_audience text default 'customer', p_partner_kind text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare
  t text := trim(coalesce(p_title, ''));
  b text := trim(coalesce(p_body, ''));
  l text := trim(coalesce(p_link, ''));
  aud text;
  n integer := 0;
begin
  -- Staff with the Customers section may message one customer from their page.
  if not (has_admin_section('notifications') or (p_target = 'user' and has_admin_section('customers'))) then
    raise exception 'Admins only.';
  end if;
  if length(t) < 2 or length(t) > 80 then raise exception 'The title must be 2–80 characters.'; end if;
  if length(b) > 500 then raise exception 'The message can be at most 500 characters.'; end if;
  if l <> '' and l !~ '^(/|https://)' then raise exception 'The link must start with / or https://'; end if;
  if p_partner_kind is not null and p_partner_kind not in ('nurse', 'doctor', 'physiotherapist', 'caregiver', 'centre') then
    raise exception 'Unknown partner type.';
  end if;

  if p_target = 'user' then
    aud := case when p_audience = 'partner' then 'partner' else 'customer' end;
    if p_user is null or not exists (select 1 from profiles where id = p_user) then
      raise exception 'Pick who to send it to.';
    end if;
    insert into notifications (user_id, audience, kind, title, body, link, event)
    values (p_user, aud, 'general', t, b, l, 'admin_message');
    n := 1;
  elsif p_target = 'all_customers' then
    aud := 'customer';
    insert into notifications (user_id, audience, kind, title, body, link, event)
    select p.id, aud, 'general', t, b, l, 'admin_broadcast'
    from profiles p
    where p.role = 'customer'
      and not exists (select 1 from admin_staff s where s.user_id = p.id);
    get diagnostics n = row_count;
  elsif p_target = 'all_partners' then
    aud := 'partner';
    insert into notifications (user_id, audience, kind, title, body, link, event)
    select distinct pa.user_id, aud, 'general', t, b, l, 'admin_broadcast'
    from partners pa
    where pa.status <> 'suspended'
      and (p_partner_kind is null or pa.kind = p_partner_kind);
    get diagnostics n = row_count;
  else
    raise exception 'Unknown target.';
  end if;

  insert into admin_broadcasts (created_by, target, audience, partner_kind, user_id, title, body, link, recipients)
  values (auth.uid(), p_target, aud, case when p_target = 'all_partners' then p_partner_kind end,
          case when p_target = 'user' then p_user end, t, b, l, n);
  return n;
end $$;

revoke all on function public.admin_send_notification(text, text, text, text, uuid, text, text) from public, anon;
grant execute on function public.admin_send_notification(text, text, text, text, uuid, text, text) to authenticated;
