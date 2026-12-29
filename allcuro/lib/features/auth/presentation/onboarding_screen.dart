import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../location/presentation/location_view_model.dart';
import '../data/auth_service.dart';
import '../../profile/presentation/whatsapp_updates.dart';
import 'auth_view_model.dart';
import 'onboarding_view_model.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  final VoidCallback onCompleted;

  const OnboardingScreen({super.key, required this.onCompleted});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  // Start empty, or from the existing `profiles` row (cached by AuthService).
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _emergencyController = TextEditingController();
  bool _whatsapp = false;
  /// '' until detected from the phone's location or chosen.
  String _selectedCity = '';
  bool _detecting = false;
  static const _other = '__other__';

  List<String> get _cities => [
        if (_selectedCity.isNotEmpty && !onboardingCities.contains(_selectedCity)) _selectedCity,
        ...onboardingCities,
      ];

  /// City / area from the phone's location when permission is (or gets)
  /// granted; otherwise the customer picks or types it.
  Future<void> _detectCity() async {
    setState(() => _detecting = true);
    final location = ref.read(locationViewModelProvider.notifier);
    var gps = ref.read(locationViewModelProvider).savedAddresses.where((a) => a.id == 'gps').firstOrNull;
    if (gps == null || gps.city.isEmpty) {
      try {
        await location.useCurrentGpsLocation(requestPermission: true, onlyIfUnset: true);
      } catch (_) {}
      gps = ref.read(locationViewModelProvider).savedAddresses.where((a) => a.id == 'gps').firstOrNull;
    }
    if (!mounted) return;
    setState(() {
      _detecting = false;
      final city = gps?.city.trim() ?? '';
      if (city.isEmpty || _selectedCity.isNotEmpty) return;
      final area = gps!.locality.split(',').first.trim();
      final looksLikeCoords = RegExp(r'^-?\d').hasMatch(area);
      _selectedCity = area.isEmpty || looksLikeCoords || area.toLowerCase() == city.toLowerCase() ? city : '$area, $city';
    });
  }

  Future<void> _typeCity() async {
    final controller = TextEditingController();
    final typed = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Your city / area'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'e.g. Kothrud, Pune'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Use this')),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || typed == null || typed.trim().isEmpty) return;
    setState(() => _selectedCity = typed.trim());
  }

  Future<void> _signOut() async {
    await ref.read(authViewModelProvider.notifier).logout();
    if (mounted) context.go('/welcome');
  }

  @override
  void initState() {
    super.initState();
    final profile = ref.read(authViewModelProvider).userProfile;
    _nameController.text = profile['name'] ?? '';
    _emailController.text = profile['email'] ?? '';
    _emergencyController.text = profile['emergencyContact'] ?? '';
    _whatsapp = profile['whatsapp'] == 'on';
    final city = profile['city'] ?? '';
    if (city.isNotEmpty) {
      _selectedCity = city;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _detectCity();
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _emergencyController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(onboardingViewModelProvider);
    final notifier = ref.read(onboardingViewModelProvider.notifier);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: const BoxDecoration(gradient: AppColors.gradientPrimary),
        child: SafeArea(
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.primaryForeground.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                        border: Border.all(
                          color: AppColors.primaryForeground.withValues(alpha: 0.2),
                        ),
                      ),
                      child: const Icon(
                        Icons.person_add_alt_1_rounded,
                        size: 22,
                        color: AppColors.primaryForeground,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ALLCURO PROFILE',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 2,
                              color: AppColors.primarySoft,
                            ),
                          ),
                          Text(
                            'Complete Your Setup',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primaryForeground,
                            ),
                          ),
                        ],
                      ),
                    ),
                    TextButton.icon(
                      onPressed: state.isSubmitting ? null : _signOut,
                      style: TextButton.styleFrom(foregroundColor: AppColors.primaryForeground),
                      icon: const Icon(Icons.logout_rounded, size: 18),
                      label: const Text('Sign out', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // KYC info card (Translucent with white text)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.primaryForeground.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.xl),
                    border: Border.all(
                      color: AppColors.primaryForeground.withValues(alpha: 0.22),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: const Icon(
                          Icons.shield_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Light-Touch Care KYC',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: AppColors.primaryForeground,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'One-time details to unlock verified home nursing visits, care centre tours, and emergency dispatch.',
                              style: TextStyle(
                                fontSize: 12,
                                height: 1.35,
                                color: AppColors.primaryForeground.withValues(alpha: 0.8),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Full Name
                const _FieldLabel('Full Name'),
                const SizedBox(height: 8),
                TextField(
                  controller: _nameController,
                  decoration: _inputDecoration(
                    hintText: 'Your full name',
                    prefixIcon: Icons.person_outline_rounded,
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: AppColors.primaryForeground,
                  ),
                ),
                const SizedBox(height: 18),

                // Email
                const _FieldLabel('Email Address (Optional)'),
                const SizedBox(height: 8),
                TextField(
                  controller: _emailController,
                  keyboardType: TextInputType.emailAddress,
                  decoration: _inputDecoration(
                    hintText: 'e.g. name@domain.com',
                    prefixIcon: Icons.email_outlined,
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: AppColors.primaryForeground,
                  ),
                ),
                const SizedBox(height: 18),

                // City / Area Dropdown
                const _FieldLabel('Primary Care Location (City / Area)'),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.primaryForeground.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    border: Border.all(
                      color: AppColors.primaryForeground.withValues(alpha: 0.25),
                    ),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<String>(
                      value: _selectedCity.isEmpty ? null : _selectedCity,
                      hint: Text(
                        _detecting ? 'Finding your location…' : 'Choose your city / area',
                        style: TextStyle(color: AppColors.primaryForeground.withValues(alpha: 0.7)),
                      ),
                      isExpanded: true,
                      dropdownColor: const Color(0xFF1B432C),
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: AppColors.primaryForeground,
                      ),
                      items: _cities.map((city) {
                        return DropdownMenuItem(
                          value: city,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.location_on_rounded,
                                size: 18,
                                color: AppColors.primarySoft,
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  city,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                    color: AppColors.primaryForeground,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList()
                        ..add(
                          const DropdownMenuItem(
                            value: _other,
                            child: Text(
                              'Other city — type it',
                              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: AppColors.primarySoft),
                            ),
                          ),
                        ),
                      onChanged: (val) {
                        if (val == _other) {
                          _typeCity();
                        } else if (val != null) {
                          setState(() => _selectedCity = val);
                        }
                      },
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _detecting ? null : _detectCity,
                    style: TextButton.styleFrom(foregroundColor: AppColors.primarySoft),
                    icon: const Icon(Icons.my_location_rounded, size: 16),
                    label: Text(_detecting ? 'Finding your location…' : 'Use my current location'),
                  ),
                ),
                const SizedBox(height: 8),

                // Emergency Contact
                const _FieldLabel('Emergency Family Contact (For Safety & SOS)'),
                const SizedBox(height: 8),
                TextField(
                  controller: _emergencyController,
                  decoration: _inputDecoration(
                    hintText: '+91 Phone number & relation',
                    prefixIcon: Icons.emergency_outlined,
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    color: AppColors.primaryForeground,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Used for 24/7 in-app SOS safety alerts during home visits.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppColors.primaryForeground.withValues(alpha: 0.65),
                  ),
                ),

                const SizedBox(height: 12),
                WhatsappConsent(
                  value: _whatsapp,
                  onChanged: (v) => setState(() => _whatsapp = v),
                  color: AppColors.primaryForeground,
                  checkColor: AppColors.primary,
                ),

                if (state.error != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.destructive.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: const Color(0xFFFFB4B0)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, size: 16, color: Color(0xFFFFB4B0)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            state.error!,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFFFFB4B0),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 36),

                // Action Button
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: state.isSubmitting
                        ? null
                        : () async {
                            final ok = await notifier.completeOnboarding(
                              name: _nameController.text,
                              email: _emailController.text,
                              city: _selectedCity,
                              emergencyContact: _emergencyController.text,
                              whatsappOptIn: _whatsapp,
                            );
                            if (ok && mounted) {
                              widget.onCompleted();
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.accent,
                      foregroundColor: AppColors.accentForeground,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                      ),
                      elevation: 0,
                    ),
                    child: state.isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.primaryForeground,
                            ),
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'Start Exploring Care',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                              SizedBox(width: 8),
                              Icon(Icons.arrow_forward_rounded, size: 20),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration({
    required String hintText,
    required IconData prefixIcon,
  }) {
    return InputDecoration(
      filled: true,
      fillColor: AppColors.primaryForeground.withValues(alpha: 0.12),
      hintText: hintText,
      hintStyle: TextStyle(
        fontSize: 14,
        color: AppColors.primaryForeground.withValues(alpha: 0.5),
      ),
      prefixIcon: Icon(
        prefixIcon,
        color: AppColors.primaryForeground.withValues(alpha: 0.75),
        size: 20,
      ),
      contentPadding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        borderSide: BorderSide(
          color: AppColors.primaryForeground.withValues(alpha: 0.25),
        ),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        borderSide: BorderSide(
          color: AppColors.primaryForeground.withValues(alpha: 0.25),
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        borderSide: const BorderSide(
          color: AppColors.primarySoft,
          width: 1.5,
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  final String label;

  const _FieldLabel(this.label);

  @override
  Widget build(BuildContext context) {
    return Text(
      label,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
        color: AppColors.primaryForeground.withValues(alpha: 0.85),
      ),
    );
  }
}
