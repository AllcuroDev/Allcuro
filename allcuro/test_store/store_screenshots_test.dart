// Google Play Store screenshots of the ALLCURO customer app.
//
// Renders real app screens headlessly (no emulator, no network) with invented
// demo data at 412dp width (devicePixelRatio 1080/412).
//
// Run from the `allcuro/` folder (renders, then frames):
//
//   test_store/run_store_screenshots.sh
//
// It pins the wall clock (pin_clock.c) so regenerating gives identical images.
// Plain `flutter test test_store/store_screenshots_test.dart` also works but
// uses the real clock for the visit timeline / timer.
//
// Output (relative to allcuro/):
//   ../store_assets/play/customer/raw/0N_<name>.png    1080x2100 (412x~801 dp)
//   ../store_assets/play/customer/plain/0N_<name>.png  1080x1920 (412x~733 dp),
//     the same screen rendered on a 9:16 phone; uploadable as is.
// (--dart-define=STORE_OUT=… / STORE_PLAIN_OUT=… to change; ONLY=04 renders
// just the shots whose file name contains "04".)
//
// Then add the captions / phone frame (1080x1920) with
//   python3 test_store/frame_all.py
//
// This file lives outside test/ on purpose so the normal `flutter test` run
// does not pick it up.
//
// How it works:
// * Fonts: the real Plus Jakarta Sans files (test/fonts — the exact files
//   google_fonts downloads at runtime) are loaded under google_fonts' family
//   names (`PlusJakartaSans_regular`, `PlusJakartaSans_700`, …), runtime
//   fetching is off. Material Icons come from the Flutter SDK cache. Symbols
//   Plus Jakarta Sans lacks (➔ ✓ ⚡ …) fall back to macOS system fonts, added to
//   the theme only here (lib/ is untouched).
// * Data: every Supabase-backed provider is overridden with fake rows
//   (invented names, Bengaluru localities). Supabase is never initialised
//   (no --dart-define keys), so nothing touches the network.
// * Photos: NetworkImage requests to https://demo.allcuro.test/<file> are
//   answered from test_store/images/<file> (equipment photos only; people are
//   shown with initials, as in the app).
// * Category / service artwork: the run passes SUPABASE_URL=https://demo.allcuro.test
//   (no anon key, so Supabase itself stays off) and the Storage requests
//   (`/storage/v1/object/public/service-images/<folder>/<file>`) are answered
//   from the repo's supabase_icons/<folder>/<file> — the files in the bucket.
// * No Google Maps: the visit screens use states that show no map.

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:allcuro/app/router.dart';
import 'package:allcuro/core/theme/app_theme.dart';
import 'package:allcuro/features/bookings/data/models/order.dart';
import 'package:allcuro/features/bookings/data/orders_source.dart';
import 'package:allcuro/features/equipment/data/equipment_repository.dart';
import 'package:allcuro/features/equipment/data/equipment_service.dart';
import 'package:allcuro/features/equipment/data/models/equipment.dart';
import 'package:allcuro/features/location/data/models/user_address.dart';
import 'package:allcuro/features/location/presentation/location_view_model.dart';
import 'package:allcuro/features/notifications/presentation/notifications_providers.dart';
import 'package:allcuro/features/partners/data/partners_source.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ----------------------------------------------------------------- settings

const _outDir = String.fromEnvironment('STORE_OUT', defaultValue: '../store_assets/play/customer/raw');
const _plainDir = String.fromEnvironment('STORE_PLAIN_OUT', defaultValue: '../store_assets/play/customer/plain');
const _exploreDir = String.fromEnvironment(
  'EXPLORE_OUT',
  defaultValue: '/private/tmp/claude-501/s/042540322099/scratchpad/explore',
);

/// Device pixel ratio for every shot.
/// 412dp wide (today's common Android width) on a 1080 px screen.
const _dpr = 1080 / 412;

/// Physical sizes: raw 1080x2100 (412x~801 dp), plain 1080x1920 (412x~732.6 dp).
const _rawPhysical = Size(1080, 2100);
const _plainPhysical = Size(1080, 1920);

/// The demo "now" (visit times, timer). run_store_screenshots.sh pins
/// flutter_tester's wall clock here (TZ=Asia/Kolkata) so DateTime.now() in the
/// app agrees and every run gives identical images. Without the pin the
/// harness falls back to the real clock (images then differ run to run).
final _pinnedNow = DateTime(2026, 12, 9, 11, 59);

DateTime _demoNow() {
  final real = DateTime.now();
  if (real.difference(_pinnedNow).abs() < const Duration(minutes: 5)) return _pinnedNow;
  // ignore: avoid_print
  print('NOTE: clock not pinned (use test_store/run_store_screenshots.sh); using real time.');
  return real;
}

/// --dart-define=EXPLORE=true dumps every screen at several scroll offsets
/// into EXPLORE_OUT (to pick framing); the store PNGs are not written.
const _explore = bool.fromEnvironment('EXPLORE');

/// Height of the fake Android status bar drawn on top of every screen.
const _statusBar = 24.0;

const _flutterRoot = String.fromEnvironment('FLUTTER_ROOT_DIR', defaultValue: '/Users/abhishek/development/flutter');
const _scratchFonts = '/private/tmp/claude-501/s/042540322099/scratchpad/store/fonts';

// ------------------------------------------------------------------- fonts

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  var any = false;
  for (final p in paths) {
    final f = File(p);
    if (!f.existsSync()) continue;
    final bytes = f.readAsBytesSync();
    loader.addFont(Future.value(ByteData.view(bytes.buffer)));
    any = true;
  }
  if (any) await loader.load();
}

Future<void> _loadFonts() async {
  // google_fonts asks for '<Family>_<variant>': 'regular', '500', '600', …
  const variants = {'regular': '400', '500': '500', '600': '600', '700': '700', '800': '800'};
  for (final e in variants.entries) {
    // Prefer the full files google_fonts downloads (they include ₹); else
    // the latin subset from the scratchpad.
    final full = 'test/fonts/PlusJakartaSans-${e.key}.ttf';
    await _loadFont('PlusJakartaSans_${e.key}', [
      File(full).existsSync() ? full : '$_scratchFonts/PlusJakartaSans-${e.value}.ttf',
    ]);
  }
  // google_fonts sets fontFamilyFallback: ['PlusJakartaSans']. Register the
  // latin-ext subsets (they carry ₹) under that name, one face per weight.
  await _loadFont('PlusJakartaSans', [for (final w in variants.values) '$_scratchFonts/PlusJakartaSans-$w-ext.ttf']);
  // Symbols the brand font lacks (➔, ✓, arrows…), then emoji.
  await _loadFont('StoreSymbols', ['/System/Library/Fonts/Supplemental/Arial Unicode.ttf']);
  await _loadFont('StoreEmoji', ['/System/Library/Fonts/Apple Color Emoji.ttc']);
  await _loadFont('MaterialIcons', ['$_flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  final home = Platform.environment['HOME'] ?? '';
  final cupertino = Directory('$home/.pub-cache/hosted/pub.dev')
      .listSync()
      .whereType<Directory>()
      .where((d) => d.path.contains('cupertino_icons-'))
      .map((d) => '${d.path}/assets/CupertinoIcons.ttf')
      .where((p) => File(p).existsSync())
      .toList();
  if (cupertino.isNotEmpty) await _loadFont('packages/cupertino_icons/CupertinoIcons', [cupertino.last]);
}

const _fallback = ['PlusJakartaSans', 'StoreSymbols', 'StoreEmoji'];

ThemeData _storeTheme() {
  final t = buildAppTheme();
  return t.copyWith(
    textTheme: t.textTheme.apply(fontFamilyFallback: _fallback),
    primaryTextTheme: t.primaryTextTheme.apply(fontFamilyFallback: _fallback),
  );
}

// ------------------------------------------------------------ demo photos

/// Serves `https://demo.allcuro.test/<file>` from `test_store/images/<file>`,
/// and Storage artwork from `../supabase_icons/`.
class _AssetHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async => _FakeRequest(url);

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async => _FakeRequest(url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeRequest implements HttpClientRequest {
  final Uri url;
  _FakeRequest(this.url);

  @override
  HttpHeaders get headers => _FakeHeaders();

  @override
  Future<HttpClientResponse> close() async {
    final seg = url.pathSegments;
    final bucket = seg.indexOf('service-images');
    final file = bucket >= 0
        ? File('../supabase_icons/${seg.sublist(bucket + 1).join('/')}')
        : File('test_store/images/${seg.last}');
    final bytes = file.existsSync() ? file.readAsBytesSync() : <int>[];
    return _FakeResponse(bytes, file.existsSync() ? 200 : 404);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHeaders implements HttpHeaders {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeResponse extends Stream<List<int>> implements HttpClientResponse {
  final List<int> bytes;
  @override
  final int statusCode;
  _FakeResponse(this.bytes, this.statusCode);

  @override
  int get contentLength => bytes.length;

  @override
  HttpClientResponseCompressionState get compressionState => HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.fromIterable([
    bytes,
  ]).listen(onData, onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const _photo = 'https://demo.allcuro.test';

// --------------------------------------------------------------- demo data
// Every name, number and place below is invented.

const _priya = <String, dynamic>{
  'id': 'a0000000-0000-4000-8000-000000000001',
  'slug': 'priya-sharma',
  'kind': 'nurse',
  'allcuro_code': 'AC-N-10421',
  'display_name': 'Priya Sharma',
  'photo_url': null,
  'headline': 'GNM · Critical care nurse',
  'bio':
      'Registered GNM nurse with 6 years in ICU and post-operative care at a multi-speciality hospital. '
      'Gentle with elderly patients and careful with wound care, injections and IV lines.',
  'city': 'Bengaluru',
  'locality': 'Indiranagar',
  'languages': ['English', 'Hindi', 'Kannada'],
  'skills': ['Wound Dressing', 'Injections & IV', 'Catheter Care', 'Vitals Monitoring'],
  'highlights': [
    'Ex-ICU nurse, 6 yrs hospital experience',
    'Registered with Karnataka Nursing Council',
    'Basic Life Support (BLS) certified',
  ],
  'qualification': 'GNM',
  'specialisations': ['Elderly Care', 'Post-operative Care'],
  'experience_years': 6,
  'employment_type': 'Full-time',
  'is_available': true,
  'rating': 4.9,
  'review_count': 128,
};

const _partners = <Map<String, dynamic>>[
  _priya,
  {
    'id': 'a0000000-0000-4000-8000-000000000002',
    'slug': 'anjali-nair',
    'kind': 'nurse',
    'allcuro_code': 'AC-N-10388',
    'display_name': 'Anjali Nair',
    'headline': 'B.Sc Nursing · Post-op care',
    'bio': 'B.Sc nurse focused on post-surgery recovery at home.',
    'city': 'Bengaluru',
    'locality': 'Koramangala',
    'languages': ['English', 'Malayalam', 'Hindi'],
    'skills': ['Post-op Care', 'IV Infusion', 'Wound Dressing'],
    'highlights': ['8 yrs in surgical wards'],
    'qualification': 'B.Sc Nursing',
    'specialisations': ['Post-operative Care'],
    'experience_years': 8,
    'employment_type': 'Full-time',
    'is_available': true,
    'rating': 4.8,
    'review_count': 96,
  },
  {
    'id': 'a0000000-0000-4000-8000-000000000003',
    'slug': 'meera-iyer',
    'kind': 'doctor',
    'allcuro_code': 'AC-D-20117',
    'display_name': 'Dr. Meera Iyer',
    'headline': 'MBBS, MD · General physician',
    'bio': 'General physician doing home consultations for elders.',
    'city': 'Bengaluru',
    'locality': 'Jayanagar',
    'languages': ['English', 'Tamil', 'Kannada'],
    'skills': ['Home Consultation', 'Geriatric Care'],
    'highlights': ['11 yrs clinical practice'],
    'qualification': 'MBBS, MD',
    'specialisations': ['Geriatrics'],
    'experience_years': 11,
    'employment_type': 'Freelance',
    'is_available': true,
    'rating': 4.9,
    'review_count': 74,
  },
  {
    'id': 'a0000000-0000-4000-8000-000000000004',
    'slug': 'kavya-reddy',
    'kind': 'nurse',
    'allcuro_code': 'AC-N-10502',
    'display_name': 'Kavya Reddy',
    'headline': 'GNM · Elder care',
    'bio': 'Elder-care nurse, patient and calm.',
    'city': 'Bengaluru',
    'locality': 'HSR Layout',
    'languages': ['English', 'Telugu', 'Kannada'],
    'skills': ['Elderly Care', 'Injections', 'BP & Sugar Check'],
    'highlights': ['4 yrs in elder care'],
    'qualification': 'GNM',
    'specialisations': ['Dementia Care'],
    'experience_years': 4,
    'employment_type': 'Part-time',
    'is_available': true,
    'rating': 4.7,
    'review_count': 61,
  },
  {
    'id': 'a0000000-0000-4000-8000-000000000005',
    'slug': 'arjun-menon',
    'kind': 'physiotherapist',
    'allcuro_code': 'AC-P-30044',
    'display_name': 'Arjun Menon',
    'headline': 'BPT · Stroke rehab',
    'bio': 'Physiotherapist for stroke and knee-replacement rehab.',
    'city': 'Bengaluru',
    'locality': 'Whitefield',
    'languages': ['English', 'Malayalam'],
    'skills': ['Stroke Rehab', 'Knee Rehab', 'Mobility'],
    'highlights': ['7 yrs neuro rehab'],
    'qualification': 'BPT',
    'specialisations': ['Neuro Rehab'],
    'experience_years': 7,
    'employment_type': 'Freelance',
    'is_available': true,
    'rating': 4.8,
    'review_count': 52,
  },
  {
    'id': 'a0000000-0000-4000-8000-000000000006',
    'slug': 'sunita-gowda',
    'kind': 'caregiver',
    'allcuro_code': 'AC-C-40019',
    'display_name': 'Sunita Gowda',
    'headline': 'GDA · Patient care attendant',
    'bio': 'Trained attendant for bedridden and elderly patients.',
    'city': 'Bengaluru',
    'locality': 'Malleshwaram',
    'languages': ['Kannada', 'Hindi'],
    'skills': ['Bedridden Care', 'Feeding', 'Mobility Help'],
    'highlights': ['5 yrs home care'],
    'qualification': 'GDA',
    'specialisations': ['Elderly Care'],
    'experience_years': 5,
    'employment_type': 'Live-in',
    'is_available': true,
    'rating': 4.6,
    'review_count': 38,
  },
  _centre,
];

const _centre = <String, dynamic>{
  'id': 'c0000000-0000-4000-8000-000000000001',
  'slug': 'sukoon-care-home',
  'kind': 'centre',
  'display_name': 'Sukoon Assisted Care Home',
  'photo_url': null,
  'headline': 'Elder & recovery care',
  'centre_type': 'Elder care & rehab',
  'bio': 'Nurses on duty day and night, in a calm garden home.',
  'city': 'Bengaluru',
  'locality': 'JP Nagar',
  'year_established': 2016,
  'staff_ratio': '1 : 3',
  'beds_available': 6,
  'services_included': [
    '24/7 Nursing',
    'Doctor rounds',
    'Physiotherapy',
    'Dietitian meals',
    'Dementia care',
    'Ambulance on call',
  ],
  'room_types': ['Private room', 'Twin sharing'],
  // The only bundled centre photo shows people's faces; leave it out.
  'photos': <String>[],
  'licence_no': 'KA-CE-2016-0412',
  'public_phone': '',
  'price_per_day': 2800,
  'price_per_month': 72000,
  'discount_percent': 10,
  'rating': 4.8,
  'review_count': 57,
};

Map<String, dynamic> _offer(
  String id,
  String partner,
  String? service,
  String label,
  String unit,
  int price,
  int discount,
) => {
  'id': id,
  'partner_id': partner,
  'service_id': service,
  'label': label,
  'unit': unit,
  'price': price,
  'discount_percent': discount,
  'final_price': (price * (1 - discount / 100)).round(),
};

final _offerings = <String, List<Map<String, dynamic>>>{
  _priya['id'] as String: [
    _offer('o1', _priya['id'] as String, 'nurse-home-visit', 'Nurse home visit', 'per visit', 799, 0),
    _offer('o2', _priya['id'] as String, 'wound-dressing', 'Wound dressing', 'per visit', 999, 10),
    _offer('o3', _priya['id'] as String, 'injection-administration', 'Injection at home', 'per visit', 699, 0),
    _offer('o4', _priya['id'] as String, null, '12-hour day shift', 'per shift', 1800, 0),
  ],
  'a0000000-0000-4000-8000-000000000002': [
    _offer('o5', 'a0000000-0000-4000-8000-000000000002', 'nurse-home-visit', 'Nurse home visit', 'per visit', 899, 0),
    _offer('o6', 'a0000000-0000-4000-8000-000000000002', null, '12-hour day shift', 'per shift', 1800, 0),
  ],
  'a0000000-0000-4000-8000-000000000003': [
    _offer(
      'o7',
      'a0000000-0000-4000-8000-000000000003',
      'doctor-home-consultation',
      'Home consultation',
      'per visit',
      1499,
      0,
    ),
  ],
  'a0000000-0000-4000-8000-000000000004': [
    _offer('o8', 'a0000000-0000-4000-8000-000000000004', 'nurse-home-visit', 'Nurse home visit', 'per visit', 699, 0),
    _offer('o9', 'a0000000-0000-4000-8000-000000000004', null, '12-hour night shift', 'per shift', 1800, 0),
  ],
  'a0000000-0000-4000-8000-000000000005': [
    _offer(
      'o10',
      'a0000000-0000-4000-8000-000000000005',
      'general-physiotherapy',
      'Physio session',
      'per session',
      799,
      0,
    ),
  ],
  'a0000000-0000-4000-8000-000000000006': [
    _offer('o11', 'a0000000-0000-4000-8000-000000000006', null, '12-hour attendant shift', 'per shift', 1200, 0),
  ],
};

class _DemoPartnersSource extends PartnersSource {
  const _DemoPartnersSource();

  @override
  Future<PartnerRows> fetch() async => PartnerRows(partners: _partners, offeringsByPartner: _offerings);
}

Map<String, dynamic> _equip(
  String slug,
  String title,
  String category,
  int day,
  int month,
  int deposit,
  String photo, {
  int discount = 0,
  List<String> features = const [],
  String condition = 'Sanitised',
}) => {
  'id': slug,
  'slug': slug,
  'title': title,
  'category': category,
  'condition': condition,
  'description': '',
  'features': features,
  'daily_rate': day,
  'monthly_rate': month,
  'deposit_amount': deposit,
  'discount_percent': discount,
  'stock_quantity': 4,
  'photo_url': photo.isEmpty ? null : '$_photo/$photo',
  'available_pincodes': '',
  'is_available': true,
};

final _equipmentRows = [
  _equip(
    'semi-fowler-bed',
    '3-Function Hospital Bed',
    'Beds',
    250,
    4500,
    3000,
    'eq-bed.jpg',
    discount: 10,
    features: ['Manual crank', 'Side rails', 'Mattress included'],
  ),
  _equip(
    'oxygen-concentrator-5l',
    'Oxygen Concentrator 5 L',
    'Respiratory',
    450,
    8500,
    10000,
    'eq-oxygen.jpg',
    features: ['93% ± 3% purity', 'Low noise', 'Nebuliser port'],
  ),
  _equip(
    'foldable-wheelchair',
    'Foldable Wheelchair',
    'Mobility',
    120,
    1800,
    1500,
    'eq-wheelchair.jpg',
    discount: 15,
    features: ['Lightweight frame', 'Foldable'],
  ),
  _equip('air-mattress', 'Anti-Bedsore Air Mattress', 'Beds', 90, 1500, 1000, '', features: ['Alternating pressure']),
];

class _DemoEquipmentService extends EquipmentService {
  const _DemoEquipmentService();

  @override
  Future<List<Equipment>> fetchAll() async => _equipmentRows.map(equipmentFromRow).toList();
}

String _iso(DateTime t) => t.toUtc().toIso8601String();

/// Orders are built at render time so the visit timer reads naturally.
Map<String, dynamic> _visitBase(DateTime now) => {
  'customer_id': 'u1',
  'type': 'visit',
  'visit_kind': 'nurse',
  'title': 'Wound Dressing',
  'slot': 'Today · Afternoon (02:00 PM – 08:00 PM)',
  'duration_minutes': 60,
  'patient': {'name': 'Kamala Kulkarni', 'age': 74, 'gender': 'Female', 'notes': 'Post-op knee dressing, diabetic'},
  'contact_name': 'Aditi Kulkarni',
  'contact_phone': '',
  'address': 'Flat 302, Lakeview Residency, 12th Main',
  'locality': 'Indiranagar',
  'city': 'Bengaluru',
  'partner_id': _priya['id'],
  'lines': [
    {'label': 'Wound Dressing', 'amount': 899},
    {'label': 'ALLCURO Quality & Safety Fee', 'amount': 99},
    {'label': 'GST (18%)', 'amount': 180},
  ],
  'subtotal': 899,
  'discount': 0,
  'amount': 1178,
  'payment_status': 'paid',
  'payment_method': 'upi',
  'paid_at': _iso(now.subtract(const Duration(hours: 3))),
  'created_at': _iso(now.subtract(const Duration(hours: 3, minutes: 2))),
};

const _inProgressId = 'b0000000-0000-4000-8000-000000000001';
const _completedId = 'b0000000-0000-4000-8000-000000000002';

List<Order> _orders(DateTime now) => [
  Order.fromRow({
    ..._visitBase(now),
    'id': _inProgressId,
    'code': 'ALC-NUR-24817',
    'status': 'in_progress',
    'assigned_at': _iso(now.subtract(const Duration(hours: 2, minutes: 40))),
    'en_route_at': _iso(now.subtract(const Duration(minutes: 52))),
    'arrived_at': _iso(now.subtract(const Duration(minutes: 24))),
    'started_at': _iso(now.subtract(const Duration(minutes: 21, seconds: 36))),
    'ends_at': _iso(now.add(const Duration(minutes: 38, seconds: 24))),
  }),
  Order.fromRow({
    ..._visitBase(now),
    'id': _completedId,
    'code': 'ALC-NUR-24790',
    'title': 'Nurse Home Visit',
    'slot': 'Yesterday · Morning (08:00 AM – 02:00 PM)',
    'lines': [
      {'label': 'Nurse Home Visit', 'amount': 799},
      {'label': 'ALLCURO Quality & Safety Fee', 'amount': 99},
      {'label': 'GST (18%)', 'amount': 162},
    ],
    'subtotal': 799,
    'amount': 1060,
    'status': 'completed',
    'assigned_at': _iso(now.subtract(const Duration(days: 1, hours: 4))),
    'started_at': _iso(now.subtract(const Duration(days: 1, hours: 2))),
    'ends_at': _iso(now.subtract(const Duration(days: 1, hours: 1))),
    'completed_at': _iso(now.subtract(const Duration(days: 1, hours: 1))),
    'report': {
      'vitals': {
        'arrival': {
          'bloodPressure': '138/86',
          'pulse': '82',
          'pulseRhythm': 'Regular',
          'spo2': '96',
          'bloodSugar': '164',
          'sugarContext': 'Post-meal',
          'temperature': '98.6',
          'tempUnit': 'F',
          'pain': '3',
        },
        'mid': {},
        'departure': {
          'bloodPressure': '128/82',
          'pulse': '76',
          'pulseRhythm': 'Regular',
          'spo2': '98',
          'temperature': '98.4',
          'tempUnit': 'F',
          'pain': '1',
        },
      },
      'services': ['Wound care & dressing', 'Medication given as prescribed', 'Vital signs monitoring'],
      'conditions': ['Stable & comfortable'],
      'notes':
          'Knee wound clean and healing well, no signs of infection. Dressing changed. Advised leg elevation and next dressing in 48 hours.',
      'partnerSignature': 'Priya Sharma',
      'partnerSignedAt': now.subtract(const Duration(days: 1, hours: 1)).millisecondsSinceEpoch,
      'patientSignature': 'Aditi Kulkarni',
      'patientSignedAt': now.subtract(const Duration(days: 1, hours: 1)).millisecondsSinceEpoch,
    },
  }),
];

class _DemoOrdersSource extends OrdersSource {
  final List<Order> orders;
  const _DemoOrdersSource(this.orders);

  @override
  Stream<List<Order>> watchMine() => Stream.value(orders);

  @override
  Stream<Order?> watchOrder(String id) => Stream.value(orders.where((o) => o.id == id).firstOrNull);

  @override
  Stream<PartnerLocation?> watchPartnerLocation(String orderId) => Stream.value(null);

  @override
  Future<List<OrderEvent>> fetchEvents(String orderId) async {
    final o = orders.where((o) => o.id == orderId).firstOrNull;
    if (o == null) return const [];
    OrderEvent ev(String s, DateTime? t, [String actor = 'system']) =>
        OrderEvent(status: s, actor: actor, createdAt: t);
    return [
      ev('paid', o.paidAt),
      if (o.assignedAt != null) ev('assigned', o.assignedAt, 'admin'),
      if (o.enRouteAt != null) ev('en_route', o.enRouteAt, 'partner'),
      if (o.arrivedAt != null) ev('arrived', o.arrivedAt, 'partner'),
      if (o.startedAt != null) ev('in_progress', o.startedAt, 'partner'),
      if (o.completedAt != null) ev('completed', o.completedAt, 'partner'),
    ];
  }

  @override
  Future<PartnerInfo?> fetchPartner(String partnerId) async =>
      partnerId == _priya['id'] ? PartnerInfo.fromRow(_priya) : null;

  @override
  Future<String?> fetchOtp(String orderId) async => '4826';

  @override
  Future<void> rate(String orderId, int stars, String review) async {}
}

const _homeAddress = UserAddress(
  id: 'demo-home',
  title: 'Home',
  addressLine: 'Flat 302, Lakeview Residency, 12th Main',
  locality: 'Indiranagar',
  city: 'Bengaluru',
  pincode: '560038',
  tag: AddressTag.home,
  isDefault: true,
);

class _DemoLocation extends LocationViewModel {
  _DemoLocation() {
    state = LocationState(currentAddress: _homeAddress, savedAddresses: const [_homeAddress]);
  }
}

/// Signed-in customer (AuthService reads these from SharedPreferences when
/// Supabase isn't configured).
const _signedInPrefs = <String, Object>{
  'auth.customer_logged_in': true,
  'auth.customer_onboarded': true,
  'auth.customer_name': 'Aditi Kulkarni',
  'auth.customer_city': 'Indiranagar, Bengaluru',
  'auth.customer_email': 'aditi@example.com',
};

List<Override> _overrides({List<Order> orders = const []}) => [
  partnersSourceProvider.overrideWithValue(const _DemoPartnersSource()),
  equipmentServiceProvider.overrideWithValue(const _DemoEquipmentService()),
  ordersSourceProvider.overrideWithValue(_DemoOrdersSource(orders)),
  locationViewModelProvider.overrideWith((ref) => _DemoLocation()),
  unreadNotificationsCountProvider.overrideWithValue(2),
];

// ------------------------------------------------------------ status bar

class _StatusBar extends StatelessWidget {
  final Color color;
  final Color? background;
  const _StatusBar({required this.color, this.background});

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: 'PlusJakartaSans_600',
      fontFamilyFallback: _fallback,
      fontSize: 12.5,
      fontWeight: FontWeight.w600,
      color: color,
      decoration: TextDecoration.none,
    );
    return IgnorePointer(
      child: Container(
        height: _statusBar,
        color: background,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Text('9:41', style: style),
              const Spacer(),
              Icon(Icons.signal_cellular_alt_rounded, size: 14, color: color),
              const SizedBox(width: 4),
              Icon(Icons.wifi_rounded, size: 14, color: color),
              const SizedBox(width: 4),
              Icon(Icons.battery_full_rounded, size: 14, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- capture

final _boundaryKey = GlobalKey();

Future<void> _settle(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  // Let image decoding (real async work) finish, then draw again.
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _capture(WidgetTester tester, String file, {String dir = _outDir}) async {
  final boundary = _boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _dpr);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    final out = File('$dir/$file');
    out.parent.createSync(recursive: true);
    out.writeAsBytesSync(data!.buffer.asUint8List());
    // ignore: avoid_print
    print('wrote ${out.absolute.path} (${image.width}x${image.height})');
  });
}

typedef _Prepare = Future<void> Function(WidgetTester tester);

class _Shot {
  final String file;
  final String route;
  final List<Override> Function(DateTime now) overrides;
  final _Prepare? prepare;

  /// The screen's green app header runs under the status bar: draw the
  /// status bar in white on it. Otherwise dark icons on the page colour.
  final bool onGreenHeader;

  const _Shot(this.file, this.route, this.overrides, {this.prepare, this.onGreenHeader = false});
}

/// The screen's main list: the vertical Scrollable that scrolls furthest.
ScrollableState _main(WidgetTester tester) {
  ScrollableState? best;
  for (final e in find.byType(Scrollable).evaluate()) {
    final st = (e as StatefulElement).state as ScrollableState;
    if (st.position.axis != Axis.vertical || !st.position.hasContentDimensions) continue;
    if (best == null || st.position.maxScrollExtent > best.position.maxScrollExtent) best = st;
  }
  return best!;
}

/// Scrolls the main list so [finder] sits [offset] px below the top.
Future<void> _scrollTo(WidgetTester tester, Finder finder, {double offset = 90}) async {
  final pos = _main(tester).position;
  for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
    pos.jumpTo((pos.pixels + 250).clamp(0.0, pos.maxScrollExtent));
    await tester.pump();
  }
  final dy = tester.getTopLeft(finder.first).dy - offset;
  pos.jumpTo((pos.pixels + dy).clamp(0.0, pos.maxScrollExtent));
  await tester.pump();
}

const _onGreen = Colors.white;

final _shots = <_Shot>[
  _Shot('01_home.png', '/', (now) => _overrides(), onGreenHeader: true),
  _Shot('02_professionals.png', '/nurses', (now) => _overrides()),
  _Shot('03_nurse_detail.png', '/nurses/priya-sharma', (now) => _overrides()),
  // Service picked on the nurse's card; show the chosen service, the time
  // slots and the total.
  _Shot(
    '04_booking.png',
    '/nurse-quick-booking?nurse=priya-sharma&option=iv-infusion',
    (now) => _overrides(),
    onGreenHeader: true,
    prepare: (t) => _scrollTo(t, find.text('2. Timing & Shift Slot'), offset: 355),
  ),
  // In progress: OTP already used, no live map (Google Maps can't render here).
  _Shot('05_visit_in_progress.png', '/bookings/$_inProgressId', (now) => _overrides(orders: _orders(now))),
  _Shot(
    '06_visit_report.png',
    '/bookings/$_completedId',
    (now) => _overrides(orders: [_orders(now)[1]]),
    prepare: (t) => _scrollTo(t, find.text('Vital signs & visit report'), offset: 157),
  ),
  _Shot(
    '07_care_centre.png',
    '/centres/sukoon-care-home',
    (now) => _overrides(),
    prepare: (t) => _scrollTo(t, find.text('Sukoon Assisted Care Home'), offset: 44),
  ),
  _Shot('08_equipment.png', '/equipment', (now) => _overrides(), onGreenHeader: true),
];

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    GoogleFonts.config.allowRuntimeFetching = false;
    await _loadFonts();
  });

  const only = String.fromEnvironment('ONLY');
  // raw/: 1080x2100 (framed later); plain/: 1080x1920, a 9:16
  // screenshot Play accepts as is (the same screen on a shorter phone).
  const variants = {'raw': _rawPhysical, 'plain': _plainPhysical};
  for (final shot in _shots) {
    if (only.isNotEmpty && !shot.file.contains(only)) continue;
    for (final variant in variants.entries) {
      if (_explore && variant.key != 'raw') continue;
      testWidgets('store screenshot ${variant.key}/${shot.file}', (tester) async {
        HttpOverrides.global = _AssetHttpOverrides();
        // ignore: invalid_use_of_visible_for_testing_member
        SharedPreferences.setMockInitialValues(_signedInPrefs);
        tester.view.devicePixelRatio = _dpr;
        tester.view.physicalSize = variant.value;
        tester.view.padding = const FakeViewPadding(top: _statusBar * _dpr);
        tester.view.viewPadding = const FakeViewPadding(top: _statusBar * _dpr);
        addTearDown(tester.view.reset);

        final now = _demoNow();
        await tester.pumpWidget(
          ProviderScope(
            overrides: shot.overrides(now),
            child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: _storeTheme(),
              themeMode: ThemeMode.light,
              routerConfig: GoRouter(initialLocation: shot.route, routes: appRouter.configuration.routes),
              builder: (context, child) => RepaintBoundary(
                key: _boundaryKey,
                child: Stack(
                  children: [
                    child!,
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: shot.onGreenHeader
                          ? const _StatusBar(color: _onGreen)
                          : _StatusBar(color: AppColors.ink, background: Theme.of(context).scaffoldBackgroundColor),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        if (shot.prepare != null) {
          await shot.prepare!(tester);
          await _settle(tester, frames: 4);
        }
        if (_explore) {
          // Development aid: dump the screen at several scroll offsets.
          final state = _main(tester);
          for (var off = 0.0; off <= state.position.maxScrollExtent + 1; off += 450) {
            state.position.jumpTo(off.clamp(0.0, state.position.maxScrollExtent));
            await _settle(tester, frames: 3);
            await _capture(tester, '${shot.file.replaceAll('.png', '')}_${off.toInt()}.png', dir: _exploreDir);
          }
        } else {
          await _capture(tester, shot.file, dir: variant.key == 'raw' ? _outDir : _plainDir);
        }
        // Unmount so periodic timers / animations stop before the test ends.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
