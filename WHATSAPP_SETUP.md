# WhatsApp notifications (Meta WhatsApp Cloud API)

Works like the emails: every in-app notification has an **event**, and in
**Admin → Send Notifications → WhatsApp** the admin picks which events also go out on
WhatsApp. Emails, pushes and the app inbox are not affected.

How it works: `notifications` insert → trigger `notifications_whatsapp` (supabase/whatsapp.sql) →
Edge Function `whatsapp` (allcuro_backend/supabase/functions/whatsapp) → Meta.
Each message is written to `whatsapp_log` with sent / delivered / read / failed.

A message goes out only when **all** of these are true:

1. WhatsApp is switched on (master switch)
2. the event is switched on
3. Meta has approved that event's text
4. the person turned on "Get updates on WhatsApp" (profile, sign-up, or the card in My Bookings)

## What you need to do (one time)

### 1. In Meta

1. [business.facebook.com](https://business.facebook.com) → Settings → **Business verification**: finish it.
2. [developers.facebook.com](https://developers.facebook.com) → My Apps → your app (type *Business*) → add the **WhatsApp** product.
3. WhatsApp → **API Setup**: add and verify the sending number. Note the **Phone number ID** and the
   **WhatsApp Business Account ID** (both are long ids, not the phone number).
4. WhatsApp Manager → add a **payment method**. Without it Meta won't deliver these messages.
5. Business settings → Users → **System users** → add one (Admin) → *Assign assets*: the app and the WhatsApp
   account, full control → **Generate token**, expiry *Never*, permissions `whatsapp_business_messaging`
   and `whatsapp_business_management`. (The token on the API Setup page stops working after a day.)
6. App → Settings → Basic → **App secret**.

### 2. Save them in Supabase

Run this yourself; don't share the token or secret in chat or email. For the verify token make up any word.

```bash
cd allcuro_backend
supabase secrets set \
  WHATSAPP_TOKEN='...' \
  WHATSAPP_PHONE_NUMBER_ID='...' \
  WHATSAPP_WABA_ID='...' \
  WHATSAPP_APP_SECRET='...' \
  WHATSAPP_VERIFY_TOKEN='...'
```

### 3. Connect the webhook (delivery status + STOP replies)

App → WhatsApp → **Configuration** → Webhook → Edit:

- Callback URL: `https://pxjyfgoirspcpguzeqet.supabase.co/functions/v1/whatsapp`
- Verify token: the word you chose above
- Subscribe to **messages** and **message_template_status_update**

The app must be **Live** (not Development) for Meta to send these.

### 4. In the admin panel → Send Notifications → WhatsApp

1. **Send test** with "Hello World" to your own number. It checks the connection.
2. Read the texts, change any you like, then **Submit to Meta**.
3. **Refresh status** until they show *Approved*. Send a test of one or two.
4. Switch **WhatsApp notifications** on.

## Good to know

- **Changing a text** needs a new approval. The approved text stays in use until then.
- **Variables** such as `{{first_name}}` are filled in for each message. The editor lists the ones each event has.
- **Categories:** booking and account messages are *Utility*. Messages from admin and announcements are
  *Marketing*, which costs more and is off by default. Meta can move a template to Marketing; the panel shows it.
- **STOP / START:** replying STOP turns the person's WhatsApp updates off, START turns them on again.
- **Health details and OTPs** are never put in a message. The visit message links to the booking, behind sign-in.
- **Team alerts** (SOS, centre declined) go to the numbers entered under "Team numbers". Add only people who agreed.
- **Prices:** [Meta's pricing page](https://developers.facebook.com/documentation/business-messaging/whatsapp/pricing).

## New environments

Run order: … → email.sql → booking_v2.sql → **whatsapp.sql**, then:

```bash
supabase secrets set WHATSAPP_SECRET=$(openssl rand -hex 32)
supabase functions deploy whatsapp --no-verify-jwt
```

```sql
insert into private.whatsapp_config (id, function_url, secret)
values (true, 'https://<project-ref>.supabase.co/functions/v1/whatsapp', '<same value as WHATSAPP_SECRET>')
on conflict (id) do update set function_url = excluded.function_url, secret = excluded.secret;
```

Adding an event: add it to `email_events` (email.sql) and to the list in whatsapp.sql with its text.
