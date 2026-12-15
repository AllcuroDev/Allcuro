import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../data/addresses_source.dart';
import '../data/models/user_address.dart';

class LocationState {
  final UserAddress currentAddress;
  final List<UserAddress> savedAddresses;
  final bool isGpsDetecting;

  const LocationState({
    required this.currentAddress,
    required this.savedAddresses,
    this.isGpsDetecting = false,
  });

  LocationState copyWith({
    UserAddress? currentAddress,
    List<UserAddress>? savedAddresses,
    bool? isGpsDetecting,
  }) {
    return LocationState(
      currentAddress: currentAddress ?? this.currentAddress,
      savedAddresses: savedAddresses ?? this.savedAddresses,
      isGpsDetecting: isGpsDetecting ?? this.isGpsDetecting,
    );
  }
}

/// Shown until the member adds an address or uses their location.
const _unsetAddress = UserAddress(
  id: 'unset',
  title: 'Set your location',
  addressLine: 'Add your address',
  locality: '',
  arrivalTime: '',
  tag: AddressTag.other,
);

class LocationViewModel extends StateNotifier<LocationState> {
  final AddressesSource _source;
  late final Future<void> _ready;
  Future<void>? _syncing;

  LocationViewModel([this._source = const AddressesSource()])
    : super(
        LocationState(currentAddress: _unsetAddress, savedAddresses: const []),
      ) {
    _ready = _loadCache();
  }

  /// Resolves once the on-device copy has been read.
  Future<void> get ready => _ready;

  Future<void> _loadCache() async {
    final cache = await _source.readCache();
    if (!mounted || cache.saved.isEmpty) return;
    // Anything added before the cache finished loading stays on top.
    final fresh = state.savedAddresses;
    final saved = [
      ...fresh,
      ...cache.saved.where((c) => !fresh.any((f) => f.id == c.id)),
    ];
    final current = state.currentAddress.id != _unsetAddress.id
        ? state.currentAddress
        : saved.firstWhere(
            (a) => a.id == cache.currentId,
            orElse: () => saved.firstWhere((a) => a.isDefault, orElse: () => saved.first),
          );
    state = state.copyWith(currentAddress: current, savedAddresses: saved);
  }

  void _persist() {
    _source.writeCache(state.savedAddresses, state.currentAddress.id);
  }

  /// Called when the auth state settles or changes: signed in → pull the
  /// customer's rows (uploading local-only ones once); signed out → forget
  /// the account's server addresses, keeping the ones made on this phone.
  Future<void> onAuthChanged({required bool signedIn}) async {
    await _ready;
    if (!mounted) return;
    if (signedIn) {
      await syncFromServer();
      return;
    }
    final kept = state.savedAddresses.where((a) => !a.isRemote).toList();
    if (kept.length == state.savedAddresses.length) return;
    final current = state.currentAddress.isRemote
        ? (kept.where((a) => a.id != 'gps').firstOrNull ?? _unsetAddress)
        : state.currentAddress;
    state = state.copyWith(currentAddress: current, savedAddresses: kept);
    _persist();
  }

  /// Loads `customer_addresses` as the saved list; the default (else newest)
  /// becomes the current address. Local-only addresses are uploaded once,
  /// skipping any already on the server (same address line + locality).
  Future<void> syncFromServer() => _syncing ??= _sync().whenComplete(() => _syncing = null);

  Future<void> _sync() async {
    if (!_source.canSync) return;
    final List<UserAddress> remote;
    try {
      remote = await _source.fetchMine();
    } catch (e) {
      debugPrint('Addresses: not loaded — $e');
      return;
    }
    if (!mounted) return;

    final remoteKeys = {for (final r in remote) r.dedupeKey};
    final uploaded = <UserAddress>[];
    final pending = <UserAddress>[];
    final renamed = <String, String>{}; // local id → server id
    for (final local in state.savedAddresses.where((a) => a.isLocalOnly)) {
      final match = remote.where((r) => r.dedupeKey == local.dedupeKey).firstOrNull;
      if (match != null) {
        renamed[local.id] = match.id;
        continue;
      }
      if (remoteKeys.contains(local.dedupeKey)) continue;
      try {
        final row = await _source.insert(
          local,
          // With nothing on the server yet, the address in use becomes the default.
          isDefault: remote.isEmpty && uploaded.isEmpty && local.id == state.currentAddress.id,
        );
        uploaded.add(row);
        remoteKeys.add(row.dedupeKey);
        renamed[local.id] = row.id;
      } catch (e) {
        debugPrint('Addresses: "${local.title}" not uploaded — $e');
        pending.add(local);
      }
    }
    if (!mounted) return;

    final merged = sortSavedAddresses([...remote, ...uploaded]);
    final gps = state.savedAddresses.where((a) => a.id == 'gps');
    final saved = [...gps, ...merged, ...pending];
    final currentId = renamed[state.currentAddress.id] ?? state.currentAddress.id;
    final UserAddress current;
    if (merged.isNotEmpty) {
      current = merged.first;
    } else {
      current = saved.where((a) => a.id == currentId).firstOrNull ?? state.currentAddress;
    }
    state = state.copyWith(currentAddress: current, savedAddresses: saved);
    _persist();
  }

  /// Picks the address bookings start with. Signed in, it also becomes the
  /// default on the server. Returns false when that write failed.
  Future<bool> selectAddress(UserAddress address) async {
    state = state.copyWith(
      currentAddress: address,
      savedAddresses: [
        for (final a in state.savedAddresses)
          address.isRemote && a.isRemote ? a.copyWith(isDefault: a.id == address.id) : a,
      ],
    );
    _persist();
    if (!address.isRemote || !_source.canSync) return true;
    try {
      await _source.makeDefault(address.id);
      return true;
    } catch (e) {
      debugPrint('Addresses: default not saved — $e');
      return false;
    }
  }

  /// Reads the phone's location as soon as the app opens when permission is
  /// already granted (never prompts — [askLocationOnce] does that, once). The
  /// fix becomes the current location unless a saved address was picked, and
  /// always prefills a new address. Fails quietly.
  Future<void> autoDetect() async {
    await _ready;
    if (!mounted) return;
    try {
      if (!await locationPermissionGranted()) return;
      await useCurrentGpsLocation(requestPermission: false, onlyIfUnset: true);
    } catch (_) {}
  }

  /// Whether the app may read the location right now (no prompt).
  static Future<bool> locationPermissionGranted() async {
    try {
      final p = await Geolocator.checkPermission();
      return p == LocationPermission.always || p == LocationPermission.whileInUse;
    } catch (_) {
      return false;
    }
  }

  /// Whether the system location prompt can still be shown (never asked yet).
  static Future<bool> locationPermissionAskable() async {
    try {
      return await Geolocator.checkPermission() == LocationPermission.denied;
    } catch (_) {
      return false;
    }
  }

  /// Reads the real GPS position and turns it into a locality name.
  /// Throws a readable message when location is off or denied.
  Future<void> useCurrentGpsLocation({bool requestPermission = true, bool onlyIfUnset = false}) async {
    state = state.copyWith(isGpsDetecting: true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw 'Location is turned off. Turn it on, or add the address instead.';
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw 'Location permission denied. Allow it, or add the address instead.';
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );

      var addressLine = 'Current location';
      var city = '';
      var street = '';
      var pincode = '';
      var locality =
          '${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
      // Reverse geocoding is not available on Flutter web; keep coordinates there.
      if (!kIsWeb) {
        try {
          final marks = await Geocoding().placemarkFromCoordinates(
            pos.latitude,
            pos.longitude,
          );
          if (marks.isNotEmpty) {
            final p = marks.first;
            bool filled(String? e) => e != null && e.trim().isNotEmpty;
            final area = <String?>[
              p.subLocality,
              p.locality,
            ].where(filled).join(', ');
            final road = <String?>[
              p.street,
              p.thoroughfare,
              p.name,
            ].firstWhere(filled, orElse: () => null);
            if (area.isNotEmpty) locality = area;
            // A prefill for the address form (street & landmark, locality,
            // city, pincode) — every field stays editable; the house / flat
            // is always typed by the customer.
            city = <String?>[p.locality, p.subAdministrativeArea].firstWhere(filled, orElse: () => null)?.trim() ?? '';
            final pin = (p.postalCode ?? '').replaceAll(RegExp(r'\s'), '');
            if (RegExp(r'^[1-9]\d{5}$').hasMatch(pin)) pincode = pin;
            if (road != null) {
              addressLine = road.trim();
              // A bare plus-code / house number is not a useful street.
              if (!RegExp(r'^[A-Z0-9]{4,}\+[A-Z0-9]{2,}|^\d+$').hasMatch(addressLine)) street = addressLine;
            }
          }
        } catch (_) {}
      }

      final gpsAddress = UserAddress(
        id: 'gps',
        title: 'Current Location',
        addressLine: addressLine,
        locality: locality,
        arrivalTime: '',
        tag: AddressTag.other,
        city: city,
        landmark: street,
        pincode: pincode,
        lat: pos.latitude,
        lng: pos.longitude,
      );
      // Auto-detection never overrides an address picked (or synced) meanwhile.
      final keepCurrent = onlyIfUnset && state.currentAddress.id != _unsetAddress.id && state.currentAddress.id != 'gps';
      state = state.copyWith(
        currentAddress: keepCurrent ? state.currentAddress : gpsAddress,
        savedAddresses: [
          gpsAddress,
          ...state.savedAddresses.where((a) => a.id != gpsAddress.id),
        ],
        isGpsDetecting: false,
      );
    } catch (e) {
      state = state.copyWith(isGpsDetecting: false);
      rethrow;
    }
  }

  /// Coordinates to send with a home-visit booking: the selected address's
  /// own, else the phone's current position when location permission is
  /// already granted (never prompts). Null when neither is available — the
  /// tracker then geocodes the typed address.
  Future<({double lat, double lng})?> visitCoordinates() async {
    final a = state.currentAddress;
    if (a.lat != null && a.lng != null) return (lat: a.lat!, lng: a.lng!);
    if (kIsWeb) return null;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always && permission != LocationPermission.whileInUse) return null;
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 8)),
      );
      return (lat: pos.latitude, lng: pos.longitude);
    } catch (_) {
      return null;
    }
  }

  static UserAddress _compose({
    required String id,
    required String houseNo,
    required String landmark,
    required String locality,
    required AddressTag tag,
    String city = '',
    String pincode = '',
    bool isDefault = false,
    DateTime? createdAt,
    double? lat,
    double? lng,
  }) {
    final cleanAddressLine = landmark.trim().isEmpty ? houseNo.trim() : '${houseNo.trim()}, ${landmark.trim()}';
    return UserAddress(
      id: id,
      title: UserAddress.titleFor(tag),
      addressLine: cleanAddressLine,
      locality: locality.trim(),
      arrivalTime: '',
      tag: tag,
      isDefault: isDefault,
      houseNo: houseNo.trim(),
      landmark: landmark.trim(),
      city: city.trim(),
      pincode: pincode.trim(),
      createdAt: createdAt,
      lat: lat,
      lng: lng,
    );
  }

  /// Adds an address and selects it. Signed in, it is saved to the account
  /// (as the default). Returns false when that write failed — the address is
  /// then kept on this phone and uploaded on the next sync. [lat]/[lng] are
  /// the GPS fix the form was prefilled from, when it was.
  Future<bool> addNewAddress({
    required String houseNo,
    required String landmark,
    required String locality,
    required AddressTag tag,
    String city = '',
    String pincode = '',
    double? lat,
    double? lng,
  }) async {
    final newAddr = _compose(
      id: 'addr-${DateTime.now().millisecondsSinceEpoch}',
      houseNo: houseNo,
      landmark: landmark,
      locality: locality,
      tag: tag,
      city: city,
      pincode: pincode,
      lat: lat,
      lng: lng,
    );

    state = state.copyWith(
      currentAddress: newAddr,
      savedAddresses: [newAddr, ...state.savedAddresses],
    );
    _persist();
    if (!_source.canSync) return true;
    try {
      final row = await _source.insert(newAddr, isDefault: true);
      if (!mounted) return true;
      _replace(newAddr.id, row, clearOtherDefaults: true);
      return true;
    } catch (e) {
      debugPrint('Addresses: not saved to the account — $e');
      return false;
    }
  }

  /// Edits a saved address in place. Returns false when the server write failed.
  Future<bool> updateAddress(
    UserAddress original, {
    required String houseNo,
    required String landmark,
    required String locality,
    required AddressTag tag,
    String city = '',
    String pincode = '',
  }) async {
    // A new address text drops the old coordinates: they'd point elsewhere.
    final edited = _compose(
      id: original.id,
      houseNo: houseNo,
      landmark: landmark,
      locality: locality,
      tag: tag,
      city: city,
      pincode: pincode,
      isDefault: original.isDefault,
      createdAt: original.createdAt,
    );
    _replace(original.id, edited);
    if (!_source.canSync || original.id == 'gps') return true;
    try {
      final row = original.isRemote
          ? await _source.update(edited)
          : await _source.insert(edited, isDefault: state.currentAddress.id == original.id);
      if (!mounted) return true;
      _replace(original.id, row);
      return true;
    } catch (e) {
      debugPrint('Addresses: edit not saved — $e');
      return false;
    }
  }

  /// Removes a saved address. If it was in use, the next one takes over.
  Future<bool> deleteAddress(UserAddress address) async {
    final remaining = state.savedAddresses.where((a) => a.id != address.id).toList();
    final wasCurrent = state.currentAddress.id == address.id;
    final next = wasCurrent
        ? (remaining.where((a) => a.id != 'gps').firstOrNull ?? remaining.firstOrNull ?? _unsetAddress)
        : state.currentAddress;
    state = state.copyWith(currentAddress: next, savedAddresses: remaining);
    _persist();
    if (!address.isRemote || !_source.canSync) return true;
    try {
      await _source.delete(address.id);
      if (wasCurrent && next.isRemote) await selectAddress(next);
      return true;
    } catch (e) {
      debugPrint('Addresses: delete not saved — $e');
      return false;
    }
  }

  void _replace(String id, UserAddress next, {bool clearOtherDefaults = false}) {
    state = state.copyWith(
      currentAddress: state.currentAddress.id == id ? next : state.currentAddress,
      savedAddresses: [
        for (final a in state.savedAddresses)
          if (a.id == id) next else if (clearOtherDefaults && next.isDefault) a.copyWith(isDefault: false) else a,
      ],
    );
    _persist();
  }
}

final locationViewModelProvider =
    StateNotifierProvider<LocationViewModel, LocationState>((ref) {
      final vm = LocationViewModel(ref.watch(addressesSourceProvider));
      // Follow sign-in / sign-out: pull the account's saved addresses.
      ref.listen<AuthStatus>(
        authViewModelProvider.select((s) => s.status),
        (_, status) {
          if (status == AuthStatus.unknown) return;
          vm.onAuthChanged(
            signedIn: status == AuthStatus.authenticated || status == AuthStatus.onboarded,
          );
        },
        fireImmediately: true,
      );
      // Auto-detect location as soon as the app opens.
      vm.autoDetect();
      return vm;
    });
