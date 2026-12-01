enum AddressTag { home, work, parents, other }

final _uuidPattern = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);

class UserAddress {
  final String id;
  final String title;
  final String addressLine;
  final String locality;
  final String arrivalTime;
  final AddressTag tag;
  final bool isDefault;

  /// Where the address is, when known (set for the phone's GPS location).
  final double? lat;
  final double? lng;

  /// The parts typed into the address form, kept so it can be edited again
  /// (`customer_addresses.house_no / landmark / city / pincode`).
  final String houseNo;
  final String landmark;
  final String city;
  final String pincode;

  /// When the row was created on the server (null for local-only addresses).
  final DateTime? createdAt;

  const UserAddress({
    required this.id,
    required this.title,
    required this.addressLine,
    required this.locality,
    this.arrivalTime = '44 mins',
    required this.tag,
    this.isDefault = false,
    this.lat,
    this.lng,
    this.houseNo = '',
    this.landmark = '',
    this.city = '',
    this.pincode = '',
    this.createdAt,
  });

  String get shortAddress {
    if (locality.isNotEmpty) {
      return locality;
    }
    return addressLine;
  }

  String get fullAddress {
    final area = [
      locality,
      if (city.isNotEmpty && !locality.toLowerCase().contains(city.toLowerCase())) city,
      pincode,
    ].where((s) => s.trim().isNotEmpty).join(', ');
    return area.isEmpty ? addressLine : '$addressLine, $area';
  }

  /// Saved on the server (`customer_addresses.id` is a uuid).
  bool get isRemote => _uuidPattern.hasMatch(id);

  /// A saved address that has not reached the server yet (not the GPS fix,
  /// not the "set your location" placeholder).
  bool get isLocalOnly => !isRemote && id != 'gps' && id != 'unset';

  /// Two addresses are the same place when their address line and locality
  /// match (case and spacing aside) — used to avoid uploading duplicates.
  String get dedupeKey => '${_norm(addressLine)}|${_norm(locality)}';

  static String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static String titleFor(AddressTag tag) => switch (tag) {
    AddressTag.home => 'Home',
    AddressTag.work => 'Work',
    AddressTag.parents => "Parents' Home",
    AddressTag.other => 'Other',
  };

  static AddressTag tagFrom(Object? value) =>
      AddressTag.values.firstWhere((t) => t.name == value, orElse: () => AddressTag.other);

  static double? _double(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

  static String _str(Object? v) => v == null ? '' : v.toString();

  /// A `customer_addresses` row.
  factory UserAddress.fromRow(Map<String, dynamic> row) {
    final tag = tagFrom(row['tag']);
    final houseNo = _str(row['house_no']).trim();
    final landmark = _str(row['landmark']).trim();
    var line = _str(row['address_line']).trim();
    if (line.isEmpty) line = [houseNo, landmark].where((s) => s.isNotEmpty).join(', ');
    final title = _str(row['title']).trim();
    return UserAddress(
      id: _str(row['id']),
      title: title.isEmpty ? titleFor(tag) : title,
      addressLine: line,
      locality: _str(row['locality']).trim(),
      arrivalTime: '',
      tag: tag,
      isDefault: row['is_default'] == true,
      lat: _double(row['lat']),
      lng: _double(row['lng']),
      houseNo: houseNo,
      landmark: landmark,
      city: _str(row['city']).trim(),
      pincode: _str(row['pincode']).trim(),
      createdAt: DateTime.tryParse(_str(row['created_at'])),
    );
  }

  /// Columns to insert / update (`user_id` and `is_default` are added by the caller).
  Map<String, dynamic> toRow() => {
    'tag': tag.name,
    'title': title,
    'house_no': houseNo,
    'address_line': addressLine,
    'landmark': landmark,
    'locality': locality,
    'city': city,
    'pincode': pincode,
    'lat': lat,
    'lng': lng,
  };

  /// The on-device cache format.
  factory UserAddress.fromJson(Map<String, dynamic> json) => UserAddress(
    id: _str(json['id']),
    title: _str(json['title']),
    addressLine: _str(json['addressLine']),
    locality: _str(json['locality']),
    arrivalTime: _str(json['arrivalTime']),
    tag: tagFrom(json['tag']),
    isDefault: json['isDefault'] == true,
    lat: _double(json['lat']),
    lng: _double(json['lng']),
    houseNo: _str(json['houseNo']),
    landmark: _str(json['landmark']),
    city: _str(json['city']),
    pincode: _str(json['pincode']),
    createdAt: DateTime.tryParse(_str(json['createdAt'])),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'addressLine': addressLine,
    'locality': locality,
    'arrivalTime': arrivalTime,
    'tag': tag.name,
    'isDefault': isDefault,
    'lat': lat,
    'lng': lng,
    'houseNo': houseNo,
    'landmark': landmark,
    'city': city,
    'pincode': pincode,
    if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
  };

  UserAddress copyWith({
    String? id,
    String? title,
    String? addressLine,
    String? locality,
    String? arrivalTime,
    AddressTag? tag,
    bool? isDefault,
    double? lat,
    double? lng,
    String? houseNo,
    String? landmark,
    String? city,
    String? pincode,
    DateTime? createdAt,
  }) {
    return UserAddress(
      id: id ?? this.id,
      title: title ?? this.title,
      addressLine: addressLine ?? this.addressLine,
      locality: locality ?? this.locality,
      arrivalTime: arrivalTime ?? this.arrivalTime,
      tag: tag ?? this.tag,
      isDefault: isDefault ?? this.isDefault,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      houseNo: houseNo ?? this.houseNo,
      landmark: landmark ?? this.landmark,
      city: city ?? this.city,
      pincode: pincode ?? this.pincode,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

/// Orders server rows the way the app lists them: the default first, then
/// newest first. The first entry is the current address.
List<UserAddress> sortSavedAddresses(Iterable<UserAddress> list) {
  final out = list.toList();
  out.sort((a, b) {
    if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
    final at = a.createdAt, bt = b.createdAt;
    if (at == null || bt == null) return 0;
    return bt.compareTo(at);
  });
  return out;
}
