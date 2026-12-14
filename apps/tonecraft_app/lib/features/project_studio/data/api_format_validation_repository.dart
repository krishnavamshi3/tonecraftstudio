import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the free `validate_format` Function (no model, no credits).
class ApiFormatValidationRepository implements FormatValidationRepository {
  ApiFormatValidationRepository(this._api);

  final ApiClient _api;

  @override
  Future<Result<FormatReport>> validate({
    required FormatKind kind,
    required String text,
    List<String>? characters,
    List<String>? locations,
    ProjectType? projectType,
  }) async {
    final res = await _api.postJson(
      'validate_format',
      body: {
        'kind': kind.wire,
        'text': text,
        if (characters != null) 'characters': characters,
        if (locations != null) 'locations': locations,
        if (projectType != null) 'projectType': projectType.wire,
      },
    );
    return res.map((json) {
      final summary =
          (json['summary'] as Map?)?.cast<String, Object?>() ?? const {};
      return FormatReport(
        valid: json['valid'] as bool? ?? false,
        issues: [
          for (final i in (json['issues'] as List? ?? const []))
            if (i is Map)
              FormatIssue(
                line: (i['line'] as num?)?.toInt() ?? 0,
                message: i['message'] as String? ?? '',
              ),
        ],
        summary: summary,
        scenes: [
          for (final s in (summary['scenes'] as List? ?? const []))
            if (s is Map) _scene(s.cast<String, dynamic>()),
        ],
      );
    });
  }

  static ScriptScene _scene(Map<String, dynamic> s) => ScriptScene(
    number: (s['number'] as num?)?.toInt() ?? 0,
    title: s['title'] as String? ?? '',
    durationSec: (s['durationSec'] as num?)?.toDouble() ?? 0,
    mood: s['mood'] as String? ?? '',
    setting: s['setting'] as String? ?? '',
    location: s['location'] as String? ?? '',
    characters: [
      for (final c in (s['characters'] as List? ?? const [])) c.toString(),
    ],
    camera: s['camera'] as String? ?? '',
    audio: s['audio'] as String? ?? '',
    enter: s['enter'] as String? ?? '',
    exit: s['exit'] as String? ?? '',
    transition: s['transition'] as String? ?? '',
    dialogue: [
      for (final d in (s['dialogue'] as List? ?? const []))
        if (d is Map)
          ScriptDialogue(
            speaker: d['speaker'] as String? ?? '',
            text: d['text'] as String? ?? '',
            delivery: d['delivery'] as String? ?? '',
          ),
    ],
    actions: [
      for (final a in (s['actions'] as List? ?? const []))
        if (a is Map)
          ScriptAction(
            character: a['character'] as String? ?? '',
            action: a['action'] as String? ?? '',
            startSec: (a['startSec'] as num?)?.toDouble(),
            endSec: (a['endSec'] as num?)?.toDouble(),
          ),
    ],
  );
}
