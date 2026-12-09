import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/screen_header.dart';

/// Shown for /medicines while medicine ordering is switched off
/// (see `AppFeatures.medicines`) — same message as the website.
class MedicinesComingSoonScreen extends StatelessWidget {
  const MedicinesComingSoonScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            ScreenHeader(
              title: 'Medicines',
              onBack: () => context.canPop() ? context.pop() : context.go('/'),
            ),
            const EmptyState(
              icon: Icons.medication_outlined,
              title: 'Coming soon',
              message: 'Medicine ordering is on its way. Meanwhile, book a nurse, doctor or physiotherapist at home.',
            ),
          ],
        ),
      ),
    );
  }
}
