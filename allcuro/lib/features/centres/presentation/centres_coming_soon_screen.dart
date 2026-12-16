import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/ui/app_shell.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/screen_header.dart';

/// Shown for /centres, /centres/:id and /centre-booking/:id while care centre
/// booking is switched off (see `AppFeatures.centres`) — same message as the
/// website. Inside the app shell so the Care Centres tab keeps its bottom bar.
class CentresComingSoonScreen extends StatelessWidget {
  const CentresComingSoonScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AppShell(
      currentPath: '/centres',
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          ScreenHeader(
            title: 'Care Centres',
            onBack: () => context.canPop() ? context.pop() : context.go('/'),
          ),
          const EmptyState(
            icon: Icons.apartment_rounded,
            title: 'Coming soon',
            message:
                'Booking ICU step-down, rehab and senior-living centres is on its way. Meanwhile, book a nurse, doctor or physiotherapist at home.',
          ),
        ],
      ),
    );
  }
}
