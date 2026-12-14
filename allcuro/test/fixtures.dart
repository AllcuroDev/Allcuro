// Test-only fixtures shaped like Supabase rows. The app itself ships no
// partner, equipment, medicine or booking data — these exist so tests can
// exercise populated screens alongside the empty states.

import 'package:allcuro/features/bookings/data/models/order.dart';
import 'package:allcuro/features/bookings/data/orders_source.dart';
import 'package:allcuro/features/equipment/data/equipment_repository.dart';
import 'package:allcuro/features/equipment/data/equipment_service.dart';
import 'package:allcuro/features/equipment/data/models/equipment.dart';
import 'package:allcuro/features/medicines/data/medicine.dart';
import 'package:allcuro/features/partners/data/nearby.dart';
import 'package:allcuro/features/partners/data/partners_source.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const testNurseRow = <String, dynamic>{
  'id': '00000000-0000-0000-0000-000000000001',
  'slug': 'test-nurse',
  'kind': 'nurse',
  'allcuro_code': 'AC-N-00001',
  'display_name': 'Test Nurse',
  'photo_url': null,
  'headline': 'GNM Diploma',
  'bio': 'Fixture nurse used by widget tests.',
  'city': 'Test City',
  'locality': 'Test Locality',
  'languages': ['English'],
  'skills': ['Wound Dressing', 'Injections & IV'],
  'highlights': ['Fixture highlight'],
  'qualification': 'GNM',
  'specialisations': ['Elderly Care'],
  'experience_years': 5,
  'employment_type': 'Part-time',
  'is_available': true,
  'rating': null,
  'review_count': 0,
};

const testCaregiverRow = <String, dynamic>{
  'id': '00000000-0000-0000-0000-000000000002',
  'slug': 'test-caregiver',
  'kind': 'caregiver',
  'display_name': 'Test Caregiver',
  'headline': '',
  'qualification': 'GDA',
  'city': 'Test City',
  'locality': '',
  'languages': <String>[],
  'skills': <String>[],
  'highlights': <String>[],
  'specialisations': <String>[],
  'experience_years': 0,
  'employment_type': 'Full-time',
  'is_available': false,
  'rating': 4.5,
  'review_count': 12,
};

const testCentreRow = <String, dynamic>{
  'id': '00000000-0000-0000-0000-000000000003',
  'slug': 'test-centre',
  'kind': 'centre',
  'display_name': 'Test Care Centre',
  'photo_url': null,
  'headline': 'Elderly care',
  'centre_type': 'Rehab & recovery',
  'bio': 'Fixture centre used by widget tests.',
  'city': 'Test City',
  'locality': 'Test Locality',
  'year_established': 2019,
  'staff_ratio': '1 : 4',
  'beds_available': 2,
  'services_included': ['24/7 Nursing', 'Physiotherapy'],
  'room_types': ['Shared room', 'Private room'],
  'photos': <String>[],
  'licence_no': 'TEST-LIC-1',
  'public_phone': '',
  'price_per_day': 2000,
  'price_per_month': 50000,
  'discount_percent': 10,
  'rating': null,
  'review_count': 0,
};

const testOfferingRows = <Map<String, dynamic>>[
  {
    'id': 'o1',
    'partner_id': '00000000-0000-0000-0000-000000000001',
    'service_id': 'wound-dressing',
    'label': 'Wound dressing visit',
    'unit': 'per visit',
    'price': 700,
    'discount_percent': 10,
    'final_price': 630,
  },
];

const testEquipmentRow = <String, dynamic>{
  'id': 'e1',
  'slug': 'test-wheelchair',
  'title': 'Test Wheelchair',
  'category': 'Mobility',
  'condition': 'New',
  'description': '',
  'features': <String>[],
  'daily_rate': 100,
  'monthly_rate': 2000,
  'deposit_amount': 1000,
  'discount_percent': 10,
  'stock_quantity': 3,
  'photo_url': null,
  'available_pincodes': '',
  'is_available': true,
};

const testMedicines = <Medicine>[
  Medicine(id: 'test-pain-650', name: 'Test Pain Relief 650 mg', pack: 'Strip of 15 tablets', mrp: 34, price: 30, rx: false, category: 'Fever & Pain'),
  Medicine(id: 'test-allergy-10', name: 'Test Allergy 10 mg', pack: 'Strip of 10 tablets', mrp: 22, price: 19, rx: false, category: 'Cold & Allergy'),
  Medicine(id: 'test-ors', name: 'Test ORS Powder', pack: 'Pack of 5 sachets', mrp: 110, price: 99, rx: false, category: 'Stomach Care'),
  Medicine(id: 'test-rx-antibiotic', name: 'Test Antibiotic 500 mg', pack: 'Strip of 3 tablets', mrp: 119, price: 101, rx: true, category: 'Antibiotics'),
  Medicine(id: 'test-rx-bp', name: 'Test BP 5 mg', pack: 'Strip of 15 tablets', mrp: 64, price: 55, rx: true, category: 'BP & Heart'),
  Medicine(id: 'test-vitamin', name: 'Test Multivitamin', pack: 'Bottle of 30 tablets', mrp: 320, price: 272, rx: false, category: 'Vitamins'),
];

const _visitBase = <String, dynamic>{
  'customer_id': 'u1',
  'type': 'visit',
  'visit_kind': 'nurse',
  'slot': 'Today · Afternoon (02:00 PM – 08:00 PM)',
  'duration_minutes': 60,
  'patient': {'name': 'Test Patient', 'age': 70, 'gender': 'Female', 'notes': 'Post-op dressing'},
  'contact_name': 'Test Customer',
  'contact_phone': '+910000000000',
  'address': '1 Test Street',
  'locality': 'Test Locality',
  'city': 'Test City',
  'lines': [
    {'label': 'Wound Dressing', 'amount': 650},
    {'label': 'ALLCURO Quality & Safety Fee', 'amount': 99},
    {'label': 'GST (18%)', 'amount': 134},
  ],
  'subtotal': 650,
  'discount': 0,
  'amount': 883,
  'payment_status': 'paid',
  'payment_method': 'upi',
  'paid_at': '2026-11-30T10:00:00Z',
  'created_at': '2026-11-30T09:59:00Z',
};

/// Paid, waiting for the care desk to assign a nurse.
final awaitingVisitOrder = Order.fromRow({
  ..._visitBase,
  'id': '10000000-0000-0000-0000-000000000001',
  'code': 'ALC-NUR-10001',
  'title': 'Wound Dressing',
  'status': 'paid',
});

/// Completed with a visit report, not yet rated.
final completedVisitOrder = Order.fromRow({
  ..._visitBase,
  'id': '10000000-0000-0000-0000-000000000002',
  'code': 'ALC-NUR-10002',
  'title': 'Injection visit',
  'status': 'completed',
  'partner_id': testNurseRow['id'],
  'started_at': '2026-11-30T11:00:00Z',
  'ends_at': '2026-11-30T12:00:00Z',
  'completed_at': '2026-11-30T12:02:00Z',
  'report': {
    'vitals': {
      'arrival': {'bloodPressure': '130/85', 'pulse': '78', 'pulseRhythm': 'Regular', 'spo2': '97', 'temperature': '98.4', 'tempUnit': 'F'},
      'mid': {},
      'departure': {'bloodPressure': '126/82', 'pulse': '74', 'spo2': '98', 'temperature': '98.2', 'tempUnit': 'F'},
    },
    'services': ['Wound care & dressing'],
    'conditions': ['Stable & comfortable'],
    'notes': 'Dressing changed, wound healing well.',
    'partnerSignature': 'Test Nurse',
    'partnerSignedAt': 1764504000000,
    'patientSignature': 'Test Patient',
    'patientSignedAt': 1764504060000,
  },
});

final centreOrder = Order.fromRow({
  'id': '10000000-0000-0000-0000-000000000003',
  'code': 'ALC-CTR-10003',
  'customer_id': 'u1',
  'type': 'centre',
  'title': 'Test Care Centre · Private room',
  'item': {'centreName': 'Test Care Centre', 'roomType': 'Private room', 'days': 30},
  'slot': 'Check-in: Tomorrow, 10:00 AM · 30 Days',
  'patient': {'name': 'Test Patient', 'age': 70, 'gender': 'Female'},
  'address': 'Test Care Centre, Test Locality, Test City',
  'lines': [
    {'label': 'Private room (30 days)', 'amount': 54000},
    {'label': 'Refundable security deposit (held in escrow)', 'amount': 5000},
  ],
  'amount': 59000,
  'payment_status': 'paid',
  'status': 'confirmed',
  'created_at': '2026-11-29T09:00:00Z',
});

final medicineOrder = Order.fromRow({
  'id': '10000000-0000-0000-0000-000000000004',
  'code': 'ALC-MED-10004',
  'customer_id': 'u1',
  'type': 'medicine',
  'title': 'Medicine order · 2 items',
  'item': {
    'items': [
      {'id': 'test-vitamin', 'name': 'Test Multivitamin', 'pack': 'Bottle of 30 tablets', 'qty': 2, 'price': 272, 'mrp': 320},
    ],
  },
  'slot': 'Delivery today, within 3 hrs',
  'address': '1 Test Street',
  'lines': [
    {'label': 'Item total (MRP)', 'amount': 640},
    {'label': 'Discount on MRP', 'amount': -96},
    {'label': 'Delivery fee (free above ₹499)', 'amount': 0},
  ],
  'amount': 544,
  'payment_status': 'paid',
  'status': 'paid',
  'created_at': '2026-11-28T09:00:00Z',
});

/// Bookings as Supabase would stream them to the signed-in customer.
class FixtureOrdersSource extends OrdersSource {
  final List<Order> orders;

  const FixtureOrdersSource(this.orders);

  @override
  Stream<List<Order>> watchMine() => Stream.value(orders);

  @override
  Stream<Order?> watchOrder(String id) => Stream.value(orders.where((o) => o.id == id).firstOrNull);

  @override
  Stream<PartnerLocation?> watchPartnerLocation(String orderId) => Stream.value(null);

  @override
  Future<PartnerInfo?> fetchPartner(String partnerId) async =>
      partnerId == testNurseRow['id'] ? PartnerInfo.fromRow(testNurseRow) : null;

  @override
  Future<String?> fetchOtp(String orderId) async => '1234';

  @override
  Future<void> rate(String orderId, int stars, String review) async {}
}

class FixturePartnersSource extends PartnersSource {
  const FixturePartnersSource();

  @override
  Future<PartnerRows> fetch() async => PartnerRows(
        partners: const [testNurseRow, testCaregiverRow, testCentreRow],
        offeringsByPartner: {testNurseRow['id'] as String: testOfferingRows},
      );
}

class FixtureEquipmentService extends EquipmentService {
  const FixtureEquipmentService();

  @override
  Future<List<Equipment>> fetchAll() async => [equipmentFromRow(testEquipmentRow)];
}

/// Overrides that make every data source return the fixtures above.
List<Override> seededOverrides() => [
      // The customer is in the seeded partners' city (nearby-only lists).
      customerCityProvider.overrideWithValue('Test City'),
      partnersSourceProvider.overrideWithValue(const FixturePartnersSource()),
      equipmentServiceProvider.overrideWithValue(const FixtureEquipmentService()),
      ordersSourceProvider.overrideWithValue(
        FixtureOrdersSource([awaitingVisitOrder, completedVisitOrder, centreOrder, medicineOrder]),
      ),
      medicineCatalogProvider.overrideWith((ref) async {
        MedicineCatalog.replaceAll(testMedicines);
        return MedicineCatalog.all;
      }),
    ];
