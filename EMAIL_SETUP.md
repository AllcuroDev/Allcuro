# Email notifications (Brevo)

Every in-app notification has an **event** (booking confirmed, visit assigned, payout paid, …).
In **Admin → Send Notifications → Emails** the admin switches emails on, sets the sender and
chooses which events are also emailed. The app inbox and push notifications are unchanged.

How it works: `notifications` insert → trigger `notifications_email` (supabase/email.sql) →
Edge Function `email` (allcuro_backend/supabase/functions/email) → Brevo transactional API.
Each send is written to `email_log` (shown under "Recent emails").

Already done on the live project: SQL applied, function deployed, `EMAIL_SECRET` set and
`private.email_config` filled in.

## What you need to do (one time)

1. **Verify the sender in Brevo.** Brevo → Senders, Domains & Dedicated IPs → add the domain
   `allcuro.com` (add the DKIM/DMARC DNS records Brevo shows) or at least the sender address
   you'll use (default `care@allcuro.com`). Unverified senders are rejected.
2. **Give the function your API key** (Brevo → SMTP & API → API Keys, starts with `xkeysib-`):

   ```bash
   cd allcuro_backend
   supabase secrets set BREVO_API_KEY=xkeysib-...
   ```

   If Brevo has "Authorised IPs" turned on for API keys, turn it off (Edge Functions have no fixed IP).
3. **Admin → Send Notifications → Emails:** check the sender name/address, press **Send test**
   to your own address, then switch **Email notifications** on and pick the events.

## Who receives what

| Audience | Address used |
| --- | --- |
| Customers | `profiles.email` (asked at sign-up / Edit profile) |
| Partners | `partners.email`, else `profiles.email` |
| Admin team | `profiles.email` of admins / staff with the matching section (SOS → Live Ops, centre responses → Orders) |

No address → no email (logged as "skipped" only when the trigger had already queued it).

## Re-running / new environments

Run order: … → admin_notifications → customers → **email.sql**. For a fresh project also:

```sql
insert into private.email_config (id, function_url, secret)
values (true, 'https://<project-ref>.supabase.co/functions/v1/email', '<same value as EMAIL_SECRET>')
on conflict (id) do update set function_url = excluded.function_url, secret = excluded.secret;
```

```bash
supabase secrets set EMAIL_SECRET=$(openssl rand -hex 32) BREVO_API_KEY=xkeysib-...
supabase functions deploy email --no-verify-jwt
```

Adding a new event: pass `p_event => 'my_event'` to `notify(...)` and add a row to the
`email_events` seed in email.sql (it shows up in the admin list automatically).
