import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../../core/di/core_providers.dart';
import '../../data/repositories/studio_repository_impl.dart';

/// Binds the [StudioRepository] port to its implementation (composition root).
final studioRepositoryProvider = Provider<StudioRepository>((ref) {
  return StudioRepositoryImpl(ref.watch(apiClientProvider));
});

/// Exposes the studio status as an [AsyncValue] for the UI. Errors surface as a
/// thrown [Failure] so the page can render a typed message.
final studioStatusProvider = FutureProvider<StudioStatus>((ref) async {
  final result = await ref.watch(studioRepositoryProvider).getStatus();
  return switch (result) {
    Ok<StudioStatus>(:final value) => value,
    Err<StudioStatus>(:final failure) => throw failure,
  };
});
