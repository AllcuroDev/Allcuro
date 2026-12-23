import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/app_shell.dart';
import '../../../core/ui/empty_state.dart';
import '../../../core/ui/partner_avatar.dart';
import '../../../core/ui/surface.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../auth/presentation/quick_login_sheet.dart';
import '../../nurses/data/models/nurse.dart';
import '../../partners/data/nearby.dart';
import '../../partners/data/nearby_partners.dart';
import '../../nurses/presentation/nurse_slot_sheet.dart';
import '../../nurses/presentation/quick_booking/nurse_quick_booking_screen.dart' show bookingPath;
import '../data/master_services_catalog.dart';
import '../data/services_catalog.dart';
import '../data/services_repository.dart';

class ServiceDetailScreen extends ConsumerStatefulWidget {
  final String serviceId;

  const ServiceDetailScreen({super.key, required this.serviceId});

  @override
  ConsumerState<ServiceDetailScreen> createState() => _ServiceDetailScreenState();
}

class _ServiceDetailScreenState extends ConsumerState<ServiceDetailScreen> {
  void _handleBookingGuard(VoidCallback onAuthenticated) {
    final authState = ref.read(authViewModelProvider);
    final isAuthenticated =
        authState.status == AuthStatus.onboarded || authState.status == AuthStatus.authenticated;

    if (isAuthenticated) {
      onAuthenticated();
    } else {
      QuickLoginSheet.show(
        context,
        title: 'Login to Book',
        subtitle: 'Verify your mobile number to proceed with booking',
        onSuccess: onAuthenticated,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(servicesCatalogProvider); // rebuild once live services load
    final found = MasterServicesCatalog.getById(widget.serviceId);
    if (found == null) {
      // Unknown service id: not found, like the website (never a stand-in service).
      return AppShell(
        currentPath: '/services/${widget.serviceId}',
        child: catalog.isLoading
            ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
            : ListView(
                padding: const EdgeInsets.only(top: 40),
                children: [
                  EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Service not found',
                    message: 'This service may have been removed or renamed. Browse our services to find what you need.',
                    action: OutlinedButton(
                      onPressed: () => context.go('/'),
                      child: const Text('Back to home'),
                    ),
                  ),
                ],
              ),
      );
    }
    final masterService = found;
    // Bundled card data only refines which nurses are suggested for this service.
    final degreeFilters = ServicesCatalog.getById(widget.serviceId)?.nurseDegreeFilters ?? const <String>[];

    final serviceName = masterService.name;
    final servicePrice = masterService.price;
    final serviceDesc = masterService.description;
    final serviceDuration = masterService.duration;
    final serviceProfessional = masterService.professional;
    final serviceNotes = masterService.notes;
    // Hospital Companion is non-clinical: a companion is assigned, not a nurse.
    final isCompanion = masterService.mainCategory == 'Hospital Companion';

    final List<String> proceduresList = masterService.includes
        .split(';')
        .map((e) => e.trim().replaceAll(RegExp(r'\.$'), ''))
        .where((e) => e.isNotEmpty)
        .toList();

    return AppShell(
      currentPath: '/services/${widget.serviceId}',
      bottomBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.card,
          border: const Border(top: BorderSide(color: AppColors.border)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      servicePrice,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        color: AppColors.ink,
                      ),
                    ),
                    Text(
                      serviceDuration,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.mutedForeground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: () {
                  _handleBookingGuard(() {
                    context.push(bookingPath(service: widget.serviceId));
                  });
                },
                icon: const Icon(Icons.bolt_rounded, size: 18),
                label: const Text(
                  'Book Service',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                  elevation: 0,
                ),
              ),
            ],
          ),
        ),
      ),
      child: Builder(
        builder: (context) {
          // Only professionals in the customer's city who can take visits.
          final nearby = ref.watch(nearbyNursesProvider);
          final city = ref.watch(customerCityProvider);
          final all = nearby.valueOrNull ?? const <Nurse>[];
          final filtered = all.where((n) {
            if (degreeFilters.isEmpty) return true;
            return degreeFilters.any((f) =>
                n.level.toLowerCase().contains(f.toLowerCase()) ||
                n.tags.any((t) => t.toLowerCase().contains(f.toLowerCase())));
          }).toList();
          // Partners who list this exact service among their rates come first.
          final offering = all.where((n) => n.shifts.any((s) => s.serviceId == widget.serviceId)).toList();
          final nurses = offering.isNotEmpty ? offering : (filtered.isNotEmpty ? filtered : all);

          return ListView(
            padding: const EdgeInsets.only(bottom: 24),
            physics: const BouncingScrollPhysics(),
            children: [
              // ---------------------------------------------------------------
              // 1. HEADER: BACK + TITLE + DESCRIPTION + WHAT'S INCLUDED
              // ---------------------------------------------------------------
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                decoration: const BoxDecoration(
                  color: AppColors.secondary,
                  border: Border(bottom: BorderSide(color: AppColors.border)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        InkWell(
                          onTap: () {
                            if (context.canPop()) {
                              context.pop();
                            } else {
                              context.go('/');
                            }
                          },
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          child: Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: AppColors.card,
                              shape: BoxShape.circle,
                              border: Border.all(color: AppColors.border),
                            ),
                            child: const Icon(Icons.arrow_back_rounded, size: 18, color: AppColors.ink),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                serviceName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.ink,
                                ),
                              ),
                              Text(
                                '$serviceDuration · $serviceProfessional',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.mutedForeground,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(AppRadius.pill),
                          ),
                          child: Text(
                            servicePrice,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      serviceDesc,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.45,
                        color: AppColors.mutedForeground,
                      ),
                    ),
                    const SizedBox(height: 14),
                    _IncludedCard(items: proceduresList, note: serviceNotes),
                  ],
                ),
              ),

              // Sub-services: the customer picks one, then books it.
              if (masterService.subServices.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Choose a speciality',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink),
                      ),
                      const SizedBox(height: 8),
                      for (final x in masterService.subServices)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Material(
                            color: AppColors.card,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.lg),
                              side: const BorderSide(color: AppColors.border),
                            ),
                            child: ListTile(
                              key: ValueKey('sub-${x.id}'),
                              title: Text(x.name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                              subtitle: x.detail.isEmpty ? null : Text(x.detail, style: const TextStyle(fontSize: 11.5)),
                              trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.primary),
                              onTap: () => _handleBookingGuard(
                                () => context.push(bookingPath(service: widget.serviceId, sub: x.id)),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

              // ---------------------------------------------------------------
              // 2. NURSES LIST
              // ---------------------------------------------------------------
              if (isCompanion)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE3F5F2),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.verified_user_outlined, color: Color(0xFF0F766E), size: 22),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'A verified, background-checked ALLCURO companion is assigned to you. '
                            'This is non-clinical support — the hospital\'s doctors and nurses provide all medical care.',
                            style: TextStyle(fontSize: 12.5, height: 1.4, color: Color(0xFF134E4A)),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else if (!nearby.hasValue)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Center(child: CircularProgressIndicator(color: AppColors.primary)),
                )
              else if (nurses.isEmpty)
                EmptyState(
                  icon: Icons.medical_services_outlined,
                  title: noneNearbyTitle(city),
                  message: 'You can still book this service — our care desk will assign '
                      'a verified ALLCURO nurse and call you to confirm.',
                )
              else
                for (final nurse in nurses)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    child: _NurseCard(
                      nurse: nurse,
                      onView: () => context.push('/nurses/${nurse.id}'),
                      onBookOrSlot: () => _showSlotBookingSheet(context, nurse, serviceName),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }

  void _showSlotBookingSheet(BuildContext context, Nurse nurse, String serviceName) {
    // Pick one of the partner's own rates + an arrival time (web NurseCard → SlotSheet).
    if (nurse.shifts.isEmpty) {
      _handleBookingGuard(() => context.push(bookingPath(service: widget.serviceId, nurse: nurse.id)));
      return;
    }
    NurseSlotSheet.show(
      context,
      nurse,
      serviceId: widget.serviceId,
      onBook: (path) => _handleBookingGuard(() => context.push(path)),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// WHAT'S INCLUDED (always visible, plain checklist)
// ─────────────────────────────────────────────────────────────────────────────
class _IncludedCard extends StatelessWidget {
  final List<String> items;
  final String? note;

  const _IncludedCard({required this.items, this.note});

  @override
  Widget build(BuildContext context) {
    final hasNote = note != null && note!.isNotEmpty && note != '—';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "What's included",
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: AppColors.ink),
        ),
        const SizedBox(height: 6),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.check_rounded, size: 15, color: AppColors.primary),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.isEmpty ? item : item[0].toUpperCase() + item.substring(1),
                    style: const TextStyle(fontSize: 12.5, height: 1.35, color: AppColors.ink),
                  ),
                ),
              ],
            ),
          ),
        if (hasNote) ...[
          const SizedBox(height: 6),
          Text(
            note!,
            style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
          ),
        ],
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// NURSE CARD (No fixed price; displays availability & slot selector)
// ─────────────────────────────────────────────────────────────────────────────
class _NurseCard extends StatelessWidget {
  final Nurse nurse;
  final VoidCallback onView;
  final VoidCallback onBookOrSlot;

  const _NurseCard({
    required this.nurse,
    required this.onView,
    required this.onBookOrSlot,
  });

  @override
  Widget build(BuildContext context) {
    return Surface(
      onTap: onBookOrSlot,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar initials
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  PartnerAvatar.initialsOf(nurse.name),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  nurse.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14.5,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(Icons.verified, color: AppColors.success, size: 14),
                            ],
                          ),
                        ),
                        if (nurse.reviews > 0)
                        Row(
                          children: [
                            const Icon(Icons.star_rounded, color: Color(0xFFF59E0B), size: 14),
                            const SizedBox(width: 2),
                            Text(
                              nurse.rating.toStringAsFixed(1),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                color: AppColors.ink,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (nurse.level.isNotEmpty) nurse.level,
                        if (nurse.experience > 0) '${nurse.experience} yrs exp',
                        if (nurse.city.isNotEmpty) nurse.city,
                      ].join(' · '),
                      style: const TextStyle(fontSize: 11.5, color: AppColors.mutedForeground),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Availability badge and action buttons (No individual fixed price shown!)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: nurse.available ? AppColors.success : AppColors.mutedForeground,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        nurse.available ? 'Available' : 'Currently unavailable',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: nurse.available ? AppColors.success : AppColors.mutedForeground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Row(
                children: [
                  OutlinedButton(
                    onPressed: onView,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.border),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: Size.zero,
                    ),
                    child: const Text('Profile',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: onBookOrSlot,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      elevation: 0,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: Size.zero,
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Book Slot',
                            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800)),
                        SizedBox(width: 4),
                        Icon(Icons.arrow_forward_rounded, size: 12),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}


