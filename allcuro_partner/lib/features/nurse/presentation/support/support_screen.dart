import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/screen_header.dart';
import '../../../../core/ui/surface.dart';
import '../../../sos/presentation/sos_sheet.dart';

/// Nurse's support & SOS screen, pushed from the "More tools" grid. The SOS
/// button raises a real alert (`raise_sos`) and offers 112 / the care desk;
/// chat is not wired up yet.
class SupportScreen extends StatelessWidget {
  final VoidCallback onBack;

  const SupportScreen({super.key, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: Column(
          children: [
            ScreenHeader(title: 'Support & SOS', onBack: onBack),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  Material(
                    color: AppColors.destructive,
                    borderRadius: BorderRadius.circular(AppRadius.xxl),
                    child: InkWell(
                      onTap: () => showSosSheet(context),
                      borderRadius: BorderRadius.circular(AppRadius.xxl),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 18, horizontal: 16),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.emergency_outlined,
                              color: AppColors.destructiveForeground,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Emergency SOS — Alert ALLCURO',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppColors.destructiveForeground,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text(
                    'General support',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Surface(
                    padding: const EdgeInsets.all(16),
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Chat coming soon — demo')),
                      );
                    },
                    child: const Row(
                      children: [
                        Icon(Icons.chat_outlined, color: AppColors.primary),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Chat with support',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                            ),
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: AppColors.mutedForeground),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Support hours: Mon–Sat, 8 AM – 10 PM',
                    style: TextStyle(fontSize: 12, color: AppColors.mutedForeground),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
