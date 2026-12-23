import 'package:freezed_annotation/freezed_annotation.dart';

part 'shift_option.freezed.dart';
part 'shift_option.g.dart';

@freezed
abstract class ShiftOption with _$ShiftOption {
  const factory ShiftOption({
    required String label,
    required int price,
    required bool available,

    /// 'per visit', 'per shift', 'per day'… (partner_offerings.unit).
    @Default('') String unit,

    /// Price before the admin's discount; 0 when there is none.
    @Default(0) int mrp,
    String? serviceId,

    /// partner_offerings_public.id — what checkout sends as `offeringId`.
    @Default('') String offeringId,

    /// Areas of specialisation ticked under [serviceId]
    /// (partner_offerings.sub_service_ids); empty = all of them.
    @Default(<String>[]) List<String> subServiceIds,
  }) = _ShiftOption;

  factory ShiftOption.fromJson(Map<String, dynamic> json) => _$ShiftOptionFromJson(json);
}
