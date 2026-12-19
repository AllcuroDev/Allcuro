-- ==============================================================================
-- ALLCURO — Centre admissions (care centre ⇄ its booked admissions)
-- Run after features.sql (order: schema → services → marketplace → coupons →
-- orders → features → centre_admissions). Safe to re-run.
--
-- A centre order (`orders.type = 'centre'`) names its centre in
-- `item->>'partnerId'` (set by the payments function); `orders.partner_id`
-- stays null because that column means "the visit's assigned partner".
-- This file lets the booked centre:
--   • read its own admissions (and their order_events, via the existing policy),
--   • answer a paid admission: accept (→ status 'confirmed'), decline or
--     waitlist (status unchanged; the admin follows up / refunds),
--   • get a notification when a new admission is paid or cancelled.
-- Admins get a notification when a centre declines or waitlists.
-- ==============================================================================

do $$ begin
  if to_regclass('public.orders') is null then raise exception 'Run supabase/orders.sql first.'; end if;
  if to_regprocedure('public.notify(uuid, text, text, text, text, uuid, text, text)') is null then
    raise exception 'Run supabase/features.sql first.';
  end if;
end $$;

-- 1. The centre's answer ---------------------------------------------------------
alter table public.orders add column if not exists centre_response text;
alter table public.orders add column if not exists centre_response_note text not null default '';
alter table public.orders add column if not exists centre_response_at timestamp with time zone;

alter table public.orders drop constraint if exists orders_centre_response_check;
alter table public.orders add constraint orders_centre_response_check
  check (centre_response is null or centre_response in ('accepted', 'declined', 'waitlisted'));

-- The booked centre's partners.id for an order (null for other types).
create or replace function public.order_centre_id(o public.orders)
returns uuid language sql immutable as $$
  select case when o.type = 'centre' then nullif(o.item->>'partnerId', '')::uuid end;
$$;

create index if not exists orders_centre_idx on public.orders ((nullif(item->>'partnerId', '')))
  where type = 'centre';

-- 2. Read access ------------------------------------------------------------------
-- Same as orders.sql, plus: a centre reads the admissions booked with it.
-- (Compared as text so an odd item->>'partnerId' on any row can never make
-- the cast — and so every orders query — fail.)
drop policy if exists "Orders: customer, assigned partner, admin read" on public.orders;
create policy "Orders: customer, assigned partner, admin read"
  on public.orders for select to authenticated
  using (customer_id = auth.uid() or has_admin_section('orders', 'live_ops', 'payouts', 'centres_beds', 'analytics')
         or partner_id in (select my_partner_ids())
         or (type = 'centre' and nullif(item->>'partnerId', '') in (select id::text from my_partner_ids() as id)));

-- 3. Answer an admission ------------------------------------------------------------
-- p_response: 'accepted' | 'declined' | 'waitlisted'. Only for paid admissions
-- that are still open (paid / confirmed). Accepting moves the order to
-- 'confirmed' (customer is notified by orders_notify). Declining / waitlisting
-- keeps the status and logs an order_events row so the admin sees it.
create or replace function public.centre_respond_admission(p_order uuid, p_response text, p_note text default '')
returns public.orders language plpgsql security definer set search_path = public as $$
declare
  o orders;
  note text := left(trim(coalesce(p_note, '')), 500);
  adm record;
begin
  if p_response not in ('accepted', 'declined', 'waitlisted') then
    raise exception 'Choose accept, decline or waitlist.';
  end if;
  select * into o from orders where id = p_order for update;
  if not found or o.type <> 'centre'
     or order_centre_id(o) is null or order_centre_id(o) not in (select my_partner_ids()) then
    raise exception 'This admission isn’t booked with your centre.';
  end if;
  if o.payment_status <> 'paid' or o.status not in ('paid', 'confirmed') then
    raise exception 'This admission can’t be changed any more.';
  end if;
  if p_response = 'declined' and note = '' then
    raise exception 'Tell us why you’re declining.';
  end if;

  perform _act('partner', note);
  update orders set
    centre_response = p_response,
    centre_response_note = note,
    centre_response_at = now(),
    status = case when p_response = 'accepted' then 'confirmed' else status end
  where id = o.id returning * into o;

  -- Status didn't change for decline / waitlist, so orders_track logged nothing.
  if p_response <> 'accepted' then
    insert into order_events (order_id, status, actor, note)
    values (o.id, o.status, 'partner',
            case p_response when 'declined' then 'Declined by centre' else 'Waitlisted by centre' end
            || coalesce(': ' || nullif(note, ''), ''));
    -- The care desk follows up with the family (rebook / refund).
    for adm in select id from admin_recipients('orders') as id loop
      perform notify(adm.id, 'admin', 'order',
        case p_response when 'declined' then 'Centre declined · ' else 'Centre waitlisted · ' end || o.code,
        coalesce(nullif(note, ''), o.title), o.id, '', p_event => 'centre_response');
    end loop;
  end if;
  return o;
end $$;
revoke all on function public.centre_respond_admission(uuid, text, text) from public, anon;
grant execute on function public.centre_respond_admission(uuid, text, text) to authenticated;

-- 4. Tell the centre about a new paid admission, and when one is cancelled ------------------------------------
create or replace function public.orders_notify_centre()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  centre_user uuid;
begin
  if new.type <> 'centre' or new.status is not distinct from old.status then return new; end if;
  select user_id into centre_user from partners where id = order_centre_id(new);
  if new.status = 'paid' then
    perform notify(centre_user, 'partner', 'order', 'New admission · ' || new.code,
      new.title || coalesce(' · ' || nullif(new.slot, ''), ''), new.id, '/centre/requests', p_event => 'admission_new');
  elsif new.status = 'cancelled' and old.status in ('paid', 'confirmed', 'in_progress') then
    perform notify(centre_user, 'partner', 'order', 'Admission cancelled · ' || new.code,
      coalesce(nullif(new.cancel_reason, ''), new.title), new.id, '/centre/requests', p_event => 'admission_cancelled');
  end if;
  return new;
end $$;

drop trigger if exists orders_notify_centre on public.orders;
create trigger orders_notify_centre after update of status on public.orders
  for each row execute procedure public.orders_notify_centre();
