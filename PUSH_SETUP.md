# Push notifications (Firebase Cloud Messaging): setup

Every row added to `public.notifications` (booking updates, new visits, approvals, payouts, SOS: see
`supabase/features.sql`) is also sent as a push notification to the person's phones and browsers:

```
notifications INSERT ──trigger (pg_net)──▶ Edge Function `push` ──FCM HTTP v1──▶ Android / iOS / browser
```

The code is all in place, but **nothing is sent until the steps below are done**. Until then the
apps and the website run as before, and the in-app bell (Realtime) still works.

| Piece | Where |
|---|---|
| Device tokens, trigger, config table | `supabase/push.sql` |
| Sender | `allcuro_backend/supabase/functions/push/index.ts` |
| Customer app | `allcuro/lib/core/network/push_notifications.dart` |
| Partner app | `allcuro_partner/lib/core/network/push_notifications.dart` |
| Website + partner portal | `allcuro_web/src/lib/push.ts`, `src/components/PushPrompt.tsx`, `public/firebase-messaging-sw.js` |

Customer notifications go to the customer app and the customer website. Partner notifications go to
the partner app and the partner portal (`/partner`). Admin notifications aren't pushed.

---

## 1. Create the Firebase project

1. Go to <https://console.firebase.google.com> and click **Add project** (e.g. "ALLCURO"). Google Analytics is optional.
2. In **Project settings → General → Your apps**, add these apps:

| App | Platform | ID to enter | Download | Put it at |
|---|---|---|---|---|
| Customer app | Android | `com.allcuro.app` | `google-services.json` | `allcuro/android/app/google-services.json` |
| Partner app | Android | `com.allcuro_partner.app` | `google-services.json` | `allcuro_partner/android/app/google-services.json` |
| Customer app | iOS | `com.allcuro.app` | `GoogleService-Info.plist` | `allcuro/ios/Runner/GoogleService-Info.plist` |
| Partner app | iOS | bundle ID of the partner app (see the note below) | `GoogleService-Info.plist` | `allcuro_partner/ios/Runner/GoogleService-Info.plist` |
| Website | Web | nickname "ALLCURO web" | config shown on screen | step 3 |

On Android, nothing else is needed. The Gradle build applies the Google Services plugin as soon as
`google-services.json` exists.

**Partner iOS bundle ID:** right now it is `com.allcuro_partner.app`. Apple doesn't allow `_` in
bundle IDs, so change it in Xcode (e.g. to `com.allcuro.partner`) before you register it with
Firebase and the App Store.

## 2. iOS only: Xcode and APNs

Do this for each app (`allcuro/ios`, `allcuro_partner/ios`):

1. Open `ios/Runner.xcworkspace` in Xcode.
2. Drag `GoogleService-Info.plist` into **Runner**, ticking **Copy items if needed** and target **Runner**.
   It must be part of the target, not just sitting in the folder.
3. **Runner target → Signing & Capabilities → + Capability**: add **Push Notifications**, then
   **Background Modes** with **Remote notifications** ticked.
4. Apple Developer account → **Keys** → create a key with **Apple Push Notifications service (APNs)**
   and download the `.p8` file. Then in Firebase, **Project settings → Cloud Messaging → Apple app
   configuration**, upload it (with its Key ID and your Team ID) for each iOS app.

iOS pushes only arrive on a real iPhone, not the simulator.

## 3. Website (customer site and partner portal)

1. Firebase **Project settings → General → Your apps → Web app**: copy the config values.
2. **Project settings → Cloud Messaging → Web Push certificates → Generate key pair**: this is the VAPID key.
3. Add the values to `allcuro_web/.env` locally and to **Vercel → Settings → Environment Variables**,
   then redeploy (they're baked in at build time):

```
FIREBASE_API_KEY=...
FIREBASE_AUTH_DOMAIN=<project>.firebaseapp.com
FIREBASE_PROJECT_ID=<project>
FIREBASE_MESSAGING_SENDER_ID=...
FIREBASE_APP_ID=1:...:web:...
FIREBASE_VAPID_KEY=...
```

These are public identifiers, so they're safe in the browser.

Signed-in visitors see a **Turn on notifications** button in the bell panel. Browsers only allow the
permission prompt after a click, so it isn't shown on page load. iPhone Safari only supports web push
for sites added to the home screen.

## 4. Server: secrets, database, function

Run from `allcuro_backend/`:

```bash
# a) The sender's credentials. Firebase → Project settings → Service accounts →
#    "Generate new private key" downloads a JSON file. Store the whole file:
supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat ~/Downloads/<project>-firebase-adminsdk-xxxxx.json)"

# b) A shared secret so that only your database can call the function:
PUSH_SECRET=$(openssl rand -hex 32)
supabase secrets set PUSH_SECRET=$PUSH_SECRET
echo $PUSH_SECRET        # needed in step d

# c) Deploy. The database calls it with the secret, not a user JWT, hence --no-verify-jwt:
supabase functions deploy push --no-verify-jwt
```

d) In the **Supabase SQL editor**:

1. Run `supabase/push.sql`. It runs after `account_deletion.sql` and is safe to re-run.
2. Point the trigger at the function. Use the same secret as in step b:

```sql
insert into private.push_config (id, function_url, secret)
values (true, 'https://<project-ref>.supabase.co/functions/v1/push', '<PUSH_SECRET from step b>')
on conflict (id) do update set function_url = excluded.function_url, secret = excluded.secret, enabled = true;
```

To pause all pushes: `update private.push_config set enabled = false;`

If `push.sql` reports that pg_net isn't available, enable it under **Database → Extensions → pg_net**
and run the file again.

## 5. Build the apps and test

```bash
cd allcuro         && flutter run --dart-define-from-file=supabase.json
cd allcuro_partner && flutter run --dart-define-from-file=supabase.json
```

1. Sign in. The app asks for notification permission (Android 13+ and iOS).
2. Check that the device appears: `select user_id, platform, app, updated_at from push_tokens order by updated_at desc;`
3. Put the app in the background and create a notification for that user:

```sql
select public.notify('<user uuid>', 'customer', 'general', 'Test push', 'Hello from ALLCURO');
-- use 'partner' as the second argument for the partner app / portal
```

4. If nothing arrives, check:
   - **Edge Functions → push → Logs**: 401 means the secret differs between the function and `private.push_config`;
     503 means a secret is missing.
   - **pg_net requests**: `select status_code, content, created from net._http_response order by created desc limit 5;`

Tapping a push opens the related booking or visit, otherwise the notifications screen. When the app
or tab is already open, the in-app snackbar or toast shows instead. Signing out removes the device's
token, and tokens that FCM reports as dead are deleted automatically.
