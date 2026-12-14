import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/visits_remote.dart';

/// Enter the patient's 4-digit OTP — the START code (begins the visit) or the
/// END code (finishes it; shown in the family's app once the visit starts).
/// A wrong code comes back from [onSubmit] as `false`; a lock / state error as
/// [VisitActionException] — both shown inline. Closes and calls [onDone] on
/// success.
class VisitOtpSheet extends StatefulWidget {
  final Future<bool> Function(String otp) onSubmit;
  final VoidCallback onDone;
  final String title;
  final String subtitle;
  final String button;
  final String wrongOtp;

  const VisitOtpSheet({
    super.key,
    required this.onSubmit,
    required this.onDone,
    this.title = 'Start visit',
    this.subtitle = 'Ask the patient / family for the 4-digit visit OTP in their ALLCURO app.',
    this.button = 'Verify OTP & start visit',
    this.wrongOtp =
        'Wrong OTP — ask the patient/family for the 4-digit code in their ALLCURO app. After 5 wrong tries the visit locks.',
  });

  /// The end-of-visit variant.
  const VisitOtpSheet.end({super.key, required this.onSubmit, required this.onDone})
    : title = 'Finish visit',
      subtitle =
          'Ask the patient / family for the 4-digit END OTP in their ALLCURO app. It appears there once the visit has started. '
          'The report is then submitted and can no longer be edited.',
      button = 'Verify end OTP & complete visit',
      wrongOtp =
          'Wrong end OTP — ask the family for the code shown under “Finish visit” in their ALLCURO app. After 5 wrong tries ALLCURO support has to finish the visit.';

  @override
  State<VisitOtpSheet> createState() => _VisitOtpSheetState();
}

class _VisitOtpSheetState extends State<VisitOtpSheet> {
  final _otp = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _otp.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _otp.text.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(code)) {
      setState(() => _error = 'Enter the 4-digit OTP');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    String? error;
    try {
      if (!await widget.onSubmit(code)) error = widget.wrongOtp;
    } on VisitActionException catch (e) {
      error = e.message;
    }
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context);
      widget.onDone();
      return;
    }
    setState(() {
      _busy = false;
      _error = error;
      _otp.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xxl)),
      ),
      padding: EdgeInsets.fromLTRB(24, 20, 24, MediaQuery.of(context).viewInsets.bottom + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            widget.title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: AppColors.ink),
          ),
          Text(widget.subtitle, style: const TextStyle(fontSize: 12, color: AppColors.mutedForeground)),
          const SizedBox(height: 20),
          TextField(
            key: const ValueKey('visit-otp'),
            controller: _otp,
            autofocus: true,
            keyboardType: TextInputType.number,
            maxLength: 4,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 8),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: '• • • •',
              counterText: '',
              filled: true,
              fillColor: AppColors.background,
              errorText: _error,
              errorMaxLines: 4,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                borderSide: const BorderSide(color: AppColors.border),
              ),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              key: const ValueKey('visit-otp-submit'),
              onPressed: _busy ? null : _submit,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.primaryForeground,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
              ),
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : Text(widget.button, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }
}
