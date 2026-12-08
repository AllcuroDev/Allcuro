import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;

import '../../../core/app_config.dart';
import '../../../core/theme/app_theme.dart';
import '../../nurse/presentation/requests/visit_map_card.dart' show callNumber;
import '../data/sos_remote.dart';

/// Opens the emergency sheet: raise an SOS to ALLCURO (with the device
/// location when allowed) for [orderId] or without a booking, follow its
/// status live (open → acknowledged → resolved), and call 112 / the care desk.
Future<void> showSosSheet(BuildContext context, {String? orderId}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxl))),
    builder: (_) => SosSheet(orderId: orderId),
  );
}

class SosSheet extends StatefulWidget {
  final String? orderId;

  const SosSheet({super.key, this.orderId});

  @override
  State<SosSheet> createState() => _SosSheetState();
}

class _SosSheetState extends State<SosSheet> {
  SosAlert? _alert;
  RealtimeChannel? _channel;
  bool _loading = SosRemote.isAvailable;
  bool _raising = false;
  String? _error;

  /// "What's happening?" — optional, sent as `raise_sos`'s `p_note`.
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (SosRemote.isAvailable) unawaited(_loadActive());
  }

  @override
  void dispose() {
    final channel = _channel;
    if (channel != null) unawaited(SosRemote.unwatch(channel));
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadActive() async {
    final alert = await SosRemote.latestActive(orderId: widget.orderId);
    if (!mounted) return;
    setState(() => _loading = false);
    if (alert != null) _follow(alert);
  }

  void _follow(SosAlert alert) {
    setState(() => _alert = alert);
    if (_channel != null) return;
    _channel = SosRemote.watch(alert.id, (next) {
      if (mounted) setState(() => _alert = next);
    });
  }

  Future<void> _raise() async {
    if (_raising) return;
    setState(() {
      _raising = true;
      _error = null;
    });
    try {
      final alert = await SosRemote.raise(orderId: widget.orderId, note: _note.text.trim());
      if (!mounted) return;
      _follow(alert);
    } on SosException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _raising = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final alert = _alert;
    final canRaise = SosRemote.isAvailable && !_loading && (alert == null || alert.status == SosStatus.resolved);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(color: AppColors.sosRedSoft, shape: BoxShape.circle),
                  child: const Icon(Icons.warning_amber_rounded, color: AppColors.sosRed, size: 22),
                ),
                const SizedBox(width: 12),
                const Text(
                  'Emergency SOS',
                  style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.sosRed, fontSize: 18),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Text(
              'For a medical or safety emergency, call 112 first. Alert ALLCURO so our emergency desk '
              'can see where you are and call you back.',
              style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.ink),
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Center(child: CircularProgressIndicator(color: AppColors.sosRed)),
              )
            else if (alert != null)
              _StatusCard(alert: alert),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(fontSize: 12.5, color: AppColors.destructive)),
            ],
            if (!SosRemote.isAvailable)
              const Text(
                'Alerts to ALLCURO need a connection (demo build) — use the phone options below.',
                style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
              ),
            if (canRaise) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _note,
                maxLines: 2,
                maxLength: 500,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 14, color: AppColors.ink),
                decoration: InputDecoration(
                  labelText: 'What’s happening? (optional)',
                  hintText: 'e.g. Patient collapsed, need an ambulance',
                  hintStyle: const TextStyle(color: AppColors.mutedForeground, fontSize: 13),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    borderSide: const BorderSide(color: AppColors.sosRed, width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.sosRed,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: _raising ? null : _raise,
                icon: _raising
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.campaign_outlined, size: 18),
                label: Text(_raising ? 'Sending alert…' : 'Alert ALLCURO now'),
              ),
              const SizedBox(height: 4),
              const Text(
                'Your current location is shared with the response team when location access is allowed.',
                style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                if (AppConfig.supportPhone.isNotEmpty) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => callNumber(context, AppConfig.supportPhone),
                      icon: const Icon(Icons.support_agent, size: 16),
                      label: const Text('Care desk'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.sosRed),
                    onPressed: () => callNumber(context, '112'),
                    icon: const Icon(Icons.phone_in_talk, size: 16),
                    label: const Text('Call 112'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  final SosAlert alert;

  const _StatusCard({required this.alert});

  @override
  Widget build(BuildContext context) {
    final (icon, color, bg, title, body) = switch (alert.status) {
      SosStatus.open => (
        Icons.schedule,
        AppColors.sosRed,
        AppColors.sosRedSoft,
        'Alert sent',
        'Waiting for the ALLCURO emergency desk to respond.',
      ),
      SosStatus.acknowledged => (
        Icons.support_agent,
        AppColors.amber,
        AppColors.amberSoft,
        'ALLCURO is on it',
        'Our emergency desk has your alert and is calling you.',
      ),
      SosStatus.resolved => (
        Icons.check_circle_outline,
        AppColors.success,
        AppColors.successSoft,
        'Resolved',
        alert.resolutionNote.isEmpty ? 'Reach the care desk any time if you need more help.' : alert.resolutionNote,
      ),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.md)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: color)),
                const SizedBox(height: 2),
                Text(body, style: const TextStyle(fontSize: 12.5, color: AppColors.ink, height: 1.35)),
                if (alert.status == SosStatus.open && !alert.hasLocation)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      'Sent without your location (permission not granted).',
                      style: TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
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
