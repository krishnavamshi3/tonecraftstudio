import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/auth/presentation/auth_providers.dart';
import 'package:tonecraft_app/features/character_vault/presentation/character_providers.dart';
import 'package:tonecraft_app/features/location_vault/presentation/location_providers.dart';
import 'package:tonecraft_app/features/project_studio/data/api_ideation_repository.dart';
import 'package:tonecraft_app/features/project_studio/presentation/ideate_card.dart';
import 'package:tonecraft_app/features/project_studio/presentation/project_providers.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../support/fakes.dart';

Project _project() => Project(
  id: 'proj_1',
  ownerId: 'uid-1',
  title: 'T',
  concept: 'A mother feeds her toddler at midnight',
  visualStyle: 's',
  targetAge: '',
  castCharacterIds: const [],
  castRoles: const {},
  deliverables: const Deliverables(),
  approvedForGeneration: false,
  sceneCount: 0,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

void main() {
  testWidgets(
    'ideate, edit the look, accept: concept, look and outline saved',
    (tester) async {
      final repo = FakeProjectRepository();
      final ideation = FakeIdeationRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            projectRepositoryProvider.overrideWithValue(repo),
            ideationRepositoryProvider.overrideWithValue(ideation),
            authStateProvider.overrideWith((ref) => Stream.value(tUser)),
            charactersStreamProvider.overrideWith((ref) => Stream.value([])),
            locationsStreamProvider.overrideWith((ref) => Stream.value([])),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(authStateProvider);
              return MaterialApp(
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: IdeateCard(project: _project(), castNames: const []),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ideate'));
      await tester.pumpAndSettle();
      expect(ideation.lastIdea, 'A mother feeds her toddler at midnight');
      expect(ideation.lastDuration, 40);
      expect(find.text('1. Midnight'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(
          TextField,
          'Look & continuity (applies to every scene)',
        ),
        'My edited look',
      );
      await tester.ensureVisible(find.text('Use this'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this'));
      await tester.pumpAndSettle();

      final saved = repo.updated.single;
      expect(saved.concept, 'A quiet midnight feed.');
      expect(saved.agentMemory!.worldBible, 'My edited look');
      expect(saved.agentMemory!.storyArcSummary, '1. Midnight: Feeding.');
    },
  );

  test('parseConceptIdeation tolerates odd fields', () {
    final r = parseConceptIdeation({
      'concept': ' C ',
      'look': 'L',
      'outlineText': '1. A: b',
      'outline': [
        {'title': 'A', 'summary': 'b', 'durationSec': 8},
        {'title': '', 'summary': 'dropped'},
        'junk',
      ],
      'newCharacters': [
        {'name': 'Mimi', 'role': 'Co-Star', 'description': 'toddler'},
      ],
    });
    expect(r.concept, 'C');
    expect(r.outline.single.durationSec, 8);
    expect(r.cast.newCharacters.single.name, 'Mimi');
  });
}
