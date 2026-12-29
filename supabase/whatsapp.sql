-- ==============================================================================
-- ALLCURO — WHATSAPP NOTIFICATIONS (Meta WhatsApp Cloud API)
-- Run after email.sql. Safe to re-run. Setup steps: WHATSAPP_SETUP.md.
--
-- Works like email.sql: every in-app notification carries an `event`; the admin
-- picks which events ALSO go out on WhatsApp (Admin panel → Send Notifications →
-- WhatsApp, section 'notifications'). The difference: a business may only start
-- a WhatsApp chat with a message template Meta has approved, so each event has
-- its own template text here, submitted to Meta from the admin panel.
--
--   profiles.whatsapp_opt_in  The person agreed to WhatsApp updates. No opt-in →
--                        nothing is sent. Replying STOP turns it off.
--   whatsapp_settings    One row: master on/off (default OFF) and the numbers of
--                        the ALLCURO team that get admin alerts.
--   whatsapp_events      One row per event: on/off, message text with {{variables}},
--                        and what Meta says about its template. Re-running keeps
--                        the admin's switches and texts.
--   whatsapp_log         Every message, with sent / delivered / read / failed.
--   private.whatsapp_config  The `whatsapp` function URL + shared secret.
--   notifications_whatsapp   AFTER INSERT trigger on notifications. A failure
--                        never blocks the notification itself.
--
-- Messages go to the login number (profiles.phone), customers and partners alike.
-- ==============================================================================

do $$
begin
  if to_regclass('public.email_events') is null then
    raise exception 'Run supabase/email.sql first.';
  end if;
end $$;

-- ------------------------------------------------------------------------------
-- 1. OPT-IN
-- ------------------------------------------------------------------------------
alter table public.profiles add column if not exists whatsapp_opt_in boolean not null default false;
alter table public.profiles add column if not exists whatsapp_opt_in_at timestamp with time zone;  -- last change

create or replace function public.profiles_whatsapp_touch()
returns trigger language plpgsql set search_path = public as $$
begin
  -- The time of consent is the database's, never the client's.
  if tg_op = 'INSERT' then
    new.whatsapp_opt_in_at := case when new.whatsapp_opt_in then now() end;
  elsif new.whatsapp_opt_in is distinct from old.whatsapp_opt_in then
    new.whatsapp_opt_in_at := now();
  else
    new.whatsapp_opt_in_at := old.whatsapp_opt_in_at;
  end if;
  return new;
end $$;
drop trigger if exists profiles_whatsapp_touch on public.profiles;
create trigger profiles_whatsapp_touch before insert or update on public.profiles
  for each row execute procedure public.profiles_whatsapp_touch();

-- ------------------------------------------------------------------------------
-- 2. SETTINGS
-- ------------------------------------------------------------------------------
create table if not exists public.whatsapp_settings (
    id boolean primary key default true check (id),
    enabled boolean not null default false,
    team_numbers text[] not null default '{}',      -- digits with country code, e.g. 919876543210
    updated_by uuid references auth.users(id) on delete set null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);
insert into public.whatsapp_settings (id) values (true) on conflict (id) do nothing;

create or replace function public.whatsapp_settings_touch()
returns trigger language plpgsql set search_path = public as $$
declare
  n text;
  digits text;
  clean text[] := '{}';
begin
  foreach n in array coalesce(new.team_numbers, '{}') loop
    digits := regexp_replace(n, '\D', '', 'g');
    if length(digits) = 10 then digits := '91' || digits; end if;
    if digits = '' then continue; end if;
    if length(digits) not between 11 and 15 then raise exception '% is not a valid WhatsApp number.', n; end if;
    if not digits = any (clean) then clean := clean || digits; end if;
  end loop;
  if coalesce(array_length(clean, 1), 0) > 10 then raise exception 'Add at most 10 team numbers.'; end if;
  new.team_numbers := clean;
  new.updated_at := timezone('utc'::text, now());
  new.updated_by := coalesce(auth.uid(), new.updated_by);
  return new;
end $$;
drop trigger if exists whatsapp_settings_touch on public.whatsapp_settings;
create trigger whatsapp_settings_touch before update on public.whatsapp_settings
  for each row execute procedure public.whatsapp_settings_touch();

-- ------------------------------------------------------------------------------
-- 3. EVENTS
-- ------------------------------------------------------------------------------
-- submitted / live: { name, language, body, button_url }. `submitted` is the
-- version last sent to Meta; it becomes `live` once approved. Messages always
-- use `live`, so editing a text never breaks what is already approved.
create table if not exists public.whatsapp_events (
    event text primary key,
    audience text not null check (audience in ('customer', 'partner', 'admin')),
    label text not null,
    description text not null default '',
    enabled boolean not null default false,
    category text not null default 'UTILITY' check (category in ('UTILITY', 'MARKETING')),
    body text not null,
    vars text[] not null default '{}',              -- variables this event can fill in
    button_label text not null default '',
    button_path text not null default '',           -- '' = no button; may end in {{order_id}}
    submitted jsonb,
    live jsonb,
    meta_status text not null default 'NOT_SUBMITTED',
    meta_reason text not null default '',
    meta_category text not null default '',         -- Meta may re-class UTILITY as MARKETING (costs more)
    meta_synced_at timestamp with time zone,
    sort_order integer not null default 0,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

-- The rules Meta rejects templates for, checked while typing instead.
create or replace function public.whatsapp_events_guard()
returns trigger language plpgsql set search_path = public as $$
declare
  v text;
begin
  new.body := btrim(replace(new.body, E'\r', ''));
  new.updated_at := timezone('utc'::text, now());
  if length(new.body) not between 10 and 900 then raise exception 'The message must be 10–900 characters.'; end if;
  if new.body ~ '^\{\{' or new.body ~ '\}\}$' then
    raise exception 'WhatsApp doesn''t allow a message to start or end with a variable. Add some words around it.';
  end if;
  if new.body ~ '\}\}\s*\{\{' then raise exception 'Put some words between two variables.'; end if;
  if new.body ~ E'\n\n\n' then raise exception 'Leave at most one empty line between paragraphs.'; end if;
  for v in select m[1] from regexp_matches(new.body, '\{\{([^}]*)\}\}', 'g') m loop
    if not v = any (new.vars) then
      raise exception '{{%}} can''t be used here. Available: %', v,
        (select string_agg('{{' || x || '}}', ' ') from unnest(new.vars) x);
    end if;
  end loop;
  if regexp_replace(new.body, '\{\{[^}]*\}\}', '', 'g') ~ '[{}]' then
    raise exception 'Check the curly brackets: variables look like {{first_name}}.';
  end if;
  return new;
end $$;
drop trigger if exists whatsapp_events_guard on public.whatsapp_events;
create trigger whatsapp_events_guard before insert or update of body, vars on public.whatsapp_events
  for each row execute procedure public.whatsapp_events_guard();

-- Never put health details or OTPs in these: the report and the codes stay
-- behind sign-in. Re-running updates labels, never switches or texts.
insert into public.whatsapp_events (event, audience, label, description, enabled, category, body, vars, button_label, button_path, sort_order)
select v.event, v.audience, coalesce(e.label, v.event), coalesce(e.description, ''), v.enabled, v.category, v.body,
       case v.vars when 'order' then array['first_name', 'service', 'booking_code', 'professional', 'slot', 'amount', 'details']
                   else array['first_name', 'title', 'details'] end,
       v.button_label, v.button_path, coalesce(e.sort_order, 99)
from (values
  ('booking_paid', 'customer', true, 'UTILITY', 'order',
   E'Hi {{first_name}}, your ALLCURO booking is confirmed.\n\nService: {{service}}\nBooking ID: {{booking_code}}\nTime: {{slot}}\nAmount paid: ₹{{amount}}\n\nWe will keep you updated here.',
   'View booking', '/bookings/{{order_id}}'),
  ('partner_assigned', 'customer', true, 'UTILITY', 'order',
   E'Hi {{first_name}}, {{professional}} has been assigned to your booking {{booking_code}}.\n\nService: {{service}}\nTime: {{slot}}\n\nYou can see their profile in your booking.',
   'View booking', '/bookings/{{order_id}}'),
  ('partner_on_the_way', 'customer', true, 'UTILITY', 'order',
   E'Hi {{first_name}}, {{professional}} is on the way for your booking {{booking_code}}. You can follow them live on the map.',
   'Track visit', '/bookings/{{order_id}}'),
  ('partner_arrived', 'customer', true, 'UTILITY', 'order',
   E'Hi {{first_name}}, {{professional}} has arrived for your booking {{booking_code}}. Open your booking to start the visit.',
   'Open booking', '/bookings/{{order_id}}'),
  ('visit_started', 'customer', false, 'UTILITY', 'order',
   E'Hi {{first_name}}, your booking {{booking_code}} for {{service}} is now in progress.',
   'View booking', '/bookings/{{order_id}}'),
  ('order_confirmed', 'customer', true, 'UTILITY', 'order',
   E'Hi {{first_name}}, your ALLCURO order {{booking_code}} is confirmed.\n\nItem: {{service}}\n\nWe will keep you updated here.',
   'View order', '/bookings/{{order_id}}'),
  ('visit_completed', 'customer', true, 'UTILITY', 'order',
   E'Hi {{first_name}}, your home visit {{booking_code}} is complete. Sign in to see your visit summary and payment receipt.\n\nThank you for choosing ALLCURO.',
   'View booking', '/bookings/{{order_id}}'),
  ('booking_completed', 'customer', true, 'UTILITY', 'order',
   E'Hi {{first_name}}, your ALLCURO order {{booking_code}} for {{service}} is complete. Your payment receipt is in your booking.\n\nThank you for choosing ALLCURO.',
   'View order', '/bookings/{{order_id}}'),
  ('booking_cancelled', 'customer', true, 'UTILITY', 'order',
   E'Hi {{first_name}}, your ALLCURO booking {{booking_code}} for {{service}} has been cancelled.\n\nNote: {{details}}\n\nContact our care desk if you need help.',
   'View booking', '/bookings/{{order_id}}'),
  ('admin_message', 'customer', false, 'MARKETING', 'plain',
   E'Hi {{first_name}}, a message from the ALLCURO care team:\n\n{{title}}\nDetails: {{details}}\n\nThank you for choosing ALLCURO.', '', ''),
  ('admin_broadcast', 'customer', false, 'MARKETING', 'plain',
   E'Hi {{first_name}}, news from ALLCURO:\n\n{{title}}\nDetails: {{details}}\n\nThank you for choosing ALLCURO.', '', ''),
  ('profile_updated', 'customer', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, your ALLCURO profile details were updated. If this was not you, please contact our care desk.',
   'View profile', '/profile'),
  ('visit_assigned', 'partner', false, 'UTILITY', 'order',
   E'Hi {{first_name}}, a new ALLCURO visit has been assigned to you.\n\nService: {{service}}\nBooking ID: {{booking_code}}\nTime: {{slot}}\n\nOpen the visit for the address and details.',
   'View visit', '/partner/nurse/visit/{{order_id}}'),
  ('visit_reassigned', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, one of your ALLCURO visits has changed: {{title}}. This visit has been moved to another partner.',
   'Open portal', '/partner'),
  ('visit_cancelled', 'partner', false, 'UTILITY', 'order',
   E'Hi {{first_name}}, the visit {{booking_code}} for {{service}} (time: {{slot}}) has been cancelled. You do not need to travel.',
   'Open portal', '/partner'),
  ('visit_completed_partner', 'partner', false, 'UTILITY', 'order',
   E'Hi {{first_name}}, your visit {{booking_code}} is marked complete and its report is saved.\n\nThank you for your care.',
   'View visit', '/partner/nurse/visit/{{order_id}}'),
  ('admission_new', 'partner', false, 'UTILITY', 'order',
   E'Hi {{first_name}}, your centre has a new ALLCURO admission request.\n\nBooking ID: {{booking_code}}\nStarts: {{slot}}\n\nPlease accept or decline it in the portal.',
   'View admission', '/partner/centre/requests'),
  ('admission_cancelled', 'partner', false, 'UTILITY', 'order',
   E'Hi {{first_name}}, the admission {{booking_code}} at your centre has been cancelled.',
   'Open portal', '/partner/centre/requests'),
  ('partner_approved', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, your ALLCURO partner profile is verified and live. Families in your city can now book you.',
   'Open portal', '/partner'),
  ('partner_changes_requested', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, we reviewed your ALLCURO partner profile and need some changes.\n\nNote: {{details}}\n\nPlease update your profile and submit it again.',
   'Open portal', '/partner'),
  ('site_visit_scheduled', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, a site visit is scheduled for your centre. {{details}} Please keep your documents ready.',
   'Open portal', '/partner'),
  ('partner_suspended', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, your ALLCURO partner profile is paused.\n\nNote: {{details}}\n\nContact our care desk for help.',
   'Open portal', '/partner'),
  ('profile_turned_off', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, your ALLCURO partner profile has been turned off for now.\n\nNote: {{details}}\n\nContact our care desk for help.',
   'Open portal', '/partner'),
  ('profile_reactivated', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, your ALLCURO partner profile is active again. Families can find and book you.',
   'Open portal', '/partner'),
  ('payout_paid', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, your ALLCURO payout has been sent: {{title}}.\n\nFor: {{details}}\n\nIt may take a little time to show in your account.',
   'Open portal', '/partner'),
  ('partner_profile_updated', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, there is a change on your ALLCURO partner account: {{title}}. If this was not expected, contact our care desk right away.',
   'Open portal', '/partner'),
  ('sos_update', 'partner', false, 'UTILITY', 'plain',
   E'Hi {{first_name}}, an update on your ALLCURO SOS alert: {{title}}. Call our emergency desk if you still need help.', '', ''),
  ('sos_raised', 'admin', false, 'UTILITY', 'plain',
   E'ALLCURO team alert: {{title}}.\n\nDetails: {{details}}\n\nOpen Live Ops in the admin panel now.', '', ''),
  ('centre_response', 'admin', false, 'UTILITY', 'plain',
   E'ALLCURO team alert: {{title}}.\n\nDetails: {{details}}\n\nOpen Orders in the admin panel to follow up.', '', '')
) as v(event, audience, enabled, category, vars, body, button_label, button_path)
left join public.email_events e on e.event = v.event
on conflict (event) do update set
  audience = excluded.audience, label = excluded.label, description = excluded.description, sort_order = excluded.sort_order;

-- email.sql's wording mentions PDFs / emails: WhatsApp's own.
update public.whatsapp_events set label = 'Visit completed (report ready)',
  description = 'Home visit finished. Links to the booking; the report itself is never sent on WhatsApp.' where event = 'visit_completed';
update public.whatsapp_events set label = 'Visit completed',
  description = 'The partner finished a visit and its report is saved.' where event = 'visit_completed_partner';
update public.whatsapp_events set description = 'Alerts the team numbers when someone raises an SOS.' where event = 'sos_raised';
update public.whatsapp_events set description = 'Alerts the team numbers so they can rebook or refund.' where event = 'centre_response';

-- ------------------------------------------------------------------------------
-- 4. LOG
-- ------------------------------------------------------------------------------
create table if not exists public.whatsapp_log (
    id uuid primary key default gen_random_uuid(),
    notification_id uuid references public.notifications(id) on delete set null,
    user_id uuid references auth.users(id) on delete cascade,
    event text not null default '',
    to_phone text not null default '',
    status text not null check (status in ('sending', 'sent', 'delivered', 'read', 'failed')),
    provider_message_id text unique,
    error text not null default '',
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);
create index if not exists whatsapp_log_created_idx on public.whatsapp_log (created_at desc);
-- The function claims this row before calling Meta: one message per
-- notification and number, even if the database call is repeated.
create unique index if not exists whatsapp_log_once_uidx on public.whatsapp_log (notification_id, to_phone)
  where notification_id is not null;

-- ------------------------------------------------------------------------------
-- 5. ACCESS — staff with the Send Notifications section
-- ------------------------------------------------------------------------------
alter table public.whatsapp_settings enable row level security;
alter table public.whatsapp_events enable row level security;
alter table public.whatsapp_log enable row level security;

drop policy if exists "WhatsApp settings: admin read" on public.whatsapp_settings;
create policy "WhatsApp settings: admin read" on public.whatsapp_settings
  for select to authenticated using (has_admin_section('notifications'));
drop policy if exists "WhatsApp settings: admin update" on public.whatsapp_settings;
create policy "WhatsApp settings: admin update" on public.whatsapp_settings
  for update to authenticated using (has_admin_section('notifications')) with check (has_admin_section('notifications'));
drop policy if exists "WhatsApp events: admin read" on public.whatsapp_events;
create policy "WhatsApp events: admin read" on public.whatsapp_events
  for select to authenticated using (has_admin_section('notifications'));
drop policy if exists "WhatsApp events: admin update" on public.whatsapp_events;
create policy "WhatsApp events: admin update" on public.whatsapp_events
  for update to authenticated using (has_admin_section('notifications')) with check (has_admin_section('notifications'));
drop policy if exists "WhatsApp log: admin read" on public.whatsapp_log;
create policy "WhatsApp log: admin read" on public.whatsapp_log
  for select to authenticated using (has_admin_section('notifications'));

revoke all on public.whatsapp_settings, public.whatsapp_events, public.whatsapp_log from anon, authenticated;
grant select on public.whatsapp_settings, public.whatsapp_events, public.whatsapp_log to authenticated;
grant update (enabled, team_numbers) on public.whatsapp_settings to authenticated;
grant update (enabled, body) on public.whatsapp_events to authenticated;
grant all on public.whatsapp_settings, public.whatsapp_events, public.whatsapp_log to service_role;

-- ------------------------------------------------------------------------------
-- 6. CONFIG (function URL + shared secret) — set once in the SQL editor:
--
--   insert into private.whatsapp_config (id, function_url, secret)
--   values (true, 'https://<project-ref>.supabase.co/functions/v1/whatsapp', '<same value as WHATSAPP_SECRET>')
--   on conflict (id) do update set function_url = excluded.function_url, secret = excluded.secret;
-- ------------------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
create table if not exists private.whatsapp_config (
    id boolean primary key default true check (id),
    function_url text not null default '',
    secret text not null default '',
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);
revoke all on private.whatsapp_config from public, anon, authenticated;

-- ------------------------------------------------------------------------------
-- 7. TRIGGER
-- ------------------------------------------------------------------------------
create or replace function public.notifications_whatsapp()
returns trigger language plpgsql security definer set search_path = public, private as $$
declare
  cfg private.whatsapp_config%rowtype;
  marker text;
begin
  if coalesce(new.event, '') = '' then return new; end if;
  begin
    if not exists (select 1 from whatsapp_settings where id and enabled) then return new; end if;
    if not exists (select 1 from whatsapp_events where event = new.event and enabled and live is not null) then return new; end if;
    if new.audience = 'admin' then
      -- One notification per admin, but the team numbers get the alert once.
      if not exists (select 1 from whatsapp_settings where id and team_numbers <> '{}') then return new; end if;
      marker := md5(new.event || new.title || new.body || coalesce(new.order_id::text, ''));
      if coalesce(current_setting('allcuro.whatsapp_admin', true), '') = marker then return new; end if;
      perform set_config('allcuro.whatsapp_admin', marker, true);
    elsif not exists (select 1 from profiles where id = new.user_id and whatsapp_opt_in and coalesce(phone, '') <> '') then
      return new;
    end if;
    select * into cfg from private.whatsapp_config where id;
    if not found or cfg.function_url = '' or cfg.secret = '' then return new; end if;
    perform net.http_post(
      url := cfg.function_url,
      body := jsonb_build_object('notification_id', new.id),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-whatsapp-secret', cfg.secret),
      timeout_milliseconds := 10000
    );
  exception when others then
    raise warning 'whatsapp not queued for notification %: %', new.id, sqlerrm;
  end;
  return new;
end $$;
revoke all on function public.notifications_whatsapp() from public, anon, authenticated;

drop trigger if exists notifications_whatsapp on public.notifications;
create trigger notifications_whatsapp after insert on public.notifications
  for each row execute procedure public.notifications_whatsapp();

notify pgrst, 'reload schema';
