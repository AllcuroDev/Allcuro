import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/supabase_config.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../auth/presentation/quick_login_sheet.dart';
import '../data/coupons_service.dart';

final couponsServiceProvider = Provider<CouponsService>((ref) => const CouponsService());

/// Coupon entry + discount state for a checkout page — the app twin of the
/// website's `CouponBox.tsx` + `useCheckoutDiscount` (lib/coupons.ts).
///
/// Signed-in customers get the best automatic discount (rpc
/// `best_auto_discount`), or the coupon they typed instead (rpc
/// `validate_coupon`); guests are asked to sign in. Re-checked whenever
/// [base] changes. [onChanged] reports the discount to show in the bill
/// (null = none); send its `code` as `couponCode` in the payments request.
class CouponBox extends ConsumerStatefulWidget {
  final num base;
  final CouponScope scope;
  final ValueChanged<AppliedDiscount?> onChanged;

  const CouponBox({super.key, required this.base, required this.scope, required this.onChanged});

  @override
  ConsumerState<CouponBox> createState() => _CouponBoxState();
}

class _CouponBoxState extends ConsumerState<CouponBox> {
  final _input = TextEditingController();
  String? _code;
  AppliedDiscount? _applied;
  bool _busy = false;
  String? _error;
  int _request = 0;

  bool get _signedIn {
    final s = ref.read(authViewModelProvider).status;
    return s == AuthStatus.authenticated || s == AuthStatus.onboarded;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  @override
  void didUpdateWidget(covariant CouponBox old) {
    super.didUpdateWidget(old);
    if (old.base != widget.base || old.scope != widget.scope) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _set(AppliedDiscount? d) {
    if (!mounted) return;
    setState(() => _applied = d);
    widget.onChanged(d);
  }

  /// Stale results (another amount, a removed code, signed out) never count.
  Future<void> _refresh() async {
    if (!mounted) return;
    final id = ++_request;
    final base = widget.base;
    if (!_signedIn || !SupabaseConfig.isConfigured || base <= 0) {
      if (_applied != null) _set(null);
      return;
    }
    final service = ref.read(couponsServiceProvider);
    final code = _code;
    if (code != null) {
      try {
        final d = await service.validate(code, base, widget.scope);
        if (id == _request) _set(d);
        return;
      } catch (e) {
        if (id != _request || !mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(e is CouponException ? '$code: ${e.message}' : 'Coupon removed.'),
          backgroundColor: AppColors.destructive,
          behavior: SnackBarBehavior.floating,
        ));
        _code = null;
      }
    }
    final auto = await service.bestAuto(base, widget.scope);
    if (id == _request) _set(auto);
  }

  Future<void> _apply() async {
    final raw = _input.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final id = ++_request;
    try {
      final d = await ref.read(couponsServiceProvider).validate(raw, widget.base, widget.scope);
      if (!mounted || id != _request) return;
      _code = d.code;
      _input.clear();
      setState(() => _busy = false);
      _set(d);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Coupon applied: ${d.title}'),
        backgroundColor: AppColors.primary,
        behavior: SnackBarBehavior.floating,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is CouponException ? e.message : 'Couldn’t check that coupon. Please try again.';
      });
    }
  }

  void _remove() {
    _code = null;
    _set(null);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    // Sign-in / sign-out re-checks the discount.
    ref.listen(authViewModelProvider.select((s) => s.status), (_, _) => _refresh());
    final status = ref.watch(authViewModelProvider.select((s) => s.status));
    final signedIn = status == AuthStatus.authenticated || status == AuthStatus.onboarded;

    if (!signedIn) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.secondary,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            const Icon(Icons.local_offer_outlined, size: 18, color: AppColors.primary),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'Have a coupon? Sign in to apply coupons and offers.',
                style: TextStyle(fontSize: 12, color: AppColors.ink, fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: () => QuickLoginSheet.show(
                context,
                title: 'Sign in to Apply Coupons',
                subtitle: 'Coupons and offers are for signed-in customers',
              ),
              child: const Text('Sign in', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
            ),
          ],
        ),
      );
    }

    final applied = _applied;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (applied != null)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, size: 18, color: AppColors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        applied.code ?? 'Offer applied',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: AppColors.primaryDeep),
                      ),
                      Text(
                        '${applied.title} · You save ${inr(applied.amount)}',
                        style: const TextStyle(fontSize: 11.5, color: AppColors.primaryDeep),
                      ),
                    ],
                  ),
                ),
                if (applied.code != null)
                  TextButton(
                    onPressed: _remove,
                    child: const Text('Remove', style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.primary)),
                  ),
              ],
            ),
          ),
        if (applied?.code == null)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  enabled: !_busy,
                  textCapitalization: TextCapitalization.characters,
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  onSubmitted: (_) => _apply(),
                  decoration: InputDecoration(
                    hintText: applied != null ? 'Have a coupon code instead?' : 'Have a coupon code?',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    errorText: _error,
                    prefixIcon: const Icon(Icons.local_offer_outlined, size: 18),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                onPressed: _busy ? null : _apply,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.ink,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
                  elevation: 0,
                ),
                child: _busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Text('Apply', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
      ],
    );
  }
}
