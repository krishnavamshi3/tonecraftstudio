import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

class _Slow extends FakeProjectRepository {
  @override
  Future<Result<Project>> createProject(Project project) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return super.createProject(project);
  }
}

void main() {
  test(
    'slow create with no listener does not throw Future already completed',
    () async {
      final c = ProviderContainer(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          projectRepositoryProvider.overrideWithValue(_Slow()),
        ],
      );
      addTearDown(c.dispose);
      await c.read(authStateProvider.future);
      final r = await c
          .read(projectStudioControllerProvider.notifier)
          .create(title: 'x');
      expect(r.isOk, isTrue);
    },
  );
}
