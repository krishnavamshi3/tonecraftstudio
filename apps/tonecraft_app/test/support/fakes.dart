import 'dart:async';
import 'dart:typed_data';

import 'package:tonecraft_app/features/project_studio/data/text_file_saver.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// In-memory [AuthRepository] for tests.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.user, this.signInResult});

  AuthUser? user;
  Result<AuthUser>? signInResult;

  @override
  Stream<AuthUser?> authStateChanges() => Stream.value(user);

  @override
  AuthUser? get currentUser => user;

  @override
  Future<Result<AuthUser>> signInWithGoogle() async {
    final result =
        signInResult ?? const Result.err(AuthFailure('no result configured'));
    if (result case Ok<AuthUser>(:final value)) user = value;
    return result;
  }

  @override
  Future<Result<void>> signOut() async {
    user = null;
    return const Result.ok(null);
  }

  @override
  Future<Result<String>> idToken({bool forceRefresh = false}) async =>
      const Result.ok('fake-token');
}

/// In-memory [CharacterRepository] that records writes.
class FakeCharacterRepository implements CharacterRepository {
  final List<Character> created = [];
  final List<Character> updated = [];
  final List<String> deleted = [];
  Result<Character>? updateResult;

  @override
  Future<Result<Character>> createCharacter(Character character) async {
    created.add(character);
    return Result.ok(character);
  }

  @override
  Future<Result<void>> deleteCharacter(String id) async {
    deleted.add(id);
    return const Result.ok(null);
  }

  @override
  Future<Result<List<Character>>> listCharacters(String ownerId) async =>
      Result.ok(created.where((c) => c.ownerId == ownerId).toList());

  @override
  Stream<List<Character>> watchCharacters(String ownerId) =>
      Stream.value(created.where((c) => c.ownerId == ownerId).toList());

  @override
  Future<Result<Character>> updateCharacter(Character character) async {
    if (updateResult case final r?) return r;
    updated.add(character);
    return Result.ok(character);
  }
}

/// In-memory [ProjectRepository] that records writes.
class FakeProjectRepository implements ProjectRepository {
  final List<Project> created = [];
  final List<Project> updated = [];
  final List<String> deleted = [];

  @override
  Future<Result<Project>> createProject(Project project) async {
    created.add(project);
    return Result.ok(project);
  }

  @override
  Future<Result<Project>> updateProject(Project project) async {
    updated.add(project);
    return Result.ok(project);
  }

  @override
  Future<Result<void>> deleteProject(String id) async {
    deleted.add(id);
    return const Result.ok(null);
  }

  @override
  Future<Result<Project>> getProject(String id) async {
    for (final p in created) {
      if (p.id == id) return Result.ok(p);
    }
    return const Result.err(NotFoundFailure('not found'));
  }

  @override
  Future<Result<List<Project>>> listProjects(String ownerId) async =>
      Result.ok(created.where((p) => p.ownerId == ownerId).toList());

  @override
  Stream<List<Project>> watchProjects(String ownerId) =>
      Stream.value(created.where((p) => p.ownerId == ownerId).toList());
}

/// In-memory [ScriptGenerationRepository] for tests.
class FakeScriptGenerationRepository implements ScriptGenerationRepository {
  FakeScriptGenerationRepository({this.result});

  Result<GeneratedScript>? result;
  final List<String> docTypes = [];
  String? lastProjectId;
  String? lastUserNotes;
  String? lastCurrentScript;
  List<ScriptCastMember> lastCast = const [];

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
    docTypes.add(docType);
    lastUserNotes = userNotes;
    lastCurrentScript = currentScript;
    lastCast = cast;
    lastProjectId = projectId;
    return result ??
        Result.ok(
          GeneratedScript(
            scriptText: 'Twinkle twinkle little star ($docType)',
            docType: docType,
            modelUsed: 'gemini-fake',
            creditsUsed: 1,
          ),
        );
  }
}

/// In-memory [CastSuggestionRepository] for tests.
class FakeCastSuggestionRepository implements CastSuggestionRepository {
  FakeCastSuggestionRepository({this.result});

  Result<CastSuggestion>? result;
  List<CastCandidate> lastCandidates = const [];
  String? lastConcept;
  String? lastScriptText;
  List<String> lastExistingCast = const [];
  List<Location> lastPlaces = const [];
  int calls = 0;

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
    calls++;
    lastScriptText = scriptText;
    lastExistingCast = existingCast;
    lastPlaces = places;
    lastCandidates = candidates;
    lastConcept = concept;
    return result ??
        const Result.ok(CastSuggestion(matches: [], newCharacters: []));
  }
}

/// Records saved text files instead of opening a share sheet.
class FakeTextFileSaver implements TextFileSaver {
  final saved = <String, String>{};

  @override
  Future<Result<void>> save({
    required String filename,
    required String text,
  }) async {
    saved[filename] = text;
    return const Result.ok(null);
  }
}

/// In-memory [AudioUploader] that records uploads and returns a fake URL.
class FakeAudioUploader implements AudioUploader {
  FakeAudioUploader({this.result});

  Result<String>? result;
  final List<String> uploadedPaths = [];
  Uint8List? lastBytes;

  @override
  Future<Result<String>> upload({
    required Uint8List bytes,
    required String ownerId,
    required String projectId,
    required String filename,
    required String contentType,
  }) async {
    lastBytes = bytes;
    uploadedPaths.add('audio/$ownerId/$projectId/$filename');
    return result ?? Result.ok('https://fake.store/$projectId/$filename');
  }
}

/// In-memory [AudioProbeRepository].
class FakeAudioProbeRepository implements AudioProbeRepository {
  FakeAudioProbeRepository({this.result});

  Result<AudioMetadata>? result;

  @override
  Future<Result<AudioMetadata>> probe({
    required String url,
    String? mimeType,
  }) async {
    return result ??
        Result.ok(
          AudioMetadata(
            durationSec: 42,
            mimeType: mimeType ?? 'audio/mpeg',
            sampleRate: 44100,
            channels: 2,
          ),
        );
  }
}

/// In-memory [TranscriptionRepository].
class FakeTranscriptionRepository implements TranscriptionRepository {
  FakeTranscriptionRepository({this.result});

  Result<GeneratedTranscript>? result;
  AudioAsset? lastAudio;

  @override
  Future<Result<GeneratedTranscript>> transcribe({
    required AudioAsset audio,
    String? projectId,
    String? title,
    ProjectType? projectType,
  }) async {
    lastAudio = audio;
    return result ??
        Result.ok(
          const GeneratedTranscript(
            transcriptText: 'Twinkle twinkle little star',
            modelUsed: 'gemini-fake',
            creditsUsed: 2,
          ),
        );
  }
}

/// In-memory [FormatValidationRepository]; returns [report] for every call.
class FakeFormatValidationRepository implements FormatValidationRepository {
  FakeFormatValidationRepository({
    this.report = const FormatReport(valid: true),
  });

  FormatReport report;
  String? lastText;

  @override
  Future<Result<FormatReport>> validate({
    required FormatKind kind,
    required String text,
    List<String>? characters,
    List<String>? locations,
    ProjectType? projectType,
  }) async {
    lastText = text;
    return Result.ok(report);
  }
}

/// In-memory [AudioGenerationRepository].
class FakeAudioGenerationRepository implements AudioGenerationRepository {
  FakeAudioGenerationRepository({this.songResult, this.voiceoverResult});

  Result<GeneratedAudioAsset>? songResult;
  Result<GeneratedAudioAsset>? voiceoverResult;
  final List<String> calls = [];

  @override
  Future<Result<GeneratedAudioAsset>> generateSong({
    required String lyrics,
    String songLength = 'clip',
    String style = '',
    String? projectId,
    String? title,
    ProjectType? projectType,
  }) async {
    calls.add('song:$songLength');
    return songResult ??
        const Result.ok(
          GeneratedAudioAsset(
            url: 'https://fake.store/song.mp3',
            mimeType: 'audio/mpeg',
            durationSec: 30,
            modelUsed: 'lyria-3-clip-preview',
            creditsUsed: 6,
          ),
        );
  }

  @override
  Future<Result<GeneratedAudioAsset>> generateVoiceover({
    required String scriptText,
    String voiceName = 'Kore',
    bool multiSpeaker = false,
    String? projectId,
    String? title,
  }) async {
    calls.add('voiceover:$voiceName');
    return voiceoverResult ??
        const Result.ok(
          GeneratedAudioAsset(
            url: 'https://fake.store/voice.wav',
            mimeType: 'audio/wav',
            durationSec: 12,
            modelUsed: 'gemini-3.8-flash-lite-tts',
            creditsUsed: 2,
          ),
        );
  }
}

/// In-memory [SceneRepository] that records the timeline writes.
class FakeSceneRepository implements SceneRepository {
  Result<void>? replaceResult;
  final List<List<Scene>> replaced = [];
  final List<bool> replaceIncludeMedia = [];
  final List<Scene> updated = [];
  final List<bool> updatedIncludeMedia = [];

  /// What the server "persisted" per scene id (tests set this to simulate the
  /// server-side save); absent = the server did not write the scene.
  final Map<String, Scene> stored = {};

  @override
  Future<Result<Scene?>> getScene(String projectId, String sceneId) async =>
      Result.ok(stored[sceneId]);

  @override
  Stream<List<Scene>> watchScenes(String projectId, String ownerId) =>
      Stream.value(replaced.isEmpty ? const [] : replaced.last);

  @override
  Future<Result<void>> replaceScenes(
    String projectId,
    String ownerId,
    List<Scene> scenes, {
    bool includeMedia = true,
  }) async {
    replaceIncludeMedia.add(includeMedia);
    if (replaceResult case Err<void>(:final failure)) {
      return Result.err(failure);
    }
    replaced.add(scenes);
    return const Result.ok(null);
  }

  @override
  Future<Result<Scene>> updateScene(
    Scene scene, {
    bool includeMedia = false,
  }) async {
    updated.add(scene);
    updatedIncludeMedia.add(includeMedia);
    return Result.ok(scene);
  }
}

/// In-memory [SceneRecommendationRepository].
class FakeSceneRecommendationRepository
    implements SceneRecommendationRepository {
  FakeSceneRecommendationRepository({this.result});

  Result<SceneRecommendation>? result;
  String? lastProjectId;
  String? lastProductionFlow;

  @override
  Future<Result<SceneRecommendation>> recommend({
    required String projectId,
    required String productionFlow,
    required String audioUrl,
    required String audioMimeType,
    required double audioDurationSec,
    String scriptText = '',
    String transcriptText = '',
    String concept = '',
    String visualStyle = '3D Stop-Motion Felt Storybook',
    String targetAge = 'Toddlers 2–5 yrs',
    String vocalMode = 'mixed',
    String narrationMode = 'mixed',
    String title = 'ToneCraft Video',
    List<String> castCharacterIds = const [],
    String? agentModel,
  }) async {
    lastProjectId = projectId;
    lastProductionFlow = productionFlow;
    return result ??
        Result.ok(
          SceneRecommendation(
            scenes: [
              fakeScene(id: 'scene_1', index: 0),
              fakeScene(id: 'scene_2', index: 1),
            ],
            memory: const ProjectMemory(
              worldBible: 'A felt storybook world.',
              characterContinuity: '',
              storyArcSummary: '',
            ),
            modelUsed: 'gemini-4-hydrogen',
            creditsUsed: 2,
          ),
        );
  }
}

/// In-memory [SceneDirectionRepository] (the Director Agent).
class FakeSceneDirectionRepository implements SceneDirectionRepository {
  FakeSceneDirectionRepository({this.result});

  Result<SceneDirection>? result;
  String? lastScope;
  String? lastTargetSceneId;
  String? lastCustomInstruction;
  int lastSceneCount = 0;

  @override
  Future<Result<SceneDirection>> direct({
    required String projectId,
    required List<Scene> scenes,
    required Project project,
    List<Character> characters = const [],
    String scope = 'all',
    String? targetSceneId,
    String customInstruction = '',
    String? agentModel,
  }) async {
    lastScope = scope;
    lastTargetSceneId = targetSceneId;
    lastCustomInstruction = customInstruction;
    lastSceneCount = scenes.length;
    return result ??
        Result.ok(
          SceneDirection(
            scenes: [
              fakeScene(id: 'scene_1', index: 0),
              fakeScene(id: 'scene_2', index: 1, title: 'Directed Chorus'),
            ],
            memory: const ProjectMemory(
              worldBible: 'A directed felt world.',
              characterContinuity: '',
              storyArcSummary: '',
              version: 2,
            ),
            agentNotes: 'Directed all scenes.',
            modelUsed: 'gemini-3.5-flash-lite',
            creditsUsed: 1,
          ),
        );
  }
}

/// In-memory [FrameGenerationRepository].
class FakeFrameGenerationRepository implements FrameGenerationRepository {
  FakeFrameGenerationRepository({this.result, this.failSceneIds = const {}});

  Result<GeneratedFrame>? result;

  /// Scene ids whose generation fails with a (non-fatal) model error.
  final Set<String> failSceneIds;
  final List<String> tiers = [];
  bool lastUseCurrentFrameAsBase = false;
  String? lastRepromptInstruction;
  int lastCharacterCount = 0;
  Scene? lastPreviousScene;
  String lastWorldBible = '';

  @override
  Future<Result<GeneratedFrame>> generate({
    required String tier,
    required Scene scene,
    required String aspectRatio,
    required String visualStyle,
    required String projectTitle,
    required String projectId,
    Scene? previousScene,
    String worldBible = '',
    List<Character> characters = const [],
    Map<String, CastRole> castRoles = const {},
    String? imageModel,
    String? imageSize,
    String? repromptInstruction,
    bool useCurrentFrameAsBase = false,
  }) async {
    tiers.add(tier);
    lastUseCurrentFrameAsBase = useCurrentFrameAsBase;
    lastRepromptInstruction = repromptInstruction;
    lastCharacterCount = characters.length;
    lastPreviousScene = previousScene;
    lastWorldBible = worldBible;
    if (failSceneIds.contains(scene.id)) {
      return const Result.err(
        ServerFailure('Image model did not return a starting frame.'),
      );
    }
    return result ??
        Result.ok(
          GeneratedFrame(
            frameUrl: 'https://fake.store/${scene.id}_$tier.png',
            tier: tier,
            modelUsed: 'gemini-fake-image',
            imageSize: tier == 'final' ? '2K' : '640px low-res',
            creditsUsed: tier == 'final' ? 7 : 2,
          ),
        );
  }
}

/// In-memory [VideoGenerationRepository].
class FakeVideoGenerationRepository implements VideoGenerationRepository {
  FakeVideoGenerationRepository({this.result});

  Result<GeneratedSceneVideo>? result;
  final List<String> aspectRatios = [];
  bool lastForce = false;
  Scene? lastPreviousScene;
  String lastWorldBible = '';
  String? lastResolution;
  String? lastNarrationMode;
  String? lastVideoModel;
  int lastCharacterCount = 0;

  @override
  Future<Result<GeneratedSceneVideo>> generate({
    required Scene scene,
    required String aspectRatio,
    required String visualStyle,
    required String projectTitle,
    required String projectId,
    Scene? previousScene,
    String worldBible = '',
    List<Character> characters = const [],
    Map<String, CastRole> castRoles = const {},
    String? videoModel,
    String? resolution,
    String narrationMode = 'mixed',
    bool force = false,
  }) async {
    lastNarrationMode = narrationMode;
    lastForce = force;
    aspectRatios.add(aspectRatio);
    lastPreviousScene = previousScene;
    lastWorldBible = worldBible;
    lastResolution = resolution;
    lastVideoModel = videoModel;
    lastCharacterCount = characters.length;
    final tall = aspectRatio == '9:16';
    return result ??
        Result.ok(
          GeneratedSceneVideo(
            clipUrl:
                'https://fake.store/${scene.id}_${tall ? "9x16" : "16x9"}'
                '.mp4',
            interactionId: 'int_${scene.id}_${tall ? "tall" : "wide"}',
            extendedFromPrevious: previousScene != null,
            creditsUsed: 32,
            durationSec: 8,
            modelUsed: 'gemini-omni-1.2-flash',
            resolutionUsed: resolution ?? '720p',
          ),
        );
  }
}

/// In-memory [AssemblyRepository].
class FakeAssemblyRepository implements AssemblyRepository {
  FakeAssemblyRepository({this.result});

  Result<AssembledVideo>? result;
  final List<String> formats = [];
  int lastSceneCount = 0;
  int lastCharacterCount = 0;
  bool lastBurnSubtitles = false;
  bool lastUpscale1080p = false;
  bool lastAllowAnimaticFallback = false;
  String? lastShortsMode;
  String? lastAudioUrl;
  bool lastUseClipAudio = false;
  List<AssemblyVoiceover> lastVoiceovers = const [];
  String lastMusicUrl = '';

  @override
  Future<Result<AssembledVideo>> assemble({
    required String projectId,
    required String projectTitle,
    required String audioUrl,
    required String aspectRatio,
    required List<Scene> scenes,
    List<Character> characters = const [],
    bool burnSubtitles = false,
    bool upscale1080p = false,
    bool allowAnimaticFallback = false,
    String shortsMode = 'reframe_highlights',
    bool useClipAudio = false,
    List<AssemblyVoiceover> voiceovers = const [],
    String musicUrl = '',
  }) async {
    lastUseClipAudio = useClipAudio;
    lastVoiceovers = voiceovers;
    lastMusicUrl = musicUrl;
    formats.add(aspectRatio);
    lastSceneCount = scenes.length;
    lastCharacterCount = characters.length;
    lastBurnSubtitles = burnSubtitles;
    lastUpscale1080p = upscale1080p;
    lastAllowAnimaticFallback = allowAnimaticFallback;
    lastShortsMode = shortsMode;
    lastAudioUrl = audioUrl;
    final tall = aspectRatio == '9:16';
    return result ??
        Result.ok(
          AssembledVideo(
            format: aspectRatio,
            mode: tall
                ? 'Native 9:16 AI Shorts Master'
                : '16:9 YouTube Long Master',
            url:
                'https://fake.store/outputs/${tall ? "short9x16" : "long16x9"}.mp4',
            filename: '${tall ? "short9x16" : "long16x9"}.mp4',
            durationSec: 24,
            sceneCount: scenes.length,
            renderedAt: '2026-12-11T00:00:00Z',
            isAnimaticPreview: allowAnimaticFallback,
          ),
        );
  }
}

/// In-memory [LedgerRepository].
class FakeLedgerRepository implements LedgerRepository {
  FakeLedgerRepository({this.entries = const []});

  final List<CreditLedgerEntry> entries;
  String? lastOwnerId;
  String? lastProjectId;

  @override
  Stream<List<CreditLedgerEntry>> watchLedger(
    String ownerId, {
    String? projectId,
  }) {
    lastOwnerId = ownerId;
    lastProjectId = projectId;
    final filtered = entries
        .where(
          (e) =>
              e.ownerId == ownerId &&
              (projectId == null || e.projectId == projectId),
        )
        .toList();
    return Stream.value(filtered);
  }
}

/// In-memory [AdminAllowlistRepository] that records allowlist mutations.
class FakeAdminAllowlistRepository implements AdminAllowlistRepository {
  FakeAdminAllowlistRepository({List<AllowedUser> seed = const []})
    : _users = {for (final u in seed) u.email: u};

  final Map<String, AllowedUser> _users;
  final List<AllowedUser> upserted = [];
  final List<String> removed = [];
  Result<List<AllowedUser>>? listResult;
  Result<AllowedUser>? upsertResult;

  @override
  Future<Result<List<AllowedUser>>> listAllowedUsers() async {
    if (listResult case final r?) return r;
    return Result.ok(_users.values.toList(growable: false));
  }

  @override
  Future<Result<AllowedUser>> upsertAllowedUser(AllowedUser user) async {
    if (upsertResult case final r?) return r;
    upserted.add(user);
    _users[user.email] = user;
    return Result.ok(user);
  }

  @override
  Future<Result<void>> removeAllowedUser(String email) async {
    removed.add(email);
    _users.remove(email);
    return const Result.ok(null);
  }
}

/// A planning-only scene (no ownerId/projectId — as the director returns it).
Scene fakeScene({required String id, required int index, String? title}) =>
    Scene(
      id: id,
      projectId: '',
      ownerId: '',
      index: index,
      title: title ?? 'Scene ${index + 1}',
      startSec: index * 8,
      endSec: index * 8 + 8,
      durationSec: 8,
      lyrics: 'la la la',
      sectionType: 'Verse',
      characterIds: const [],
      lipSyncIntensity: 'full_singing',
      visualPrompt: 'A cozy felt scene.',
      cameraMotion: 'slow push in',
      isRecommendedShort: false,
      shortReason: '',
      includeInShort: false,
    );

const tUser = AuthUser(
  uid: 'uid-1',
  email: 'creator@example.com',
  emailVerified: true,
  displayName: 'Creator',
);

/// Records uploads and returns a deterministic URL.
class FakeCharacterImageUploader implements CharacterImageUploader {
  final List<CharacterImageView> views = [];
  final List<String> contentTypes = [];

  @override
  Future<Result<String>> upload({
    required Uint8List bytes,
    required String ownerId,
    required String characterId,
    required CharacterImageView view,
    required String contentType,
  }) async {
    views.add(view);
    contentTypes.add(contentType);
    return Result.ok('https://fake.store/$characterId/${view.wire}.png');
  }
}

/// Minimal valid PNG header (signature + IHDR dims) that passes
/// [CharacterImagePolicy] — enough for tests; it is never decoded.
Uint8List validCharacterPng({int width = 1024, int height = 1024}) =>
    Uint8List.fromList([
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
      0,
      0,
      0,
      13,
      0x49,
      0x48,
      0x44,
      0x52,
      width >> 24,
      width >> 16 & 255,
      width >> 8 & 255,
      width & 255,
      height >> 24,
      height >> 16 & 255,
      height >> 8 & 255,
      height & 255,
    ]);

/// Records AI character/prop generations and returns a fixed image.
class FakeCharacterGenerationRepository
    implements CharacterGenerationRepository {
  final List<({String name, String prompt, String kind})> calls = [];
  List<String> lastReferences = const [];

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
    lastReferences = referenceImageUrls;
    calls.add((name: name, prompt: prompt, kind: kind));
    return Result.ok(
      GeneratedCharacter(
        referenceImageUrl: 'https://img/${name.toLowerCase()}.png',
        modelUsed: 'fake',
        styleDna: prompt,
      ),
    );
  }
}

/// In-memory locations: records creates; the live list is overridden in tests
/// through `locationsStreamProvider`.
class FakeLocationRepository implements LocationRepository {
  final List<Location> created = [];

  @override
  Future<Result<Location>> createLocation(Location location) async {
    created.add(location);
    return Result.ok(location);
  }

  @override
  Future<Result<Location>> updateLocation(Location location) async =>
      Result.ok(location);

  @override
  Future<Result<void>> deleteLocation(String id) async => const Result.ok(null);

  @override
  Stream<List<Location>> watchLocations(String ownerId) =>
      Stream.value(List.of(created));
}

/// In-memory voice-over store: records what the client wrote. Like the real
/// rules, the client can only ever write the script.
class FakeVoiceoverRepository implements VoiceoverRepository {
  final Map<String, String> scripts = {};
  final List<String> deletedScenes = [];
  int deleteAllCalls = 0;
  Result<void>? saveResult;

  @override
  Stream<List<SceneVoiceover>> watchVoiceovers(
    String projectId,
    String ownerId,
  ) => Stream.value([
    for (final e in scripts.entries)
      SceneVoiceover(sceneId: e.key, script: e.value),
  ]);

  @override
  Future<Result<void>> saveScript(
    String projectId,
    String ownerId,
    String sceneId,
    String script,
  ) async {
    if (saveResult != null) return saveResult!;
    scripts[sceneId] = script;
    return const Result.ok(null);
  }

  @override
  Future<Result<void>> deleteVoiceover(String projectId, String sceneId) async {
    deletedScenes.add(sceneId);
    scripts.remove(sceneId);
    return const Result.ok(null);
  }

  @override
  Future<Result<void>> deleteAll(String projectId, String ownerId) async {
    deleteAllCalls++;
    scripts.clear();
    return const Result.ok(null);
  }
}

/// Fake `generate_scene_voiceover`: records the request, returns [result].
class FakeSceneVoiceoverGeneration
    implements SceneVoiceoverGenerationRepository {
  Result<GeneratedSceneVoiceover>? result;
  final List<Map<String, Object?>> requests = [];

  @override
  Future<Result<GeneratedSceneVoiceover>> generate({
    required String projectId,
    required String sceneId,
    required String script,
    required List<String> cast,
    Map<String, String> voices = const {},
    int sceneDurationSec = 0,
    String? mood,
    String? title,
    String narrationMode = 'mixed',
    bool force = false,
  }) async {
    requests.add({
      'projectId': projectId,
      'sceneId': sceneId,
      'script': script,
      'cast': cast,
      'voices': voices,
      'sceneDurationSec': sceneDurationSec,
      'mood': mood,
      'force': force,
    });
    return result ??
        Result.ok(
          GeneratedSceneVoiceover(
            url: 'https://store/vo_$sceneId.mp3',
            durationSec: 6,
            voices: voices,
            fitsScene: true,
            creditsUsed: voices.length > 1 ? 4 : 2,
          ),
        );
  }
}

/// In-memory [MusicRepository]: tests seed [music] (or just a prompt).
class FakeMusicRepository implements MusicRepository {
  ProjectMusic? music;
  int deleteCalls = 0;
  Result<void>? saveResult;

  @override
  Stream<ProjectMusic?> watchMusic(String projectId, String ownerId) =>
      Stream.value(music);

  @override
  Future<Result<void>> savePrompt(
    String projectId,
    String ownerId,
    String prompt,
  ) async {
    if (saveResult != null) return saveResult!;
    music = ProjectMusic(
      prompt: prompt,
      url: music?.url,
      status: music?.status ?? 'idle',
      durationSec: music?.durationSec,
      text: music?.text ?? '',
    );
    return const Result.ok(null);
  }

  @override
  Future<Result<void>> deleteMusic(String projectId) async {
    deleteCalls++;
    music = null;
    return const Result.ok(null);
  }
}

/// In-memory [BackgroundMusicGenerationRepository] recording each request.
class FakeBackgroundMusicGeneration
    implements BackgroundMusicGenerationRepository {
  Result<GeneratedBackgroundMusic>? result;
  final List<Map<String, Object?>> requests = [];

  @override
  Future<Result<GeneratedBackgroundMusic>> generate({
    required String projectId,
    required String prompt,
    String? title,
    bool force = false,
  }) async {
    requests.add({'projectId': projectId, 'prompt': prompt, 'force': force});
    return result ??
        const Result.ok(
          GeneratedBackgroundMusic(
            url: 'https://store/music.mp3',
            durationSec: 30,
            creditsUsed: kMusicCredits,
          ),
        );
  }
}

/// In-memory [MusicPromptWriterRepository] recording each request. Set [gate] to
/// hold the reply until the test completes it.
class FakeMusicPromptWriter implements MusicPromptWriterRepository {
  Result<WrittenMusicPrompt>? result;
  Completer<void>? gate;
  final List<Map<String, Object?>> requests = [];

  @override
  Future<Result<WrittenMusicPrompt>> write({
    required String projectId,
    required String title,
    required String concept,
    required String visualStyle,
    required String targetAge,
    required List<MusicSceneBrief> scenes,
  }) async {
    requests.add({
      'projectId': projectId,
      'title': title,
      'concept': concept,
      'scenes': scenes,
    });
    await gate?.future;
    return result ??
        const Result.ok(
          WrittenMusicPrompt(
            prompt: 'AI brief: playful ukulele, 110 BPM, bright hook.',
            creditsUsed: kMusicDraftCredits,
          ),
        );
  }
}

/// In-memory [YoutubeMetadataWriterRepository] recording each request. Set
/// [result] to simulate a failure.
class FakeYoutubeMetadataWriter implements YoutubeMetadataWriterRepository {
  Result<WrittenYoutubeMetadata>? result;
  final List<Map<String, Object?>> requests = [];

  @override
  Future<Result<WrittenYoutubeMetadata>> write({
    required String projectId,
    required String title,
    required String concept,
    required String visualStyle,
    required String targetAge,
    required bool isShort,
    required int totalSeconds,
    required List<String> characters,
    required List<YoutubeSceneBrief> scenes,
  }) async {
    requests.add({
      'projectId': projectId,
      'title': title,
      'isShort': isShort,
      'totalSeconds': totalSeconds,
      'characters': characters,
      'scenes': scenes,
    });
    return result ??
        const Result.ok(
          WrittenYoutubeMetadata(
            metadata: YoutubeMetadata(
              title: 'Sleepy Moon Lullaby for Toddlers',
              description: 'A moon that cannot sleep.\nSing along!',
              tags: ['lullaby', 'sleepy moon'],
              hashtags: ['#lullaby', '#toddlers'],
              thumbnailText: 'Moon cannot sleep',
            ),
            creditsUsed: 1,
          ),
        );
  }
}

class FakeYoutubePublish implements YoutubePublishRepository {
  FakeYoutubePublish({
    this.link = const YoutubeLinkStatus(configured: true, connected: true),
  });

  YoutubeLinkStatus link;
  Result<PublishedVideo>? result;
  Result<String> connectResult = const Result.ok(
    'https://accounts.example/consent',
  );
  final List<YoutubePublishRequest> published = [];
  int connects = 0;
  int disconnects = 0;

  @override
  Future<Result<YoutubeLinkStatus>> status() async => Result.ok(link);

  @override
  Future<Result<String>> connect() async {
    connects++;
    return connectResult;
  }

  @override
  Future<Result<void>> disconnect() async {
    disconnects++;
    link = const YoutubeLinkStatus(configured: true, connected: false);
    return const Result.ok(null);
  }

  @override
  Future<Result<PublishedVideo>> publish(YoutubePublishRequest request) async {
    published.add(request);
    return result ??
        Result.ok(
          PublishedVideo(
            videoId: 'vid1',
            url: 'https://youtu.be/vid1',
            privacyStatus: request.privacy.wire,
            publishAt: request.publishAt?.toUtc().toIso8601String(),
          ),
        );
  }
}

class FakeIdeationRepository implements IdeationRepository {
  FakeIdeationRepository({this.result});

  Result<ConceptIdeation>? result;
  String? lastIdea;
  int? lastDuration;
  String? lastAudio;
  int calls = 0;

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
    calls++;
    lastIdea = idea;
    lastDuration = targetDurationSec;
    lastAudio = audioNotes;
    return result ??
        const Result.ok(
          ConceptIdeation(
            concept: 'A quiet midnight feed.',
            look: 'Pastel room, amber lamp, blue moonlight.',
            outline: [OutlineScene(title: 'Midnight', summary: 'Feeding.')],
            outlineText: '1. Midnight: Feeding.',
            cast: CastSuggestion(matches: [], newCharacters: []),
          ),
        );
  }
}
