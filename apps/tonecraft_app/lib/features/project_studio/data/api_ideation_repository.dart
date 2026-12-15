import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';
import 'api_cast_suggestion_repository.dart';

/// Calls the server-side ideation (Function `ideate_concept`, which holds the
/// Gemini key). Returns a proposal; nothing is saved.
class ApiIdeationRepository implements IdeationRepository {
  ApiIdeationRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<ConceptIdeation>> ideate({
    required String idea,
    required String title,
    required String visualStyle,
    required String targetAge,
    required List<CastCandidate> candidates,
    int? targetDurationSec,
    String audioNotes = '',
    String? narrationMode,
    String? projectId,
    List<String> existingCast = const [],
    List<Location> places = const [],
  }) async {
    final res = await _api.postJson(
      'ideate_concept',
      body: {
        'idea': idea,
        'project': {
          'title': title,
          'visualStyle': visualStyle,
          'targetAge': targetAge,
        },
        if (targetDurationSec != null) 'targetDurationSec': targetDurationSec,
        if (audioNotes.trim().isNotEmpty) 'audioNotes': audioNotes.trim(),
        if (narrationMode != null) 'narrationMode': narrationMode,
        if (projectId != null) 'projectId': projectId,
        if (places.isNotEmpty)
          'places': [
            for (final l in places)
              {'name': l.name, 'tag': l.tag, 'description': l.description},
          ],
        if (existingCast.isNotEmpty)
          'existingCast': [
            for (final n in existingCast) {'name': n},
          ],
        'candidates': [
          for (final c in candidates)
            {'id': c.id, 'name': c.name, 'tag': c.tag, 'styleDna': c.styleDna},
        ],
      },
    );
    return res.map(parseConceptIdeation);
  }
}

/// Decode the `ideate_concept` response (tolerant of missing/odd fields).
ConceptIdeation parseConceptIdeation(Map<String, dynamic> json) {
  String s(Object? v) => (v as String?)?.trim() ?? '';
  return ConceptIdeation(
    concept: s(json['concept']),
    look: s(json['look']),
    outlineText: s(json['outlineText']),
    outline: [
      for (final e in (json['outline'] as List<dynamic>? ?? const []))
        if (e is Map<String, dynamic> && s(e['title']).isNotEmpty)
          OutlineScene(
            title: s(e['title']),
            summary: s(e['summary']),
            mood: s(e['mood']),
            camera: s(e['camera']),
            audio: s(e['audio']),
            enter: s(e['enter']),
            exit: s(e['exit']),
            durationSec: (e['durationSec'] as num?)?.toInt(),
          ),
    ],
    cast: parseCastSuggestion(json),
  );
}
