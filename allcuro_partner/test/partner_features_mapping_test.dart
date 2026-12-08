import 'package:allcuro_partner/core/provider_role.dart';
import 'package:allcuro_partner/features/centre/data/centre_inventory_mapping.dart';
import 'package:allcuro_partner/features/centre/data/models/bed_slot.dart';
import 'package:allcuro_partner/features/centre/data/models/equipment_item.dart';
import 'package:allcuro_partner/features/centre/data/models/room.dart';
import 'package:allcuro_partner/features/centre/data/models/staff_member.dart';
import 'package:allcuro_partner/features/earnings/data/earnings_models.dart';
import 'package:allcuro_partner/features/notifications/data/partner_notification.dart';
import 'package:allcuro_partner/features/sos/data/sos_remote.dart';
import 'package:flutter_test/flutter_test.dart';

const _uuid = '7d1c0c1e-0000-4000-8000-000000000001';

void main() {
  group('centre_rooms ↔ Room', () {
    test('maps ward, room_number, rate_per_day, amenities and beds jsonb', () {
      final room = roomFromRow({
        'id': _uuid,
        'partner_id': 'p1',
        'ward': 'Care Wing A',
        'room_number': '101 · Care',
        'rate_per_day': '1500.00', // numeric can arrive as a string
        'amenities': ['AC', 'Oxygen Support'],
        'beds': [
          {'id': 'b1', 'label': 'Bed 101-A', 'occupied': true},
          {'id': 'b2', 'label': 'Bed 101-B', 'occupied': false},
          {}, // malformed → defaults
        ],
      });
      expect(room.id, _uuid);
      expect(room.ward, 'Care Wing A');
      expect(room.roomNumber, '101 · Care');
      expect(room.ratePerDay, '₹1500/day');
      expect(room.amenities, ['AC', 'Oxygen Support']);
      expect(room.beds, hasLength(3));
      expect(room.beds[0].occupied, isTrue);
      expect(room.beds[1].label, 'Bed 101-B');
      expect(room.beds[2].id, 'bed-3');
      expect(room.beds[2].occupied, isFalse);
    });

    test('writes columns without an id; beds as [{id,label,occupied}]', () {
      const room = Room(
        id: 'r-123',
        ward: 'ICU',
        roomNumber: '7 · ICU',
        ratePerDay: '₹2,450.50/day',
        amenities: ['AC'],
        beds: [BedSlot(id: 'b-r-123-1', label: 'Bed 7-A', occupied: true)],
      );
      final row = roomToRow(room, partnerId: 'p1', sortOrder: 2);
      expect(row.containsKey('id'), isFalse);
      expect(row['partner_id'], 'p1');
      expect(row['room_number'], '7 · ICU');
      expect(row['rate_per_day'], 2450.5);
      expect(row['amenities'], ['AC']);
      expect(row['sort_order'], 2);
      expect(row['beds'], [
        {'id': 'b-r-123-1', 'label': 'Bed 7-A', 'occupied': true},
      ]);
      // And back again.
      final back = roomFromRow({...row, 'id': _uuid});
      expect(back.ratePerDay, '₹2450.50/day');
      expect(back.beds.single.occupied, isTrue);
    });

    test('rate labels parse leniently', () {
      expect(rateFromLabel('₹1500/day'), 1500);
      expect(rateFromLabel('₹1,23,000/day'), 123000);
      expect(rateFromLabel('free'), 0);
      expect(rateLabel(800), '₹800/day');
    });
  });

  group('centre_staff ↔ StaffMember', () {
    test('role_type values are the enum names', () {
      for (final role in StaffRoleType.values) {
        final s = StaffMember(id: 's1', name: 'A B', roleType: role, qualification: 'GNM', experienceYears: 3);
        final row = staffToRow(s, partnerId: 'p1');
        expect(row['role_type'], role.name);
        expect(staffFromRow({...row, 'id': _uuid}).roleType, role);
      }
    });

    test('round-trips every column and falls back on unknown roles', () {
      const s = StaffMember(
        id: 's-1',
        name: 'Kavya N',
        roleType: StaffRoleType.criticalCareNurse,
        qualification: 'B.Sc Nursing',
        experienceYears: 6,
        ratio: '1:2',
        shiftRate: 2200,
        isCertified: true,
        certificateExpiring: true,
      );
      final row = staffToRow(s, partnerId: 'p1');
      expect(row, {
        'partner_id': 'p1',
        'name': 'Kavya N',
        'role_type': 'criticalCareNurse',
        'qualification': 'B.Sc Nursing',
        'experience_years': 6,
        'ratio': '1:2',
        'shift_rate': 2200.0,
        'is_certified': true,
        'certificate_expiring': true,
      });
      final back = staffFromRow({...row, 'id': _uuid, 'shift_rate': '2200.00'});
      expect(back.id, _uuid);
      expect(back.shiftRate, 2200);
      expect(back.certificateExpiring, isTrue);
      expect(staffFromRow({'id': _uuid, 'name': 'X', 'role_type': 'surgeon'}).roleType, StaffRoleType.careAttendant);
    });
  });

  group('centre_equipment ↔ EquipmentItem', () {
    test('category / condition values are the enum names', () {
      for (final c in EquipmentCategory.values) {
        for (final k in EquipmentCondition.values) {
          final item = EquipmentItem(
            id: 'eq-1',
            title: 'Oxygen concentrator',
            category: c,
            condition: k,
            dailyRate: 300,
            monthlyRate: 6000,
            depositAmount: 5000,
            stockQuantity: 2,
          );
          final row = equipmentToRow(item, partnerId: 'p1');
          expect(row['category'], c.name);
          expect(row['condition'], k.name);
          final back = equipmentFromRow({...row, 'id': _uuid});
          expect(back.category, c);
          expect(back.condition, k);
        }
      }
    });

    test('maps rates, stock and availability; unknown enums fall back', () {
      final item = equipmentFromRow({
        'id': _uuid,
        'title': 'ICU bed',
        'category': 'spaceship',
        'condition': null,
        'daily_rate': '450.00',
        'monthly_rate': 9000,
        'deposit_amount': 10000,
        'stock_quantity': 3,
        'specifications': '5-function',
        'is_available': false,
      });
      expect(item.category, EquipmentCategory.mobility);
      expect(item.condition, EquipmentCondition.brandNew);
      expect(item.dailyRate, 450);
      expect(item.monthlyRate, 9000);
      expect(item.stockQuantity, 3);
      expect(item.specifications, '5-function');
      expect(item.isAvailable, isFalse);
    });
  });

  group('earnings & payouts', () {
    test('rows map and totals add up by status and month', () {
      final now = DateTime(2026, 12, 15);
      final earnings = [
        PartnerEarning.fromRow({
          'id': 'e1',
          'order_id': 'o1',
          'order_code': 'ALC-NUR-1',
          'title': 'Home nursing visit',
          'gross': '1000.00',
          'commission_percent': '20.00',
          'commission': 200,
          'amount': 800,
          'status': 'pending',
          'earned_at': '2026-12-02T12:00:00Z',
        }),
        PartnerEarning.fromRow({
          'id': 'e2',
          'order_id': 'o2',
          'amount': 500,
          'status': 'processing',
          'earned_at': '2026-12-05T12:00:00Z',
        }),
        PartnerEarning.fromRow({
          'id': 'e3',
          'order_id': 'o3',
          'amount': 700,
          'status': 'paid',
          'earned_at': '2026-11-10T10:00:00Z',
        }),
        PartnerEarning.fromRow({'id': 'e4', 'order_id': 'o4', 'amount': 100, 'status': 'on_hold'}),
      ];
      expect(earnings.first.gross, 1000);
      expect(earnings.first.commissionPercent, 20);
      expect(earnings.first.orderCode, 'ALC-NUR-1');
      expect(earnings[3].status, EarningStatus.onHold);

      final payout = PartnerPayout.fromRow({
        'id': 'po1',
        'amount': '700.00',
        'earnings_count': 1,
        'reference': 'UTR123',
        'status': 'paid',
        'created_at': '2026-11-20T10:00:00Z',
        'paid_at': '2026-11-21T10:00:00Z',
      });
      expect(payout.status, PayoutStatus.paid);
      expect(payout.amount, 700);
      expect(payout.reference, 'UTR123');
      expect(payout.paidAt, isNotNull);

      final data = PartnerEarningsData.from(earnings, [payout], now: now);
      expect(data.pending, 800);
      expect(data.processing, 500);
      expect(data.paid, 700);
      expect(data.onHold, 100);
      expect(data.thisMonth, 1300);
      expect(data.isEmpty, isFalse);
      expect(PartnerEarningsData.empty.isEmpty, isTrue);
    });

    test('rupees use Indian grouping', () {
      expect(formatRupees(0), '₹0');
      expect(formatRupees(800), '₹800');
      expect(formatRupees(123456), '₹1,23,456');
      expect(formatRupees(1234.5), '₹1,234.50');
    });
  });

  group('notifications', () {
    Map<String, dynamic> row(Map<String, dynamic> extra) => {
      'id': 'n1',
      'user_id': 'u1',
      'audience': 'partner',
      'kind': 'visit',
      'title': 'New visit assigned · ALC-NUR-1',
      'body': 'Home nursing visit',
      'order_id': _uuid,
      'link': '/nurse/visits/$_uuid',
      'read_at': null,
      'created_at': '2026-12-01T08:00:00Z',
      ...extra,
    };

    test('only partner rows are kept', () {
      expect(PartnerNotification.tryFromRow(row({})), isNotNull);
      expect(PartnerNotification.tryFromRow(row({'audience': 'customer'})), isNull);
      expect(PartnerNotification.tryFromRow(row({'id': null})), isNull);
    });

    test('visit links open the visit in the nurse shell only', () {
      final n = PartnerNotification.tryFromRow(row({}))!;
      expect(n.kind, NotificationKind.visit);
      expect(n.isRead, isFalse);
      expect(n.routeFor(ProviderRole.nurse), '/nurse/visits/$_uuid');
      expect(n.routeFor(ProviderRole.clinician), '/nurse/visits/$_uuid');
      expect(n.routeFor(ProviderRole.centre), isNull);
      expect(n.markedRead().isRead, isTrue);
    });

    test('payouts open earnings; account updates open the profile (as on the web)', () {
      final payout = PartnerNotification.tryFromRow(row({'kind': 'payout', 'link': '', 'order_id': null}))!;
      expect(payout.routeFor(ProviderRole.nurse), '/nurse/earnings');
      expect(payout.routeFor(ProviderRole.centre), '/centre/revenue');
      final account = PartnerNotification.tryFromRow(row({'kind': 'account', 'link': '', 'order_id': null}))!;
      expect(account.routeFor(ProviderRole.nurse), '/profile');
      expect(account.routeFor(ProviderRole.centre), '/profile');
      final reassigned = PartnerNotification.tryFromRow(row({'link': '', 'order_id': null}))!;
      expect(reassigned.routeFor(ProviderRole.nurse), isNull);
    });
  });

  test('raise_sos result maps to an alert', () {
    final alert = SosAlert.tryFromRow([
      {'id': 'a1', 'order_id': _uuid, 'status': 'acknowledged', 'lat': 12.9, 'lng': 77.6, 'note': ''},
    ])!;
    expect(alert.status, SosStatus.acknowledged);
    expect(alert.hasLocation, isTrue);
    expect(SosAlert.tryFromRow({'id': 'a2', 'status': 'open'})!.hasLocation, isFalse);
    expect(SosAlert.tryFromRow(null), isNull);
  });
}
