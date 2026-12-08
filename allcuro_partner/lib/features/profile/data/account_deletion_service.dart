import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/network/supabase_config.dart';

// Account deletion — the app twin of allcuro_web/src/pages/LegalPages.tsx and allcuro/lib/features/profile/data/account_deletion_service.dart.
// `my_account_deletion_blockers()` lists what must be finished first; the
// `account` Edge Function (POST account/delete) anonymises the orders that are
// kept, removes the user's files and deletes the auth user.

/// A readable reason the account wasn't deleted — shown to the user as is.
class AccountDeletionException implements Exception {
  final String message;

  /// What still has to be finished first (409 from the function).
  final List<String> blockers;

  /// The session is gone (401): sign out locally and ask to sign in again.
  final bool signedOut;

  const AccountDeletionException(this.message, {this.blockers = const [], this.signedOut = false});

  @override
  String toString() => message;
}

class AccountDeletionService {
  const AccountDeletionService();

  /// False in builds without Supabase keys (demo builds).
  bool get isAvailable => supabaseOrNull != null;

  /// Reasons the signed-in account can't be deleted yet; empty means OK.
  Future<List<String>> blockers() async {
    final client = supabaseOrNull;
    if (client == null) return const [];
    try {
      final res = await client.rpc('my_account_deletion_blockers');
      return res is List ? [for (final r in res) '$r'] : const [];
    } catch (e) {
      debugPrint('Deletion blockers: $e');
      throw const AccountDeletionException('Could not check your account. Please try again.');
    }
  }

  /// Deletes the signed-in account. Throws [AccountDeletionException].
  Future<void> deleteAccount() async {
    final client = supabaseOrNull;
    if (client == null) throw const AccountDeletionException('Account deletion isn’t available in this build.');
    final session = client.auth.currentSession;
    if (session == null) {
      throw const AccountDeletionException('Your session has expired. Please sign in again.', signedOut: true);
    }
    if (session.isExpired) {
      try {
        await client.auth.refreshSession();
      } catch (_) {
        throw const AccountDeletionException('Your session has expired. Please sign in again.', signedOut: true);
      }
    }
    try {
      final res = await client.functions.invoke('account/delete', body: {'confirm': 'DELETE'});
      final data = res.data;
      if (data is Map && data['deleted'] == true) return;
      throw const AccountDeletionException('Your account could not be deleted. Please try again.');
    } on FunctionException catch (e) {
      final body = e.details is Map ? Map<String, dynamic>.from(e.details as Map) : const <String, dynamic>{};
      final error = body['error'] is String && (body['error'] as String).isNotEmpty
          ? body['error'] as String
          : 'Your account could not be deleted. Please try again.';
      switch (e.status) {
        case 409:
          final list = body['blockers'];
          throw AccountDeletionException(error, blockers: list is List ? [for (final b in list) '$b'] : const []);
        case 401:
          throw AccountDeletionException(error, signedOut: true);
        case 0:
          throw const AccountDeletionException('Could not reach ALLCURO. Check your connection and try again.');
        default:
          throw AccountDeletionException(error);
      }
    } on AccountDeletionException {
      rethrow;
    } catch (e) {
      debugPrint('Account delete: $e');
      throw const AccountDeletionException('Could not reach ALLCURO. Check your connection and try again.');
    }
  }

  /// Drops the (now invalid) session on this device only.
  Future<void> signOutLocally() async {
    try {
      await supabaseOrNull?.auth.signOut(scope: SignOutScope.local);
    } catch (_) {
      // The user no longer exists; the local session is cleared either way.
    }
  }
}

final accountDeletionServiceProvider = Provider<AccountDeletionService>((ref) => const AccountDeletionService());
