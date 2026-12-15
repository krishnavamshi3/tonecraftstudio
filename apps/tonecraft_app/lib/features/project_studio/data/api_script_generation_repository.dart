import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../location_vault/data/location_wire.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side AI script generator (Function `generate_script`, which
/// holds the Gemini key). Returns a draft the caller persists onto the project.
class ApiScriptGenerationRepository implements ScriptGenerationRepository {
  ApiScriptGenerationRepository(this._api, [this._locations = noLocations]);

  final ApiClient _api;
  final LocationSupplier _locations;

  @override
  Future<Result<GeneratedScript>> generate({
    required String docType,
    required String title,
    required String concept,
    required String visualStyle,
    required String targetAge,
    String vocalMode = 'mixed',
    String narrationMode = 'mixed',
    String? agentModel,
    String? userNotes,
    String? currentScript,
    String? projectId,
    List<ScriptCastMember> cast = const [],
  }) async {
    final res = await _api.postJson(
      'generate_script',
      body: {
        'locations': locationsToWire(_locations()),
        'docType': docType,
        'project': {
          'title': title,
          'concept': concept,
          'visualStyle': visualStyle,
          'targetAge': targetAge,
          'vocalMode': vocalMode,
          'narrationMode': narrationMode,
        },
        'characters': [
          for (final c in cast)
            {
              'name': c.name,
              'tag': c.tag,
              'role': c.role,
              'styleDna': c.styleDna,
            },
        ],
        if (agentModel != null) 'agentModel': agentModel,
        if (userNotes != null) 'userNotes': userNotes,
        if (currentScript != null) 'currentScript': currentScript,
        if (projectId != null) 'projectId': projectId,
      },
    );

    return res.flatMap((json) {
      final scriptText = json['scriptText'] as String?;
      if (scriptText == null || scriptText.isEmpty) {
        return const Result.err(
          ServerFailure(
            'Generator returned an empty script.',
            code: 'no_script',
          ),
        );
      }
      return Result.ok(
        GeneratedScript(
          scriptText: scriptText,
          docType: json['docType'] as String? ?? docType,
          modelUsed: json['modelUsed'] as String? ?? 'unknown',
          creditsUsed: (json['creditsUsed'] as num?)?.toInt() ?? 0,
        ),
      );
    });
  }
}
