import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/allcuro_chip.dart';
import '../../../../core/ui/app_shell.dart';
import '../../../../core/ui/partner_avatar.dart';
import '../../../../core/ui/surface.dart';
import '../../../../core/ui/tappable.dart';
import '../../../../core/utils/currency.dart';
import '../../../auth/presentation/auth_view_model.dart';
import '../../../auth/presentation/quick_login_sheet.dart';
import '../../../partners/data/nearby.dart';
import '../../../partners/data/partner_reviews.dart';
import '../../data/models/nurse.dart';
import '../quick_booking/nurse_quick_booking_screen.dart' show bookingPath;
import 'nurse_detail_view_model.dart';

/// Ports `src/routes/nurses.$nurseId.tsx`. Families see only the basics:
/// photo, name, qualification, experience, specialisations, availability and
/// reviews — never contact details, bio or address.
class NurseDetailScreen extends ConsumerWidget {
  final String nurseId;

  const NurseDetailScreen({super.key, required this.nurseId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nurseAsync = ref.watch(nurseDetailViewModelProvider(nurseId));
    final path = '/nurses/$nurseId';

    return nurseAsync.when(
      loading: () => AppShell(
        currentPath: path,
        child: const Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      ),
      error: (error, _) => _NotFound(path: path),
      data: (nurse) => nurse == null
          ? _NotFound(path: path)
          : _NurseDetail(nurse: nurse, path: path),
    );
  }
}

class _NotFound extends StatelessWidget {
  final String path;

  const _NotFound({required this.path});

  @override
  Widget build(BuildContext context) {
    return AppShell(
      currentPath: path,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Nurse unavailable',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => context.go('/nurses'),
              child: const Text('Back to nurses'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NurseDetail extends ConsumerWidget {
  final Nurse nurse;
  final String path;

  const _NurseDetail({required this.nurse, required this.path});

  void _handleBookingGuard(BuildContext context, WidgetRef ref) {
    final authState = ref.read(authViewModelProvider);
    final isAuthenticated =
        authState.status == AuthStatus.onboarded || authState.status == AuthStatus.authenticated;

    void proceed() => context.push(bookingPath(nurse: nurse.id));

    if (isAuthenticated) {
      proceed();
    } else {
      QuickLoginSheet.show(
        context,
        title: 'Quick Login to Book',
        subtitle: 'Enter your phone number to book ${nurse.name}',
        onSuccess: proceed,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppShell(
      currentPath: path,
      bottomBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: AppColors.border)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'FROM',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.2,
                      color: AppColors.mutedForeground,
                    ),
                  ),
                  if (nurse.shifts.isEmpty)
                    const Text(
                      'Rate shared by care desk',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.ink),
                    )
                  else
                  Text.rich(
                    TextSpan(
                      text: inr(nurse.shifts.first.price),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                      children: [
                        TextSpan(
                          text: nurse.shifts.first.unit.isEmpty ? ' / visit' : ' ${nurse.shifts.first.unit}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: AppColors.mutedForeground,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            ElevatedButton(
              onPressed: () => _handleBookingGuard(context, ref),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.primaryForeground,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 16,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                ),
                elevation: 0,
              ),
              child: Text(
                'Book ${nurse.kind == 'doctor' ? 'this doctor' : 'now'}',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Tappable(
                  onTap: () {
                    if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go('/nurses');
                    }
                  },
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      '← Back',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.0,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PartnerAvatar(
                      name: nurse.name,
                      photoUrl: nurse.photo,
                      size: 80,
                      radius: AppRadius.xxl,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nurse.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.ink,
                            ),
                          ),
                          Text(
                            [
                              if (nurse.level.isNotEmpty) nurse.level,
                              if (nurse.experience > 0) '${nurse.experience} yrs experience',
                            ].join(' · '),
                            style: const TextStyle(
                              fontSize: 14,
                              color: AppColors.mutedForeground,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (nurse.reviews == 0)
                  const Text(
                    'New on ALLCURO · no reviews yet',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.mutedForeground),
                  )
                else
                Row(
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      size: 16,
                      color: AppColors.accent,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      nurse.rating.toStringAsFixed(1),
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '(${nurse.reviews} reviews)',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (nurse.isFreelance)
                  _Section(
                    title: 'Availability',
                    child: _Availability(windows: nurse.windows),
                  ),
                if (nurse.tags.isNotEmpty)
                _Section(
                  title: 'Specialisations',
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: nurse.tags.map(AllcuroChip.new).toList(),
                  ),
                ),
                if (nurse.shifts.isNotEmpty)
                _Section(
                  title: 'Rates',
                  child: Surface(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: [
                        for (int i = 0; i < nurse.shifts.length; i++) ...[
                          if (i > 0)
                            const Divider(height: 1, color: AppColors.border),
                          Opacity(
                            opacity: nurse.shifts[i].available ? 1 : 0.5,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              child: Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Row(
                                    children: [
                                      Container(
                                        width: 8,
                                        height: 8,
                                        decoration: BoxDecoration(
                                          color: nurse.shifts[i].available
                                              ? AppColors.success
                                              : AppColors.border,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Flexible(
                                        child: Text(
                                          nurse.shifts[i].unit.isEmpty
                                              ? nurse.shifts[i].label
                                              : '${nurse.shifts[i].label} · ${nurse.shifts[i].unit}',
                                          style: const TextStyle(
                                            fontSize: 14,
                                            color: AppColors.ink,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                  ),
                                  ),
                                  Text(
                                    nurse.shifts[i].available
                                        ? inr(nurse.shifts[i].price)
                                        : 'Unavailable',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                _Section(
                  title: 'Reviews',
                  child: _Reviews(partnerId: nurse.partnerId),
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final Widget child;

  const _Section({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: AppColors.mutedForeground,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _Availability extends StatelessWidget {
  final List<AvailabilityWindow> windows;

  const _Availability({required this.windows});

  @override
  Widget build(BuildContext context) {
    final upcoming = upcomingWindows(windows);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          availabilityLabel(windows),
          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.primary),
        ),
        for (final w in upcoming) ...[
          const SizedBox(height: 6),
          Text(
            '${formatDay(w.start)} · ${formatClock(w.start)} – ${formatClock(w.end)}',
            style: const TextStyle(fontSize: 13, color: AppColors.ink),
          ),
        ],
      ],
    );
  }
}

class _Reviews extends ConsumerWidget {
  final String partnerId;

  const _Reviews({required this.partnerId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviews = ref.watch(partnerReviewsProvider(partnerId)).valueOrNull ?? const <PartnerReview>[];
    if (reviews.isEmpty) {
      return const Text(
        'No reviews yet',
        style: TextStyle(fontSize: 13, color: AppColors.mutedForeground),
      );
    }
    return Column(
      children: [
        for (final r in reviews)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Surface(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      for (var i = 1; i <= 5; i++)
                        Icon(
                          i <= r.rating ? Icons.star_rounded : Icons.star_border_rounded,
                          size: 15,
                          color: AppColors.accent,
                        ),
                      const Spacer(),
                      Text(r.monthLabel, style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground)),
                    ],
                  ),
                  if (r.text.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(r.text, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.ink)),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}
