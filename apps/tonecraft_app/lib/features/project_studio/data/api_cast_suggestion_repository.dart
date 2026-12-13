import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side cast suggester (Function `suggest_cast`, which holds
/// the Gemini key). Returns a proposal; nothing is saved.
class ApiCastSuggestionRepository implements CastSuggestionRepository {
  ApiCastSuggestionRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<CastSuggestion>> suggest({
    required String title,
    required String concept,
    required String visualStyle,
    required String targetAge,
    required List<CastCandidate> candidates,
    String? projectId,
    String? scriptText,
    List<String> existingCast = const [],
    List<Location> places = const [],
  }) async {
    final res = await _api.postJson(
      'suggest_cast',
      body: {
        'project': {
          'title': title,
          'concept': concept,
          'visualStyle': visualStyle,
          'targetAge': targetAge,
          if (scriptText != null && scriptText.trim().isNotEmpty)
            'scriptText': scriptText,
        },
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
        if (projectId != null) 'projectId': projectId,
      },
    );
    return res.map(parseCastSuggestion);
  }
}

/// Decode the `suggest_cast` response (tolerant of missing/odd fields).
CastSuggestion parseCastSuggestion(Map<String, dynamic> json) {
  List<Map<String, dynamic>> items(Object? v) => [
    for (final e in (v as List<dynamic>? ?? const []))
      if (e is Map<String, dynamic>) e,
  ];
  return CastSuggestion(
    matches: [
      for (final m in items(json['matches']))
        if ((m['characterId'] as String?)?.isNotEmpty ?? false)
          CastMatchSuggestion(
            characterId: m['characterId'] as String,
            role: CastRole.fromWire(m['role'] as String?),
            reason: (m['reason'] as String?) ?? '',
          ),
    ],
    newCharacters: [
      for (final n in items(json['newCharacters']))
        if (((n['name'] as String?) ?? '').trim().isNotEmpty)
          NewCharacterSuggestion(
            name: (n['name'] as String).trim(),
            role: CastRole.fromWire(n['role'] as String?),
            description: (n['description'] as String?) ?? '',
            kind: n['kind'] == 'prop'
                ? SuggestionKind.prop
                : SuggestionKind.character,
          ),
    ],
    newPlaces: [
      for (final p in items(json['newPlaces']))
        if (((p['name'] as String?) ?? '').trim().isNotEmpty)
          PlaceSuggestion(
            name: (p['name'] as String).trim(),
            description: (p['description'] as String?) ?? '',
          ),
    ],
    creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
  );
}
