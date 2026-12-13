import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';

/// Calls the server-side AI character generator (Function `characters_generate`,
/// which holds the Gemini key). Returns a draft the caller then persists via the
/// [CharacterRepository].
class ApiCharacterGenerationRepository
    implements CharacterGenerationRepository {
  ApiCharacterGenerationRepository(this._api);

  final ApiClient _api;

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
    final res = await _api.postJson(
      'characters_generate',
      body: {
        'name': name,
        'prompt': prompt,
        if (imageModel != null) 'imageModel': imageModel,
        if (imageSize != null) 'imageSize': imageSize,
        if (projectId != null) 'projectId': projectId,
        if (kind != 'character') 'kind': kind,
        if (baseImageUrl != null) 'baseImageUrl': baseImageUrl,
        if (editInstruction != null) 'editInstruction': editInstruction,
        if (referenceImageUrls.isNotEmpty)
          'referenceImageUrls': referenceImageUrls,
      },
    );

    return res.flatMap((json) {
      final url = json['referenceImageUrl'] as String?;
      if (url == null || url.isEmpty) {
        return const Result.err(
          ServerFailure('Generator did not return an image.', code: 'no_image'),
        );
      }
      return Result.ok(
        GeneratedCharacter(
          referenceImageUrl: url,
          modelUsed: json['modelUsed'] as String? ?? 'unknown',
          styleDna: json['styleDna'] as String? ?? prompt,
        ),
      );
    });
  }
}
