import 'package:flutter/foundation.dart';

import '../../../core/network/partner_remote.dart';
import '../../../core/network/supabase_config.dart';

/// An area under a service (`services.sub_services`), e.g. Gynaecologist → Obstetrician.
class CatalogSubService {
  final String id;
  final String name;
  final String detail;

  const CatalogSubService({required this.id, required this.name, this.detail = ''});
}

/// A bookable service from the admin-managed catalog (`public.services`).
class CatalogService {
  final String id;
  final String name;
  final String categoryId;
  final List<String> extraCategoryIds;
  final double? priceFrom;
  final double discountPercent;

  /// Areas of specialisation a partner can tick under this service.
  final List<CatalogSubService> subServices;

  const CatalogService({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.priceFrom,
    required this.discountPercent,
    this.extraCategoryIds = const [],
    this.subServices = const [],
  });

  bool inCategory(String category) => categoryId == category || extraCategoryIds.contains(category);

  factory CatalogService.fromRow(Map<String, dynamic> r) => CatalogService(
        id: '${r['id']}',
        name: '${r['name'] ?? ''}',
        categoryId: '${r['category_id'] ?? ''}',
        extraCategoryIds: [for (final x in (r['extra_category_ids'] as List?) ?? const []) '$x'],
        priceFrom: (r['price_from'] as num?)?.toDouble(),
        discountPercent: (r['discount_percent'] as num?)?.toDouble() ?? 0,
        subServices: [
          for (final x in (r['sub_services'] as List?) ?? const [])
            if (x is Map && '${x['id'] ?? ''}'.isNotEmpty && '${x['name'] ?? ''}'.isNotEmpty)
              CatalogSubService(id: '${x['id']}', name: '${x['name']}', detail: '${x['detail'] ?? ''}'),
        ],
      );
}

/// One of the partner's `public.partner_offerings` rows. Partners pick
/// services; price and discount are set by the admin only (enforced by the
/// `partner_offerings_guard` trigger).
class PartnerOffering {
  final String id;
  final String? serviceId;
  final String label;
  final String unit;
  final double? price;
  final double? discountPercent;

  /// Areas ticked under this service; empty = all of them.
  final List<String> subServiceIds;

  const PartnerOffering({
    required this.id,
    required this.serviceId,
    required this.label,
    required this.unit,
    required this.price,
    required this.discountPercent,
    this.subServiceIds = const [],
  });

  factory PartnerOffering.fromRow(Map<String, dynamic> r) => PartnerOffering(
        id: '${r['id']}',
        serviceId: r['service_id'] as String?,
        label: '${r['label'] ?? ''}',
        unit: '${r['unit'] ?? ''}',
        price: (r['price'] as num?)?.toDouble(),
        discountPercent: (r['discount_percent'] as num?)?.toDouble(),
        subServiceIds: [for (final x in (r['sub_service_ids'] as List?) ?? const []) '$x'],
      );
}

/// Services catalog + the partner's offerings — the same queries as the web
/// portal's public profile page (`PublicProfilePage.tsx`).
class OfferingsRemote {
  OfferingsRemote._();

  static const _offeringColumns = 'id, service_id, label, unit, price, discount_percent, sub_service_ids';

  static Future<List<CatalogService>> catalog() async {
    final client = supabaseOrNull;
    if (client == null) return const [];
    try {
      final rows = await client
          .from('services')
          .select('id, name, category_id, extra_category_ids, price_from, discount_percent, sub_services')
          .eq('is_active', true)
          .order('sort_order');
      return [for (final r in rows) CatalogService.fromRow(r)];
    } catch (e) {
      debugPrint('[offerings] catalog failed: $e');
      return const [];
    }
  }

  static Future<List<PartnerOffering>> offerings(String partnerId) async {
    final client = supabaseOrNull;
    if (client == null) return const [];
    try {
      final rows = await client
          .from('partner_offerings')
          .select(_offeringColumns)
          .eq('partner_id', partnerId)
          .order('sort_order');
      return [for (final r in rows) PartnerOffering.fromRow(r)];
    } catch (e) {
      debugPrint('[offerings] load failed: $e');
      return const [];
    }
  }

  /// Saves the picked catalog services (keeping each one's ticked areas) —
  /// newly picked ones added, dropped ones removed, prices stay the admin's —
  /// then returns the partner's offerings as saved.
  static Future<List<PartnerOffering>> sync({
    required String partnerId,
    required List<PartnerOffering> current,
    required List<String> picked,
  }) {
    final ticks = {for (final o in current) if (o.serviceId != null) o.serviceId!: o.subServiceIds};
    return setServices(partnerId, {for (final id in picked) id: ticks[id] ?? const []});
  }

  /// Saves the partner's catalog services and the areas ticked under each
  /// (`public.partner_set_services`), then returns their offerings as saved.
  static Future<List<PartnerOffering>> setServices(String partnerId, Map<String, List<String>> picks) async {
    final client = supabaseOrNull;
    if (client == null) return const [];
    try {
      await client.rpc<dynamic>('partner_set_services', params: {
        'p_partner': partnerId,
        'p_services': [
          for (final e in picks.entries) {'serviceId': e.key, 'subIds': e.value},
        ],
      });
    } catch (e) {
      debugPrint('[offerings] save failed: $e');
      throw const PartnerSaveException('Could not update the services you offer. Please try again.');
    }
    return offerings(partnerId);
  }
}
