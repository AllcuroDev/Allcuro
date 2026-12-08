import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/centre_repository.dart';
import '../data/centre_service.dart';

/// Stateless: admissions live in Supabase (`orders`), so the service is just
/// the client for them.
final centreServiceProvider = Provider<CentreService>((ref) => CentreService());

final centreRepositoryProvider = Provider<CentreRepository>((ref) {
  return CentreRepository(ref.watch(centreServiceProvider));
});
