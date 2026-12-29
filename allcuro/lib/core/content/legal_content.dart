// ALLCURO legal content: Privacy Policy and Terms & Conditions.
//
// IMPORTANT: this text should be reviewed by a qualified lawyer before launch.
//
// The same text lives in three places, generated from one source; keep them in step:
//   allcuro_web/src/data/legal.ts
//   allcuro/lib/core/content/legal_content.dart
//   allcuro_partner/lib/core/content/legal_content.dart
// Contact details (email, phone) are not written here: each page shows the live
// values from site_settings key "contact".

import 'package:flutter/foundation.dart';

enum LegalLink { privacy, terms, deleteAccount }

/// A paragraph ([text]) or a bullet list ([bullets]).
@immutable
class LegalBlock {
  final String? text;
  final List<String>? bullets;

  const LegalBlock.p(String this.text) : bullets = null;
  const LegalBlock.list(List<String> this.bullets) : text = null;
}

@immutable
class LegalSection {
  final String heading;
  final List<LegalBlock> body;

  /// Links shown under the section.
  final List<LegalLink> links;

  /// Show the live contact details (email, phone) under the section.
  final bool contact;

  const LegalSection({required this.heading, required this.body, this.links = const [], this.contact = false});
}

@immutable
class LegalDoc {
  final String title;
  final String lastUpdated;
  final List<String> intro;
  final List<LegalLink> introLinks;
  final List<LegalSection> sections;

  const LegalDoc({
    required this.title,
    required this.lastUpdated,
    required this.intro,
    required this.introLinks,
    required this.sections,
  });
}

const legalLinkLabels = <LegalLink, String>{
  LegalLink.privacy: 'Privacy Policy',
  LegalLink.terms: 'Terms & Conditions',
  LegalLink.deleteAccount: 'Delete Account',
};

const privacyPolicy = LegalDoc(
  title: 'Privacy Policy',
  lastUpdated: '29 December 2026',
  intro: [
    'ALLCURO runs a home-healthcare marketplace in India through its website and its customer and partner apps (together, the "Platform"). Families use the Platform to book home visits by verified nurses, doctors and physiotherapists, care-centre admissions and medical equipment on rent. Healthcare professionals and care centres ("Partners") use it to receive and manage that work.',
    'This Privacy Policy explains what personal data we collect, why we collect it, who we share it with and the choices and rights you have. It is published under the Information Technology Act, 2000 and the Information Technology (Reasonable Security Practices and Procedures and Sensitive Personal Data or Information) Rules, 2011, and is written to meet the Digital Personal Data Protection Act, 2023 ("DPDP Act"). For the purposes of the DPDP Act, ALLCURO is the Data Fiduciary for the personal data described here.',
    'This policy should be read together with our Terms & Conditions.',
  ],
  introLinks: [LegalLink.terms],
  sections: [
    LegalSection(
      heading: '1. Data we collect from customers',
      body: [
        LegalBlock.p('When you use the Platform to book care, we collect:'),
        LegalBlock.list([
          'Account details: your mobile number (used for sign-in by one-time password), name, email address (optional), city and an emergency family contact.',
          'Patient details you enter for a booking: the patient\'s name, age, gender, relationship to you, medical conditions, care needs and any notes for the care professional.',
          'Addresses: the care address and any saved addresses, with map coordinates.',
          'Booking and payment records: the services booked, dates, amounts, coupons used, payment status and the payment reference returned by our payment gateway.',
          'Visit records: visit start and end times, the Vital Signs & Visit Report written by the care professional, ratings and reviews.',
          'Location: your device location when you allow it, to set a care address and to share your position if you raise an SOS alert.',
          'Messages and support requests you send to our care desk.',
        ]),
      ],
    ),
    LegalSection(
      heading: '2. Data we collect from partners',
      body: [
        LegalBlock.p('When you sign up as a nurse, doctor, physiotherapist, caregiver or care centre, we also collect:'),
        LegalBlock.list([
          'Identity (KYC): your Aadhaar number, of which we store only the last 4 digits, and photos of your Aadhaar card. We do not store your full Aadhaar number.',
          'Professional registration: your nursing or medical registration (NUID, State Nursing Council or National Medical Commission / State Medical Council registration), qualifications, certificates and other documents you upload, and the result of checking them against public registers.',
          'Profile details: photo, experience, skills, languages, service areas, availability and, for care centres, facility details, licences, rooms and staff information.',
          'Bank details: account holder name, account number and IFSC, used only to pay out your earnings.',
          'Work records: visits assigned and completed, visit reports you write, ratings, earnings, commission and payouts.',
          'Location: your device location during an active visit, so the family and our care desk can follow the visit, and when you raise an SOS alert.',
        ]),
      ],
    ),
    LegalSection(
      heading: '3. Data collected automatically',
      body: [
        LegalBlock.list([
          'Device and app information such as device model, operating system, app version and notification token, used to keep you signed in and send booking updates.',
          'Basic logs (for example, sign-in times and errors) used to keep the Platform secure and working.',
        ]),
        LegalBlock.p('We do not use advertising trackers and we do not sell personal data.'),
      ],
    ),
    LegalSection(
      heading: '4. Why we use your data',
      body: [
        LegalBlock.list([
          'To create and secure your account and sign you in by SMS one-time password.',
          'To take bookings, match them with a suitable verified Partner, and run the visit (start OTP, live tracking, visit report).',
          'To take payments, issue refunds and keep accounting and tax records.',
          'To verify Partners before they can accept work, and to pay Partners their earnings.',
          'To respond to SOS alerts, support requests, complaints and disputes.',
          'To send service messages about your bookings, visits, verification and payouts.',
          'To keep the Platform safe, prevent fraud and misuse, and meet our legal obligations.',
          'To improve our services using aggregated information that does not identify you.',
        ]),
        LegalBlock.p('We process personal data on the basis of your consent, which you give when you sign up and when you make a booking, and for the legitimate uses permitted by the DPDP Act, such as responding to a medical emergency or complying with law. You may withdraw your consent at any time (see "Your rights"), but we may then be unable to provide some or all of the services.'),
      ],
    ),
    LegalSection(
      heading: '5. Health information',
      body: [
        LegalBlock.p('Health information, such as the patient\'s conditions, care needs and Vital Signs & Visit Reports, is sensitive personal data. We collect only what is needed to deliver the care you book. When a visit is completed, the report is emailed as a PDF to you and to the Partner who made the visit, if we have your email addresses. It is never sent on WhatsApp. It is shown only to you, to the Partner assigned to your booking and to authorised ALLCURO care-desk staff who need it to coordinate care or handle an emergency.'),
        LegalBlock.p('Visit reports are records written by the care professional. They are not a diagnosis or prescription by ALLCURO, and they do not replace a consultation with your doctor.'),
      ],
    ),
    LegalSection(
      heading: '6. Location',
      body: [
        LegalBlock.list([
          'Customers: we use your location, if you allow it, to find your address and to show nearby services. Your care address is shared with the Partner assigned to your booking.',
          'Partners: while a visit is in progress we use your location so the family and our care desk can see that you are on the way and on site. We do not track Partners outside active visits.',
          'SOS: when anyone raises an SOS alert, their current location is shared with the ALLCURO care desk so help can be arranged.',
        ]),
        LegalBlock.p('You can turn off location access in your device settings, but some features, such as live tracking and SOS location, will not work without it.'),
      ],
    ),
    LegalSection(
      heading: '7. Who we share data with',
      body: [
        LegalBlock.list([
          'The assigned Partner: when a booking is assigned, the Partner sees the patient\'s details, the care address, the contact number for the visit and the care notes needed to do the visit.',
          'Customers: families see a Partner\'s public profile (name, photo, qualifications, experience, ratings) and, during a visit, the Partner\'s live location.',
          'Service providers who process data on our behalf, under contract: Supabase (hosting, database, sign-in and file storage), Twilio (sending SMS one-time passwords), Brevo (sending emails), Meta Platforms (WhatsApp messages, only if you turn on WhatsApp updates), Cashfree Payments (payment processing, refunds and payouts) and Google Maps (maps, address search and location).',
          'Authorities: government, regulators, courts or law-enforcement agencies, when required by law or to protect someone\'s life or safety.',
          'A successor business, if ALLCURO is merged, acquired or restructured, subject to this policy.',
        ]),
        LegalBlock.p('We do not sell or rent personal data, and we do not share it with advertisers.'),
      ],
    ),
    LegalSection(
      heading: '8. Payments',
      body: [
        LegalBlock.p('Payments are processed by Cashfree Payments, a licensed payment aggregator. Your card, UPI, net-banking or wallet details are entered on Cashfree\'s secure checkout and are never stored by ALLCURO. We keep only the payment reference, amount and status.'),
      ],
    ),
    LegalSection(
      heading: '9. Where your data is stored',
      body: [
        LegalBlock.p('Your data is stored with our service providers, whose servers may be located in or outside India. Where data is transferred outside India, we do so only as permitted under the DPDP Act and with providers that protect it with reasonable security safeguards.'),
      ],
    ),
    LegalSection(
      heading: '10. Children',
      body: [
        LegalBlock.p('You must be at least 18 years old to create an account. Care for a child or another person who cannot consent may be booked only by a parent, lawful guardian or authorised family member, who gives consent for the patient\'s data to be used to deliver that care. We do not knowingly create accounts for children, do not track or monitor children\'s behaviour and do not direct advertising at them.'),
      ],
    ),
    LegalSection(
      heading: '11. Security',
      body: [
        LegalBlock.p('We use reasonable security practices in line with the SPDI Rules, including encryption in transit, access controls that limit each user to their own records, role-based access for our staff, and secure storage for KYC documents. No system is completely secure; if a personal data breach occurs, we will act to contain it and inform affected users and the Data Protection Board of India as required by law.'),
      ],
    ),
    LegalSection(
      heading: '12. How long we keep data',
      body: [
        LegalBlock.list([
          'Account and profile data: for as long as your account is open.',
          'After you delete your account: your profile, saved addresses, partner profile, KYC and registration documents, bank details and uploaded files are deleted.',
          'Booking and payment records are kept after deletion, with your name, phone number and address removed (anonymised), because Indian tax and accounting laws require us to keep transaction records, usually for at least 8 years.',
          'Partner earnings and payout records are kept for the same reason.',
          'We may keep data for longer where needed to resolve a dispute, handle a legal claim or comply with a legal order.',
        ]),
      ],
    ),
    LegalSection(
      heading: '13. Your rights',
      body: [
        LegalBlock.p('Under the DPDP Act you have the right to:'),
        LegalBlock.list([
          'Access: ask for a summary of the personal data we hold about you and how we use it, and who we have shared it with.',
          'Correction and completion: correct inaccurate or incomplete data. You can edit most details yourself in your profile.',
          'Erasure: ask us to delete your data, subject to the records we must keep by law. You can delete your account yourself (see below).',
          'Withdraw consent: stop us from processing your data for a purpose you consented to.',
          'Grievance redressal: complain to us and get a response.',
          'Nominate: nominate another person to exercise your rights if you die or become unable to do so.',
        ]),
        LegalBlock.p('To use any of these rights, contact us using the details below. We may need to confirm your identity first. If you are not satisfied with our response, you may complain to the Data Protection Board of India.'),
      ],
    ),
    LegalSection(
      heading: '14. Deleting your account',
      body: [
        LegalBlock.p('You can delete your ALLCURO account at any time from the Delete Account page on our website or from Profile > Delete account in the app. The same account works for customers and partners.'),
        LegalBlock.p('Before deleting, any active bookings, visits in progress, pending admission requests, unpaid earnings or open SOS alerts must be completed or resolved. Deleting is permanent and cannot be undone.'),
      ],
      links: [LegalLink.deleteAccount],
    ),
    LegalSection(
      heading: '15. Grievance Officer and contact',
      body: [
        LegalBlock.p('If you have a question, request or complaint about your personal data or this policy, contact ALLCURO\'s Grievance Officer. We will acknowledge your message promptly and resolve it within the time required by law, and in any case within 30 days.'),
      ],
      contact: true,
    ),
    LegalSection(
      heading: '16. Changes to this policy',
      body: [
        LegalBlock.p('We may update this policy from time to time. We will post the new version here with a new "Last updated" date and, for significant changes, tell you in the app or by SMS. Using the Platform after an update means you accept the updated policy.'),
      ],
    ),
  ],
);

const termsAndConditions = LegalDoc(
  title: 'Terms & Conditions',
  lastUpdated: '7 December 2026',
  intro: [
    'These Terms & Conditions ("Terms") govern your use of the ALLCURO website and the ALLCURO customer and partner apps (together, the "Platform"). By creating an account or using the Platform you agree to these Terms and to our Privacy Policy. If you do not agree, please do not use the Platform.',
    'These Terms are an electronic record under the Information Technology Act, 2000 and do not require a physical or digital signature.',
  ],
  introLinks: [LegalLink.privacy],
  sections: [
    LegalSection(
      heading: '1. What ALLCURO does',
      body: [
        LegalBlock.p('ALLCURO is a technology marketplace. It connects families ("Customers") with independent, verified healthcare professionals (nurses, doctors, physiotherapists and caregivers) and care centres ("Partners") for care at home or in a care centre, and offers medical equipment on rent.'),
        LegalBlock.list([
          'Partners are independent professionals or establishments, not employees of ALLCURO. Each Partner is responsible for the care they provide and for holding a valid registration or licence.',
          'ALLCURO verifies Partners\' identity and registration before they can accept work, coordinates bookings and payments, and supports both sides through its care desk.',
          'ALLCURO is not a hospital, clinic or pharmacy, and does not itself practise medicine or nursing.',
          'Any medical advice comes from the treating professional, using their own judgement and within the limits of their registration and applicable professional rules, including the Telemedicine Practice Guidelines where they apply. A home visit or a visit report is not a substitute for a consultation with your own doctor where one is needed.',
        ]),
      ],
    ),
    LegalSection(
      heading: '2. Not an emergency service',
      body: [
        LegalBlock.p('ALLCURO is not an emergency or ambulance service. In a medical emergency, call 112 (or 108 for an ambulance) or go to the nearest hospital immediately. The SOS feature alerts the ALLCURO care desk, which will try to help, but it does not replace emergency services.'),
      ],
    ),
    LegalSection(
      heading: '3. Eligibility',
      body: [
        LegalBlock.p('You must be at least 18 years old and able to enter into a binding contract under Indian law to use the Platform. If you book care for someone else, you confirm that you are authorised to do so and to share their information with us.'),
      ],
    ),
    LegalSection(
      heading: '4. Your account and sign-in',
      body: [
        LegalBlock.list([
          'You sign in with your mobile number and a one-time password (OTP) sent by SMS. Keep your phone and OTPs secure and never share an OTP with anyone, including people claiming to be from ALLCURO.',
          'You are responsible for activity on your account and for keeping your details accurate and up to date.',
          'Tell us immediately if you think someone else has used your account.',
        ]),
      ],
    ),
    LegalSection(
      heading: '5. Bookings and payment',
      body: [
        LegalBlock.list([
          'All bookings are prepaid online through our payment partner, Cashfree Payments. A booking is confirmed only after the payment succeeds. We do not accept cash payments to Partners for bookings made on the Platform.',
          'Prices are set by ALLCURO and shown before you pay, including any applicable taxes and charges. Prices may change, but the price shown when you paid applies to that booking.',
          'Coupons and offers are subject to their own conditions, may be withdrawn at any time, have no cash value and cannot be combined unless stated.',
          'ALLCURO assigns a suitable verified Partner to your booking. If the chosen Partner becomes unavailable, we may assign another Partner with similar qualifications.',
          'You must give accurate patient, address and care information. Partners may decline or stop a visit if the information was materially wrong or the situation is unsafe.',
        ]),
      ],
    ),
    LegalSection(
      heading: '6. Visits and the start OTP',
      body: [
        LegalBlock.list([
          'For every home visit you receive a visit start OTP. Share it with the Partner only when they have arrived and you are satisfied they are the assigned person. The visit starts when the Partner enters the OTP.',
          'During the visit you can follow the Partner\'s live location, and afterwards you can read the Vital Signs & Visit Report.',
          'Please provide a safe environment and treat Partners with respect. Partners may leave a visit if they are harassed, threatened or put at risk.',
        ]),
      ],
    ),
    LegalSection(
      heading: '7. Cancellations and refunds',
      body: [
        LegalBlock.p('To cancel or reschedule a booking, or to raise a problem with a visit, contact the ALLCURO care desk. Refunds, if any, depend on when you cancel and whether the Partner has already been assigned or travelled, and are decided by the care desk fairly and in line with applicable consumer protection law. Approved refunds are made to the original payment method through Cashfree, usually within 5 to 7 working days.'),
      ],
    ),
    LegalSection(
      heading: '8. Acceptable use',
      body: [
        LegalBlock.p('You agree not to:'),
        LegalBlock.list([
          'give false information, impersonate anyone or create accounts for others without their authority;',
          'arrange or pay for services booked through the Platform directly with a Partner to avoid the Platform;',
          'harass, abuse, discriminate against or endanger Partners, Customers or ALLCURO staff;',
          'ask a Partner to do anything illegal, unsafe or outside their professional scope;',
          'misuse the SOS feature, interfere with the Platform\'s security or copy its content without permission.',
        ]),
      ],
    ),
    LegalSection(
      heading: '9. Partner obligations',
      body: [
        LegalBlock.p('If you are a Partner, you also agree to:'),
        LegalBlock.list([
          'provide true, complete and current KYC, registration, qualification, licence and bank details, and update them if they change;',
          'hold and maintain a valid registration with the relevant council (such as a State Nursing Council, the National Medical Commission or a State Medical Council) or the licences required for your care centre;',
          'provide care with reasonable skill and care, within your qualifications and in line with applicable law and professional codes of conduct;',
          'arrive on time, use the visit start OTP, behave professionally and respect the privacy and dignity of patients and families;',
          'write an accurate and honest Vital Signs & Visit Report for every visit;',
          'keep patient information confidential and use it only to provide the booked care.',
        ]),
        LegalBlock.p('ALLCURO\'s approval of your profile is not an endorsement of your clinical work, and ALLCURO may re-verify you at any time.'),
      ],
    ),
    LegalSection(
      heading: '10. Partner payouts and commission',
      body: [
        LegalBlock.p('Partners earn the amount shown for each completed booking, after ALLCURO\'s commission or platform fee and any applicable taxes or deductions. Earnings are paid to the bank account you registered, on the payout schedule shown in the partner app. ALLCURO may withhold or adjust a payout for a booking that is cancelled, refunded, disputed or found to involve fraud or a breach of these Terms. Partners are responsible for their own income tax and GST obligations.'),
      ],
    ),
    LegalSection(
      heading: '11. Limitation of liability',
      body: [
        LegalBlock.list([
          'The Platform is provided "as is". We work to keep it available and accurate but do not guarantee that it will be uninterrupted or error-free.',
          'Partners are independently responsible for the professional services they provide. To the extent permitted by law, ALLCURO is not liable for the acts, omissions or clinical decisions of Partners, but we will help you raise a complaint and cooperate with any investigation.',
          'To the extent permitted by law, ALLCURO is not liable for indirect or consequential losses, and ALLCURO\'s total liability for any claim relating to a booking is limited to the amount you paid for that booking.',
          'Nothing in these Terms limits liability that cannot be limited under Indian law, or your rights under the Consumer Protection Act, 2019.',
        ]),
      ],
    ),
    LegalSection(
      heading: '12. Suspension and termination',
      body: [
        LegalBlock.p('We may suspend or close an account, hide a Partner\'s profile or cancel a booking if we reasonably believe these Terms or the law have been broken, if information provided was false, or to protect the safety of any person. You may stop using the Platform and delete your account at any time; outstanding bookings, payments and payouts must be settled first.'),
      ],
      links: [LegalLink.deleteAccount],
    ),
    LegalSection(
      heading: '13. Changes to these Terms',
      body: [
        LegalBlock.p('We may update these Terms from time to time. We will post the new version here with a new "Last updated" date and, for significant changes, tell you in the app or by SMS. Using the Platform after an update means you accept the updated Terms.'),
      ],
    ),
    LegalSection(
      heading: '14. Governing law and disputes',
      body: [
        LegalBlock.p('These Terms are governed by the laws of India. Please contact us first so we can try to resolve any dispute informally. Subject to your rights under consumer protection law, the courts in India having jurisdiction over ALLCURO\'s registered office will have jurisdiction over disputes arising from these Terms.'),
      ],
    ),
    LegalSection(
      heading: '15. Contact',
      body: [
        LegalBlock.p('For questions about these Terms, bookings, payouts or complaints, contact the ALLCURO care desk:'),
      ],
      contact: true,
    ),
  ],
);
