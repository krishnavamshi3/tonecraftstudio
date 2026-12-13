/// A model the creator can pick for a scene. Ids mirror the server catalog
/// (`functions/tonecraft/infrastructure/ai/models.py`).
class ModelOption {
  const ModelOption(this.id, this.label, this.note);

  final String id;
  final String label;
  final String note;
}

/// Image models for starting frames. Gemini docs: the Flash image model keeps up
/// to 4 characters' likeness; Pro adds more fidelity and 2K/4K; Nano Banana 3 is
/// the top tier.
const kImageModelOptions = <ModelOption>[
  ModelOption(
    'gemini-3.1-flash-lite-image',
    'Flash Lite',
    'fast · 2–3 credits',
  ),
  ModelOption('gemini-3-pro-image', 'Pro', 'detailed · 3–5 credits'),
  ModelOption('gemini-nano-banana-3', 'Nano Banana 3', 'best · 4–6 credits'),
];

/// Video models (Gemini Omni). `gemini-omni-1.2-flash` is the only current one.
const kVideoModelOptions = <ModelOption>[
  ModelOption('gemini-omni-1.2-flash', 'Omni 1.2 Flash', 'stable'),
];

/// What a scene sends to the models, summarised for [adviseSceneModels].
class SceneInputs {
  const SceneInputs({
    required this.characters,
    this.groups = 0,
    this.hasLocationImage = false,
    this.hasPreviousFrame = false,
    this.durationSec = 8,
    this.extendsPrevious = false,
    this.tier = 'draft',
  });

  /// Characters attached to the scene (a group counts once).
  final int characters;

  /// How many of those are group characters.
  final int groups;
  final bool hasLocationImage;
  final bool hasPreviousFrame;
  final int durationSec;
  final bool extendsPrevious;

  /// 'draft' or 'final' frame being generated.
  final String tier;
}

class SceneModelAdvice {
  const SceneModelAdvice({
    required this.imageModelId,
    required this.imageReason,
    required this.videoModelId,
    required this.videoReason,
    this.warnings = const [],
    this.suggestGroup = false,
  });

  final String imageModelId;
  final String imageReason;
  final String videoModelId;
  final String videoReason;

  /// Things that will degrade the result whichever model is used.
  final List<String> warnings;

  /// True when folding the scene's characters into one group would fix the
  /// warnings (more characters than the models can hold individually).
  final bool suggestGroup;
}

/// Limits from the Gemini API docs, kept here so advice and warnings agree.
const kFrameMaxCharacters = 4; // frames send at most 4 characters' images
const kOmniMaxCharacterRefs = 2; // Omni: ≤ 3 images each for ≤ 2 characters
const kOmniMaxExtensionSec = 10;

/// Pick the best image + video model for one scene from the references that go
/// into it, and say why. Pure and deterministic.
SceneModelAdvice adviseSceneModels(SceneInputs s) {
  final n = s.characters;
  final warnings = <String>[];

  String image;
  String imageWhy;
  if (n <= 2 && s.groups == 0) {
    image = kImageModelOptions[0].id;
    imageWhy = n == 0
        ? 'No character images to hold, so the fast model is enough.'
        : '$n character${n == 1 ? '' : 's'} — Flash Lite keeps their likeness '
              'at the lowest cost.';
  } else if (s.tier == 'final' && n >= 3) {
    image = kImageModelOptions[2].id;
    imageWhy =
        '$n characters in a final frame — Nano Banana 3 holds the most '
        'identities at the best detail.';
  } else {
    image = kImageModelOptions[1].id;
    imageWhy = s.groups > 0
        ? 'A group image with other references — Pro keeps every member '
              'distinct.'
        : '$n characters${s.hasLocationImage ? ' plus a location' : ''} — Pro '
              'holds more identities than Flash Lite.';
  }
  if (n > kFrameMaxCharacters) {
    warnings.add(
      'Only the first $kFrameMaxCharacters characters\' images reach the frame '
      'model. Combine the others into a group character.',
    );
  }

  final video = kVideoModelOptions[0].id;
  var videoWhy =
      'Omni 1.2 Flash is the current stable video model'
      '${s.extendsPrevious ? ' and supports extending the previous scene' : ''}.';
  if (n > kOmniMaxCharacterRefs) {
    warnings.add(
      'The video model takes identity references for at most '
      '$kOmniMaxCharacterRefs characters (up to 3 images each, 6 in total); '
      'this scene has $n. '
      '${s.groups > 0 ? 'Fold the single characters into a group too, or drop one.' : 'Use a group character so they all stay consistent.'}',
    );
  }
  if (s.extendsPrevious && s.durationSec > kOmniMaxExtensionSec) {
    warnings.add(
      'Extending a scene is limited to $kOmniMaxExtensionSec s per turn; '
      'this scene is ${s.durationSec} s.',
    );
  }
  if (s.groups > 0 && n > 1) {
    videoWhy += ' The group image counts as one reference.';
  }

  return SceneModelAdvice(
    imageModelId: image,
    imageReason: imageWhy,
    videoModelId: video,
    videoReason: videoWhy,
    warnings: warnings,
    suggestGroup: n > kOmniMaxCharacterRefs && n >= 2,
  );
}
