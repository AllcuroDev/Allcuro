import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../data/auth_repository.dart';
import '../data/auth_service.dart';
import '../../profile/presentation/whatsapp_updates.dart';
import 'auth_view_model.dart';

const _resendCooldownSeconds = 30;

enum _Step { phone, otp, profile }

/// In-flow Quick Login Bottom Sheet:
/// Real Supabase phone OTP (same as the full /auth/phone screen) without
/// navigating away from the current booking. Mirrors the website's
/// `LoginForm.tsx`: phone → OTP → profile details only when the account has
/// not finished setup yet.
class QuickLoginSheet extends ConsumerStatefulWidget {
  final String title;
  final String subtitle;
  final VoidCallback? onSuccess;

  const QuickLoginSheet({
    super.key,
    this.title = 'Quick Login to Continue',
    this.subtitle = 'Enter your mobile number to confirm your booking with verified providers',
    this.onSuccess,
  });

  static Future<bool> show(
    BuildContext context, {
    String title = 'Quick Login to Continue',
    String subtitle = 'Enter your mobile number to confirm your booking with verified providers',
    VoidCallback? onSuccess,
  }) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => QuickLoginSheet(
        title: title,
        subtitle: subtitle,
        onSuccess: onSuccess,
      ),
    );
    return result ?? false;
  }

  @override
  ConsumerState<QuickLoginSheet> createState() => _QuickLoginSheetState();
}

class _QuickLoginSheetState extends ConsumerState<QuickLoginSheet> {
  late _Step _step;
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _emergencyController = TextEditingController();
  String _city = onboardingCities.first;
  bool _whatsapp = false;
  String _phone = '';
  bool _isLoading = false;
  String? _errorMessage;
  Timer? _resendTimer;
  int _resendSecondsLeft = 0;

  @override
  void initState() {
    super.initState();
    // Signed in earlier but never finished setup: go straight to the profile step.
    final auth = ref.read(authViewModelProvider);
    if (auth.status == AuthStatus.authenticated) {
      _step = _Step.profile;
      _prefillProfile(auth.userProfile);
    } else {
      _step = _Step.phone;
    }
  }

  @override
  void dispose() {
    _resendTimer?.cancel();
    _phoneController.dispose();
    _otpController.dispose();
    _nameController.dispose();
    _emailController.dispose();
    _emergencyController.dispose();
    super.dispose();
  }

  void _prefillProfile(Map<String, String> profile) {
    _nameController.text = profile['name'] ?? '';
    _emailController.text = profile['email'] ?? '';
    _emergencyController.text = profile['emergencyContact'] ?? '';
    final city = profile['city'] ?? '';
    if (city.isNotEmpty) _city = city;
    _whatsapp = profile['whatsapp'] == 'on';
  }

  void _startResendCooldown() {
    _resendTimer?.cancel();
    setState(() => _resendSecondsLeft = _resendCooldownSeconds);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      if (_resendSecondsLeft <= 1) {
        timer.cancel();
        setState(() => _resendSecondsLeft = 0);
      } else {
        setState(() => _resendSecondsLeft -= 1);
      }
    });
  }

  Future<void> _sendOtp({bool resend = false}) async {
    final phone = _phoneController.text.replaceAll(RegExp(r'\D'), '');
    if (phone.length != 10) {
      setState(() => _errorMessage = 'Enter a valid 10-digit mobile number.');
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authRepositoryProvider).sendOtp(phone);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _phone = phone;
        _step = _Step.otp;
        if (!resend) _otpController.clear();
      });
      _startResendCooldown();
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = resend ? 'Could not resend code. Try again later.' : 'Something went wrong. Please try again.';
      });
    }
  }

  Future<void> _verifyOtp() async {
    final otp = _otpController.text.trim();
    if (otp.length != 6) {
      setState(() => _errorMessage = 'Enter the 6-digit code we sent you.');
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authRepositoryProvider).verifyOtp(phone: _phone, otp: otp);
      final auth = ref.read(authViewModelProvider.notifier);
      await auth.onOtpVerified();
      if (!mounted) return;
      final state = ref.read(authViewModelProvider);
      if (state.status == AuthStatus.onboarded) {
        _finish();
      } else {
        // New / incomplete account: one-time profile details.
        _resendTimer?.cancel();
        setState(() {
          _isLoading = false;
          _step = _Step.profile;
          _prefillProfile(state.userProfile);
        });
      }
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Verification failed. Please try again.';
      });
    }
  }

  Future<void> _saveProfile() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorMessage = 'Please enter your full name.');
      return;
    }
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      await ref.read(authViewModelProvider.notifier).onOnboardingCompleted(
            name: name,
            email: _emailController.text.trim(),
            city: _city,
            emergencyContact: _emergencyController.text.trim(),
            whatsappOptIn: _whatsapp,
          );
      if (!mounted) return;
      _finish();
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Could not complete profile setup. Please try again.';
      });
    }
  }

  void _finish() {
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop(true);
    widget.onSuccess?.call();
    messenger.showSnackBar(
      const SnackBar(
        content: Text('✓ Successfully logged in! You can now proceed.'),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  String get _headerSubtitle {
    switch (_step) {
      case _Step.phone:
        return widget.subtitle;
      case _Step.otp:
        return 'Enter the 6-digit code sent to +91 $_phone';
      case _Step.profile:
        return 'One-time details to unlock verified home visits, care centre stays and emergency dispatch.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
      ),
      padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + bottomInset),
      // Scrolls when the keyboard + large font scale exceed the sheet height.
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Drag Handle
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Header Row with Icon
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Icon(
                    _step == _Step.profile ? Icons.person_add_alt_1_rounded : Icons.lock_clock_rounded,
                    color: AppColors.primary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _step == _Step.profile ? 'Complete Your Setup' : widget.title,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _headerSubtitle,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.mutedForeground,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            if (_errorMessage != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline_rounded, size: 16, color: Color(0xFFDC2626)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(fontSize: 12, color: Color(0xFFDC2626), fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            if (_step == _Step.phone) ..._phoneStep(),
            if (_step == _Step.otp) ..._otpStep(),
            if (_step == _Step.profile) ..._profileStep(),

            const SizedBox(height: 12),
            Center(
              child: Text(
                '🔒 We only use your number for booking updates and OTPs.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.mutedForeground.withValues(alpha: 0.8),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _phoneStep() => [
        const _Label('Mobile Number'),
        const SizedBox(height: 6),
        Container(
          decoration: _boxDecoration,
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                decoration: const BoxDecoration(
                  border: Border(right: BorderSide(color: AppColors.border)),
                ),
                child: const Text(
                  '🇮🇳 +91',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: AppColors.ink),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  autofocus: true,
                  maxLength: 10,
                  autofillHints: const [AutofillHints.telephoneNumberNational],
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    hintText: 'Enter 10 digit number',
                    hintStyle: TextStyle(fontSize: 14, color: AppColors.mutedForeground),
                    border: InputBorder.none,
                    counterText: '',
                  ),
                  onSubmitted: (_) => _sendOtp(),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _PrimaryButton(label: 'Send OTP Verification', loading: _isLoading, onPressed: _sendOtp),
      ];

  List<Widget> _otpStep() {
    final canResend = _resendSecondsLeft == 0 && !_isLoading;
    return [
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const _Label('6-Digit OTP Code'),
          InkWell(
            onTap: _isLoading
                ? null
                : () {
                    _resendTimer?.cancel();
                    setState(() {
                      _step = _Step.phone;
                      _errorMessage = null;
                      _resendSecondsLeft = 0;
                    });
                  },
            child: const Text(
              'Change number',
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: AppColors.primary),
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: _boxDecoration,
        child: TextField(
          controller: _otpController,
          keyboardType: TextInputType.number,
          autofocus: true,
          maxLength: 6,
          textAlign: TextAlign.center,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.ink, letterSpacing: 12),
          decoration: const InputDecoration(
            hintText: '••••••',
            hintStyle: TextStyle(fontSize: 22, color: AppColors.mutedForeground, letterSpacing: 12),
            border: InputBorder.none,
            counterText: '',
          ),
          onChanged: (v) {
            if (v.length == 6 && !_isLoading) _verifyOtp();
          },
          onSubmitted: (_) => _verifyOtp(),
        ),
      ),
      const SizedBox(height: 8),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              AuthService.isDemo
                  ? 'Demo mode: use ${AuthService.demoOtp} as verification code'
                  : 'Didn’t get it? Check the number above.',
              style: const TextStyle(fontSize: 11, color: AppColors.mutedForeground),
            ),
          ),
          InkWell(
            onTap: canResend ? () => _sendOtp(resend: true) : null,
            child: Text(
              _resendSecondsLeft > 0 ? 'Resend in ${_resendSecondsLeft}s' : 'Resend code',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: canResend ? AppColors.primary : AppColors.mutedForeground,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      _PrimaryButton(label: 'Verify & Continue', loading: _isLoading, onPressed: _verifyOtp),
    ];
  }

  List<Widget> _profileStep() {
    final cities = [
      ...onboardingCities,
      if (!onboardingCities.contains(_city)) _city,
    ];
    return [
      const _Label('Full Name'),
      const SizedBox(height: 6),
      _TextBox(controller: _nameController, hint: 'Your full name', icon: Icons.person_outline_rounded, autofocus: true),
      const SizedBox(height: 14),
      const _Label('Email Address (Optional)'),
      const SizedBox(height: 6),
      _TextBox(
        controller: _emailController,
        hint: 'name@domain.com',
        icon: Icons.email_outlined,
        keyboardType: TextInputType.emailAddress,
      ),
      const SizedBox(height: 14),
      const _Label('Primary Care Location (City / Area)'),
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: _boxDecoration,
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: _city,
            isExpanded: true,
            icon: const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.mutedForeground),
            items: [
              for (final c in cities)
                DropdownMenuItem(
                  value: c,
                  child: Text(
                    c,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _city = v);
            },
          ),
        ),
      ),
      const SizedBox(height: 14),
      const _Label('Emergency Family Contact (For Safety & SOS)'),
      const SizedBox(height: 6),
      _TextBox(
        controller: _emergencyController,
        hint: '+91 phone number & relation',
        icon: Icons.emergency_outlined,
        keyboardType: TextInputType.text,
      ),
      const SizedBox(height: 8),
      WhatsappConsent(value: _whatsapp, onChanged: _isLoading ? null : (v) => setState(() => _whatsapp = v)),
      const SizedBox(height: 12),
      _PrimaryButton(label: 'Save & Continue', loading: _isLoading, onPressed: _saveProfile),
    ];
  }

  static final _boxDecoration = BoxDecoration(
    color: AppColors.secondary,
    borderRadius: BorderRadius.circular(AppRadius.lg),
    border: Border.all(color: AppColors.border),
  );
}

class _Label extends StatelessWidget {
  final String text;

  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.ink),
      );
}

class _TextBox extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final TextInputType? keyboardType;
  final bool autofocus;

  const _TextBox({
    required this.controller,
    required this.hint,
    required this.icon,
    this.keyboardType,
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: _QuickLoginSheetState._boxDecoration,
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        autofocus: autofocus,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.ink),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(fontSize: 14, color: AppColors.mutedForeground),
          prefixIcon: Icon(icon, size: 20, color: AppColors.mutedForeground),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatelessWidget {
  final String label;
  final bool loading;
  final VoidCallback onPressed;

  const _PrimaryButton({required this.label, required this.loading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 15),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.lg)),
          elevation: 0,
        ),
        child: loading
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : Text(label, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
      ),
    );
  }
}
