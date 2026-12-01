import 'package:allcuro/core/utils/phone_call.dart';
import 'package:allcuro/features/bookings/data/sos_source.dart';
import 'package:allcuro/features/location/data/models/user_address.dart';
import 'package:allcuro/features/location/presentation/location_view_model.dart';
import 'package:allcuro/features/notifications/data/models/app_notification.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _uuid1 = '11111111-1111-4111-8111-111111111111';
const _uuid2 = '22222222-2222-4222-8222-222222222222';

void main() {
  group('UserAddress ↔ customer_addresses', () {
    test('fromRow maps every column', () {
      final a = UserAddress.fromRow({
        'id': _uuid1,
        'user_id': 'u',
        'tag': 'parents',
        'title': "Parents' Home",
        'house_no': 'Flat 301',
        'address_line': 'Flat 301, Near Metro',
        'landmark': 'Near Metro',
        'locality': 'Indiranagar',
        'city': 'Bengaluru',
        'pincode': '560038',
        'lat': 12.97,
        'lng': '77.64',
        'is_default': true,
        'created_at': '2026-11-30T10:00:00Z',
      });
      expect(a.id, _uuid1);
      expect(a.tag, AddressTag.parents);
      expect(a.title, "Parents' Home");
      expect(a.houseNo, 'Flat 301');
      expect(a.landmark, 'Near Metro');
      expect(a.addressLine, 'Flat 301, Near Metro');
      expect(a.locality, 'Indiranagar');
      expect(a.city, 'Bengaluru');
      expect(a.pincode, '560038');
      expect(a.lat, 12.97);
      expect(a.lng, 77.64);
      expect(a.isDefault, isTrue);
      expect(a.createdAt, DateTime.utc(2026, 11, 30, 10));
      expect(a.isRemote, isTrue);
      expect(a.isLocalOnly, isFalse);
      expect(a.fullAddress, 'Flat 301, Near Metro, Indiranagar, Bengaluru, 560038');
    });

    test('fromRow falls back for missing title, line and unknown tag', () {
      final a = UserAddress.fromRow({
        'id': _uuid1,
        'tag': 'castle',
        'title': '',
        'house_no': '12',
        'address_line': '',
        'landmark': 'MG Road',
        'locality': 'Ashok Nagar, Bengaluru',
        'city': 'Bengaluru',
        'lat': null,
        'lng': null,
        'is_default': false,
      });
      expect(a.tag, AddressTag.other);
      expect(a.title, 'Other');
      expect(a.addressLine, '12, MG Road');
      expect(a.lat, isNull);
      // City already in the locality isn't repeated.
      expect(a.fullAddress, '12, MG Road, Ashok Nagar, Bengaluru');
    });

    test('toRow writes the table columns (no id / user / default)', () {
      const a = UserAddress(
        id: 'addr-1',
        title: 'Home',
        addressLine: 'Flat 2, Park St',
        locality: 'Indiranagar',
        tag: AddressTag.home,
        houseNo: 'Flat 2',
        landmark: 'Park St',
        lat: 1.5,
        lng: 2.5,
      );
      expect(a.toRow(), {
        'tag': 'home',
        'title': 'Home',
        'house_no': 'Flat 2',
        'address_line': 'Flat 2, Park St',
        'landmark': 'Park St',
        'locality': 'Indiranagar',
        'city': '',
        'pincode': '',
        'lat': 1.5,
        'lng': 2.5,
      });
      expect(a.isLocalOnly, isTrue);
    });

    test('cache JSON round-trips', () {
      final a = UserAddress.fromRow({
        'id': _uuid2,
        'tag': 'work',
        'title': 'Work',
        'address_line': 'Tower B',
        'locality': 'Whitefield',
        'lat': 12.9,
        'lng': 77.7,
        'is_default': true,
        'created_at': '2026-11-01T00:00:00Z',
      });
      final b = UserAddress.fromJson(a.toJson());
      expect(b.toJson(), a.toJson());
      expect(b.isDefault, isTrue);
      expect(b.createdAt, a.createdAt);
    });

    test('dedupe key ignores case and spacing; sort puts default then newest first', () {
      const x = UserAddress(id: 'a', title: 'Home', addressLine: ' Flat 2,  Park St', locality: 'Indiranagar ', tag: AddressTag.home);
      const y = UserAddress(id: 'b', title: 'Home', addressLine: 'flat 2, park st', locality: 'INDIRANAGAR', tag: AddressTag.home);
      expect(x.dedupeKey, y.dedupeKey);

      final old = UserAddress.fromRow({'id': _uuid1, 'address_line': 'old', 'created_at': '2026-01-01T00:00:00Z'});
      final recent = UserAddress.fromRow({'id': _uuid2, 'address_line': 'new', 'created_at': '2026-06-01T00:00:00Z'});
      final def = UserAddress.fromRow({
        'id': '33333333-3333-4333-8333-333333333333',
        'address_line': 'default',
        'is_default': true,
        'created_at': '2025-01-01T00:00:00Z',
      });
      expect(sortSavedAddresses([old, recent, def]).map((a) => a.addressLine), ['default', 'new', 'old']);
      expect(sortSavedAddresses([old, recent]).first.addressLine, 'new');
    });
  });

  group('LocationViewModel local cache', () {
    test('signed out: added addresses persist and come back on next launch', () async {
      SharedPreferences.setMockInitialValues({});
      final vm = LocationViewModel();
      await vm.ready;
      final synced = await vm.addNewAddress(
        houseNo: 'Flat 9',
        landmark: 'Lake Rd',
        locality: 'Koramangala',
        tag: AddressTag.work,
      );
      expect(synced, isTrue);
      expect(vm.state.currentAddress.addressLine, 'Flat 9, Lake Rd');
      await Future<void>.delayed(Duration.zero);

      final next = LocationViewModel();
      await next.ready;
      expect(next.state.savedAddresses, hasLength(1));
      expect(next.state.currentAddress.title, 'Work');
      expect(next.state.currentAddress.houseNo, 'Flat 9');

      final edited = next.state.currentAddress;
      await next.updateAddress(edited, houseNo: 'Flat 10', landmark: '', locality: 'Koramangala', tag: AddressTag.home);
      expect(next.state.currentAddress.addressLine, 'Flat 10');
      expect(next.state.currentAddress.title, 'Home');

      await next.deleteAddress(next.state.currentAddress);
      expect(next.state.savedAddresses, isEmpty);
      expect(next.state.currentAddress.id, 'unset');
      vm.dispose();
      next.dispose();
    });
  });

  group('AppNotification', () {
    test('parses a customer row and maps its link to the booking route', () {
      final n = AppNotification.fromRow({
        'id': 'n1',
        'user_id': 'u',
        'audience': 'customer',
        'kind': 'visit',
        'title': 'Your nurse is on the way',
        'body': 'Arriving soon.',
        'order_id': 'o1',
        'link': '/bookings/o1',
        'read_at': null,
        'created_at': '2026-12-01T08:00:00Z',
      });
      expect(n.isForCustomer, isTrue);
      expect(n.kind, 'visit');
      expect(n.isRead, isFalse);
      expect(n.route, '/bookings/o1');
      expect(n.createdAt.toUtc(), DateTime.utc(2026, 12, 1, 8));
      expect(n.markedRead().isRead, isTrue);
    });

    test('falls back to the order id, and to null without one', () {
      final viaOrder = AppNotification.fromRow({'id': 'n2', 'audience': 'customer', 'order_id': 'o2', 'link': ''});
      expect(viaOrder.route, '/bookings/o2');
      final none = AppNotification.fromRow({'id': 'n3', 'audience': 'partner', 'link': '/nurse/visits/o3'});
      expect(none.isForCustomer, isFalse);
      expect(none.route, isNull);
      expect(none.kind, 'general');
      final read = AppNotification.fromRow({'id': 'n4', 'read_at': '2026-12-01T09:00:00Z'});
      expect(read.isRead, isTrue);
    });

    test('relativeTime', () {
      final now = DateTime(2026, 12, 1, 12);
      expect(relativeTime(now.subtract(const Duration(seconds: 20)), now: now), 'just now');
      expect(relativeTime(now.subtract(const Duration(minutes: 5)), now: now), '5 min ago');
      expect(relativeTime(now.subtract(const Duration(hours: 3)), now: now), '3 h ago');
      expect(relativeTime(now.subtract(const Duration(days: 1)), now: now), 'yesterday');
      expect(relativeTime(now.subtract(const Duration(days: 4)), now: now), '4 days ago');
      expect(relativeTime(DateTime(2026, 10, 2), now: now), '2 Oct');
      expect(relativeTime(DateTime(2025, 10, 2), now: now), '2 Oct 2025');
    });
  });

  test('SosAlert parses status and times', () {
    final a = SosAlert.fromRow({
      'id': 's1',
      'order_id': 'o1',
      'status': 'acknowledged',
      'note': 'Patient fainted',
      'resolution_note': null,
      'created_at': '2026-12-01T08:00:00Z',
      'acknowledged_at': '2026-12-01T08:02:00Z',
    });
    expect(a.isAcknowledged, isTrue);
    expect(a.orderId, 'o1');
    expect(a.resolutionNote, '');
    expect(a.acknowledgedAt, isNotNull);
    expect(a.resolvedAt, isNull);
  });

  test('telUri keeps only + and digits', () {
    expect(telUri('+91 80-1234 5678').toString(), 'tel:+918012345678');
    expect(telUri('112').toString(), 'tel:112');
  });
}
