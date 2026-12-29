-- ==============================================================================
-- ALLCURO — EMAIL NOTIFICATIONS (Brevo)
-- Run after customers.sql (file 13). Safe to re-run. Setup steps: EMAIL_SETUP.md.
--
-- Every in-app notification carries an `event` (features.sql notify(…, p_event)).
-- The admin picks which events are ALSO sent by email (Admin panel → Send
-- Notifications → Emails, section 'notifications'):
--
--   email_settings     One row: master on/off, website URL used for buttons in
--                      the email, footer line (company name / address).
--   email_senders      The From addresses the admin can use (e.g. no-reply@ for
--                      automatic emails, care@ for messages from the team). Each
--                      must be a sender / domain verified in Brevo. One is the
--                      default.
--   email_events       One row per event: on/off, which sender (null = default)
--                      and an optional Brevo template id (designed in Brevo's
--                      editor; null = ALLCURO's built-in layout). The list is
--                      seeded here; re-running keeps the admin's choices.
--   email_log          Every email the `email` Edge Function sent, failed or
--                      skipped (newest first in the panel).
--   private.email_config  The `email` function URL + shared secret (same idea as
--                      private.push_config). Until filled in, nothing is sent.
--   notifications_email  AFTER INSERT trigger on notifications: when emails are
--                      on, the event is on and the recipient has an email address,
--                      queues an async call (pg_net) to the `email` function. A
--                      failure never blocks the notification itself.
--
-- Recipient address: customers and admins → profiles.email; partners →
-- partners.email when filled, else profiles.email. No address → no email.
-- ==============================================================================

do $$
begin
  if not exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'notifications' and column_name = 'event') then
    raise exception 'Run supabase/features.sql first: it adds notifications.event.';
  end if;
  if to_regprocedure('public.has_admin_section(text[])') is null then
    raise exception 'Run supabase/admin_staff.sql first.';
  end if;
end $$;

do $$
begin
  create extension if not exists pg_net;
exception when others then
  raise notice 'pg_net not available (%): emails will not be sent from this database.', sqlerrm;
end $$;

-- ------------------------------------------------------------------------------
-- 1. SETTINGS (single row)
-- ------------------------------------------------------------------------------
create table if not exists public.email_settings (
    id boolean primary key default true check (id),
    enabled boolean not null default false,
    site_url text not null default 'https://www.allcuro.com',
    footer_note text not null default '',
    updated_by uuid references auth.users(id) on delete set null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null,
    constraint email_settings_site_url check (site_url ~ '^https://[^\s/]+')
);
alter table public.email_settings add column if not exists footer_note text not null default '';
insert into public.email_settings (id) values (true) on conflict (id) do nothing;

-- ------------------------------------------------------------------------------
-- 1b. SENDERS — the From addresses. Exactly one is the default.
-- ------------------------------------------------------------------------------
create table if not exists public.email_senders (
    id uuid primary key default gen_random_uuid(),
    label text not null,                       -- admin-only name, e.g. 'No-reply'
    name text not null,                        -- shown in the inbox, e.g. 'ALLCURO'
    email text not null unique,
    reply_to text not null default '',         -- where replies go ('' = to the sender)
    is_default boolean not null default false,
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null,
    constraint email_senders_label check (length(btrim(label)) between 1 and 40),
    constraint email_senders_name check (length(btrim(name)) between 1 and 70),
    constraint email_senders_email check (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    constraint email_senders_reply_to check (reply_to = '' or reply_to ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$')
);
create unique index if not exists email_senders_one_default on public.email_senders (is_default) where is_default;

-- First run only: no-reply for automatic emails, the care desk for team messages.
-- (The single sender that used to live on email_settings is replaced by these.)
do $$
begin
  if not exists (select 1 from public.email_senders) then
    insert into public.email_senders (label, name, email, reply_to, is_default) values
      ('No-reply', 'ALLCURO', 'no-reply@allcuro.com', 'care@allcuro.com', true),
      ('Care desk', 'ALLCURO Care', 'care@allcuro.com', '', false);
    perform set_config('allcuro.email_senders_seeded', 'on', false);
  end if;
end $$;
alter table public.email_settings drop column if exists sender_name;
alter table public.email_settings drop column if exists sender_email;
alter table public.email_settings drop column if exists reply_to;

-- ------------------------------------------------------------------------------
-- 2. EVENTS — which notifications also go out by email
-- ------------------------------------------------------------------------------
create table if not exists public.email_events (
    event text primary key,
    audience text not null check (audience in ('customer', 'partner', 'admin')),
    label text not null,
    description text not null default '',
    enabled boolean not null default false,
    sender_id uuid references public.email_senders(id) on delete set null,   -- null = default sender
    brevo_template_id integer check (brevo_template_id is null or brevo_template_id > 0),
    sort_order integer not null default 0,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);
alter table public.email_events add column if not exists sender_id uuid references public.email_senders(id) on delete set null;
alter table public.email_events add column if not exists brevo_template_id integer
  check (brevo_template_id is null or brevo_template_id > 0);

-- Defaults: what a customer / partner would expect in their mailbox is on;
-- the minute-by-minute visit updates (on the way, arrived, started) and
-- admin broadcasts are off. Re-running updates wording, never the switches.
insert into public.email_events (event, audience, label, description, enabled, sort_order) values
  ('booking_paid',              'customer', 'Booking confirmed (payment received)', 'Right after a customer pays for any booking.', true, 10),
  ('partner_assigned',          'customer', 'Professional assigned',                'A nurse / doctor / physio is assigned to their visit.', true, 11),
  ('partner_on_the_way',        'customer', 'Professional on the way',              'The professional started travelling.', false, 12),
  ('partner_arrived',           'customer', 'Professional arrived',                 'The professional reached the address.', false, 13),
  ('visit_started',             'customer', 'Visit / order started',                'Visit started with the OTP, or an order moved to in progress.', false, 14),
  ('order_confirmed',           'customer', 'Order confirmed',                      'Equipment, medicine or care-centre order confirmed.', true, 15),
  ('visit_completed',           'customer', 'Visit completed (report + bill PDFs)', 'Home visit finished. Attaches the visit report and the payment receipt as PDFs.', true, 16),
  ('booking_completed',         'customer', 'Order completed',                      'Equipment, medicine or care-centre order completed — asks them to rate it.', true, 16),
  ('booking_cancelled',         'customer', 'Booking cancelled',                    'A booking was cancelled (with the refund note).', true, 17),
  ('admin_message',             'customer', 'Message from admin (one person)',      'Send Notifications → One person, and messages from the Customers page.', true, 18),
  ('admin_broadcast',           'customer', 'Announcements to all customers',       'Send Notifications → All customers.', false, 19),
  ('profile_updated',           'customer', 'Profile updated',                      'The customer changed their name, email, care location or emergency contact.', true, 20),
  ('visit_assigned',            'partner',  'New visit assigned',                   'Admin assigned a visit to the partner.', true, 30),
  ('visit_reassigned',          'partner',  'Visit moved to another partner',       'A visit was taken off the partner.', true, 31),
  ('visit_cancelled',           'partner',  'Visit cancelled',                      'A visit assigned to the partner was cancelled.', true, 32),
  ('visit_completed_partner',   'partner',  'Visit completed (report PDF)',         'The partner finished a visit. Attaches the visit report as a PDF.', true, 32),
  ('admission_new',             'partner',  'New care-centre admission',            'A family paid for an admission at the centre.', true, 33),
  ('admission_cancelled',       'partner',  'Care-centre admission cancelled',      'A paid admission at the centre was cancelled.', true, 34),
  ('partner_approved',          'partner',  'Profile verified and live',            'Admin approved the partner.', true, 35),
  ('partner_changes_requested', 'partner',  'Changes requested on profile',         'Admin sent the profile back with a note.', true, 36),
  ('site_visit_scheduled',      'partner',  'Site visit scheduled',                 'Admin scheduled a care-centre site visit.', true, 37),
  ('partner_suspended',         'partner',  'Profile paused',                       'Admin suspended the partner.', true, 38),
  ('profile_turned_off',        'partner',  'Profile turned off by ALLCURO',        'Admin switched the partner off (still approved).', true, 39),
  ('profile_reactivated',       'partner',  'Profile active again',                 'Admin switched the partner back on.', true, 40),
  ('payout_paid',               'partner',  'Payout sent to bank',                  'Admin settled a payout.', true, 41),
  ('partner_profile_updated',   'partner',  'Profile or bank details updated',      'The public profile or bank details of an approved partner changed.', true, 41),
  ('sos_update',                'partner',  'SOS acknowledged / resolved',          'Update on an SOS the customer or partner raised (both apps).', false, 42),
  ('sos_raised',                'admin',    'SOS raised',                           'Emails every admin with Live Ops access when someone raises an SOS.', true, 60),
  ('centre_response',           'admin',    'Centre declined or waitlisted',        'Emails admins with Orders access so they can rebook / refund.', true, 61)
on conflict (event) do update set
  audience = excluded.audience, label = excluded.label,
  description = excluded.description, sort_order = excluded.sort_order;

-- When the senders were just created: messages the team writes come from the
-- care desk (people may reply to them); everything else uses the default (no-reply).
update public.email_events e set sender_id = s.id
from public.email_senders s
where coalesce(current_setting('allcuro.email_senders_seeded', true), '') = 'on'
  and s.email = 'care@allcuro.com' and e.event in ('admin_message', 'admin_broadcast')
  and e.sender_id is null;

-- ------------------------------------------------------------------------------
-- 3. LOG
-- ------------------------------------------------------------------------------
create table if not exists public.email_log (
    id uuid primary key default gen_random_uuid(),
    notification_id uuid references public.notifications(id) on delete set null,
    user_id uuid references auth.users(id) on delete set null,
    event text not null default '',
    to_email text not null default '',
    subject text not null default '',
    status text not null check (status in ('sent', 'failed', 'skipped')),
    provider_message_id text,
    error text not null default '',
    created_at timestamp with time zone default timezone('utc'::text, now()) not null
);
create index if not exists email_log_created_idx on public.email_log (created_at desc);
create unique index if not exists email_log_notification_uidx on public.email_log (notification_id)
  where notification_id is not null and status = 'sent';

-- ------------------------------------------------------------------------------
-- 4. ACCESS — staff with the Send Notifications section read + change; the
--    Edge Function uses the service role.
-- ------------------------------------------------------------------------------
alter table public.email_settings enable row level security;
alter table public.email_events enable row level security;
alter table public.email_log enable row level security;
alter table public.email_senders enable row level security;

drop policy if exists "Email senders: admin" on public.email_senders;
create policy "Email senders: admin" on public.email_senders
  for all to authenticated using (has_admin_section('notifications')) with check (has_admin_section('notifications'));

drop policy if exists "Email settings: admin read" on public.email_settings;
create policy "Email settings: admin read" on public.email_settings
  for select to authenticated using (has_admin_section('notifications'));
drop policy if exists "Email settings: admin update" on public.email_settings;
create policy "Email settings: admin update" on public.email_settings
  for update to authenticated using (has_admin_section('notifications')) with check (has_admin_section('notifications'));

drop policy if exists "Email events: admin read" on public.email_events;
create policy "Email events: admin read" on public.email_events
  for select to authenticated using (has_admin_section('notifications'));
drop policy if exists "Email events: admin update" on public.email_events;
create policy "Email events: admin update" on public.email_events
  for update to authenticated using (has_admin_section('notifications')) with check (has_admin_section('notifications'));

drop policy if exists "Email log: admin read" on public.email_log;
create policy "Email log: admin read" on public.email_log
  for select to authenticated using (has_admin_section('notifications'));

revoke all on public.email_settings, public.email_events, public.email_log, public.email_senders from anon, authenticated;
grant select on public.email_settings, public.email_events, public.email_log, public.email_senders to authenticated;
grant update (enabled, site_url, footer_note) on public.email_settings to authenticated;
grant update (enabled, sender_id, brevo_template_id) on public.email_events to authenticated;
grant insert (label, name, email, reply_to, is_default), update (label, name, email, reply_to, is_default), delete
  on public.email_senders to authenticated;

-- Stamp who changed what.
create or replace function public.email_settings_touch()
returns trigger language plpgsql set search_path = public as $$
begin
  new.updated_at := timezone('utc'::text, now());
  if tg_table_name = 'email_settings' then
    new.updated_by := coalesce(auth.uid(), new.updated_by);
    new.site_url := rtrim(btrim(new.site_url), '/');
    new.footer_note := left(btrim(new.footer_note), 300);
  end if;
  return new;
end $$;
drop trigger if exists email_settings_touch on public.email_settings;
create trigger email_settings_touch before update on public.email_settings
  for each row execute procedure public.email_settings_touch();
drop trigger if exists email_events_touch on public.email_events;
create trigger email_events_touch before update on public.email_events
  for each row execute procedure public.email_settings_touch();

-- Senders: tidy the input; making one the default un-defaults the others; the
-- default can't be deleted or switched off (pick another default first).
create or replace function public.email_senders_guard()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    if old.is_default then raise exception 'This is the default sender. Make another sender the default first.'; end if;
    return old;
  end if;
  new.label := btrim(new.label);
  new.name := btrim(new.name);
  new.email := lower(btrim(new.email));
  new.reply_to := lower(btrim(new.reply_to));
  new.updated_at := timezone('utc'::text, now());
  -- (the inner update below, moving the default, is allowed to un-default)
  if tg_op = 'UPDATE' and old.is_default and not new.is_default
     and coalesce(current_setting('allcuro.email_sender_switch', true), '') <> 'on' then
    raise exception 'Make another sender the default instead.';
  end if;
  if new.is_default and (tg_op = 'INSERT' or not old.is_default) then
    perform set_config('allcuro.email_sender_switch', 'on', true);
    update email_senders set is_default = false where is_default and id <> new.id;
    perform set_config('allcuro.email_sender_switch', '', true);
  end if;
  if not new.is_default
     and coalesce(current_setting('allcuro.email_sender_switch', true), '') <> 'on'
     and not exists (select 1 from email_senders where is_default and id <> new.id) then
    new.is_default := true;   -- the first sender is the default
  end if;
  return new;
end $$;
revoke all on function public.email_senders_guard() from public, anon, authenticated;
drop trigger if exists email_senders_guard on public.email_senders;
create trigger email_senders_guard before insert or update or delete on public.email_senders
  for each row execute procedure public.email_senders_guard();

-- ------------------------------------------------------------------------------
-- 5. RECIPIENT ADDRESS
-- ------------------------------------------------------------------------------
create or replace function public.email_address_for(p_user uuid, p_audience text)
returns text language sql stable security definer set search_path = public as $$
  select e from (
    select nullif(lower(btrim(coalesce(
      case when p_audience = 'partner' then
        (select nullif(btrim(pa.email), '') from partners pa
          where pa.user_id = p_user order by pa.updated_at desc nulls last limit 1)
      end,
      (select nullif(btrim(pr.email), '') from profiles pr where pr.id = p_user),
      ''))), '') as e
  ) x
  where e ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$';
$$;
revoke all on function public.email_address_for(uuid, text) from public, anon, authenticated;

-- ------------------------------------------------------------------------------
-- 6. CONFIG (function URL + shared secret) — set once in the SQL editor:
--
--   insert into private.email_config (id, function_url, secret)
--   values (true, 'https://<project-ref>.supabase.co/functions/v1/email', '<same value as EMAIL_SECRET>')
--   on conflict (id) do update set function_url = excluded.function_url, secret = excluded.secret;
-- ------------------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists private.email_config (
    id boolean primary key default true check (id),
    function_url text not null default '',
    secret text not null default '',
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);
revoke all on private.email_config from public, anon, authenticated;

-- ------------------------------------------------------------------------------
-- 7. TRIGGER — every new notification whose event is switched on → `email`
-- ------------------------------------------------------------------------------
create or replace function public.notifications_email()
returns trigger language plpgsql security definer set search_path = public, private as $$
declare
  cfg private.email_config%rowtype;
begin
  if coalesce(new.event, '') = '' then return new; end if;
  begin
    if not exists (select 1 from email_settings where id and enabled) then return new; end if;
    if not exists (select 1 from email_events where event = new.event and enabled) then return new; end if;
    select * into cfg from private.email_config where id;
    if not found or cfg.function_url = '' or cfg.secret = '' then return new; end if;
    if email_address_for(new.user_id, new.audience) is null then return new; end if;
    perform net.http_post(
      url := cfg.function_url,
      body := jsonb_build_object('notification_id', new.id),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-email-secret', cfg.secret),
      timeout_milliseconds := 10000
    );
  exception when others then
    raise warning 'email not queued for notification %: %', new.id, sqlerrm;
  end;
  return new;
end $$;
revoke all on function public.notifications_email() from public, anon, authenticated;

drop trigger if exists notifications_email on public.notifications;
create trigger notifications_email after insert on public.notifications
  for each row execute procedure public.notifications_email();
