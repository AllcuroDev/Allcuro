-- ==============================================================================
-- ALLCURO — PUSH NOTIFICATIONS (Firebase Cloud Messaging)
-- Run after account_deletion.sql. Safe to re-run. Setup steps: PUSH_SETUP.md.
--
--   push_tokens       One row per device / browser that may receive pushes:
--                     the FCM registration token, its platform and which app
--                     (customer app + site, or partner app + portal) it is for.
--                     Written only through register_push_token /
--                     unregister_push_token; a user reads / deletes their own.
--   private.push_config  The `push` Edge Function URL + shared secret. Not
--                     readable by any client (private schema, no grants). Until
--                     it is filled in, nothing is sent — the in-app inbox and
--                     Realtime work exactly as before.
--   notifications_push  AFTER INSERT trigger on public.notifications: queues an
--                     async HTTP call (pg_net) to the `push` function with the
--                     notification id. The call runs after the transaction
--                     commits; a failure (or a missing config / pg_net) never
--                     blocks or rolls back the notification itself.
--
-- Audience → app: 'customer' rows go to app 'customer' tokens, 'partner' rows
-- to app 'partner' tokens; 'admin' rows are not pushed (no admin app).
-- ==============================================================================

do $$
begin
  if to_regclass('public.notifications') is null then
    raise exception 'Run supabase/features.sql first: it creates public.notifications.';
  end if;
end $$;

-- pg_net ships with Supabase (creates schema "net"). Ignored where unavailable:
-- the trigger then simply skips sending.
do $$
begin
  create extension if not exists pg_net;
exception when others then
  raise notice 'pg_net not available (%): push notifications will not be sent from this database.', sqlerrm;
end $$;

-- ------------------------------------------------------------------------------
-- 1. DEVICE TOKENS
-- ------------------------------------------------------------------------------
create table if not exists public.push_tokens (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    token text not null unique,
    platform text not null check (platform in ('android', 'ios', 'web')),
    app text not null check (app in ('customer', 'partner')),
    created_at timestamp with time zone default timezone('utc'::text, now()) not null,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);

create index if not exists push_tokens_user_idx on public.push_tokens (user_id, app);

alter table public.push_tokens enable row level security;
drop policy if exists "Push tokens: own read" on public.push_tokens;
create policy "Push tokens: own read"
  on public.push_tokens for select to authenticated using (user_id = auth.uid());
drop policy if exists "Push tokens: own delete" on public.push_tokens;
create policy "Push tokens: own delete"
  on public.push_tokens for delete to authenticated using (user_id = auth.uid());
revoke all on public.push_tokens from anon, authenticated;
grant select, delete on public.push_tokens to authenticated;

-- Stores this device's token for the signed-in user. A token already stored
-- for someone else (shared phone / browser, new sign-in) moves to this user.
create or replace function public.register_push_token(p_token text, p_platform text, p_app text)
returns void language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then raise exception 'Sign in first' using errcode = '42501'; end if;
  p_token := btrim(coalesce(p_token, ''));
  if length(p_token) < 20 or length(p_token) > 4096 then
    raise exception 'Invalid push token' using errcode = '22023';
  end if;
  if p_platform not in ('android', 'ios', 'web') then
    raise exception 'platform must be android, ios or web' using errcode = '22023';
  end if;
  if p_app not in ('customer', 'partner') then
    raise exception 'app must be customer or partner' using errcode = '22023';
  end if;

  insert into push_tokens (user_id, token, platform, app)
  values (uid, p_token, p_platform, p_app)
  on conflict (token) do update
    set user_id = excluded.user_id, platform = excluded.platform, app = excluded.app,
        updated_at = timezone('utc'::text, now());

  -- Keep the newest 10 devices per user and app; older tokens are stale.
  delete from push_tokens t
  where t.user_id = uid and t.app = p_app
    and t.id not in (select id from push_tokens
                     where user_id = uid and app = p_app
                     order by updated_at desc limit 10);
end $$;

-- Removes one of the signed-in user's tokens (call before signing out).
create or replace function public.unregister_push_token(p_token text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return; end if;
  delete from push_tokens where token = btrim(coalesce(p_token, '')) and user_id = auth.uid();
end $$;

revoke all on function public.register_push_token(text, text, text) from public, anon;
revoke all on function public.unregister_push_token(text) from public, anon;
grant execute on function public.register_push_token(text, text, text) to authenticated;
grant execute on function public.unregister_push_token(text) to authenticated;

-- ------------------------------------------------------------------------------
-- 2. CONFIG (function URL + shared secret) — set once in the SQL editor:
--
--   insert into private.push_config (id, function_url, secret)
--   values (true, 'https://<project-ref>.supabase.co/functions/v1/push', '<same value as PUSH_SECRET>')
--   on conflict (id) do update set function_url = excluded.function_url, secret = excluded.secret;
--
-- To pause pushes: update private.push_config set enabled = false;
-- ------------------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists private.push_config (
    id boolean primary key default true check (id),   -- single row
    function_url text not null default '',
    secret text not null default '',
    enabled boolean not null default true,
    updated_at timestamp with time zone default timezone('utc'::text, now()) not null
);
revoke all on private.push_config from public, anon, authenticated;

-- ------------------------------------------------------------------------------
-- 3. TRIGGER — every new notification → `push` Edge Function (async)
-- ------------------------------------------------------------------------------
create or replace function public.notifications_push()
returns trigger language plpgsql security definer set search_path = public, private as $$
declare
  cfg private.push_config%rowtype;
  target_app text;
begin
  target_app := case new.audience when 'customer' then 'customer' when 'partner' then 'partner' end;
  if target_app is null then return new; end if;

  begin
    select * into cfg from private.push_config where id;
    if not found or not cfg.enabled or cfg.function_url = '' or cfg.secret = '' then
      return new;  -- not configured yet: in-app inbox only
    end if;
    -- No device registered for this account in that app → nothing to send.
    if not exists (select 1 from push_tokens where user_id = new.user_id and app = target_app) then
      return new;
    end if;
    perform net.http_post(
      url := cfg.function_url,
      body := jsonb_build_object('notification_id', new.id),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', cfg.secret),
      timeout_milliseconds := 10000
    );
  exception when others then
    -- pg_net missing, bad URL, … — never lose the notification over a push.
    raise warning 'push not queued for notification %: %', new.id, sqlerrm;
  end;
  return new;
end $$;
revoke all on function public.notifications_push() from public, anon, authenticated;

drop trigger if exists notifications_push on public.notifications;
create trigger notifications_push after insert on public.notifications
  for each row execute procedure public.notifications_push();
