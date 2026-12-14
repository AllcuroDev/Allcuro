-- ==============================================================================
-- ALLCURO — Delete my account (customers and partners)
-- Run after centre_admissions.sql (order: schema → services → marketplace →
-- coupons → orders → features → centre_admissions → account_deletion).
-- Safe to re-run.
--
-- The Edge Function `account` (allcuro_backend/supabase/functions/account)
-- does the deletion with the service role:
--   1. account_deletion_blockers(uid)   — refuses while something is still open
--   2. prepare_account_deletion(uid)    — scrubs personal data kept on records
--   3. removes the user's files (avatars, centre-photos, kyc-documents,
--      prescriptions under `<uid>/…`)
--   4. auth.admin.deleteUser(uid)       — cascades profile, partner rows,
--      addresses, notifications, offerings, centre rooms/staff/equipment…
--
-- What is KEPT (anonymised) for tax / accounting / clinical record-keeping:
-- orders and their payments (customer detached, contact + address + patient
-- removed) and partner earnings / payouts (partner detached).
-- Apps call my_account_deletion_blockers() first to explain what's in the way.
-- ==============================================================================

do $$ begin
  if to_regprocedure('public.centre_respond_admission(uuid, text, text)') is null then
    raise exception 'Run supabase/centre_admissions.sql first.';
  end if;
end $$;

-- 1. Keep records when the person goes ------------------------------------------
alter table public.orders alter column customer_id drop not null;
alter table public.orders drop constraint if exists orders_customer_id_fkey;
alter table public.orders add constraint orders_customer_id_fkey
  foreign key (customer_id) references auth.users(id) on delete set null;

alter table public.partner_earnings alter column partner_id drop not null;
alter table public.partner_earnings drop constraint if exists partner_earnings_partner_id_fkey;
alter table public.partner_earnings add constraint partner_earnings_partner_id_fkey
  foreign key (partner_id) references public.partners(id) on delete set null;

alter table public.partner_payouts alter column partner_id drop not null;
alter table public.partner_payouts drop constraint if exists partner_payouts_partner_id_fkey;
alter table public.partner_payouts add constraint partner_payouts_partner_id_fkey
  foreign key (partner_id) references public.partners(id) on delete set null;

alter table public.orders add column if not exists customer_deleted_at timestamp with time zone;

-- 2. What stops a deletion right now ------------------------------------------------
-- Human-readable reasons; empty array = OK to delete.
create or replace function public.account_deletion_blockers(p_user uuid)
returns text[] language plpgsql stable security definer set search_path = public as $$
declare
  out text[] := '{}';
  n integer;
  owed numeric;
begin
  if exists (select 1 from profiles where id = p_user and role = 'admin') then
    return array['Admin accounts can’t be deleted from the app. Ask another admin to remove it.'];
  end if;
  if exists (select 1 from admin_staff where user_id = p_user) then
    return array['Team (sub-admin) accounts are removed by the ALLCURO admin from the admin panel.'];
  end if;

  select count(*) into n from orders
  where customer_id = p_user and payment_status = 'paid'
    and status in ('paid', 'assigned', 'confirmed', 'en_route', 'arrived', 'in_progress');
  if n > 0 then
    out := array_append(out, format('You have %s active booking(s). Wait until they are completed, or ask the care desk to cancel them.', n));
  end if;

  select count(*) into n from orders o
  where o.status in ('assigned', 'confirmed', 'en_route', 'arrived', 'in_progress')
    and (o.partner_id in (select id from partners where user_id = p_user)
         or (o.type = 'centre' and nullif(o.item->>'partnerId', '') in (select id::text from partners where user_id = p_user)));
  if n > 0 then
    out := array_append(out, format('You have %s visit(s) or admission(s) in progress. Finish them, or ask ALLCURO to reassign them.', n));
  end if;

  select count(*) into n from orders o
  where o.type = 'centre' and o.status = 'paid' and o.payment_status = 'paid'
    and coalesce(o.centre_response, '') <> 'declined'
    and nullif(o.item->>'partnerId', '') in (select id::text from partners where user_id = p_user);
  if n > 0 then
    out := array_append(out, format('You have %s admission request(s) waiting for your answer. Accept or decline them first.', n));
  end if;

  select coalesce(sum(amount), 0) into owed from partner_earnings
  where partner_id in (select id from partners where user_id = p_user)
    and status in ('pending', 'processing', 'on_hold');
  if owed > 0 then
    out := array_append(out, format('ALLCURO still owes you ₹%s in earnings. We’ll settle it first — contact the care desk.', owed));
  end if;

  select count(*) into n from sos_alerts where raised_by = p_user and status <> 'resolved';
  if n > 0 then
    out := array_append(out, 'An SOS alert you raised is still open.');
  end if;
  return out;
end $$;
revoke all on function public.account_deletion_blockers(uuid) from public, anon, authenticated;
grant execute on function public.account_deletion_blockers(uuid) to service_role;

-- For the signed-in user (apps show these before the confirm button).
create or replace function public.my_account_deletion_blockers()
returns text[] language sql stable security definer set search_path = public as $$
  select case when auth.uid() is null then array['Sign in first.']
              else account_deletion_blockers(auth.uid()) end;
$$;
revoke all on function public.my_account_deletion_blockers() from public, anon;
grant execute on function public.my_account_deletion_blockers() to authenticated;

-- 3. Scrub personal data that stays on kept records --------------------------------
-- Service role only (the `account` Edge Function). Raises if blocked.
create or replace function public.prepare_account_deletion(p_user uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  why text[];
begin
  why := account_deletion_blockers(p_user);
  if array_length(why, 1) > 0 then
    raise exception '%', array_to_string(why, ' ');
  end if;

  perform set_config('allcuro.system', 'on', true);

  -- Orders: keep the money trail, drop who / where / patient details.
  update orders set
    contact_name = 'Deleted user',
    contact_phone = '',
    address = '',
    locality = '',
    lat = null,
    lng = null,
    patient = '{}'::jsonb,
    customer_deleted_at = now()
  where customer_id = p_user;

  -- Live locations / SOS pins of the partner.
  delete from partner_locations where partner_id in (select id from partners where user_id = p_user);
end $$;
revoke all on function public.prepare_account_deletion(uuid) from public, anon, authenticated;
grant execute on function public.prepare_account_deletion(uuid) to service_role;
