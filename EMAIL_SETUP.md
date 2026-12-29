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

1. **Verify the domain in Brevo.** Brevo → Senders, Domains & Dedicated IPs → Domains → add
   `allcuro.com` and add the DNS records Brevo shows (Brevo code, DKIM, DMARC) at your domain
   registrar. Once the domain is verified, **any** address on it works as a sender —
   `no-reply@`, `care@`, `partners@` … — without creating a mailbox for no-reply.
   (Without the domain, add each address as a sender and click the link Brevo emails to it —
   that's impossible for no-reply@, so the domain route is the one to use.)
2. **Give the function your API key** (Brevo → SMTP & API → API Keys, starts with `xkeysib-`):

   ```bash
   cd allcuro_backend
   supabase secrets set BREVO_API_KEY=xkeysib-...
   ```

   If Brevo has "Authorised IPs" turned on for API keys, turn it off (Edge Functions have no fixed IP).
3. **Admin → Send Notifications → Emails:** press **Send test** to your own address, then
   switch **Email notifications** on and pick the events.

## Senders (From addresses)

Admin → Emails → *Sender addresses*. Seeded with:

| Sender | Used for | Replies go to |
| --- | --- | --- |
| **No-reply** `ALLCURO <no-reply@allcuro.com>` (default) | all automatic emails | care@allcuro.com |
| **Care desk** `ALLCURO Care <care@allcuro.com>` | messages the team writes in Send Notifications | care@allcuro.com |

Add more (e.g. `partners@` for partner emails) and pick one per event in the *From* column.
Events left on "Default" use the default sender.

## Designing emails

Every email uses ALLCURO's built-in layout (ALLCURO header, title, message, button, care-desk box,
footer with Privacy/Terms and the footer line set in the admin) unless the event has a
**Brevo template id**:

1. Brevo → Campaigns → Templates → *New template* → design it in the drag-and-drop editor.
2. Use these placeholders (Brevo fills them in for each email):

   | Placeholder | Example |
   | --- | --- |
   | `{{ params.title }}` | Booking confirmed · AC-10482 |
   | `{{ params.body }}` | Payment received. We are assigning your doctor. |
   | `{{ params.first_name }}` | Priya (may be empty — write `Hi {{ params.first_name \| default: "there" }}`) |
   | `{{ params.button_url }}` / `{{ params.button_label }}` | link + text for the button |
   | `{{ params.site_url }}` | https://www.allcuro.com |

   Put `{{ params.title }}` in the template's **subject** too. Sender/reply-to set in the
   template are ignored — the event's sender in the admin is used.
3. Save and **activate** the template, note its id (#3 etc.), test it from the admin's
   *Send a test email* box with that id, then enter the id in the event's *Template* column.

## Emails with PDFs

| Event | Goes to | Attached |
| --- | --- | --- |
| Visit completed (`visit_completed`) | customer | visit report + payment receipt |
| Visit completed (`visit_completed_partner`) | partner | visit report only |

The `email` function makes the PDFs (`functions/_shared/pdf.ts`). A visit an admin closes without a report sends the
customer the receipt only, and the partner nothing. If a PDF can't be made, the email still goes and the log says so.
With a Brevo template on these events, send yourself a real one first to check the attachments arrive.

`profile_updated` / `partner_profile_updated` go out when a customer's details, or an approved partner's public
profile or bank details, change: at most one per 10 minutes.

## Who receives what

| Audience | Address used |
| --- | --- |
| Customers | `profiles.email` (asked at sign-up / Edit profile) |
| Partners | `partners.email` (Public profile → How we reach you; centres also at sign-up), else `profiles.email` |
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
