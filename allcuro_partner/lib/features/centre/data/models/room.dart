import 'bed_slot.dart';

/// A room in the centre, with the beds inside it. Grouped by [ward] in
/// `RoomInventoryScreen`. Stored in `centre_rooms`.
class Room {
  final String id;
  final String ward;
  final String roomNumber;

  /// Display label, e.g. '₹1500/day' (`centre_rooms.rate_per_day` is numeric).
  final String ratePerDay;
  final List<BedSlot> beds;
  final List<String> amenities;

  const Room({
    required this.id,
    required this.ward,
    required this.roomNumber,
    required this.ratePerDay,
    required this.beds,
    this.amenities = const [],
  });

  Room copyWith({
    String? id,
    String? ward,
    String? roomNumber,
    String? ratePerDay,
    List<BedSlot>? beds,
    List<String>? amenities,
  }) => Room(
    id: id ?? this.id,
    ward: ward ?? this.ward,
    roomNumber: roomNumber ?? this.roomNumber,
    ratePerDay: ratePerDay ?? this.ratePerDay,
    beds: beds ?? this.beds,
    amenities: amenities ?? this.amenities,
  );
}
