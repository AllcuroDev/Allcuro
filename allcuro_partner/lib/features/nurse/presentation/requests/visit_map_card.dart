import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/app_config.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/surface.dart';
import '../../data/models/nurse_visit_model.dart';

/// Google Maps directions to the visit (app if installed, else the web).
Uri directionsUri(NurseVisit visit) {
  final destination = visit.hasCoordinates ? '${visit.lat},${visit.lng}' : visit.fullAddress;
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': destination,
    'travelmode': 'driving',
  });
}

Future<void> openDirections(BuildContext context, NurseVisit visit) async {
  final ok = await launchUrl(directionsUri(visit), mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Could not open Google Maps.')));
  }
}

Future<void> callNumber(BuildContext context, String phone) async {
  final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
  if (digits.isEmpty) return;
  final ok = await launchUrl(Uri(scheme: 'tel', path: digits));
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not start a call to $phone.')));
  }
}

/// The patient's address on a map with the partner's own position, plus a
/// "Navigate" button. Without a Maps SDK key (demo builds) the map is left out.
class VisitMapCard extends StatefulWidget {
  final NurseVisit visit;

  /// The partner's latest GPS fix, when location sharing is on.
  final LatLng? partnerPosition;

  const VisitMapCard({super.key, required this.visit, this.partnerPosition});

  @override
  State<VisitMapCard> createState() => _VisitMapCardState();
}

class _VisitMapCardState extends State<VisitMapCard> {
  LatLng? _destination;
  bool _geocodeFailed = false;
  GoogleMapController? _controller;
  bool _fitted = false;

  @override
  void initState() {
    super.initState();
    _resolveDestination();
  }

  @override
  void didUpdateWidget(VisitMapCard old) {
    super.didUpdateWidget(old);
    if (old.visit.id != widget.visit.id) {
      _destination = null;
      _fitted = false;
      _resolveDestination();
    }
    if (old.partnerPosition == null && widget.partnerPosition != null) _fit();
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _resolveDestination() async {
    final v = widget.visit;
    if (v.hasCoordinates) {
      _destination = LatLng(v.lat!, v.lng!);
      return;
    }
    // No pin from the customer — geocode the typed address (only needed for the map).
    if (!AppConfig.mapsConfigured || v.fullAddress.isEmpty) return;
    try {
      final found = await Geocoding().locationFromAddress(v.fullAddress);
      if (!mounted || found.isEmpty) return;
      setState(() => _destination = LatLng(found.first.latitude, found.first.longitude));
      _fit();
    } catch (e) {
      debugPrint('[maps] geocoding failed: $e');
      if (mounted) setState(() => _geocodeFailed = true);
    }
  }

  void _fit() {
    final c = _controller;
    final dest = _destination;
    if (c == null || dest == null) return;
    final me = widget.partnerPosition;
    if (me == null) {
      c.moveCamera(CameraUpdate.newLatLngZoom(dest, 15));
      return;
    }
    if (_fitted) return;
    _fitted = true;
    final bounds = LatLngBounds(
      southwest: LatLng(
        me.latitude < dest.latitude ? me.latitude : dest.latitude,
        me.longitude < dest.longitude ? me.longitude : dest.longitude,
      ),
      northeast: LatLng(
        me.latitude > dest.latitude ? me.latitude : dest.latitude,
        me.longitude > dest.longitude ? me.longitude : dest.longitude,
      ),
    );
    c.animateCamera(CameraUpdate.newLatLngBounds(bounds, 56));
  }

  @override
  Widget build(BuildContext context) {
    final visit = widget.visit;
    final dest = _destination;
    final me = widget.partnerPosition;
    return Surface(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (AppConfig.mapsConfigured && dest != null)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
              child: SizedBox(
                height: 220,
                child: GoogleMap(
                  initialCameraPosition: CameraPosition(target: dest, zoom: 14),
                  onMapCreated: (c) {
                    _controller = c;
                    _fit();
                  },
                  markers: {
                    Marker(
                      markerId: const MarkerId('patient'),
                      position: dest,
                      infoWindow: InfoWindow(title: visit.displayPatientName, snippet: visit.area),
                    ),
                    if (me != null)
                      Marker(
                        markerId: const MarkerId('me'),
                        position: me,
                        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
                        infoWindow: const InfoWindow(title: 'You'),
                      ),
                  },
                  zoomControlsEnabled: false,
                  mapToolbarEnabled: false,
                  myLocationButtonEnabled: false,
                  gestureRecognizers: const {},
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                const Icon(Icons.location_on_outlined, color: AppColors.primary, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        visit.fullAddress.isEmpty ? 'Address not provided' : visit.fullAddress,
                        style: const TextStyle(fontSize: 12.5, color: AppColors.ink, height: 1.3),
                      ),
                      if (!AppConfig.mapsConfigured || _geocodeFailed)
                        const Text(
                          'Map preview unavailable — use Navigate for directions.',
                          style: TextStyle(fontSize: 10.5, color: AppColors.mutedForeground),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  onPressed: visit.fullAddress.isEmpty && !visit.hasCoordinates
                      ? null
                      : () => openDirections(context, visit),
                  icon: const Icon(Icons.navigation_outlined, size: 16),
                  label: const Text('Navigate', style: TextStyle(fontWeight: FontWeight.w800)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
