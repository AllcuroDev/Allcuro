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

  Room copyWith({String? id, List<BedSlot>? beds}) => Room(
    id: id ?? this.id,
    ward: ward,
    roomNumber: roomNumber,
    ratePerDay: ratePerDay,
    beds: beds ?? this.beds,
    amenities: amenities,
  );
}
