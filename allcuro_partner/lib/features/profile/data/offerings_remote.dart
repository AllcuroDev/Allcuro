import 'package:flutter/foundation.dart';

import '../../../core/network/partner_remote.dart';
import '../../../core/network/supabase_config.dart';

/// A bookable service from the admin-managed catalog (`public.services`).
class CatalogService {
  final String id;
  final String name;
  final String categoryId;
  final double? priceFrom;
  final double discountPercent;

  const CatalogService({
    required this.id,
    required this.name,
    required this.categoryId,
    required this.priceFrom,
    required this.discountPercent,
  });

  factory CatalogService.fromRow(Map<String, dynamic> r) => CatalogService(
        id: '${r['id']}',
        name: '${r['name'] ?? ''}',
        categoryId: '${r['category_id'] ?? ''}',
        priceFrom: (r['price_from'] as num?)?.toDouble(),
        discountPercent: (r['discount_percent'] as num?)?.toDouble() ?? 0,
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

  const PartnerOffering({
    required this.id,
    required this.serviceId,
    required this.label,
    required this.unit,
    required this.price,
    required this.discountPercent,
  });

  factory PartnerOffering.fromRow(Map<String, dynamic> r) => PartnerOffering(
        id: '${r['id']}',
        serviceId: r['service_id'] as String?,
        label: '${r['label'] ?? ''}',
        unit: '${r['unit'] ?? ''}',
        price: (r['price'] as num?)?.toDouble(),
        discountPercent: (r['discount_percent'] as num?)?.toDouble(),
      );
}

/// Services catalog + the partner's offerings — the same queries as the web
/// portal's public profile page (`PublicProfilePage.tsx`).
class OfferingsRemote {
  OfferingsRemote._();

  static const _offeringColumns = 'id, service_id, label, unit, price, discount_percent';

  static Future<List<CatalogService>> catalog() async {
    final client = supabaseOrNull;
    if (client == null) return const [];
    try {
      final rows = await client
          .from('services')
          .select('id, name, category_id, price_from, discount_percent')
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

  /// Adds newly picked services and removes dropped ones (prices stay the
  /// admin's), then returns the partner's offerings as saved.
  static Future<List<PartnerOffering>> sync({
    required String partnerId,
    required List<PartnerOffering> current,
    required List<String> picked,
  }) async {
    final client = supabaseOrNull;
    if (client == null) return current;
    final had = [for (final o in current) ?o.serviceId];
    final add = picked.where((id) => !had.contains(id)).toList();
    final drop = [
      for (final o in current)
        if (o.serviceId != null && !picked.contains(o.serviceId)) o.id,
    ];
    try {
      if (add.isNotEmpty) {
        await client.from('partner_offerings').insert([
          for (var i = 0; i < add.length; i++)
            {'partner_id': partnerId, 'service_id': add[i], 'sort_order': had.length + i},
        ]);
      }
      if (drop.isNotEmpty) await client.from('partner_offerings').delete().inFilter('id', drop);
    } catch (e) {
      debugPrint('[offerings] sync failed: $e');
      throw const PartnerSaveException('Could not update the services you offer. Please try again.');
    }
    return offerings(partnerId);
  }
}
