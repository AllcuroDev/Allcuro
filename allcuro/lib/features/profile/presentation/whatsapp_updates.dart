import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/surface.dart';
import '../../auth/data/auth_service.dart';
import '../../auth/presentation/auth_view_model.dart';

// "Get updates on WhatsApp": the person's own choice (profiles.whatsapp_opt_in),
// like the website's WhatsappUpdates.tsx. Nothing goes out without it.

Future<void> _save(BuildContext context, WidgetRef ref, bool on) async {
  final messenger = ScaffoldMessenger.of(context);
  String text;
  try {
    await ref.read(authViewModelProvider.notifier).setWhatsappUpdates(on);
    text = on ? 'WhatsApp updates are on' : 'WhatsApp updates are off';
  } on AuthException catch (e) {
    text = e.message;
  }
  messenger.showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

/// Unticked-by-default consent line for first-time setup.
class WhatsappConsent extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color color;

  /// On the dark green setup screen the tick needs a dark mark.
  final Color? checkColor;

  const WhatsappConsent({super.key, required this.value, required this.onChanged, this.color = AppColors.ink, this.checkColor});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Row(
          children: [
            Checkbox(
              value: value,
              onChanged: onChanged == null ? null : (v) => onChanged!(v ?? false),
              activeColor: checkColor == null ? AppColors.primary : color,
              checkColor: checkColor,
              side: BorderSide(color: color.withValues(alpha: 0.7), width: 1.5),
            ),
            Expanded(
              child: Text(
                'Send me ALLCURO updates on WhatsApp. I can stop them any time.',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
              ),
            ),
          ],
        ),
      );
}

/// Switch in the profile's "Account & Preferences".
class WhatsappTile extends ConsumerWidget {
  const WhatsappTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(authViewModelProvider).userProfile['whatsapp'] == 'on';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Surface(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(AppRadius.md)),
              child: const Icon(Icons.chat_outlined, size: 18, color: AppColors.primary),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Get updates on WhatsApp',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.ink),
              ),
            ),
            Switch.adaptive(
              value: on,
              activeTrackColor: AppColors.primary,
              onChanged: (v) => _save(context, ref, v),
            ),
          ],
        ),
      ),
    );
  }
}

/// One-time ask on My Bookings, until they answer.
class WhatsappPrompt extends ConsumerStatefulWidget {
  const WhatsappPrompt({super.key});

  @override
  ConsumerState<WhatsappPrompt> createState() => _WhatsappPromptState();
}

class _WhatsappPromptState extends ConsumerState<WhatsappPrompt> {
  static const _dismissedKey = 'whatsapp_prompt.dismissed';
  bool _hidden = true;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _hidden = p.getBool(_dismissedKey) ?? false);
    });
  }

  Future<void> _dismiss() async {
    setState(() => _hidden = true);
    await (await SharedPreferences.getInstance()).setBool(_dismissedKey, true);
  }

  @override
  Widget build(BuildContext context) {
    // Only once the profile is known and says "off".
    if (_hidden || ref.watch(authViewModelProvider).userProfile['whatsapp'] != 'off') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
      child: Surface(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Get booking updates on WhatsApp?',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: AppColors.ink),
            ),
            const SizedBox(height: 4),
            const Text(
              'Sent to your login number. You can turn it off any time in your profile.',
              style: TextStyle(fontSize: 12.5, color: AppColors.mutedForeground),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  onPressed: () => _save(context, ref, true),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
                  child: const Text('Turn on'),
                ),
                TextButton(onPressed: _dismiss, child: const Text('Not now')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
