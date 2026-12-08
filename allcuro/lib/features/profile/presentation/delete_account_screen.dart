import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/content/site_contact.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/screen_header.dart';
import '../../../core/ui/surface.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../../auth/presentation/quick_login_sheet.dart';
import '../../bookings/presentation/orders_providers.dart';
import '../../notifications/presentation/notifications_providers.dart';
import '../data/account_deletion_service.dart';

/// Delete account — same behaviour as the website's /delete-account:
/// explains what is deleted and kept, lists the blockers from
/// `my_account_deletion_blockers()`, then type DELETE → confirm → delete →
/// sign out → welcome screen.
class DeleteAccountScreen extends ConsumerStatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  ConsumerState<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends ConsumerState<DeleteAccountScreen> {
  final _confirm = TextEditingController();
  List<String>? _blockers;
  String? _checkError;
  String? _error;
  bool _busy = false;
  bool _checking = false;

  AccountDeletionService get _service => ref.read(accountDeletionServiceProvider);

  @override
  void initState() {
    super.initState();
    _confirm.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (!mounted || _checking || !_service.isAvailable || !ref.read(isSignedInProvider)) return;
    setState(() {
      _checking = true;
      _checkError = null;
    });
    try {
      final b = await _service.blockers();
      if (mounted) setState(() => _blockers = b);
    } on AccountDeletionException catch (e) {
      if (mounted) setState(() => _checkError = e.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _delete() async {
    if (_confirm.text.trim() != 'DELETE' || _busy) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text('This permanently deletes your ALLCURO account. It can’t be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.destructive),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _service.deleteAccount();
      await _signOut();
      messenger.showSnackBar(const SnackBar(
        content: Text('Your ALLCURO account has been deleted'),
        behavior: SnackBarBehavior.floating,
      ));
      if (mounted) context.go('/welcome');
    } on AccountDeletionException catch (e) {
      if (!mounted) return;
      if (e.signedOut) {
        await _signOut();
        messenger.showSnackBar(SnackBar(content: Text(e.message), behavior: SnackBarBehavior.floating));
        if (mounted) context.go('/welcome');
        return;
      }
      setState(() {
        if (e.blockers.isNotEmpty) _blockers = e.blockers;
        _error = e.blockers.isNotEmpty ? null : e.message;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Local sign-out plus every cached profile / session value.
  Future<void> _signOut() async {
    await _service.signOutLocally();
    await ref.read(authViewModelProvider.notifier).logout();
    ref.invalidate(myOrdersProvider);
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(isSignedInProvider);
    final contact = ref.watch(siteContactProvider).valueOrNull ?? SiteContact.empty;
    // Signed in after the screen opened (quick login): check now.
    ref.listen<bool>(isSignedInProvider, (prev, next) {
      if (next && prev != true) _check();
    });

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          physics: const BouncingScrollPhysics(),
          children: [
            ScreenHeader(
              title: 'Delete account',
              subtitle: 'Permanently delete your ALLCURO account',
              onBack: () => context.canPop() ? context.pop() : context.go('/profile'),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const DeletionExplainer(),
                  const SizedBox(height: 16),
                  Surface(
                    radius: AppRadius.xl,
                    padding: const EdgeInsets.all(16),
                    child: _action(context, signedIn, contact),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _action(BuildContext context, bool signedIn, SiteContact contact) {
    if (!_service.isAvailable) {
      return Text(
        contact.email.isEmpty
            ? 'Account deletion isn’t available in this build. Please contact the ALLCURO care desk.'
            : 'Account deletion isn’t available in this build. Please email ${contact.email} to delete your account.',
        style: _body,
      );
    }
    if (!signedIn) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Sign in with the mobile number of the account you want to delete.', style: _body),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: () => QuickLoginSheet.show(
              context,
              title: 'Sign in to continue',
              subtitle: 'Verify your mobile number to manage your account',
            ),
            child: const Text('Sign in with phone'),
          ),
        ],
      );
    }
    if (_checkError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_checkError!, style: const TextStyle(fontSize: 13.5, color: AppColors.destructive)),
          const SizedBox(height: 10),
          OutlinedButton(onPressed: _check, child: const Text('Try again')),
        ],
      );
    }
    final blockers = _blockers;
    if (blockers == null) {
      return const Row(
        children: [
          SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary)),
          SizedBox(width: 12),
          Text('Checking your account…', style: _body),
        ],
      );
    }
    if (blockers.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Your account can’t be deleted yet',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink),
          ),
          const SizedBox(height: 4),
          const Text('Please finish or resolve the following first:', style: _body),
          const SizedBox(height: 8),
          for (final b in blockers)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.error_outline_rounded, size: 18, color: AppColors.destructive),
                  const SizedBox(width: 8),
                  Expanded(child: Text(b, style: _body)),
                ],
              ),
            ),
          if (contact.hasPhone) ...[
            const SizedBox(height: 4),
            Text(
              'Need help? Call the care desk on ${contact.phoneDisplay}.',
              style: const TextStyle(fontSize: 12.5, color: AppColors.mutedForeground),
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton(onPressed: _checking ? null : _check, child: const Text('Check again')),
        ],
      );
    }
    final ready = _confirm.text.trim() == 'DELETE' && !_busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'This is permanent and can’t be undone. To confirm, type DELETE below.',
          style: _body,
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _confirm,
          enabled: !_busy,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Type DELETE to confirm'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(fontSize: 13, color: AppColors.destructive)),
        ],
        const SizedBox(height: 14),
        ElevatedButton.icon(
          onPressed: ready ? _delete : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.destructive,
            foregroundColor: AppColors.destructiveForeground,
            disabledBackgroundColor: AppColors.destructive.withValues(alpha: 0.4),
            disabledForegroundColor: AppColors.destructiveForeground,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.pill)),
            elevation: 0,
          ),
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.destructiveForeground),
                )
              : const Icon(Icons.delete_outline_rounded, size: 18),
          label: Text(_busy ? 'Deleting…' : 'Delete my account', style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }
}

const _body = TextStyle(fontSize: 13.5, height: 1.45, color: AppColors.foreground);

/// What is deleted and what is kept — same wording as the website.
class DeletionExplainer extends StatelessWidget {
  const DeletionExplainer({super.key});

  @override
  Widget build(BuildContext context) {
    Widget heading(String t) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 6),
          child: Text(t, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: AppColors.ink)),
        );
    Widget bullet(String t) => Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [const Text('•  ', style: _body), Expanded(child: Text(t, style: _body))],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'You can delete your ALLCURO account at any time. This works for customer and partner accounts — they use '
          'the same sign-in.',
          style: _body,
        ),
        heading('What is deleted'),
        bullet('Your profile, sign-in and phone number'),
        bullet('Saved addresses and emergency contact'),
        bullet('Partner profile, KYC and registration documents, bank details and uploaded photos'),
        bullet('Notifications and other personal settings'),
        heading('What is kept (anonymised)'),
        bullet('Booking and payment records, with your name, phone number and address removed, because Indian tax and '
            'accounting laws require us to keep them'),
        bullet('Partner earnings and payout records, for the same reason'),
        const SizedBox(height: 6),
        const Text(
          'Active bookings, visits in progress, pending admission requests, unpaid earnings or open SOS alerts must be '
          'completed or resolved first.',
          style: TextStyle(fontSize: 12.5, height: 1.4, color: AppColors.mutedForeground),
        ),
      ],
    );
  }
}
