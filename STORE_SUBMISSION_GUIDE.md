# ALLCURO — Google Play & App Store submission guide

Everything to fill in on **Google Play Console** and **App Store Connect** for both apps,
plus what must be fixed in the code before the first upload.

| | Customer app | Partner app |
|---|---|---|
| Folder | `allcuro/` | `allcuro_partner/` |
| Display name | Allcuro | Allcuro Partner |
| Android package (`applicationId`) | `com.allcuro.app` | `com.allcuro_partner.app` → **change, see §1.1** |
| iOS bundle ID | `com.allcuro.app` | `com.allcuro_partner.app` → **invalid on iOS, see §1.1** |
| Version | 1.0.0 (build 1) | 1.0.0 (build 1) |
| Android min / target SDK | 24 / 36 (Flutter defaults) | 24 / 36 |
| iOS minimum | 15.0 | 15.0 |
| Website pages used by the stores | `https://allcuro.com/privacy`, `/terms`, `/delete-account` | same |

> Domain: the code assumes **allcuro.com** (`site.ts`, partner `AppConfig`). Replace it everywhere below if the live site is on a different domain.
> Store rules change often. Where this guide says **verify in console**, the exact wording/options may differ from what's written here.

---

## 0. Accounts you need first

| | Google Play | Apple |
|---|---|---|
| Account type | **Organization** (not personal) | **Organization** (not individual) |
| Why | Health / medical apps that connect patients with care providers should be published by a registered business. Personal Play accounts created after Nov 2023 also need **12 testers × 14 days of closed testing** before production — organization accounts don't. | App Review guideline **5.1.1(ix)**: apps offering services in highly regulated fields such as healthcare must be submitted by a legal entity, not an individual. |
| Needs | D-U-N-S number, company documents, website, support email/phone | D-U-N-S number, legal entity name, website |
| Cost | USD 25 one-time | USD 99 / year |

Publish **both apps from the same account** under the company's legal name. The seller name shown on the stores is the legal entity, so the Privacy Policy and Terms should name the same entity (add it to `allcuro_web/src/data/legal.ts` and both apps' `lib/core/content/legal_content.dart`).

---

## 1. Fix before the first upload (blockers)

### 1.1 Partner app IDs (decide now — the Android ID can never change after publishing)
- iOS bundle IDs may only contain letters, digits, `-` and `.` — **`com.allcuro_partner.app` will be refused** by App Store Connect.
- Use one ID on both stores, e.g. **`com.allcuro.partner`**:
  - Android: `allcuro_partner/android/app/build.gradle.kts` → `applicationId` and `namespace`.
  - iOS: Xcode → Runner target → Signing & Capabilities → Bundle Identifier (all build configs).
- Also change both apps' `namespace = "com.example…"` to the real package (cosmetic, but cleaner).

### 1.2 Release signing (Android)
Both apps sign **release builds with the debug key** (`signingConfig = signingConfigs.getByName("debug")`). Play rejects this.
1. Create an upload keystore per app: `keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`.
2. Add `android/key.properties` (git-ignored) and a `release` signing config that reads it.
3. Enrol in **Play App Signing** on first upload (default). Keep the upload keystore and its passwords safe — losing them needs a Play support reset.
4. Upload an **Android App Bundle**: `flutter build appbundle --release`.

### 1.3 iPad or iPhone only?
Both Xcode projects have `TARGETED_DEVICE_FAMILY = "1,2"` (iPhone **and** iPad). That makes **iPad screenshots mandatory** and App Review will test on iPad.
- Recommended for v1: set to **iPhone only** (`1`) in Runner → General → Supported Destinations (remove iPad). The apps still run on iPad in compatibility mode.
- If you keep iPad, prepare 13-inch iPad screenshots (§5.2) and test layouts on iPad.

### 1.4 iOS permission texts
| App | Key | Status |
|---|---|---|
| Customer | `NSLocationWhenInUseUsageDescription` | ✅ present |
| Customer | `NSPhotoLibraryUsageDescription` | ❌ **add** — `file_picker` (prescription upload) references the photo library; missing text causes an upload warning or rejection. Suggested: "ALLCURO lets you choose a photo of your prescription to attach to a medicine order." |
| Partner | Camera, Photo library, Location when in use | ✅ present |

Also add to both `Info.plist`: `ITSAppUsesNonExemptEncryption` = `NO` (the apps only use standard HTTPS), so you aren't asked about export compliance on every build.

### 1.5 Partner app — foreground location service (Android)
The partner app declares `FOREGROUND_SERVICE_LOCATION` and shows a persistent notification while sharing live location during a visit (`visit_location_tracker.dart`). Play requires a **Foreground service declaration** (see §3.10) with a short **video** showing:
1. Partner opens an assigned visit → taps "Start trip".
2. The ongoing "Sharing location" notification appears.
3. The customer's booking shows the live map.
4. Location sharing stops when the visit completes.

The app does **not** request background location (`ACCESS_BACKGROUND_LOCATION`) — keep it that way. Adding it would trigger a much stricter review.

### 1.6 Test login for reviewers (both stores need it)
Sign-in is SMS OTP, which reviewers can't receive. In Supabase → **Authentication → Sign In / Providers → Phone → Test phone numbers and OTPs**, add fixed numbers, e.g.:

| Use | Phone | OTP | Prepare in admin |
|---|---|---|---|
| Customer reviewer | +91 90000 00001 | 123456 | Profile filled in; a saved address; one completed booking (so Bookings / visit report / rating are visible) |
| Partner reviewer — nurse | +91 90000 00002 | 123456 | Partner row **approved**; one assigned visit in the future |
| Partner reviewer — centre | +91 90000 00003 | 123456 | Centre row **approved**; rooms added; one paid admission waiting |

Never reuse these numbers for real people. Do **not** delete these accounts while a review is open (App Review tests "Delete account" — use a fourth number for that, or tell them which one they may delete).

### 1.7 Production keys and config
- Cashfree: set `CASHFREE_ENV=production` and the live client ID/secret in Supabase secrets **only when you go live**; review can be done in sandbox (say so in review notes).
- Google Maps API keys: restrict the Android key to each package name + the **SHA-1 of the Play app signing key** (Play Console → Setup → App signing) and the upload key. Restrict the iOS key to each bundle ID.
- Build with the Supabase URL / anon key (the apps show demo behaviour without them).
- Set `pubspec.yaml` `description:` (still "A new Flutter project.") — not shown on stores, but tidy.

### 1.8 Medicines in the customer app — **hidden for v1 (done 2026-12-09)**

> Medicine ordering is switched off in the app (`allcuro/lib/core/config/app_features.dart` → `AppFeatures.medicines = false`): no home banner, and `/medicines` shows "Coming soon". So **leave out** every medicine / prescription answer below (Data safety photos/files rows, App Privacy photos row, listing text). Flip the flag back when the licence is in place and update the store forms in the same release.

The customer app has a full **medicine ordering** flow with prescription upload (the website still shows "Coming soon").
- Selling medicines online in India requires a pharmacy/drug licence, and both stores scrutinise prescription-drug sales (Play: "Unapproved substances" / online pharmacy rules; Apple 1.4.3 and 5.1.1). Reviewers may ask for your licence.
- If you don't have the licence yet, **hide Medicines in the app build you submit** (same "Coming soon" as the website) and leave it out of the listing, data-safety answers about prescriptions, and screenshots.
- If you keep it: keep the licence document ready to upload, mention it in review notes, and keep the "Photos and files → prescription" answers in §3.4.

### 1.9 Privacy manifest (iOS)
Flutter plugins ship their own privacy manifests. Before upload, in Xcode: Product → Archive → **Generate Privacy Report** and check nothing is flagged. If App Store Connect warns about "required reason API" usage from the Runner itself, add `ios/Runner/PrivacyInfo.xcprivacy` (NSPrivacyAccessedAPICategoryUserDefaults, reason `CA92.1`).

### 1.10 Pre-flight checklist
- [ ] IDs final (§1.1), release keystore (§1.2), iPhone-only or iPad assets (§1.3)
- [ ] Info.plist texts + encryption flag (§1.4)
- [ ] Reviewer test numbers + demo data (§1.6)
- [ ] Privacy, Terms and Delete-account pages live on the website, and the legal entity name added
- [ ] Lawyer review of the Privacy Policy / Terms
- [ ] App icons final (Android adaptive + iOS 1024×1024, no transparency on iOS)
- [ ] Tested on a real Android phone and a real iPhone with a release build
- [ ] Supabase SQL + `account` and `payments` functions deployed (done 2026-12-08); `partners` function deployed (2026-12-09)

---

## 2. Store listing text

Character limits: Play title 30, short description 80, full description 4000. Apple name 30, subtitle 30, promotional text 170, description 4000, keywords 100.

### 2.1 Customer app — "Allcuro"

**App name / Play title (30):** `Allcuro: Home Nursing & Care`

**Apple subtitle (30):** `Verified nurses at your home`

**Play short description (80):**
`Book verified nurses, doctors & physios at home. Care centres & equipment too.`

**Apple promotional text (170)** — can be changed any time without review:
`Book a verified nurse, doctor or physiotherapist at home in minutes. Track their arrival live, start the visit with an OTP and get a vital-signs report after.`

**Full description (Play & Apple):**
```
ALLCURO brings trusted healthcare to your home. Book verified nurses, doctors and physiotherapists for home visits, find a care centre for a loved one, and rent medical equipment — all in one app.

HOME VISITS BY VERIFIED PROFESSIONALS
• Nurses for injections, IV drips, wound dressing, catheter care, post-operative and elderly care
• Doctor home visits and physiotherapy sessions
• Caregivers, mother & baby care and hospital companions
• Book a short procedure visit or a longer shift — choose the date and time slot that suits you
• See each professional's qualifications, experience, languages and rating before you book

SAFE, TRACKED VISITS
• Every professional is checked by ALLCURO: registration with the nursing or medical council and ID verification
• Track your nurse or doctor live on the map as they travel to you
• The visit starts only when you share your one-time code at the door
• After the visit, view the vital signs and visit report recorded by the professional
• Rate your visit to help us keep quality high

CARE CENTRES
• Compare care centres by type, services, room types and facilities
• Book an admission for 7, 15 or 30 days and get a confirmation from the centre

MEDICAL EQUIPMENT ON RENT
• Hospital beds, oxygen concentrators, wheelchairs and more
• Weekly or monthly plans with delivery to your address

SIMPLE AND SECURE
• Sign in with your mobile number — no passwords
• Pay securely online with UPI, cards or net banking through Cashfree
• Save addresses for yourself and family members
• Coupons and offers applied automatically at checkout
• Booking updates and notifications at every step
• SOS button during a visit to reach the ALLCURO care desk

IMPORTANT
ALLCURO is not an emergency service. In a medical emergency, call 112 or go to the nearest hospital.

Questions? Write to care@allcuro.com.
```
(If Medicines stays in v1, add a "MEDICINES" block: "Order medicines with a prescription upload, delivered to your door.")

**Apple keywords (100, comma-separated, no spaces after commas, don't repeat words from the name):**
`home nurse,nursing,doctor visit,physiotherapy,elder care,caregiver,patient care,icu,injection,bed`

**Support URL:** `https://allcuro.com` (a page with contact details — the home page footer has them)
**Marketing URL (Apple, optional):** `https://allcuro.com`
**Privacy Policy URL:** `https://allcuro.com/privacy`
**Copyright (Apple):** `© 2026 <Legal entity name>`

### 2.2 Partner app — "Allcuro Partner"

**App name / Play title (30):** `Allcuro Partner`

**Apple subtitle (30):** `For nurses, doctors & centres`

**Play short description (80):**
`Get home-visit bookings as a verified nurse, doctor, physio or care centre.`

**Apple promotional text (170):**
`Join ALLCURO as a nurse, doctor, physiotherapist or care centre. Get verified, receive home-visit bookings near you and track your earnings and payouts.`

**Full description:**
```
ALLCURO Partner is the app for healthcare professionals and care centres who work with ALLCURO.

FOR NURSES, DOCTORS AND PHYSIOTHERAPISTS
• Sign up with your mobile number and get verified: nursing registration (NUID or State Nursing Council), medical council registration or physiotherapy certificate, plus Aadhaar
• Work freelance on the dates and time slots you choose, or full-time
• Receive visits assigned to you by ALLCURO, with patient details, address and directions
• Share your live location on the way so the family knows when you'll arrive
• Start the visit with the patient's one-time code, follow the visit timer and record vital signs and a visit report in the app
• See your ratings, earnings and payouts to your bank account
• SOS button to reach the ALLCURO care desk during any visit

FOR CARE CENTRES
• List your centre with photos, room types, services, staff and equipment
• Upload licences and compliance documents for verification
• Receive admission requests from families and accept, decline or waitlist them
• Track bed occupancy, revenue and reviews

YOUR PROFILE
• Edit the public profile families see: photo, headline, languages, skills and the services you offer
• Manage documents, bank details and availability in one place

ALLCURO reviews every partner before they go live. Questions? Write to care@allcuro.com.
```

**Apple keywords (100):**
`nurse jobs,home nursing,doctor,physiotherapist,care centre,healthcare,visits,earnings,caregiver`

URLs: same as the customer app (Support could be `https://allcuro.com/partner/welcome`).

---

## 3. Google Play Console — App content (Policy → App content)

Do this for **each** app. Answers differ where noted.

### 3.1 Privacy policy
`https://allcuro.com/privacy` (both apps).

### 3.2 App access
**All or some functionality is restricted** → add instructions:
- Customer: "Sign in with phone +91 90000 00001, OTP 123456. Book any nurse service; payments run in Cashfree sandbox — use UPI ID `success@upi` or Cashfree's test card."
- Partner: "Nurse: +91 90000 00002 / 123456 (approved, has an assigned visit). Care centre: +91 90000 00003 / 123456 (approved, has an admission request)."
(Use Cashfree's current sandbox test details from their docs.)

### 3.3 Ads
**No, my app does not contain ads.**

### 3.4 Data safety
General answers (both apps):
- Does your app collect or share any of the required user data types? **Yes**
- Is all data encrypted in transit? **Yes** (HTTPS / TLS to Supabase, Cashfree, Google)
- Do you provide a way for users to request that their data is deleted? **Yes** — in-app (Profile → Delete account) and web: `https://allcuro.com/delete-account`
- Independent security review: **No** (unless you get one)

"Shared" means sent to a third party. Transfers to **service providers** that process data for you (Supabase hosting, Twilio SMS, Cashfree payments, Google Maps) and transfers the **user starts and expects** (the booked nurse seeing the patient's address) are not counted as sharing by Play. With that reading, declare **Collected = Yes, Shared = No** below. If your lawyer prefers the conservative reading, mark the patient/address rows as Shared → "App functionality".

#### Customer app
| Category → data type | Collected | Required / optional | Purposes |
|---|---|---|---|
| Personal info → Name | Yes | Required | App functionality, Account management |
| Personal info → Email address | Yes | Optional | Account management, Developer communications |
| Personal info → Phone number | Yes | Required | Account management, App functionality |
| Personal info → Address | Yes | Required | App functionality (where the visit/delivery happens) |
| Personal info → User IDs | Yes | Required | Account management |
| Personal info → Other info | Yes | Optional | App functionality (emergency contact, patient name/age/gender) |
| Financial info → User payment info | Yes (entered in the Cashfree SDK) | Required to book | App functionality |
| Financial info → Purchase history | Yes | Required | App functionality (bookings, invoices) |
| Health and fitness → Health info | Yes | Optional | App functionality (patient notes, vital signs & visit report) |
| Location → Approximate location | Yes | Optional | App functionality |
| Location → Precise location | Yes | Optional | App functionality (address pin, nearby care) |
| Photos and videos → Photos | Yes *(only if Medicines is in v1)* | Optional | App functionality (prescription) |
| Files and docs | Yes *(only if Medicines is in v1)* | Optional | App functionality (prescription PDF) |
| App activity → Other user-generated content | Yes | Optional | App functionality (ratings and reviews) |
| App info and performance, Device IDs | Check the **Cashfree** and **Google Maps** SDK data-safety guidance and add what they list (usually crash/diagnostics and device identifiers for fraud prevention) | — | — |

Not collected: contacts, calendar, messages, audio, web history, installed apps, advertising ID.

#### Partner app
| Category → data type | Collected | Required / optional | Purposes |
|---|---|---|---|
| Personal info → Name, Phone number, Email, User IDs | Yes | Required (email optional) | Account management, App functionality |
| Personal info → Address | Yes | Required | App functionality (city/area served, centre address) |
| Personal info → Other info | Yes | Required | App functionality, Fraud prevention (Aadhaar last 4 digits, registration number, council, qualification, experience) |
| Financial info → Other financial info | Yes | Required for payouts | App functionality (bank account, IFSC, PAN), earnings & payouts |
| Health and fitness → Health info | Yes | Required during visits | App functionality (vital signs & visit report the partner records for the patient) |
| Location → Precise / Approximate location | Yes | Required during visits | App functionality (live tracking for the customer and care desk, SOS) |
| Photos and videos → Photos | Yes | Required | App functionality, Fraud prevention (Aadhaar card photo, certificates, profile/centre photos) |
| Files and docs | Yes | Required | App functionality (licences, compliance documents) |
| App activity → Other user-generated content | Yes | Optional | App functionality (public profile text) |
| SDK data (Google Maps) | per Google's guidance | — | — |

### 3.5 Content rating (IARC questionnaire)
- Category: **"All other app types"** (reference, utility, productivity, communication…).
- Violence, fear, sexuality, crude humour, gambling, profanity: **No**.
- Controlled substances: **No**. If Medicines ships, answer according to how the console phrases "references to drugs" — selling prescription medicine with a prescription is usually *not* "drug use" content, but read the question carefully.
- Users can interact / exchange content with each other: **No** (no chat; ratings only).
- **Shares the user's current physical location with other users: Yes** (partner's live location is shown to the customer; the customer's visit address/pin is shown to the assigned partner).
- Digital purchases: **No** (the apps sell real-world services).
- Expected result: Everyone / 3+ to Teen range with a "Shares location" notice. Accept what IARC gives.

### 3.6 Target audience and content
- Target age groups: **18 and over** only (both apps).
- Appeals to children: **No**.

### 3.7 News app → **No**. 3.8 Government app → **No**. 3.9 Financial features → **None** (paying a merchant for services isn't a financial feature).

### 3.10 Foreground service permissions (partner app only)
- Permission: `FOREGROUND_SERVICE_LOCATION`.
- Task type: **Location sharing / navigation during an active job**.
- Description: "While the partner travels to and attends a home visit assigned to them, the app shares their live location with the patient's family and the ALLCURO care desk. Sharing starts when the partner taps Start trip, shows an ongoing notification, and stops when the visit ends."
- Video link: unlisted YouTube video from §1.5.

### 3.11 Health apps declaration
Policy → App content → **Health apps**. Tick every option that matches (options **verify in console**):

| App | Select | Don't select |
|---|---|---|
| Customer | **Medical → Healthcare services and management** (connects patients with nurses, doctors, physios and care centres; booking and visit management). If Medicines ships and a "Medication / pharmacy" option exists, tick it too. | Medical device apps (the app doesn't diagnose or interpret vitals), Clinical decision support, Mental health, Period tracking, Fitness, Nutrition, Sleep |
| Partner | **Medical → Healthcare services and management** (professionals receive and manage home-care visits and record visit reports). | Same as above |

- **Health Connect:** not used — answer **No** to any Health Connect question.
- **Medical device / regulatory:** **No**. The vital-signs report only records what the professional measured; the app doesn't diagnose or recommend treatment. Keep the store text free of diagnostic or treatment claims so it stays that way.
- Disclaimer: the listing already says "not an emergency service — call 112". Keep it.

### 3.12 Data deletion
Delete account URL: `https://allcuro.com/delete-account`. Say that deletion is also available in the app (Profile → Delete account), and that booking/payment records and partner earnings are kept anonymised for tax/accounting.

### 3.13 Store settings
| | Customer | Partner |
|---|---|---|
| App or game | App | App |
| Category | **Medical** | **Business** (a work tool for professionals; Medical is also acceptable) |
| Tags (up to 5, pick the closest from Play's list) | Medical, Healthcare services / Doctor appointments, Home services, Senior care, Medical equipment | Business, Jobs, Medical, Healthcare |
| Contact email | care@allcuro.com | care@allcuro.com |
| Phone (optional) | care-desk number | care-desk number |
| Website | https://allcuro.com | https://allcuro.com/partner/welcome |

### 3.14 Countries, pricing, release
- Countries: **India** only for now (services, payments and verification are India-specific).
- Price: **Free**. No in-app products or subscriptions in Play Billing; payments go through Cashfree for real-world services, which Play allows.
- Release path: Internal testing → Closed testing → Production. Check the **pre-launch report** for crashes and accessibility before promoting.
- Target API level: the Flutter default 36 meets the current requirement. Check the warning banner in Play Console in case it has moved up.

---

## 4. App Store Connect

### 4.1 App information
| | Customer | Partner |
|---|---|---|
| Name | Allcuro: Home Nursing & Care | Allcuro Partner |
| Subtitle | Verified nurses at your home | For nurses, doctors & centres |
| Primary category | **Medical** | **Business** |
| Secondary category | **Health & Fitness** | **Medical** |
| Content rights | Does not contain third-party content | Same |
| Bundle ID | com.allcuro.app | com.allcuro.partner (after §1.1) |
| SKU | ALLCURO-CUSTOMER | ALLCURO-PARTNER |

### 4.2 App Privacy (nutrition label)
- Privacy Policy URL: `https://allcuro.com/privacy`.
- **Tracking: No.** The apps don't track users across other companies' apps or websites (no ads SDKs, no ATT prompt needed).
- Everything below is **"Data linked to you"**, used for **App Functionality** (plus Account management / Customer support where noted). Nothing is used for third-party advertising.

| Apple category → type | Customer | Partner |
|---|---|---|
| Contact Info → Name, Email, Phone, Physical Address | ✔ | ✔ |
| Contact Info → Other (emergency contact) | ✔ | — |
| Health & Fitness → Health | ✔ (patient notes, visit report) | ✔ (vitals the partner records) |
| Financial Info → Payment Info | ✔ (Cashfree SDK in the app) | — |
| Financial Info → Other Financial Info | — | ✔ (bank account, PAN, earnings) |
| Location → Precise Location, Coarse Location | ✔ | ✔ |
| Sensitive Info | — | ✔ (government ID: Aadhaar card) |
| User Content → Photos or Videos | ✔ *(only if Medicines ships)* | ✔ |
| User Content → Other User Content | ✔ (ratings, prescriptions) | ✔ (profile, documents) |
| Identifiers → User ID | ✔ | ✔ |
| Purchases → Purchase History | ✔ | — |
| Diagnostics | Add if Cashfree/Maps SDKs collect it (see their privacy manifests in the Privacy Report) | same |

### 4.3 Age rating questionnaire (verify wording in console)
Answer **None / No** to: violence, sexual content, nudity, profanity, horror, alcohol/tobacco/drugs, gambling, contests, unrestricted web access, user-generated content shared publicly, messaging/chat, advertising.

- **Medical or Treatment Information:** **Infrequent** for both apps. The apps show service descriptions and a recorded vital-signs report, but give no diagnosis or treatment guidance. (Choose "Frequent" only if you add health articles or advice.)
- **Health or wellness topics:** Yes / Infrequent, if asked.
- **Location sharing** (newer content descriptor): **Yes**. The partner's live location is shared with the customer; the customer's address is shared with the assigned partner.
- **Age assurance / parental controls:** No.
- Made for Kids: **No**.

App Store Connect works out the rating. Accept the result, and don't raise it just to be safe: a high rating hides the app from family-managed devices.

### 4.4 Pricing and availability
Free. Availability: **India** only. No In-App Purchases. Paying for real-world services (home visits, centre stays, equipment rental) outside Apple's payment system is allowed under guideline **3.1.3(e)**.

### 4.5 App Review information
- Sign-in required: **Yes** → give the test phone number and OTP from §1.6 in the username and password fields. Put the full steps in Notes.
- Contact: your name, phone and email.
- **Notes for the reviewer** (customer app, adapt for partner):
```
ALLCURO is a home-healthcare marketplace in India. Customers book verified nurses, doctors and physiotherapists for home visits, care-centre admissions and medical equipment rental.

Sign-in uses SMS OTP. Use the test number +91 90000 00001 with code 123456.

Payments are for real-world services delivered in person, so they use Cashfree (guideline 3.1.3(e)), not In-App Purchase. The build points at the Cashfree sandbox: use UPI ID success@upi.

All professionals are verified by ALLCURO before they appear: nursing/medical council registration (NUID / State Nursing Council / NMC) plus Aadhaar ID check. The vital-signs report only shows what the professional recorded. The app gives no diagnosis or treatment advice.

ALLCURO is not an emergency service. The app tells users to call 112.

Account deletion: Profile → Delete account. Please use the separate test account +91 90000 00004 / 123456 if you want to try deletion.
```
- Attachment (optional): a short screen recording of a booking → live tracking → OTP → report.

### 4.6 Other required fields
- Copyright, Support URL, Marketing URL (§2).
- Export compliance: "None of the algorithms…" (standard HTTPS only), or set `ITSAppUsesNonExemptEncryption = NO` (§1.4).
- **Account deletion (guideline 5.1.1(v)):** in-app ✅ (Profile → Delete account).
- Sign in with Apple: **not required** (phone OTP only, no third-party social login).
- Version release: "Manually release this version" for the first launch.

---

## 5. Graphics

> Ready-made Play assets: `store_assets/play/` (feature graphics + 8 framed screenshots per app). See `store_assets/README.md`.

### 5.1 Google Play
| Asset | Spec | Notes |
|---|---|---|
| App icon | 512 × 512 PNG, 32-bit, ≤ 1 MB | Same logo as the launcher icon (white "Allcuro" on #26593B). Partner: add a small "Partner" label or a different accent so the two icons can be told apart |
| Feature graphic | **1024 × 500** JPG or 24-bit PNG, no transparency | Required |
| Phone screenshots | 2–8, PNG/JPG, 9:16 portrait, **1080 × 1920** recommended (min side 320, max 3840) | At least 4 at ≥ 1080 px to be eligible for featuring |
| 7" and 10" tablet screenshots | Optional (needed only if you want tablet featuring) | |
| Promo video | Optional YouTube link | |

**Feature graphic — customer:** green (#26593B) background. On the left, "Allcuro" wordmark and the headline "Trusted care at home". Under it: "Nurses · Doctors · Physio · Care centres". On the right, a phone mockup of the home screen, or a photo of a nurse with an elderly patient. Keep text clear of the outer 10% because Play may crop the edges.

**Feature graphic — partner:** same green, headline "Grow your care practice". Under it: "Verified home-visit bookings for nurses, doctors & centres". Phone mockup of the partner home screen.

### 5.2 Apple
| Asset | Spec |
|---|---|
| App icon | 1024 × 1024 PNG, **no transparency**, no rounded corners (iOS adds them). Lives in the Xcode asset catalog |
| iPhone 6.9" screenshots | **1320 × 2868** (or 1290 × 2796) portrait. **Required.** 1–10 per language. Apple scales them down for smaller iPhones |
| iPhone 6.5" | 1242 × 2688. Only needed if you skip 6.9" |
| iPad 13" | **2064 × 2752**. Required only if the app supports iPad (§1.3) |
| App preview video | Optional, 15–30 s, same resolutions |

You can make the 6.9" screenshots on the iPhone 16/17 Pro Max simulator (`Cmd+S`). For Play, capture on a 1080 × 1920 emulator.

### 5.3 Screenshot plan (same storyboard on both stores; caption at the top of each frame)
**Customer app**
1. Home screen with service categories: "Healthcare at home, in a few taps"
2. Nurse list with ratings and qualifications: "Verified nurses, doctors & physios"
3. Booking: pick service, date and time slot: "Book a visit at a time that suits you"
4. Live tracking map on the booking: "Track your nurse live"
5. Visit OTP + timer: "Visits start only with your OTP"
6. Vital-signs & visit report: "Get a report after every visit"
7. Care centre detail: "Find the right care centre"
8. Equipment rental: "Rent hospital beds, oxygen & more"

**Partner app**
1. Role select (nurse / doctor / physio / centre): "Join ALLCURO as a care partner"
2. Verification steps: "Quick, secure verification"
3. Home with duty toggle and next visit: "Get visits near you"
4. Visit execution with map: "Navigate and share live location"
5. Vital-signs report entry: "Record vitals and visit notes"
6. Earnings & payouts: "Track earnings and payouts"
7. Centre requests (accept / decline / waitlist): "Manage admissions for your centre"
8. Public profile editor: "Show families what you offer"

Use the demo accounts (§1.6) with realistic but fake names. **Never show real patient data, Aadhaar numbers or phone numbers.**

---

## 6. After launch
- Answer every Play "policy declaration" email and every App Store Connect message promptly; health apps get re-reviewed often.
- Keep the Data safety form and App Privacy label up to date whenever you add an SDK or a data field (for example push notifications or analytics).
- When you turn on Medicines, update the listing, Data safety, App Privacy, Health declaration and screenshots in the same release.
- Version bumps: change `version: x.y.z+build` in each `pubspec.yaml`. The build number must go up for every upload.
