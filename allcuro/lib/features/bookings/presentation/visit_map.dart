import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geocoding/geocoding.dart' as geo;
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/theme/app_theme.dart';
import '../data/models/order.dart';
import 'orders_providers.dart';

/// Where the visit is: the coordinates saved with the order, else the
/// address geocoded on the phone. Null when neither works.
final visitPlaceProvider = FutureProvider.autoDispose.family<LatLng?, String>((ref, orderId) async {
  final order = ref.watch(orderProvider(orderId).select((o) => o.valueOrNull));
  if (order == null) return null;
  if (order.lat != null && order.lng != null) return LatLng(order.lat!, order.lng!);
  final address = order.fullAddress;
  if (kIsWeb || address.trim().length < 5) return null;
  try {
    final hits = await geo.Geocoding().locationFromAddress(address);
    if (hits.isEmpty) return null;
    return LatLng(hits.first.latitude, hits.first.longitude);
  } catch (_) {
    return null;
  }
});

/// "2.4 km away" / "350 m away".
String distanceLabel(LatLng a, LatLng b) {
  final metres = Geolocator.distanceBetween(a.latitude, a.longitude, b.latitude, b.longitude);
  if (metres < 1000) return '${(metres / 10).round() * 10} m away';
  return '${(metres / 1000).toStringAsFixed(metres < 10000 ? 1 : 0)} km away';
}

/// Live Google map of the partner travelling to the patient: patient marker,
/// partner marker (from `partner_locations`, updated in realtime) and a line
/// between them, with the straight-line distance.
class VisitMap extends ConsumerStatefulWidget {
  final Order order;
  final String partnerName;
  final double height;

  const VisitMap({super.key, required this.order, required this.partnerName, this.height = 260});

  @override
  ConsumerState<VisitMap> createState() => _VisitMapState();
}

class _VisitMapState extends ConsumerState<VisitMap> {
  GoogleMapController? _controller;
  LatLng? _lastFitPartner;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  /// Keeps both markers in view; only re-fits after the partner moved a bit
  /// so the customer can still pan around.
  void _fit(LatLng? home, LatLng? partner) {
    final c = _controller;
    if (c == null) return;
    if (home != null && partner != null) {
      if (_lastFitPartner != null &&
          Geolocator.distanceBetween(_lastFitPartner!.latitude, _lastFitPartner!.longitude, partner.latitude, partner.longitude) < 150) {
        return;
      }
      _lastFitPartner = partner;
      final bounds = LatLngBounds(
        southwest: LatLng(math.min(home.latitude, partner.latitude), math.min(home.longitude, partner.longitude)),
        northeast: LatLng(math.max(home.latitude, partner.latitude), math.max(home.longitude, partner.longitude)),
      );
      unawaited(c.animateCamera(CameraUpdate.newLatLngBounds(bounds, 56)).catchError((_) {}));
    } else if (home ?? partner case final only?) {
      unawaited(c.animateCamera(CameraUpdate.newLatLngZoom(only, 15)).catchError((_) {}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = ref.watch(visitPlaceProvider(widget.order.id)).valueOrNull;
    final fix = ref.watch(partnerLocationProvider(widget.order.id)).valueOrNull;
    final partner = fix == null ? null : LatLng(fix.lat, fix.lng);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fit(home, partner);
    });

    final markers = <Marker>{
      if (home != null)
        Marker(
          markerId: const MarkerId('patient'),
          position: home,
          infoWindow: const InfoWindow(title: 'Visit address'),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
        ),
      if (partner != null)
        Marker(
          markerId: const MarkerId('partner'),
          position: partner,
          rotation: fix?.heading ?? 0,
          flat: fix?.heading != null,
          infoWindow: InfoWindow(title: widget.partnerName),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        ),
    };
    final polylines = <Polyline>{
      if (home != null && partner != null)
        Polyline(
          polylineId: const PolylineId('route'),
          points: [partner, home],
          color: AppColors.primary,
          width: 4,
          patterns: [PatternItem.dash(18), PatternItem.gap(10)],
        ),
    };
    final start = partner ?? home;

    final status = partner == null
        ? '${widget.partnerName} will appear on the map once they start sharing their location.'
        : home == null
            ? '${widget.partnerName} is on the map'
            : '${widget.partnerName} is ${distanceLabel(partner, home)}';
    final updated = fix?.updatedAt;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        border: Border.all(color: AppColors.border),
        color: AppColors.card,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: widget.height,
            child: start == null
                ? const ColoredBox(
                    color: AppColors.secondary,
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Text(
                          'Locating the visit address…',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: AppColors.mutedForeground),
                        ),
                      ),
                    ),
                  )
                : GoogleMap(
                    initialCameraPosition: CameraPosition(target: start, zoom: 14),
                    markers: markers,
                    polylines: polylines,
                    myLocationButtonEnabled: false,
                    mapToolbarEnabled: false,
                    zoomControlsEnabled: false,
                    compassEnabled: false,
                    onMapCreated: (c) {
                      _controller = c;
                      _lastFitPartner = null;
                      _fit(home, partner);
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Row(
              children: [
                Icon(
                  partner == null ? Icons.location_searching_rounded : Icons.navigation_rounded,
                  size: 18,
                  color: AppColors.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    status,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                ),
                if (updated != null) ...[
                  const SizedBox(width: 8),
                  _Ago(updated),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "12 s ago", refreshed every few seconds.
class _Ago extends StatefulWidget {
  final DateTime at;

  const _Ago(this.at);

  @override
  State<_Ago> createState() => _AgoState();
}

class _AgoState extends State<_Ago> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = DateTime.now().difference(widget.at).inSeconds.clamp(0, 1 << 30);
    final text = s < 60 ? '${s}s ago' : s < 3600 ? '${s ~/ 60} min ago' : 'a while ago';
    return Text(text, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground));
  }
}
