// Google Play phone screenshots of the ALLCURO Partner app, rendered headlessly
// from the real screens with invented demo data.
//
// Run from allcuro_partner/ (the defines switch the app's Supabase layer on so
// the screens that read it directly — e.g. Public profile — have data; every
// request is answered by the in-memory fake backend below, nothing leaves the
// machine):
//
//   flutter test test_store/store_screenshots_test.dart \
//     --dart-define-from-file=test_store/store_defines.json
//
// Raw 1080x2100 PNGs go to ../store_assets/play/partner/raw/ (paths assume
// the macOS SDK/font locations below). Then make the plain and framed
// versions (captions live in that script) with:
//
//   python3 test_store/make_store_images.py
//
// Fonts: test_store/fonts/PlusJakartaSans-<weight>.ttf are the static Google
// Fonts latin + latin-ext subsets merged into one file per weight (latin-ext
// carries ₹). Symbols Jakarta lacks (✓ …) fall back to Arial Unicode (macOS);
// MaterialIcons and Roboto come from the Flutter SDK cache.
//
// The view is 1080x2100 px at devicePixelRatio 2.625 (a 411 dp wide phone,
// e.g. Pixel 7). At 360 dp several real layouts squeeze (Maps / Call buttons
// wrap letter by letter, "Physiotherapist" truncates).
//
// Lives outside test/ so the normal `flutter test` run never picks it up.
// ignore_for_file: depend_on_referenced_packages, invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:allcuro_partner/core/network/supabase_config.dart';
import 'package:allcuro_partner/core/provider_role.dart';
import 'package:allcuro_partner/core/theme/app_theme.dart';
import 'package:allcuro_partner/core/verification_status.dart';
import 'package:allcuro_partner/features/auth/data/auth_repository.dart';
import 'package:allcuro_partner/features/auth/presentation/auth_view_model.dart';
import 'package:allcuro_partner/features/auth/presentation/onboarding_view_model.dart';
import 'package:allcuro_partner/features/auth/presentation/role_select_screen.dart';
import 'package:allcuro_partner/features/centre/data/models/bed_slot.dart';
import 'package:allcuro_partner/features/centre/data/models/placement_request_summary.dart';
import 'package:allcuro_partner/features/centre/data/models/room.dart';
import 'package:allcuro_partner/features/centre/presentation/home/centre_home_view_model.dart';
import 'package:allcuro_partner/features/centre/presentation/requests/centre_requests_screen.dart';
import 'package:allcuro_partner/features/centre/presentation/requests/centre_requests_view_model.dart';
import 'package:allcuro_partner/features/centre/presentation/rooms/room_inventory_screen.dart';
import 'package:allcuro_partner/features/earnings/data/earnings_models.dart';
import 'package:allcuro_partner/features/earnings/presentation/earnings_provider.dart';
import 'package:allcuro_partner/features/identity/data/verified_identity.dart';
import 'package:allcuro_partner/features/notifications/presentation/notifications_provider.dart';
import 'package:allcuro_partner/features/nurse/data/models/nurse_visit_model.dart';
import 'package:allcuro_partner/features/nurse/presentation/earnings/earnings_screen.dart';
import 'package:allcuro_partner/features/nurse/presentation/home/nurse_home_screen.dart';
import 'package:allcuro_partner/features/nurse/presentation/requests/nurse_visit_execution_screen.dart';
import 'package:allcuro_partner/features/nurse/presentation/requests/nurse_visit_view_model.dart';
import 'package:allcuro_partner/features/nurse/presentation/schedule/nurse_schedule_screen.dart';
import 'package:allcuro_partner/features/nurse/presentation/visits/assigned_visits_provider.dart';
import 'package:allcuro_partner/features/profile/presentation/public_profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ---------------------------------------------------------------------------
// Paths
// ---------------------------------------------------------------------------

final _fontsDir = '${Directory.current.path}/test_store/fonts';
const _materialFonts = '/Users/abhishek/development/flutter/bin/cache/artifacts/material_fonts';
const _symbolFont = '/System/Library/Fonts/Supplemental/Arial Unicode.ttf';
final _outDir = '${Directory.current.parent.path}/store_assets/play/partner/raw';

// ---------------------------------------------------------------------------
// Fonts
// ---------------------------------------------------------------------------

Future<ByteData> _bytes(String path) async => ByteData.sublistView(await File(path).readAsBytes());

/// google_fonts 8.x names each loaded face `<Family>_<variant>` (variant
/// `regular`, `500`, `700italic`, …) and lists the bare family as the only
/// fallback. Every variant name gets all five static weights so a
/// `TextStyle(fontWeight: …)` inheriting from the theme picks the real face.
/// The bare `PlusJakartaSans` fallback family is Arial Unicode, so ₹, ✓ etc.
/// render instead of boxes.
Future<void> _loadFonts() async {
  GoogleFonts.config.allowRuntimeFetching = false;
  final weights = [400, 500, 600, 700, 800];
  final faces = [for (final w in weights) await _bytes('$_fontsDir/PlusJakartaSans-$w.ttf')];
  final variants = <String>[
    for (final w in ['100', '200', '300', 'regular', '500', '600', '700', '800', '900']) w,
    for (final w in ['100', '200', '300', '', '500', '600', '700', '800', '900']) '${w}italic',
  ];
  for (final v in variants) {
    final loader = FontLoader('PlusJakartaSans_$v');
    for (final f in faces) {
      loader.addFont(Future.value(f));
    }
    await loader.load();
  }
  final symbols = await _bytes(_symbolFont);
  await (FontLoader('PlusJakartaSans')..addFont(Future.value(symbols))).load();
  await (FontLoader('MaterialIcons')..addFont(_bytes('$_materialFonts/MaterialIcons-Regular.otf'))).load();
  // Text with no font family (e.g. a DropdownButton given a bare TextStyle)
  // is Roboto on Android; the test engine's default is the box font.
  final roboto = [
    for (final f in ['Regular', 'Medium', 'Bold', 'Black']) await _bytes('$_materialFonts/Roboto-$f.ttf'),
  ];
  for (final family in ['Roboto', 'FlutterTest']) {
    final loader = FontLoader(family);
    for (final f in roboto) {
      loader.addFont(Future.value(f));
    }
    await loader.load();
  }
}

// ---------------------------------------------------------------------------
// Fake backend (answers the Supabase client; no network)
// ---------------------------------------------------------------------------

const _uid = '7d1f2c84-5b1e-4a0f-9a63-2c5e8b0f4a11';
const _nursePartnerId = 'a3c1e7d2-1111-4c2b-8f00-000000000001';
const _centrePartnerId = 'a3c1e7d2-2222-4c2b-8f00-000000000002';

String _iso(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Map<String, dynamic> get _nurseRow {
  final today = DateTime.now();
  final tomorrow = today.add(const Duration(days: 1));
  return {
    'id': _nursePartnerId,
    'user_id': _uid,
    'role': 'nurse',
    'kind': 'nurse',
    'status': 'approved',
    'admin_note': '',
    'display_name': 'Priya Sharma',
    'headline': 'GNM · Home care & post-op nurse',
    'bio':
        'Seven years in surgical and elderly care at leading Bengaluru hospitals. '
        'Gentle with seniors, careful with wounds and always on time.',
    'city': 'Bengaluru',
    'locality': 'Indiranagar',
    'experience_years': 7,
    'employment_type': 'Freelance',
    'is_available': true,
    'languages': ['English', 'Hindi', 'Kannada', 'Tamil'],
    'skills': ['Injections & IV', 'Wound & Dressing', 'Post-Op', 'Diabetic Care', 'Elderly Care', 'Catheter Care'],
    'highlights': ['Former post-op ward nurse, 5 yrs', 'BLS certified'],
    'photo_url': null,
    'rating': 4.9,
    'review_count': 126,
    'details': {
      'engagement': 'freelance',
      'availability': {
        _iso(today): ['morning', 'afternoon'],
        _iso(tomorrow): ['morning', 'afternoon', 'evening', 'night'],
      },
    },
  };
}

Map<String, dynamic> get _centreRow => {
  'id': _centrePartnerId,
  'user_id': _uid,
  'role': 'centre',
  'kind': 'centre',
  'status': 'approved',
  'admin_note': '',
  'display_name': 'Aashraya Care Centre',
  'centre_type': 'Elder care & rehab',
  'city': 'Bengaluru',
  'locality': 'Whitefield',
  'is_available': true,
  'total_beds': 14,
  'beds_available': 5,
  'details': <String, dynamic>{},
};

const _catalog = [
  {'id': 's-1', 'name': 'Injection / IV at home', 'category_id': 'Nursing Care', 'price_from': 499, 'discount_percent': 0},
  {'id': 's-2', 'name': 'Wound care & dressing', 'category_id': 'Nursing Care', 'price_from': 699, 'discount_percent': 10},
  {'id': 's-3', 'name': 'Post-op care visit', 'category_id': 'Nursing Care', 'price_from': 1199, 'discount_percent': 0},
  {'id': 's-4', 'name': 'Catheter care', 'category_id': 'Nursing Care', 'price_from': 899, 'discount_percent': 0},
  {'id': 's-5', 'name': '12-hr elder care shift', 'category_id': 'Elder Care', 'price_from': 1800, 'discount_percent': 0},
  {'id': 's-6', 'name': 'New-born & mother care', 'category_id': 'Mother & Baby Care', 'price_from': 1500, 'discount_percent': 0},
];

const _offerings = [
  {'id': 'o-1', 'service_id': 's-1', 'label': 'Injection / IV at home', 'unit': 'visit', 'price': 499, 'discount_percent': 0},
  {'id': 'o-2', 'service_id': 's-2', 'label': 'Wound care & dressing', 'unit': 'visit', 'price': 699, 'discount_percent': 10},
  {'id': 'o-3', 'service_id': 's-3', 'label': 'Post-op care visit', 'unit': 'visit', 'price': 1199, 'discount_percent': 0},
  {'id': 'o-5', 'service_id': 's-5', 'label': '12-hr elder care shift', 'unit': 'shift', 'price': 1800, 'discount_percent': 0},
];

Map<String, dynamic> get _userJson => {
  'id': _uid,
  'aud': 'authenticated',
  'role': 'authenticated',
  'app_metadata': {'provider': 'phone'},
  'user_metadata': <String, dynamic>{},
  'created_at': '2026-01-01T00:00:00Z',
  'phone': '',
};

http.Client _fakeBackend() => MockClient((req) async {
  final path = req.url.path;
  final q = req.url.queryParameters;
  Object body = const [];
  if (path.startsWith('/rest/v1/') && req.method == 'GET') {
    final table = path.substring('/rest/v1/'.length);
    final role = q['role']?.replaceFirst('eq.', '');
    body = switch (table) {
      'partners' => [
        if (role == null || role == 'nurse') _nurseRow,
        if (role == null || role == 'centre') _centreRow,
      ],
      'services' => _catalog,
      'partner_offerings' => _offerings,
      _ => const [],
    };
  } else if (path.startsWith('/auth/v1/user')) {
    body = _userJson;
  }
  return http.Response(jsonEncode(body), 200, request: req, headers: {'content-type': 'application/json; charset=utf-8'});
});

String _b64(Map<String, dynamic> m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

Future<void> _startFakeSupabase() async {
  if (!SupabaseConfig.isConfigured) {
    throw StateError(
      'Run with --dart-define-from-file=test_store/store_defines.json '
      '(see the comment at the top of this file).',
    );
  }
  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
    httpClient: _fakeBackend(),
    authOptions: const FlutterAuthClientOptions(
      localStorage: EmptyLocalStorage(),
      detectSessionInUri: false,
      autoRefreshToken: false,
    ),
    debug: false,
  );
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final exp = now + 365 * 24 * 3600;
  final jwt = '${_b64({'alg': 'HS256', 'typ': 'JWT'})}.${_b64({'sub': _uid, 'role': 'authenticated', 'iat': now, 'exp': exp})}.c2ln';
  await Supabase.instance.client.auth.recoverSession(
    jsonEncode({
      'access_token': jwt,
      'token_type': 'bearer',
      'expires_in': exp - now,
      'expires_at': exp,
      'refresh_token': 'demo-refresh',
      'user': _userJson,
    }),
  );
}

// ---------------------------------------------------------------------------
// Demo data
// ---------------------------------------------------------------------------

const _nurseIdentity = VerifiedIdentity(
  fullName: 'Priya Sharma',
  gender: 'Female',
  address: 'Indiranagar, Bengaluru',
  aadhaarLast4: '0000',
  registrationLabel: 'NUID',
  registrationNumber: 'DEMO-000000',
  council: 'Karnataka State Nursing Council',
  qualification: 'GNM',
);

const _nurseSession = AuthSession(
  isLoggedIn: true,
  role: ProviderRole.nurse,
  nurseVerificationStatus: NurseVerificationStatus.verified,
  nurseIdentity: _nurseIdentity,
  nurseEngagement: PartnerEngagement.freelance,
);

const _centreSession = AuthSession(
  isLoggedIn: true,
  role: ProviderRole.centre,
  centreVerificationStatus: CentreVerificationStatus.verified,
  centreName: 'Aashraya Care Centre',
);

DateTime _todayAt(int h, [int m = 0, int dayOffset = 0]) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + dayOffset, h, m);
}

NurseVisit _visit(
  int n, {
  required String title,
  required String patient,
  required int age,
  required String gender,
  required String locality,
  required String address,
  required String slot,
  required DateTime assignedAt,
  VisitStatus status = VisitStatus.assigned,
  int minutes = 60,
  DateTime? startedAt,
  DateTime? endsAt,
  DateTime? completedAt,
  VisitReport report = const VisitReport(),
}) => NurseVisit(
  id: 'visit-$n',
  code: 'ALC-NUR-${48200 + n * 7}',
  title: title,
  slot: slot,
  durationMinutes: minutes,
  patientName: patient,
  patientAge: age,
  patientGender: gender,
  contactName: 'Family',
  // Never shown; only enables the Call button. Not a real number.
  contactPhone: '+910000000000',
  address: address,
  locality: locality,
  city: 'Bengaluru',
  status: status,
  assignedAt: assignedAt,
  createdAt: assignedAt,
  startedAt: startedAt,
  endsAt: endsAt,
  completedAt: completedAt,
  report: report,
);

List<NurseVisit> get _upcomingVisits => [
  _visit(
    1,
    title: 'Post-op wound dressing',
    patient: 'Mr. R. Iyer',
    age: 72,
    gender: 'Male',
    locality: 'Indiranagar',
    address: '14, 2nd Cross, HAL 2nd Stage',
    slot: '10:00 – 11:00 AM',
    assignedAt: _todayAt(7, 40),
  ),
  _visit(
    2,
    title: 'Insulin & vitals check',
    patient: 'Mrs. Lakshmi Rao',
    age: 68,
    gender: 'Female',
    locality: 'Jayanagar',
    address: '221, 9th Block',
    slot: '1:30 – 2:00 PM',
    minutes: 30,
    assignedAt: _todayAt(8, 5),
  ),
  _visit(
    3,
    title: 'IV antibiotics at home',
    patient: 'Mr. Farhan Ali',
    age: 54,
    gender: 'Male',
    locality: 'Koramangala',
    address: '5th Block, 17th Main',
    slot: '5:00 – 6:00 PM',
    assignedAt: _todayAt(8, 30),
  ),
  _visit(
    4,
    title: '12-hr elder care shift',
    patient: 'Mrs. Kamala Reddy',
    age: 84,
    gender: 'Female',
    locality: 'HSR Layout',
    address: 'Sector 2, 27th Main',
    slot: '8:00 AM – 8:00 PM',
    minutes: 720,
    assignedAt: _todayAt(18, 15, 1),
  ),
  _visit(
    5,
    title: 'Catheter care',
    patient: 'Mr. S. Venkatesh',
    age: 77,
    gender: 'Male',
    locality: 'Malleshwaram',
    address: '8th Cross, Margosa Road',
    slot: '4:00 – 5:00 PM',
    assignedAt: _todayAt(19, 0, 1),
  ),
];

List<NurseVisit> get _completedVisits => [
  for (var i = 0; i < 14; i++)
    _visit(
      20 + i,
      title: 'Home nursing visit',
      patient: 'Patient ${i + 1}',
      age: 60 + i,
      gender: i.isEven ? 'Male' : 'Female',
      locality: 'Bengaluru',
      address: '',
      slot: '',
      status: VisitStatus.completed,
      assignedAt: _todayAt(9, 0, -(i + 1)),
      completedAt: _todayAt(11, 0, -(i + 1)),
    ),
];

final _arrivalVitals = const VitalReading(
  values: {
    VitalField.bloodPressure: '132/84',
    VitalField.pulse: '78',
    VitalField.spo2: '97',
    VitalField.bloodSugar: '142',
    VitalField.respiratoryRate: '16',
    VitalField.temperature: '98.4',
    VitalField.pain: '2',
  },
  sugarContext: 'Post-meal',
);

NurseVisit get _reportVisit => _visit(
  1,
  title: 'Post-op wound dressing',
  patient: 'Mr. R. Iyer',
  age: 72,
  gender: 'Male',
  locality: 'Indiranagar',
  address: '14, 2nd Cross, HAL 2nd Stage',
  slot: '10:00 – 11:00 AM',
  assignedAt: _todayAt(7, 40),
  status: VisitStatus.completed,
  startedAt: DateTime.now().subtract(const Duration(minutes: 70)),
  endsAt: DateTime.now().subtract(const Duration(minutes: 10)),
  completedAt: DateTime.now().subtract(const Duration(minutes: 8)),
  report: VisitReport(
    vitals: {
      VitalInterval.arrival: _arrivalVitals,
      VitalInterval.mid: const VitalReading(
        values: {VitalField.bloodPressure: '128/82', VitalField.pulse: '76', VitalField.spo2: '98'},
      ),
      VitalInterval.departure: const VitalReading(
        values: {
          VitalField.bloodPressure: '126/80',
          VitalField.pulse: '74',
          VitalField.spo2: '98',
          VitalField.temperature: '98.2',
          VitalField.pain: '1',
        },
      ),
    },
    services: {'Wound care & dressing', 'Post-op / elderly care check', 'General health & vitals monitoring'},
    conditions: {'Stable & comfortable', 'Alert & oriented x3'},
    notes: 'Incision clean and dry, no signs of infection. Dressing changed. Family shown how to keep the site dry.',
    partnerSignature: 'Priya Sharma',
    partnerSignedAt: DateTime.now().subtract(const Duration(minutes: 9)),
    patientSignature: 'Meera Iyer (daughter)',
    patientSignedAt: DateTime.now().subtract(const Duration(minutes: 9)),
  ),
);

PartnerEarning _earning(int n, String title, double gross, EarningStatus status, int daysAgo) => PartnerEarning(
  id: 'e-$n',
  orderId: 'o-$n',
  orderCode: 'ALC-NUR-${48100 + n * 13}',
  title: title,
  gross: gross,
  commissionPercent: 20,
  commission: gross * 0.2,
  amount: gross * 0.8,
  status: status,
  earnedAt: DateTime.now().subtract(Duration(days: daysAgo, hours: 3)),
);

PartnerEarningsData get _earnings => PartnerEarningsData.from(
  [
    _earning(1, 'Elder care · 3 × 12-hr shifts', 5400, EarningStatus.pending, 1),
    _earning(2, 'IV antibiotics · 5 visits', 6000, EarningStatus.paid, 4),
  ],
  [
    PartnerPayout(
      id: 'p-1',
      amount: 14880,
      earningsCount: 15,
      reference: 'UTR DEMO40217',
      status: PayoutStatus.paid,
      createdAt: DateTime.now().subtract(const Duration(days: 4)),
      paidAt: DateTime.now().subtract(const Duration(days: 4)),
    ),
    PartnerPayout(
      id: 'p-2',
      amount: 11240,
      earningsCount: 11,
      reference: 'UTR DEMO39805',
      status: PayoutStatus.paid,
      createdAt: DateTime.now().subtract(const Duration(days: 11)),
      paidAt: DateTime.now().subtract(const Duration(days: 11)),
    ),
  ],
);

const _placements = [
  PlacementRequestSummary(
    id: 'c-1',
    careType: 'ALC-CEN-30418 · Private AC Room',
    familyContact: 'Kavya Nair (daughter)',
    preference: 'Mrs. S. Nair · 81 yrs · Female — Post-stroke rehab, physiotherapy every day',
    duration: '30 days · From Mon, 15 Dec',
  ),
  PlacementRequestSummary(
    id: 'c-2',
    careType: 'ALC-CEN-30422 · Semi-Private Room',
    familyContact: 'Rahul Menon (son)',
    preference: 'Mr. K. Menon · 76 yrs · Male — Hip fracture recovery, diabetic meals',
    duration: '14 days · From Fri, 12 Dec',
  ),
  PlacementRequestSummary(
    id: 'c-3',
    careType: 'ALC-CEN-30409 · Private AC Room',
    familyContact: 'Anita Gowda (daughter-in-law)',
    preference: 'Mrs. P. Gowda · 88 yrs · Female — Dementia care, needs night attendant',
    duration: '60 days · From Sat, 20 Dec',
    response: 'waitlisted',
  ),
];

List<BedSlot> _beds(String room, List<bool> occupied) => [
  for (var i = 0; i < occupied.length; i++)
    BedSlot(id: '$room-b$i', label: 'Bed ${String.fromCharCode(65 + i)}', occupied: occupied[i]),
];

final _rooms = [
  Room(
    id: 'r-101',
    ward: 'Ground floor · Assisted living',
    roomNumber: '101',
    ratePerDay: '₹2,400/day',
    beds: _beds('101', [true]),
    amenities: const ['AC', 'Attached bath', 'Nurse call'],
  ),
  Room(
    id: 'r-102',
    ward: 'Ground floor · Assisted living',
    roomNumber: '102',
    ratePerDay: '₹1,600/day',
    beds: _beds('102', [true, false]),
    amenities: const ['AC', 'Wheelchair access'],
  ),
  Room(
    id: 'r-103',
    ward: 'Ground floor · Assisted living',
    roomNumber: '103',
    ratePerDay: '₹1,200/day',
    beds: _beds('103', [true, true, false]),
    amenities: const ['Shared bath', 'Nurse call'],
  ),
  Room(
    id: 'r-201',
    ward: 'First floor · Rehab & recovery',
    roomNumber: '201',
    ratePerDay: '₹2,800/day',
    beds: _beds('201', [false]),
    amenities: const ['AC', 'Oxygen point', 'Physio corner'],
  ),
  Room(
    id: 'r-202',
    ward: 'First floor · Rehab & recovery',
    roomNumber: '202',
    ratePerDay: '₹1,800/day',
    beds: _beds('202', [true, false]),
    amenities: const ['AC', 'Oxygen point'],
  ),
  Room(
    id: 'r-203',
    ward: 'First floor · Rehab & recovery',
    roomNumber: '203',
    ratePerDay: '₹1,400/day',
    beds: _beds('203', [true, true, true, false]),
    amenities: const ['Shared bath'],
  ),
];

// ---------------------------------------------------------------------------
// Provider fakes
// ---------------------------------------------------------------------------

class _FakeAuth extends AuthViewModel {
  _FakeAuth(this.session);
  final AuthSession session;

  @override
  Future<AuthSession> build() async => session;

  @override
  Future<void> refreshFromServer() async {}
}

class _FakeVisits extends AssignedVisitsNotifier {
  _FakeVisits(this.visits);
  final List<NurseVisit> visits;

  @override
  Future<List<NurseVisit>> build() async => sortVisits(visits);

  @override
  Future<void> refresh() async {}

  @override
  void upsert(NurseVisit visit) {}
}

class _FakeEarnings extends PartnerEarningsNotifier {
  @override
  Future<PartnerEarningsData> build() async => _earnings;

  @override
  Future<void> refresh() async {}
}

class _FakeCentreRequests extends CentreRequestsViewModel {
  @override
  Future<List<PlacementRequestSummary>> build() async => _placements;
}

class _FakeCentreHome extends CentreHomeViewModel {
  @override
  Future<CentreHomeSummary> build() async => CentreHomeSummary(
    pendingRequestCount: _placements.length,
    admittedThisMonth: 9,
    previewRequests: _placements.take(2).toList(),
  );
}

/// The real onboarding notifier (it still hydrates from the fake backend),
/// seeded with the centre's rooms.
class _SeededOnboarding extends PartnerOnboardingNotifier {
  _SeededOnboarding(super.ref, {List<Room> rooms = const []}) {
    if (rooms.isNotEmpty) state = state.copyWith(rooms: rooms);
  }
}

List<Override> _baseOverrides(AuthSession session) => [
  authViewModelProvider.overrideWith(() => _FakeAuth(session)),
  unreadNotificationsProvider.overrideWithValue(2),
];

List<Override> _nurseOverrides(List<NurseVisit> visits) => [
  ..._baseOverrides(_nurseSession),
  assignedVisitsProvider.overrideWith(() => _FakeVisits(visits)),
  partnerEarningsProvider.overrideWith(_FakeEarnings.new),
  reportSaveStateProvider.overrideWith((ref, _) => ReportSaveState.saved),
];

List<Override> _centreOverrides() => [
  ..._baseOverrides(_centreSession),
  centreRequestsViewModelProvider.overrideWith(_FakeCentreRequests.new),
  centreHomeViewModelProvider.overrideWith(_FakeCentreHome.new),
  partnerOnboardingProvider.overrideWith((ref) => _SeededOnboarding(ref, rooms: _rooms)),
];

// ---------------------------------------------------------------------------
// Rendering
// ---------------------------------------------------------------------------

const _dpr = 2.625;
const _statusBarHeight = 24.0;

/// A plain Android status bar drawn over the app (the test view has none).
class _StatusBar extends StatelessWidget {
  const _StatusBar({required this.light});
  final bool light;

  @override
  Widget build(BuildContext context) {
    final c = light ? Colors.white : AppColors.ink;
    return IgnorePointer(
      child: SizedBox(
        height: _statusBarHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Text(
                '9:41',
                style: TextStyle(
                  fontFamily: 'PlusJakartaSans_600',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: c,
                  decoration: TextDecoration.none,
                ),
              ),
              const Spacer(),
              Icon(Icons.signal_cellular_alt_rounded, size: 14, color: c),
              const SizedBox(width: 4),
              Icon(Icons.wifi_rounded, size: 14, color: c),
              const SizedBox(width: 4),
              Icon(Icons.battery_full_rounded, size: 14, color: c),
            ],
          ),
        ),
      ),
    );
  }
}

final _boundaryKey = GlobalKey();

Future<void> _show(
  WidgetTester tester, {
  required Widget screen,
  List<Override> overrides = const [],
  bool lightStatusBar = false,
  ThemeData Function(ThemeData theme)? themeTweak,
}) async {
  tester.view.physicalSize = const Size(1080, 2100);
  tester.view.devicePixelRatio = _dpr;
  tester.view.padding = const FakeViewPadding(top: _statusBarHeight * _dpr);
  tester.view.viewPadding = const FakeViewPadding(top: _statusBarHeight * _dpr);
  tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
  tester.platformDispatcher.textScaleFactorTestValue = 1;

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: RepaintBoundary(
        key: _boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: (themeTweak ?? (t) => t)(buildAppTheme()),
          themeMode: ThemeMode.light,
          // Like the real app (which parks on the splash screen until the
          // session is read), only build the screen once auth has loaded.
          home: Consumer(
            builder: (context, ref, _) =>
                overrides.isEmpty || ref.watch(authViewModelProvider).hasValue ? screen : const SizedBox(),
          ),
          builder: (context, child) => Stack(
            children: [
              child!,
              Positioned(top: 0, left: 0, right: 0, child: _StatusBar(light: lightStatusBar)),
            ],
          ),
        ),
      ),
    ),
  );
  await _settle(tester);
}

/// Lets real async work (fake backend, image decoding) finish, then pumps
/// frames until the screen is still.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump(const Duration(milliseconds: 300));
  }
  await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 20));
}

Future<void> _capture(WidgetTester tester, String name) async {
  await tester.runAsync(() async {
    final boundary = _boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final ui.Image image = await boundary.toImage(pixelRatio: _dpr);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final file = File('$_outDir/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
    // ignore: avoid_print
    print('wrote ${file.path} (${image.width}x${image.height})');
  });
}

/// Unmounts the screen so its timers (visit clock, autosave…) are cancelled.
Future<void> _tearDown(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

Future<void> _scrollTo(WidgetTester tester, Finder target, {double alignment = 0}) async {
  // Lazy lists only build what is on screen: scroll the page's list until the
  // target exists, then align it.
  await tester.scrollUntilVisible(
    target,
    250,
    scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
  );
  await tester.pumpAndSettle();
  final ctx = tester.element(target);
  await Scrollable.ensureVisible(ctx, alignment: alignment);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await _loadFonts();
    await _startFakeSupabase();
  });

  void noop() {}

  testWidgets('01 role select', (tester) async {
    await _show(
      tester,
      lightStatusBar: true,
      screen: RoleSelectScreen(onSelect: (_, _) {}),
    );
    await tester.runAsync(() async {
      await precacheImage(const AssetImage('assets/brand/logo.png'), tester.element(find.byType(RoleSelectScreen)));
    });
    await _settle(tester);
    await _capture(tester, '01_role_select');
    await _tearDown(tester);
  });

  testWidgets('02 nurse home', (tester) async {
    await _show(
      tester,
      lightStatusBar: true,
      overrides: _nurseOverrides([..._upcomingVisits.take(3), ..._completedVisits]),
      screen: NurseHomeScreen(
        onTabSelected: (_) {},
        onProfileTap: noop,
        onSeeAllRequests: noop,
        onSeeSchedule: noop,
        onOpenRequest: (_) {},
        onOpenAvailability: noop,
        onOpenEarnings: noop,
        onOpenTraining: noop,
        onOpenRatings: noop,
        onOpenDocuments: noop,
        onOpenReferral: noop,
        onOpenSupport: noop,
        onOpenBankAccount: noop,
        onOpenPublicProfile: noop,
      ),
    );
    await _capture(tester, '02_nurse_home');
    await _tearDown(tester);
  });

  testWidgets('03 schedule', (tester) async {
    await _show(
      tester,
      lightStatusBar: true,
      overrides: _nurseOverrides([..._upcomingVisits, ..._completedVisits]),
      screen: NurseScheduleScreen(onTabSelected: (_) {}, onProfileTap: noop, onOpenVisit: (_) {}),
    );
    await _capture(tester, '03_schedule');
    await _tearDown(tester);
  });

  testWidgets('04 visit report', (tester) async {
    await _show(
      tester,
      overrides: _nurseOverrides([_reportVisit, ..._upcomingVisits.skip(1)]),
      screen: NurseVisitExecutionScreen(visitId: _reportVisit.id, onBack: noop),
    );
    await _scrollTo(tester, find.text('Vital Signs & Visit Report'));
    await _capture(tester, '04_visit_report');
    await _tearDown(tester);
  });

  testWidgets('05 earnings', (tester) async {
    await _show(
      tester,
      overrides: _nurseOverrides(const []),
      screen: EarningsScreen(onBack: noop),
    );
    await _capture(tester, '05_earnings');
    await _tearDown(tester);
  });

  testWidgets('06 public profile', (tester) async {
    await _show(
      tester,
      overrides: _nurseOverrides(const []),
      screen: PublicProfileScreen(onBack: noop),
    );
    await _scrollTo(tester, find.text('Years of experience'));
    await _capture(tester, '06_public_profile');
    await _tearDown(tester);
  });

  testWidgets('07 centre requests', (tester) async {
    await _show(
      tester,
      lightStatusBar: true,
      overrides: _centreOverrides(),
      screen: CentreRequestsScreen(onTabSelected: (_) {}, onProfileTap: noop),
    );
    await _capture(tester, '07_centre_requests');
    await _tearDown(tester);
  });

  testWidgets('08 centre rooms', (tester) async {
    await _show(
      tester,
      lightStatusBar: true,
      overrides: _centreOverrides(),
      screen: RoomInventoryScreen(onTabSelected: (_) {}, onProfileTap: noop),
    );
    await _capture(tester, '08_centre_rooms');
    await _tearDown(tester);
  });
}
