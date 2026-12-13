import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_editor_page.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/location_vault/presentation/location_providers.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

const _baseUrl = 'https://img/mimi.png';

final _mimi = Character(
  id: 'char_mimi',
  ownerId: 'uid-1',
  name: 'Mimi',
  source: CharacterSource.uploaded,
  styleDna: 'A small mouse girl with a red scarf',
  lipSyncStyle: '',
  accentColor: '#2563EB',
  images: const [CharacterImage(url: _baseUrl, view: CharacterImageView.main)],
  usedInProjects: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _FakeGen implements CharacterGenerationRepository {
  String? baseImageUrl;
  String? editInstruction;

  @override
  Future<Result<GeneratedCharacter>> generate({
    required String name,
    required String prompt,
    String? imageModel,
    String? imageSize,
    String? projectId,
    String kind = 'character',
    String? baseImageUrl,
    String? editInstruction,
    List<String> referenceImageUrls = const [],
  }) async {
    this.baseImageUrl = baseImageUrl;
    this.editInstruction = editInstruction;
    return const Result.ok(
      GeneratedCharacter(
        referenceImageUrl: 'https://img/mimi-kitchen.png',
        modelUsed: 'fake',
        styleDna: '',
      ),
    );
  }
}

void main() {
  testWidgets('a new version starts from the original and records its parent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = FakeCharacterRepository();
    final gen = _FakeGen();
    final router = GoRouter(
      initialLocation: '/vault/new?from=char_mimi',
      routes: [
        GoRoute(
          path: '/vault',
          builder: (_, __) => const Scaffold(body: Text('vault')),
        ),
        GoRoute(
          path: '/vault/:id',
          builder: (_, s) => CharacterEditorPage(
            characterId: s.pathParameters['id']!,
            projectId: s.uri.queryParameters['project'],
            fromCharacterId: s.uri.queryParameters['from'],
          ),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith((ref) => Stream.value(tUser)),
          characterRepositoryProvider.overrideWithValue(repo),
          characterGenerationRepositoryProvider.overrideWithValue(gen),
          charactersStreamProvider.overrideWith((ref) => Stream.value([_mimi])),
          locationsStreamProvider.overrideWith((ref) => Stream.value(const [])),
          projectsStreamProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        // The app's router watches auth; mirror that so the user id resolves.
        child: Consumer(
          builder: (context, ref, _) {
            ref.watch(authStateProvider);
            return MaterialApp.router(routerConfig: router);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Starts from the original: name prefix + its info + a version history.
    expect(find.text('New version of Mimi'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Mimi – '), findsOneWidget);
    expect(find.text('A small mouse girl with a red scarf'), findsOneWidget);

    // Saving the untouched look is refused: a version must look different.
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Describe the new outfit'), findsOneWidget);
    expect(repo.created, isEmpty);

    // Name it, describe the outfit, generate (an edit of the original image).
    await tester.enterText(
      find.widgetWithText(TextField, 'Mimi – '),
      'Mimi – Kitchen',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'What do you want to change?'),
      'chef apron and a tiny white hat',
    );
    await tester.tap(find.byIcon(Icons.auto_awesome));
    await tester.pumpAndSettle();
    expect(gen.baseImageUrl, _baseUrl);
    expect(gen.editInstruction, 'chef apron and a tiny white hat');

    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();

    expect(find.textContaining('signed in'), findsNothing);
    final saved = repo.created.single;
    expect(saved.name, 'Mimi – Kitchen');
    expect(saved.parentCharacterId, 'char_mimi');
    expect(saved.isVariant, isTrue);
    expect(saved.handle, '@MimiKitchen');
    expect(saved.isGlobal, isTrue);
    expect(saved.mainImage?.url, 'https://img/mimi-kitchen.png');
    // The info now describes the new look (scenes are prompted from it).
    expect(saved.styleDna, contains('chef apron'));
    expect(saved.styleDna, contains('red scarf'));
    // The original is untouched.
    expect(repo.updated, isEmpty);
  });
}
