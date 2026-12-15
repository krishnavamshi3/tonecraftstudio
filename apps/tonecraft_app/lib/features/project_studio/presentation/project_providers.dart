import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/di/core_providers.dart';
import '../../auth/presentation/auth_providers.dart';
import 'project_steps.dart' show isStoryFlow;
import '../../character_vault/presentation/character_providers.dart'
    show
        characterGenerationRepositoryProvider,
        characterRepositoryProvider,
        charactersStreamProvider,
        newCharacterId;
import '../../location_vault/presentation/location_providers.dart';
import '../data/api_assembly_repository.dart';
import '../data/api_background_music_repository.dart';
import '../data/api_music_prompt_repository.dart';
import '../data/api_youtube_metadata_repository.dart';
import '../data/api_youtube_publish_repository.dart';
import '../data/firestore_music_repository.dart';
import '../data/api_audio_generation_repository.dart';
import '../data/api_audio_probe_repository.dart';
import '../data/api_format_validation_repository.dart';
import '../data/clip_downloader.dart';
import '../data/api_frame_generation_repository.dart';
import '../data/api_scene_direction_repository.dart';
import '../data/api_scene_recommendation_repository.dart';
import '../data/api_cast_suggestion_repository.dart';
import '../data/api_ideation_repository.dart';
import '../data/api_script_generation_repository.dart';
import '../data/api_transcription_repository.dart';
import '../data/api_video_generation_repository.dart';
import '../data/api_scene_voiceover_repository.dart';
import '../data/firestore_voiceover_repository.dart';
import '../data/firebase_audio_uploader.dart';
import '../data/firestore_ledger_repository.dart';
import '../data/firestore_project_repository.dart';
import '../data/text_file_saver.dart';
import '../data/firestore_scene_repository.dart';

const _kDefaultVisualStyle = '3D Stop-Motion Felt Storybook';
const _kDefaultTargetAge = 'Toddlers 2–5 yrs';

/// Draft mode for clip generation: render cheap 360p test clips (2 credits/s)
/// instead of the project's final resolution. Session-only on purpose — it is
/// not stored on the project, so it never touches the Firestore rules.
final clipDraftModeProvider = StateProvider<bool>((ref) => false);

final projectRepositoryProvider = Provider<ProjectRepository>((ref) {
  return FirestoreProjectRepository(FirebaseFirestore.instance);
});

final scriptGenerationRepositoryProvider = Provider<ScriptGenerationRepository>(
  (ref) {
    return ApiScriptGenerationRepository(
      ref.watch(apiClientProvider),
      ref.watch(locationSupplierProvider),
    );
  },
);

final castSuggestionRepositoryProvider = Provider<CastSuggestionRepository>((
  ref,
) {
  return ApiCastSuggestionRepository(ref.watch(apiClientProvider));
});

/// Cast & places proposed by the last accepted ideation, per project. The cast
/// panel picks it up (and clears it) so the suggestions stay visible after the
/// ideate card collapses.
final ideatedCastProvider = StateProvider.family<CastSuggestion?, String>(
  (ref, projectId) => null,
);

final ideationRepositoryProvider = Provider<IdeationRepository>((ref) {
  return ApiIdeationRepository(ref.watch(apiClientProvider));
});

final audioUploaderProvider = Provider<AudioUploader>((ref) {
  return FirebaseAudioUploader(FirebaseStorage.instance);
});

final audioProbeRepositoryProvider = Provider<AudioProbeRepository>((ref) {
  return ApiAudioProbeRepository(ref.watch(apiClientProvider));
});

final transcriptionRepositoryProvider = Provider<TranscriptionRepository>((
  ref,
) {
  return ApiTranscriptionRepository(ref.watch(apiClientProvider));
});

final formatValidationRepositoryProvider = Provider<FormatValidationRepository>(
  (ref) {
    return ApiFormatValidationRepository(ref.watch(apiClientProvider));
  },
);

final clipDownloaderProvider = Provider<ClipDownloader>((ref) {
  return ShareClipDownloader();
});

final textFileSaverProvider = Provider<TextFileSaver>(
  (ref) => const ShareTextFileSaver(),
);

final audioGenerationRepositoryProvider = Provider<AudioGenerationRepository>((
  ref,
) {
  return ApiAudioGenerationRepository(ref.watch(apiClientProvider));
});

final sceneRepositoryProvider = Provider<SceneRepository>((ref) {
  return FirestoreSceneRepository(FirebaseFirestore.instance);
});

final sceneRecommendationRepositoryProvider =
    Provider<SceneRecommendationRepository>((ref) {
      return ApiSceneRecommendationRepository(
        ref.watch(apiClientProvider),
        ref.watch(locationSupplierProvider),
      );
    });

final sceneDirectionRepositoryProvider = Provider<SceneDirectionRepository>((
  ref,
) {
  return ApiSceneDirectionRepository(
    ref.watch(apiClientProvider),
    ref.watch(locationSupplierProvider),
  );
});

final frameGenerationRepositoryProvider = Provider<FrameGenerationRepository>((
  ref,
) {
  return ApiFrameGenerationRepository(
    ref.watch(apiClientProvider),
    ref.watch(locationSupplierProvider),
  );
});

final videoGenerationRepositoryProvider = Provider<VideoGenerationRepository>((
  ref,
) {
  return ApiVideoGenerationRepository(
    ref.watch(apiClientProvider),
    ref.watch(locationSupplierProvider),
  );
});

final voiceoverRepositoryProvider = Provider<VoiceoverRepository>((ref) {
  return FirestoreVoiceoverRepository(FirebaseFirestore.instance);
});

final sceneVoiceoverGenerationRepositoryProvider =
    Provider<SceneVoiceoverGenerationRepository>((ref) {
      return ApiSceneVoiceoverRepository(ref.watch(apiClientProvider));
    });

/// Live per-scene voice-overs for a project, keyed by scene id.
final voiceoversStreamProvider = StreamProvider.autoDispose
    .family<Map<String, SceneVoiceover>, String>((ref, projectId) {
      final uid = ref.watch(authStateProvider).valueOrNull?.uid;
      if (uid == null) return Stream.value(const {});
      return ref
          .watch(voiceoverRepositoryProvider)
          .watchVoiceovers(projectId, uid)
          .map((list) => {for (final v in list) v.sceneId: v});
    });

final musicRepositoryProvider = Provider<MusicRepository>((ref) {
  return FirestoreMusicRepository(FirebaseFirestore.instance);
});

final backgroundMusicGenerationRepositoryProvider =
    Provider<BackgroundMusicGenerationRepository>((ref) {
      return ApiBackgroundMusicRepository(ref.watch(apiClientProvider));
    });

final musicPromptWriterRepositoryProvider =
    Provider<MusicPromptWriterRepository>((ref) {
      return ApiMusicPromptRepository(ref.watch(apiClientProvider));
    });

final youtubeMetadataWriterRepositoryProvider =
    Provider<YoutubeMetadataWriterRepository>((ref) {
      return ApiYoutubeMetadataRepository(ref.watch(apiClientProvider));
    });

final youtubePublishRepositoryProvider = Provider<YoutubePublishRepository>((
  ref,
) {
  return ApiYoutubePublishRepository(ref.watch(apiClientProvider));
});

/// Live background-music doc for a project (null until one is started).
final musicStreamProvider = StreamProvider.autoDispose
    .family<ProjectMusic?, String>((ref, projectId) {
      final uid = ref.watch(authStateProvider).valueOrNull?.uid;
      if (uid == null) return Stream.value(null);
      return ref.watch(musicRepositoryProvider).watchMusic(projectId, uid);
    });

final assemblyRepositoryProvider = Provider<AssemblyRepository>((ref) {
  return ApiAssemblyRepository(ref.watch(apiClientProvider));
});

final ledgerRepositoryProvider = Provider<LedgerRepository>((ref) {
  return FirestoreLedgerRepository(FirebaseFirestore.instance);
});

/// Live credit-ledger entries for one project (owner-scoped), newest first.
final projectLedgerStreamProvider = StreamProvider.autoDispose
    .family<List<CreditLedgerEntry>, String>((ref, projectId) {
      final uid = ref.watch(authStateProvider).valueOrNull?.uid;
      if (uid == null) return Stream.value(const []);
      return ref
          .watch(ledgerRepositoryProvider)
          .watchLedger(uid, projectId: projectId);
    });

/// Live credit-ledger entries across ALL of the owner's projects and the global
/// vaults (owner-scoped), newest first. Feeds the dashboard summary + Usage page.
final accountLedgerStreamProvider =
    StreamProvider.autoDispose<List<CreditLedgerEntry>>((ref) {
      final uid = ref.watch(authStateProvider).valueOrNull?.uid;
      if (uid == null) return Stream.value(const []);
      return ref.watch(ledgerRepositoryProvider).watchLedger(uid);
    });

/// Live scene timeline for a project, ordered by index.
final scenesStreamProvider = StreamProvider.autoDispose
    .family<List<Scene>, String>((ref, projectId) {
      final uid = ref.watch(authStateProvider).valueOrNull?.uid;
      if (uid == null) return Stream.value(const []);
      return ref.watch(sceneRepositoryProvider).watchScenes(projectId, uid);
    });

/// Live list of the signed-in owner's projects, newest first.
final projectsStreamProvider = StreamProvider.autoDispose<List<Project>>((ref) {
  final uid = ref.watch(authStateProvider).valueOrNull?.uid;
  if (uid == null) return Stream.value(const []);
  return ref.watch(projectRepositoryProvider).watchProjects(uid);
});

/// A single project by id (one-shot).
final projectProvider = FutureProvider.autoDispose.family<Project, String>((
  ref,
  id,
) async {
  final result = await ref.watch(projectRepositoryProvider).getProject(id);
  return switch (result) {
    Ok<Project>(:final value) => value,
    Err<Project>(:final failure) => throw failure,
  };
});

/// Generate a URL-safe project id (matches firestore.rules `isValidId`).
String newProjectId() {
  final rand = Random.secure();
  final hex = List.generate(
    5,
    (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  return 'proj_$hex';
}

/// Generate a URL-safe audio asset id.
String newAudioId() {
  final rand = Random.secure();
  final hex = List.generate(
    5,
    (_) => rand.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  return 'audio_$hex';
}

String _extForMime(String mimeType) {
  if (mimeType.contains('wav')) return 'wav';
  if (mimeType.contains('ogg')) return 'ogg';
  if (mimeType.contains('mp4') || mimeType.contains('m4a')) return 'm4a';
  return 'mp3';
}

/// Create / update / delete actions for the Project Studio.
class ProjectStudioController extends AutoDisposeAsyncNotifier<void> {
  @override
  FutureOr<void> build() {}

  ProjectRepository get _repo => ref.read(projectRepositoryProvider);
  ScriptGenerationRepository get _scriptGen =>
      ref.read(scriptGenerationRepositoryProvider);
  IdeationRepository get _ideation => ref.read(ideationRepositoryProvider);

  CastSuggestionRepository get _castSuggestion =>
      ref.read(castSuggestionRepositoryProvider);
  AudioUploader get _audioUploader => ref.read(audioUploaderProvider);
  AudioProbeRepository get _audioProbe =>
      ref.read(audioProbeRepositoryProvider);
  TranscriptionRepository get _transcription =>
      ref.read(transcriptionRepositoryProvider);
  AudioGenerationRepository get _audioGen =>
      ref.read(audioGenerationRepositoryProvider);
  SceneRepository get _scenes => ref.read(sceneRepositoryProvider);
  SceneRecommendationRepository get _sceneRec =>
      ref.read(sceneRecommendationRepositoryProvider);
  SceneDirectionRepository get _sceneDirection =>
      ref.read(sceneDirectionRepositoryProvider);
  FrameGenerationRepository get _frameGen =>
      ref.read(frameGenerationRepositoryProvider);
  VideoGenerationRepository get _videoGen =>
      ref.read(videoGenerationRepositoryProvider);
  AssemblyRepository get _assembly => ref.read(assemblyRepositoryProvider);
  VoiceoverRepository get _voiceovers => ref.read(voiceoverRepositoryProvider);
  MusicRepository get _music => ref.read(musicRepositoryProvider);
  MusicPromptWriterRepository get _musicWriter =>
      ref.read(musicPromptWriterRepositoryProvider);
  BackgroundMusicGenerationRepository get _musicGen =>
      ref.read(backgroundMusicGenerationRepositoryProvider);
  SceneVoiceoverGenerationRepository get _voiceGen =>
      ref.read(sceneVoiceoverGenerationRepositoryProvider);

  /// Create a new project from the minimum a creator supplies; the rest falls
  /// back to studio defaults (matching the legacy POST /api/projects shape).
  Future<Result<Project>> create({
    required String title,
    String concept = '',
    String? visualStyle,
    String? targetAge,
    EntryMethod? entryMethod,
    ProductionFlow? productionFlow,
    ProjectType? projectType,
    NarrationMode? narrationMode,
    Deliverables deliverables = const Deliverables(),
    double? creditBudget,
    List<String> castCharacterIds = const [],
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    final now = DateTime.now();
    final project = Project(
      id: newProjectId(),
      ownerId: uid,
      title: title.trim().isEmpty ? 'Untitled Nursery Rhyme' : title.trim(),
      concept: concept.trim(),
      visualStyle: (visualStyle ?? _kDefaultVisualStyle).trim(),
      targetAge: (targetAge ?? _kDefaultTargetAge).trim(),
      entryMethod: entryMethod,
      productionFlow: productionFlow ?? projectType?.flow,
      projectType: projectType,
      // Only stories have a narration mode (songs use the vocal mode).
      narrationMode:
          (productionFlow ?? projectType?.flow) == ProductionFlow.storyVoiceover
          ? (narrationMode ?? NarrationMode.mixed)
          : null,
      creditBudget: creditBudget,
      castCharacterIds: castCharacterIds,
      deliverables: deliverables,
      approvedForGeneration: false,
      sceneCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    return _withState(() => _repo.createProject(project));
  }

  Future<Result<Project>> save(Project project) {
    return _withState(() => _repo.updateProject(project));
  }

  /// Generate song lyrics / a story script for [project] via the Studio API,
  /// then persist the draft onto the project's `scriptText`.
  Future<Result<Project>> generateScript({
    required Project project,
    required String docType,
    String? userNotes,
    List<ScriptCastMember> cast = const [],
  }) async {
    return _withState(() async {
      final draft = await _scriptGen.generate(
        docType: docType,
        title: project.title,
        concept: project.concept,
        visualStyle: project.visualStyle,
        targetAge: project.targetAge,
        vocalMode: project.vocalMode?.wire ?? 'mixed',
        narrationMode: project.effectiveNarrationMode.wire,
        userNotes: userNotes,
        projectId: project.id,
        cast: cast,
      );
      return switch (draft) {
        Ok<GeneratedScript>(:final value) => await _repo.updateProject(
          project.copyWith(scriptText: value.scriptText),
        ),
        Err<GeneratedScript>(:final failure) => Result.err(failure),
      };
    });
  }

  /// Upload a picked audio file to Storage, probe its metadata (best-effort),
  /// and attach the resulting [AudioAsset] to [project].
  Future<Result<Project>> uploadAudio({
    required Project project,
    required Uint8List bytes,
    required String originalName,
    required String mimeType,
  }) async {
    return _withState(() async {
      final audioId = newAudioId();
      final filename = '$audioId.${_extForMime(mimeType)}';

      final uploaded = await _audioUploader.upload(
        bytes: bytes,
        ownerId: project.ownerId,
        projectId: project.id,
        filename: filename,
        contentType: mimeType,
      );

      return switch (uploaded) {
        Err<String>(:final failure) => Result.err(failure),
        Ok<String>(:final value) => await _attachAudio(
          project: project,
          audioId: audioId,
          filename: filename,
          originalName: originalName,
          url: value,
          mimeType: mimeType,
        ),
      };
    });
  }

  Future<Result<Project>> _attachAudio({
    required Project project,
    required String audioId,
    required String filename,
    required String originalName,
    required String url,
    required String mimeType,
  }) async {
    // Probe is best-effort: if ffprobe is unavailable the asset still attaches
    // (durationSec 0 until a later probe fills it in).
    final probed = await _audioProbe.probe(url: url, mimeType: mimeType);
    final meta = switch (probed) {
      Ok<AudioMetadata>(:final value) => value,
      Err<AudioMetadata>() => AudioMetadata(durationSec: 0, mimeType: mimeType),
    };
    final tooLong = project.projectType?.durationProblem(meta.durationSec);
    if (tooLong != null) return Result.err(ValidationFailure(tooLong));

    final asset = AudioAsset(
      id: audioId,
      filename: filename,
      originalName: originalName,
      url: url,
      durationSec: meta.durationSec,
      mimeType: meta.mimeType,
      sampleRate: meta.sampleRate,
      channels: meta.channels,
      isSample: false,
    );
    return _repo.updateProject(project.copyWith(audio: asset));
  }

  /// Transcribe the project's attached audio and persist `transcriptText`.
  Future<Result<Project>> transcribe(Project project) async {
    final audio = project.audio;
    if (audio == null) {
      return const Result.err(
        ValidationFailure('Upload audio before transcribing.'),
      );
    }
    return _withState(() async {
      final result = await _transcription.transcribe(
        audio: audio,
        projectId: project.id,
        title: project.title,
        projectType: project.projectType,
      );
      return switch (result) {
        Ok<GeneratedTranscript>(:final value) => await _repo.updateProject(
          // Prefer the timed ToneCraft Transcript Format; fall back to the
          // legacy text when the server predates it.
          project.copyWith(
            transcriptText: value.tctText.isNotEmpty
                ? value.tctText
                : value.transcriptText,
          ),
        ),
        Err<GeneratedTranscript>(:final failure) => Result.err(failure),
      };
    });
  }

  /// Persist hand-edited or uploaded lyrics.
  Future<Result<Project>> saveLyrics(Project project, String text) {
    return _withState(
      () => _repo.updateProject(
        project.copyWith(
          scriptText: text.trim(),
          // The script's Look line is the project's look & continuity bible.
          agentMemory: ProjectMemory.withLook(
            project.agentMemory,
            scriptLook(text),
          ),
        ),
      ),
    );
  }

  /// Develop a rough [idea] into one reviewable package: refined concept, look
  /// & continuity bible, scene outline, cast and places. Nothing is saved until
  /// the creator accepts it with [acceptIdeation].
  Future<Result<ConceptIdeation>> ideateConcept({
    required Project project,
    required String idea,
    required List<Character> candidates,
    int? targetDurationSec,
    String audioNotes = '',
    List<String> castNames = const [],
    List<Location> places = const [],
  }) {
    if (idea.trim().isEmpty) {
      return Future.value(
        const Result.err(ValidationFailure('Describe your idea first.')),
      );
    }
    return _withState(
      () => _ideation.ideate(
        idea: idea.trim(),
        title: project.title,
        visualStyle: project.visualStyle,
        targetAge: project.targetAge,
        targetDurationSec: targetDurationSec,
        audioNotes: audioNotes,
        narrationMode: project.effectiveNarrationMode.wire,
        projectId: project.id,
        existingCast: castNames,
        places: places,
        candidates: [
          for (final c in candidates)
            CastCandidate(
              id: c.id,
              name: c.name,
              tag: c.handle,
              styleDna: c.styleDna,
            ),
        ],
      ),
    );
  }

  /// Store what the creator accepted: the refined concept, the look bible
  /// (`agentMemory.worldBible`) and the outline (`agentMemory.storyArcSummary`,
  /// which the first script draft is told to follow).
  Future<Result<Project>> acceptIdeation(
    Project project, {
    required String concept,
    required String look,
    required String outlineText,
  }) {
    final base = project.agentMemory;
    final withLook = ProjectMemory.withLook(base, look);
    final memory = ProjectMemory(
      worldBible: withLook?.worldBible ?? base?.worldBible ?? '',
      characterContinuity: base?.characterContinuity ?? '',
      storyArcSummary: outlineText.trim().isEmpty
          ? (base?.storyArcSummary ?? '')
          : outlineText.trim(),
      userDirectives: base?.userDirectives ?? '',
      sceneContinuityLog: base?.sceneContinuityLog ?? '',
      version: base?.version ?? 1,
    );
    return _withState(
      () => _repo.updateProject(
        project.copyWith(
          concept: concept.trim().isEmpty ? project.concept : concept.trim(),
          agentMemory: memory,
        ),
      ),
    );
  }

  /// Ask the AI which characters the project's concept needs and which of the
  /// creator's [candidates] (global characters not yet in the cast) fit. Nothing
  /// is saved — the creator reviews the proposal and then edits the cast freely.
  Future<Result<CastSuggestion>> suggestCast({
    required Project project,
    required List<Character> candidates,
    List<String> castNames = const [],
    List<Location> places = const [],
  }) {
    final hasScript = project.scriptText?.trim().isNotEmpty ?? false;
    if (project.concept.trim().isEmpty && !hasScript) {
      return Future.value(
        const Result.err(
          ValidationFailure('Add a concept to the project first.'),
        ),
      );
    }
    return _withState(
      () => _castSuggestion.suggest(
        title: project.title,
        concept: project.concept,
        visualStyle: project.visualStyle,
        targetAge: project.targetAge,
        projectId: project.id,
        scriptText: project.scriptText,
        existingCast: castNames,
        places: places,
        candidates: [
          for (final c in candidates)
            CastCandidate(
              id: c.id,
              name: c.name,
              tag: c.handle,
              styleDna: c.styleDna,
            ),
        ],
      ),
    );
  }

  /// Check a story script against the ToneCraft Script Format and the project's
  /// cast (free, no model call). Nothing is saved.
  Future<Result<FormatReport>> checkScript(
    String text,
    List<Character> cast, {
    ProjectType? projectType,
  }) {
    return ref
        .read(formatValidationRepositoryProvider)
        .validate(
          kind: FormatKind.script,
          text: text,
          projectType: projectType,
          // Names AND '@Tags' both resolve (server normalizes the '@').
          characters: [
            for (final c in cast) ...[c.name, c.handle],
          ],
          locations: [
            for (final l in ref.read(locationSupplierProvider)()) l.tag,
          ],
        );
  }

  /// Validate, then save the script only when it is valid. Returns the report so
  /// the UI can show line-numbered problems.
  Future<Result<FormatReport>> saveScript(
    Project project,
    String text,
    List<Character> cast,
  ) async {
    final report = await checkScript(
      text,
      cast,
      projectType: project.projectType,
    );
    if (report case Ok<FormatReport>(:final value) when value.valid) {
      final saved = await _withState(
        () => _repo.updateProject(project.copyWith(scriptText: text.trim())),
      );
      if (saved case Err<Project>(:final failure)) {
        return Result.err(failure);
      }
    }
    return report;
  }

  /// Ask the AI to ideate a story script in the ToneCraft format from the
  /// project's concept and cast. Not saved: the creator reviews/edits it, and
  /// it is validated on save.
  Future<Result<GeneratedScript>> ideateStoryScript({
    required Project project,
    required List<ScriptCastMember> cast,
    String? userNotes,
    String? currentScript,
  }) => _ideate(
    docType: 'storyscript',
    project: project,
    cast: cast,
    userNotes: userNotes,
    current: currentScript,
  );

  /// Ask the AI to ideate song/rhyme lyrics from the project's concept. Not
  /// saved: the creator reviews/edits them, then saves with [saveLyrics].
  Future<Result<GeneratedScript>> ideateLyrics({
    required Project project,
    List<ScriptCastMember> cast = const [],
    String? userNotes,
    String? currentLyrics,
  }) => _ideate(
    docType: 'lyric',
    project: project,
    cast: cast,
    userNotes: userNotes,
    current: currentLyrics,
  );

  /// The concept, plus the approved outline on a first draft so the script
  /// follows the scenes the creator accepted (a revision already has them).
  String _conceptWithOutline(Project project, {required bool revising}) {
    final outline = project.agentMemory?.storyArcSummary.trim() ?? '';
    if (revising || outline.isEmpty) return project.concept;
    return '${project.concept}\n\nAPPROVED SCENE OUTLINE (follow it scene by '
        'scene, keeping its camera, mood, audio and enter/exit continuity):\n'
        '$outline';
  }

  Future<Result<GeneratedScript>> _ideate({
    required String docType,
    required Project project,
    required List<ScriptCastMember> cast,
    String? userNotes,
    String? current,
  }) {
    return _withState(
      () => _scriptGen.generate(
        docType: docType,
        title: project.title,
        concept: _conceptWithOutline(
          project,
          revising: current != null || docType != 'storyscript',
        ),
        visualStyle: project.visualStyle,
        targetAge: project.targetAge,
        vocalMode: project.vocalMode?.wire ?? 'mixed',
        narrationMode: project.effectiveNarrationMode.wire,
        userNotes: userNotes,
        currentScript: current,
        projectId: project.id,
        cast: cast,
      ),
    );
  }

  /// Build the scene timeline from the project's validated script — free and
  /// deterministic (no AI): each script scene becomes a timeline scene with its
  /// duration, characters, visual prompt (who does what, when), spoken lines,
  /// audio direction and camera. Overwrites the timeline.
  Future<Result<List<Scene>>> buildScenesFromScript({
    required Project project,
    required List<Character> cast,
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    final script = project.scriptText ?? '';
    if (!isTcsText(script)) {
      return const Result.err(
        ValidationFailure('Save a valid script before building scenes.'),
      );
    }
    return _withState(() async {
      final res = await checkScript(
        script,
        cast,
        projectType: project.projectType,
      );
      if (res case Err<FormatReport>(:final failure)) {
        return Result.err(failure);
      }
      final report = (res as Ok<FormatReport>).value;
      if (!report.valid || report.scenes.isEmpty) {
        return Result.err(
          ValidationFailure(
            report.issues.isEmpty
                ? 'The script has no scenes.'
                : 'The script no longer validates: ${report.issues.first}',
          ),
        );
      }
      // Groups this project can use (Global or its own), by id -> member ids.
      final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
      final groups = {
        for (final c in [...cast, ...all])
          if (c.isGroup && (c.isGlobal || c.projectId == project.id))
            c.id: c.memberCharacterIds,
      };
      final scenes = scenesFromScript(
        projectId: project.id,
        ownerId: uid,
        scenes: report.scenes,
        groups: groups,
        // Scripts may name a character by display name or by '@Tag' (the
        // validator reports the bare tag, e.g. 'MimiKitchen'): accept both.
        characterIdsByName: {
          for (final c in cast) ...{
            c.name.trim().toLowerCase(): c.id,
            if (c.handle.isNotEmpty)
              c.handle.replaceFirst('@', '').toLowerCase(): c.id,
          },
        },
      );
      final saved = await _scenes.replaceScenes(project.id, uid, scenes);
      if (saved case Err<void>(:final failure)) {
        return Result.err(failure);
      }
      // The timeline was replaced (a confirmed action): the old scenes' voice-
      // overs no longer belong to these scenes (ids are reused), so clear them.
      await _voiceovers.deleteAll(project.id, uid);
      await _repo.updateProject(project.copyWith(sceneCount: scenes.length));
      return Result.ok(scenes);
    });
  }

  /// Validate an edited transcript with the server and save it only when it is
  /// valid. Returns the report so the UI can show line-numbered issues.
  Future<Result<FormatReport>> saveTranscript(
    Project project,
    String text,
  ) async {
    final report = await ref
        .read(formatValidationRepositoryProvider)
        .validate(kind: FormatKind.transcript, text: text);
    if (report case Ok<FormatReport>(:final value) when value.valid) {
      final saved = await _withState(
        () => _repo.updateProject(project.copyWith(transcriptText: text)),
      );
      if (saved case Err<Project>(:final failure)) {
        return Result.err(failure);
      }
    }
    return report;
  }

  /// Generate a song from the project's lyrics (scriptText) and attach it.
  Future<Result<Project>> generateSong(
    Project project, {
    String songLength = 'clip',
  }) async {
    final lyrics = project.scriptText?.trim() ?? '';
    if (lyrics.isEmpty) {
      return const Result.err(ValidationFailure('Generate song lyrics first.'));
    }
    return _withState(() async {
      final result = await _audioGen.generateSong(
        lyrics: lyrics,
        songLength: songLength,
        style: project.visualStyle,
        projectId: project.id,
        title: project.title,
        projectType: project.projectType,
      );
      return _attachGeneratedAudio(
        project,
        result,
        originalName: 'Generated song',
      );
    });
  }

  /// Generate a voice-over from the project's story script and attach it.
  Future<Result<Project>> generateVoiceover(
    Project project, {
    String voiceName = 'Kore',
    bool multiSpeaker = false,
  }) async {
    final script = project.scriptText?.trim() ?? '';
    if (script.isEmpty) {
      return const Result.err(
        ValidationFailure('Generate a story script first.'),
      );
    }
    return _withState(() async {
      final result = await _audioGen.generateVoiceover(
        scriptText: script,
        voiceName: voiceName,
        multiSpeaker: multiSpeaker,
        projectId: project.id,
        title: project.title,
      );
      return _attachGeneratedAudio(
        project,
        result,
        originalName: 'Generated voice-over',
      );
    });
  }

  Future<Result<Project>> _attachGeneratedAudio(
    Project project,
    Result<GeneratedAudioAsset> result, {
    required String originalName,
  }) async {
    return switch (result) {
      Err<GeneratedAudioAsset>(:final failure) => Result.err(failure),
      Ok<GeneratedAudioAsset>(:final value)
          when project.projectType?.durationProblem(value.durationSec) !=
              null =>
        Result.err(
          ValidationFailure(
            project.projectType!.durationProblem(value.durationSec)!,
          ),
        ),
      Ok<GeneratedAudioAsset>(:final value) => await _repo.updateProject(
        project.copyWith(
          audio: AudioAsset(
            id: newAudioId(),
            filename: value.url.split('/').last,
            originalName: originalName,
            url: value.url,
            durationSec: value.durationSec,
            mimeType: value.mimeType,
            isSample: false,
          ),
        ),
      ),
    };
  }

  /// Block generation while any '@Tag' in [texts] is not a known character or
  /// location (see [unresolvedTagFailure]).
  Failure? _unknownTags(Iterable<String> texts, {String? projectId}) =>
      unresolvedTagFailure(
        texts,
        projectId: projectId,
        characters: ref.read(charactersStreamProvider),
        locations: ref.read(locationsStreamProvider),
      );

  /// Ask the AI director to plan the scene timeline from the project's audio +
  /// script, persist the scenes to the subcollection, and update `sceneCount`.
  /// Director memory persistence (project.agentMemory) is a later refinement.
  Future<Result<List<Scene>>> recommendScenes(Project project) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    final audio = project.audio;
    if (audio == null || audio.url.isEmpty) {
      return const Result.err(
        ValidationFailure('Add audio before recommending scenes.'),
      );
    }
    final unknown = _unknownTags([
      project.scriptText ?? '',
    ], projectId: project.id);
    if (unknown != null) return Result.err(unknown);
    return _withState(() async {
      final recommended = await _sceneRec.recommend(
        projectId: project.id,
        productionFlow: project.productionFlow?.wire ?? 'song_lyrics',
        audioUrl: audio.url,
        audioMimeType: audio.mimeType,
        audioDurationSec: audio.durationSec,
        scriptText: project.scriptText ?? '',
        transcriptText: project.transcriptText ?? '',
        concept: project.concept,
        visualStyle: project.visualStyle,
        targetAge: project.targetAge,
        vocalMode: project.vocalMode?.wire ?? 'mixed',
        narrationMode: project.effectiveNarrationMode.wire,
        title: project.title,
        castCharacterIds: project.castCharacterIds,
      );
      if (recommended case Err<SceneRecommendation>(:final failure)) {
        return Result.err(failure);
      }
      final rec = (recommended as Ok<SceneRecommendation>).value;
      final scenes = rec.scenes
          .map((s) => s.copyWith(ownerId: uid, projectId: project.id))
          .toList(growable: false);

      final saved = await _scenes.replaceScenes(project.id, uid, scenes);
      if (saved case Err<void>(:final failure)) {
        return Result.err(failure);
      }
      // The timeline was replaced (a confirmed action): the old scenes' voice-
      // overs no longer belong to these scenes (ids are reused), so clear them.
      await _voiceovers.deleteAll(project.id, uid);
      // Sync sceneCount + persist the director's memory onto the project, so
      // frame generation gets world-bible continuity across sessions. The
      // timeline stream remains the source of truth for the scenes themselves.
      await _repo.updateProject(
        project.copyWith(
          sceneCount: scenes.length,
          agentMemory: ProjectMemory.withLook(
            rec.memory,
            scriptLook(project.scriptText ?? ''),
          ),
        ),
      );
      return Result.ok(scenes);
    });
  }

  /// Build a free, instant scene timeline locally (no AI, **0 credits**) from the
  /// project's audio duration + cast, and persist it — the migrated equivalent
  /// of the legacy "Build Local Beat-Grid Timeline". Overwrites the timeline.
  Future<Result<List<Scene>>> buildLocalTimeline({
    required Project project,
    List<Character> characters = const [],
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    final audio = project.audio;
    if (audio == null || audio.url.isEmpty) {
      return const Result.err(
        ValidationFailure(
          'Add audio first — the beat grid chunks the track into scenes.',
        ),
      );
    }
    return _withState(() async {
      final scenes = buildLocalBeatGrid(
        projectId: project.id,
        ownerId: uid,
        durationSec: audio.durationSec,
        concept: project.concept,
        cast: _resolveCast(project, characters),
        castRoles: project.castRoles,
        vocalMode: project.vocalMode?.wire ?? 'mixed',
      );
      final saved = await _scenes.replaceScenes(project.id, uid, scenes);
      if (saved case Err<void>(:final failure)) {
        return Result.err(failure);
      }
      // The timeline was replaced (a confirmed action): the old scenes' voice-
      // overs no longer belong to these scenes (ids are reused), so clear them.
      await _voiceovers.deleteAll(project.id, uid);
      await _repo.updateProject(project.copyWith(sceneCount: scenes.length));
      return Result.ok(scenes);
    });
  }

  /// Run the server-side Project Director Agent over the current timeline (the
  /// migrated `agent-direct`). [scope] is 'all' (re-direct every scene) or
  /// 'single' (refine only [targetSceneId]); an optional [customInstruction]
  /// steers the pass. The Function returns the full patched timeline + a
  /// version-bumped memory, which we persist. Costs credits (AI).
  Future<Result<SceneDirection>> directScenes({
    required Project project,
    required List<Scene> scenes,
    List<Character> characters = const [],
    String scope = 'all',
    String? targetSceneId,
    String customInstruction = '',
  }) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    if (scenes.isEmpty) {
      return const Result.err(
        ValidationFailure(
          'Build a scene timeline before running the Director Agent.',
        ),
      );
    }
    final unknown = _unknownTags([
      project.scriptText ?? '',
      for (final s in scenes) s.visualPrompt,
      customInstruction,
    ], projectId: project.id);
    if (unknown != null) return Result.err(unknown);
    return _withState(() async {
      final directed = await _sceneDirection.direct(
        projectId: project.id,
        scenes: scenes,
        project: project,
        characters: characters,
        scope: scope,
        targetSceneId: targetSceneId,
        customInstruction: customInstruction,
      );
      if (directed case Err<SceneDirection>(:final failure)) {
        return Result.err(failure);
      }
      final direction = (directed as Ok<SceneDirection>).value;
      // The director refines the plan but does not write animation beats: keep
      // what each scene already had, and fill any blank camera/animation.
      final before = {for (final s in scenes) s.id: s};
      final patched = direction.scenes
          .map(
            (s) => s
                .copyWith(
                  ownerId: uid,
                  projectId: project.id,
                  animationPrompt: s.animationPrompt.isEmpty
                      ? before[s.id]?.animationPrompt
                      : null,
                )
                .withMotionDefaults(),
          )
          .toList(growable: false);

      // Refining prompts must leave generated frames/clips exactly as stored.
      final saved = await _scenes.replaceScenes(
        project.id,
        uid,
        patched,
        includeMedia: false,
      );
      if (saved case Err<void>(:final failure)) {
        return Result.err(failure);
      }
      await _repo.updateProject(
        project.copyWith(
          sceneCount: patched.length,
          agentMemory: ProjectMemory.withLook(
            direction.memory,
            scriptLook(project.scriptText ?? ''),
          ),
        ),
      );
      return Result.ok(direction);
    });
  }

  /// Cast for the local grid: the project's chosen cast, or the first three
  /// available characters as a fallback (mirrors the legacy `activeCast`).
  List<Character> _resolveCast(Project project, List<Character> characters) {
    if (characters.isEmpty) return const [];
    final cast = characters
        .where((c) => project.castCharacterIds.contains(c.id))
        .toList();
    return cast.isNotEmpty ? cast : characters.take(3).toList();
  }

  /// Generate a starting keyframe for [scene] (draft = cheap preview, final =
  /// model/size-selected), then persist the URL + status onto the scene. A
  /// [repromptInstruction] refines the existing draft and bumps the history.
  Future<Result<Scene>> generateFrame({
    required Scene scene,
    required Project project,
    required String tier,
    Scene? previousScene,
    List<Character> characters = const [],
    String? repromptInstruction,
    String? imageModel,
  }) {
    return _withState(
      () => _frameCore(
        scene: scene,
        project: project,
        tier: tier,
        previousScene: previousScene,
        characters: characters,
        repromptInstruction: repromptInstruction,
        imageModel: imageModel,
      ),
    );
  }

  void _setBatch(BatchRun? run) =>
      ref.read(batchRunProvider.notifier).state = run;

  void _setClipRun(String sceneId, FrameRun? run) {
    final next = {...ref.read(clipRunsProvider)};
    run == null ? next.remove(sceneId) : next[sceneId] = run;
    ref.read(clipRunsProvider.notifier).state = next;
  }

  void _setRun(String sceneId, FrameRun? run) {
    final next = {...ref.read(frameRunsProvider)};
    run == null ? next.remove(sceneId) : next[sceneId] = run;
    ref.read(frameRunsProvider.notifier).state = next;
  }

  /// Generates + saves one frame and records its progress/result in
  /// [frameRunsProvider] so the scene card can show it.
  Future<Result<Scene>> _frameCore({
    required Scene scene,
    required Project project,
    required String tier,
    Scene? previousScene,
    List<Character> characters = const [],
    String? repromptInstruction,
    String? imageModel,
  }) async {
    _setRun(scene.id, FrameRun(FrameRunStatus.running, tier: tier));
    final res = await _frameCoreInner(
      scene: scene,
      project: project,
      tier: tier,
      previousScene: previousScene,
      characters: characters,
      repromptInstruction: repromptInstruction,
      imageModel: imageModel,
    );
    _setRun(scene.id, switch (res) {
      Ok<Scene>() => FrameRun(FrameRunStatus.done, tier: tier),
      Err<Scene>(:final failure) => FrameRun(
        FrameRunStatus.failed,
        tier: tier,
        message: failure.message,
      ),
    });
    return res;
  }

  Future<Result<Scene>> _frameCoreInner({
    required Scene scene,
    required Project project,
    required String tier,
    Scene? previousScene,
    List<Character> characters = const [],
    String? repromptInstruction,
    String? imageModel,
  }) async {
    // Refuse before spending credits: a tag that is neither a character nor a
    // place (project or global) would give a wrong image.
    final unknown = _unknownTags([
      scene.visualPrompt,
      scene.lyrics,
      repromptInstruction ?? '',
    ], projectId: project.id);
    if (unknown != null) {
      return Result.err(
        ValidationFailure(
          'Scene ${scene.index}: ${unknown.message} Use Edit to fix it, then try again.',
          code: unknown.code,
        ),
      );
    }
    final isFinal = tier == 'final';
    final reprompting = repromptInstruction != null && scene.hasDraftFrame;
    // The character image is what keeps a character consistent; without one
    // the model invents a look, so refuse before spending credits.
    final imageless = [
      for (final c in characters)
        if (c.images.isEmpty) c.name,
    ];
    if (imageless.isNotEmpty) {
      return Result.err(
        ValidationFailure(
          'Scene ${scene.index}: add an image for ${imageless.join(', ')} '
          'first — the character image is used to keep them consistent in '
          'every frame and video.',
        ),
      );
    }
    await ref.read(sceneImageModelProvider(sceneKey(scene)).notifier).ready;
    final res = await _frameGen.generate(
      tier: tier,
      scene: scene,
      aspectRatio: primaryRatio(project),
      visualStyle: project.visualStyle,
      projectTitle: project.title,
      projectId: project.id,
      worldBible: project.agentMemory?.worldBible ?? '',
      previousScene: previousScene,
      characters: characters,
      castRoles: project.castRoles,
      imageModel:
          imageModel ??
          knownModel(
            ref.read(sceneImageModelProvider(sceneKey(scene))),
            kImageModelOptions,
          ) ??
          project.deliverables.imageModel,
      imageSize: project.deliverables.imageSize,
      repromptInstruction: repromptInstruction,
      useCurrentFrameAsBase: reprompting,
    );
    if (res case Err<GeneratedFrame>(:final failure)) {
      return Result.err(failure);
    }
    final frame = (res as Ok<GeneratedFrame>).value;
    // Server-side save: use what it wrote; fall back to our own write only if it
    // did not (e.g. an older deploy).
    final server = await _storedScene(scene);
    if (server != null &&
        (isFinal ? server.finalFrameUrl : server.draftFrameUrl) ==
            frame.frameUrl) {
      return Result.ok(server);
    }
    final base = server ?? scene;
    final history = reprompting
        ? base.repromptHistoryCount + 1
        : base.repromptHistoryCount;
    final updated = isFinal
        ? base.copyWith(
            finalFrameUrl: frame.frameUrl,
            finalFrameStatus: 'ready',
            finalFrameSize: frame.imageSize,
            repromptHistoryCount: history,
          )
        : base.copyWith(
            draftFrameUrl: frame.frameUrl,
            draftFrameStatus: 'ready',
            repromptHistoryCount: history,
          );
    return _scenes.updateScene(updated, includeMedia: true);
  }

  /// Generate draft starting frames for every scene in [scenes], one after the
  /// other (each frame uses the previous scene's keyframe for continuity).
  /// Scenes that already have a draft are skipped unless [redo]. A scene that fails
  /// (e.g. the model returned no image) is recorded and the run moves on;
  /// budget, rate-limit, auth and network failures stop it.
  Future<Result<BatchFrameOutcome>> generateDraftFrames({
    required Project project,
    required List<Scene> scenes,
    required List<Character> allCharacters,
    bool redo = false,
    void Function(int done, int total)? onProgress,
  }) => _generateFrames(
    tier: 'draft',
    project: project,
    scenes: scenes,
    allCharacters: allCharacters,
    redo: redo,
    onProgress: onProgress,
  );

  /// Same as [generateDraftFrames] but for the final starting frames.
  Future<Result<BatchFrameOutcome>> generateFinalFrames({
    required Project project,
    required List<Scene> scenes,
    required List<Character> allCharacters,
    bool redo = false,
    void Function(int done, int total)? onProgress,
  }) => _generateFrames(
    tier: 'final',
    project: project,
    scenes: scenes,
    allCharacters: allCharacters,
    redo: redo,
    onProgress: onProgress,
  );

  Future<Result<BatchFrameOutcome>> _generateFrames({
    required String tier,
    required Project project,
    required List<Scene> scenes,
    required List<Character> allCharacters,
    bool redo = false,
    void Function(int done, int total)? onProgress,
  }) {
    bool has(Scene s) =>
        (tier == 'final' ? s.hasFinalFrame : s.hasDraftFrame) ||
        s.isFrameGenerating(tier);
    return _withState(() async {
      final todo = [
        for (final s in scenes)
          if (redo || !has(s)) s.id,
      ];
      for (final id in todo) {
        _setRun(id, FrameRun(FrameRunStatus.queued, tier: tier));
      }
      final label = tier == 'final' ? 'final frames' : 'draft frames';
      _setBatch(BatchRun(label: label, total: todo.length));
      var done = 0;
      var failed = 0;
      String? stoppedAt;
      Scene? prev;
      for (final original in scenes) {
        // The previous scene as it is now (just regenerated, or as stored).
        final previous = prev;
        if (!todo.contains(original.id)) {
          prev = original;
          continue;
        }
        onProgress?.call(done + failed, todo.length);
        final res = await _frameCore(
          scene: original,
          project: project,
          tier: tier,
          previousScene: previous,
          characters: sceneCastFor(original, project, allCharacters),
        );
        switch (res) {
          case Ok<Scene>(:final value):
            done++;
            prev = value;
          case Err<Scene>(:final failure):
            failed++;
            prev = original;
            // A bad reply for one scene must not sink the rest, but budget,
            // auth, rate-limit and connectivity problems would hit them all.
            if (_isBatchFatal(failure)) stoppedAt = failure.message;
        }
        _setBatch(
          ref.read(batchRunProvider)?.copyWith(done: done, failed: failed),
        );
        if (stoppedAt != null) break;
      }
      // Scenes never reached because the run stopped early: no longer queued.
      for (final id in todo) {
        if (ref.read(frameRunsProvider)[id]?.status == FrameRunStatus.queued) {
          _setRun(id, null);
        }
      }
      onProgress?.call(done + failed, todo.length);
      _setBatch(
        ref
            .read(batchRunProvider)
            ?.copyWith(
              done: done,
              failed: failed,
              finished: true,
              stoppedReason: stoppedAt,
            ),
      );
      return Result.ok(
        BatchFrameOutcome(
          total: todo.length,
          done: done,
          failed: failed,
          stoppedReason: stoppedAt,
        ),
      );
    });
  }

  static bool _isBatchFatal(Failure f) =>
      f is BudgetFailure ||
      f is AuthFailure ||
      f is PermissionFailure ||
      f is NetworkFailure ||
      (f is ServerFailure && f.status == 429);

  /// Approve every scene that has a frame and is not approved yet. Returns how
  /// many were approved.
  Future<Result<int>> approveAllFrames(List<Scene> scenes) {
    return _withState(() async {
      var count = 0;
      for (final s in scenes) {
        final hasFrame = s.hasDraftFrame || s.hasFinalFrame;
        if (!hasFrame || s.sceneApproved) continue;
        final res = await _scenes.updateScene(s.copyWith(sceneApproved: true));
        if (res case Err<Scene>(:final failure)) {
          return Result.err(failure);
        }
        count++;
      }
      return Result.ok(count);
    });
  }

  /// Render a per-scene video clip for the given [aspectRatio] ('16:9' or
  /// '9:16'), then persist the clip URL + native interaction id + status onto
  /// the scene. Requires the scene's final starting frame; a continuation scene
  /// also starts from [previousScene]'s last frame (its clip must exist first).
  Future<Result<Scene>> generateScene({
    required Scene scene,
    required Project project,
    required String aspectRatio,
    Scene? previousScene,
    List<Character> characters = const [],
    String? videoModel,
    bool force = false,
  }) async {
    // Hard rule: video is generated from the approved final starting frame
    // (never the character sheets), so no frame means no clip.
    if ((scene.finalFrameUrl ?? '').isEmpty) {
      return Result.err(
        ValidationFailure(
          'Scene ${scene.index}: generate and approve its final starting frame '
          'first — video is built from the starting frame.',
        ),
      );
    }
    final unknown = _unknownTags([
      scene.visualPrompt,
      scene.lyrics,
    ], projectId: project.id);
    if (unknown != null) {
      return Result.err(
        ValidationFailure(
          'Scene ${scene.index}: ${unknown.message} Use Edit to fix it, then try again.',
          code: unknown.code,
        ),
      );
    }
    return _withState(
      () => _clipCore(
        scene: scene,
        project: project,
        aspectRatio: aspectRatio,
        previousScene: previousScene,
        characters: characters,
        videoModel: videoModel,
        force: force,
      ),
    );
  }

  /// One clip request + persistence, without touching the notifier state (shared
  /// by [generateScene] and the batch [generateAllClips]).
  Future<Result<Scene>> _clipCore({
    required Scene scene,
    required Project project,
    required String aspectRatio,
    Scene? previousScene,
    List<Character> characters = const [],
    String? videoModel,
    bool force = false,
  }) async {
    _setClipRun(scene.id, FrameRun(FrameRunStatus.running, tier: aspectRatio));
    final res = await _clipCoreInner(
      scene: scene,
      project: project,
      aspectRatio: aspectRatio,
      previousScene: previousScene,
      characters: characters,
      videoModel: videoModel,
      force: force,
    );
    _setClipRun(scene.id, switch (res) {
      Ok<Scene>() => FrameRun(FrameRunStatus.done, tier: aspectRatio),
      Err<Scene>(:final failure) => FrameRun(
        FrameRunStatus.failed,
        tier: aspectRatio,
        message: failure.message,
      ),
    });
    return res;
  }

  Future<Result<Scene>> _clipCoreInner({
    required Scene scene,
    required Project project,
    required String aspectRatio,
    Scene? previousScene,
    List<Character> characters = const [],
    String? videoModel,
    bool force = false,
  }) async {
    final tall = aspectRatio == '9:16';
    await ref.read(sceneVideoModelProvider(sceneKey(scene)).notifier).ready;
    final res = await _videoGen.generate(
      scene: scene,
      aspectRatio: aspectRatio,
      visualStyle: project.visualStyle,
      projectTitle: project.title,
      projectId: project.id,
      worldBible: project.agentMemory?.worldBible ?? '',
      previousScene: previousScene,
      characters: characters,
      castRoles: project.castRoles,
      videoModel:
          videoModel ??
          knownModel(
            ref.read(sceneVideoModelProvider(sceneKey(scene))),
            kVideoModelOptions,
          ) ??
          project.deliverables.videoModel,
      resolution: ref.read(clipDraftModeProvider)
          ? VideoResolution.p360.wire
          : project.deliverables.resolution.wire,
      narrationMode: project.effectiveNarrationMode.wire,
      force: force,
    );
    if (res case Err<GeneratedSceneVideo>(:final failure)) {
      return Result.err(failure);
    }
    final video = (res as Ok<GeneratedSceneVideo>).value;
    // The server writes the clip onto the scene itself (so it survives the app
    // closing). Pick that up; only write it ourselves if the server did not.
    final server = await _storedScene(scene);
    if (server != null &&
        (tall ? server.clip9x16Url : server.clip16x9Url) == video.clipUrl) {
      return Result.ok(server);
    }
    final base = server ?? scene;
    final updated = tall
        ? base.copyWith(
            clip9x16Url: video.clipUrl,
            videoInteractionId9x16: video.interactionId,
            status9x16: 'ready',
          )
        : base.copyWith(
            clip16x9Url: video.clipUrl,
            videoInteractionId16x9: video.interactionId,
            status16x9: 'ready',
          );
    return _scenes.updateScene(updated, includeMedia: true);
  }

  /// The scene as stored right now (null if it can't be read or doesn't exist).
  Future<Scene?> _storedScene(Scene scene) async {
    final res = await _scenes.getScene(scene.projectId, scene.id);
    return switch (res) {
      Ok<Scene?>(:final value) => value,
      _ => null,
    };
  }

  /// "Direct all": generate the clip(s) for every scene, in order, one after
  /// another. Only scenes with an approved final starting frame are processed
  /// (the server enforces the same rule); a scene that already has a clip for a
  /// ratio is left alone. Each scene sees the previous scene as it is now, so an
  /// extending scene gets the just-rendered clip's chaining id / last frame.
  Future<Result<BatchFrameOutcome>> generateAllClips({
    required Project project,
    required List<Scene> scenes,
    required List<Character> allCharacters,
    void Function(int done, int total)? onProgress,
  }) {
    final ratios = directAllRatios(project);
    return _withState(() async {
      // Remaining = has its final frame, no clip yet, and nothing in flight on
      // the server for it (the server refuses a second concurrent run).
      bool needs(Scene s, String r) =>
          s.hasFinalFrame &&
          !(r == '9:16' ? s.hasClip9x16 : s.hasClip16x9) &&
          !s.isClipGenerating(r);
      final total = [
        for (final s in scenes)
          for (final r in ratios)
            if (needs(s, r)) 1,
      ].length;
      for (final sc in scenes) {
        for (final r in ratios) {
          if (needs(sc, r)) {
            _setClipRun(sc.id, FrameRun(FrameRunStatus.queued, tier: r));
          }
        }
      }
      _setBatch(BatchRun(label: 'video clips', total: total));
      var done = 0;
      var failed = 0;
      String? stoppedAt;
      Scene? prev;
      for (final original in scenes) {
        var current = original;
        for (final r in ratios) {
          if (!needs(current, r)) continue;
          onProgress?.call(done + failed, total);
          final res = await _clipCore(
            scene: current,
            project: project,
            aspectRatio: r,
            previousScene: prev,
            characters: sceneCastFor(current, project, allCharacters),
          );
          switch (res) {
            case Ok<Scene>(:final value):
              done++;
              current = value;
            case Err<Scene>(:final failure):
              failed++;
              if (_isBatchFatal(failure)) stoppedAt = failure.message;
          }
          _setBatch(
            ref.read(batchRunProvider)?.copyWith(done: done, failed: failed),
          );
          if (stoppedAt != null) break;
        }
        prev = current;
        if (stoppedAt != null) break;
      }
      // Clips never reached because the run stopped early: no longer queued.
      for (final sc in scenes) {
        if (ref.read(clipRunsProvider)[sc.id]?.status ==
            FrameRunStatus.queued) {
          _setClipRun(sc.id, null);
        }
      }
      onProgress?.call(done + failed, total);
      _setBatch(
        ref
            .read(batchRunProvider)
            ?.copyWith(
              done: done,
              failed: failed,
              finished: true,
              stoppedReason: stoppedAt,
            ),
      );
      return Result.ok(
        BatchFrameOutcome(
          total: total,
          done: done,
          failed: failed,
          stoppedReason: stoppedAt,
        ),
      );
    });
  }

  /// Assemble the approved scene clips + master audio into one finished MP4 for
  /// [aspectRatio] ('16:9' or '9:16'), then persist the export onto the project's
  /// matching `outputs` slot. Deliverable flags (subtitles, upscale, Shorts mode)
  /// come from the project; [allowAnimaticFallback] lets scenes without a clip
  /// render as a 0-credit storyboard still.
  Future<Result<Project>> assembleVideo({
    required Project project,
    required List<Scene> scenes,
    required String aspectRatio,
    List<Character> characters = const [],
    bool allowAnimaticFallback = false,
    List<AssemblyVoiceover> voiceovers = const [],
    String musicUrl = '',
  }) async {
    final audio = project.audio;
    final clipAudio = isStoryFlow(project);
    if (!clipAudio && (audio == null || audio.url.isEmpty)) {
      return const Result.err(
        ValidationFailure('Add audio before assembling a video.'),
      );
    }
    if (scenes.isEmpty) {
      return const Result.err(
        ValidationFailure('Plan a scene timeline before assembling.'),
      );
    }
    return _withState(() async {
      final res = await _assembly.assemble(
        projectId: project.id,
        projectTitle: project.title,
        audioUrl: audio?.url ?? '',
        useClipAudio: clipAudio,
        aspectRatio: aspectRatio,
        scenes: scenes,
        characters: characters,
        // Captions are never burned into the video (they filled the screen);
        // they ship as a separate .srt. The stored flag is ignored on purpose:
        // older projects saved it as true by default.
        burnSubtitles: false,
        upscale1080p: project.deliverables.upscaleTo1080pWithFfmpeg,
        allowAnimaticFallback: allowAnimaticFallback,
        shortsMode: project.deliverables.shortsMode.wire,
        voiceovers: voiceovers,
        musicUrl: musicUrl,
      );
      if (res case Err<AssembledVideo>(:final failure)) {
        return Result.err(failure);
      }
      final out = (res as Ok<AssembledVideo>).value;
      final output = ProjectOutput(
        url: out.url,
        filename: out.filename,
        durationSec: out.durationSec,
        mode: out.mode,
        renderedAt: out.renderedAt,
        isAnimaticPreview: out.isAnimaticPreview,
      );
      return _repo.updateProject(
        project.copyWith(
          outputs: project.outputs.withOutput(aspectRatio, output),
        ),
      );
    });
  }

  /// Set (or clear, with null) the library location a scene is set in. The tag
  /// feeds frame + clip generation for location consistency.
  Future<Result<Scene>> setSceneLocation(Scene scene, String? locationTag) {
    return _withState(
      () => _scenes.updateScene(
        locationTag == null
            ? scene.copyWith(clearLocation: true)
            : scene.copyWith(locationTag: locationTag),
      ),
    );
  }

  /// Fix small mistakes in a generated scene (title, spoken line, visual prompt,
  /// camera). Every '@Tag' must resolve to a character or location, and the
  /// characters mentioned in the prompt are added to the scene's cast so their
  /// reference images are used for its frames and clips.
  Future<Result<Scene>> editScene(
    Scene scene, {
    required String title,
    required String lyrics,
    required String visualPrompt,
    required String cameraMotion,
    String? animationPrompt,
  }) {
    return _withState(() async {
      final bad = _unknownTags([
        visualPrompt,
        lyrics,
        cameraMotion,
        animationPrompt ?? '',
      ], projectId: scene.projectId);
      if (bad != null) return Result.err(bad);
      // The text is the source of truth for who is in the scene. '@tagged'
      // characters are in; an existing cast member stays only while the text
      // still names them (by name or tag); a text with no tags leaves the cast
      // as it was. A group replaces its members.
      final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
      final usable = usableCharacters(scene.projectId, all);
      final text = '$visualPrompt\n$lyrics'.toLowerCase();
      final tagged = taggedCharacters(
        [...Tag.extract(visualPrompt), ...Tag.extract(lyrics)],
        usable,
        projectId: scene.projectId,
        preferIds: scene.characterIds.toSet(),
      );
      List<String> ids = scene.characterIds;
      if (tagged.isNotEmpty) {
        final kept = [
          for (final id in scene.characterIds)
            for (final c in usable)
              if (c.id == id &&
                  !tagged.any((t) => t.id == c.id) &&
                  (text.contains(c.name.trim().toLowerCase()) ||
                      text.contains(c.handle.toLowerCase())))
                c,
        ];
        ids = [
          for (final c in absorbGroupMembers([...kept, ...tagged])) c.id,
        ];
      }
      return _scenes.updateScene(
        scene.copyWith(
          title: title.trim(),
          lyrics: lyrics.trim(),
          visualPrompt: visualPrompt.trim(),
          cameraMotion: cameraMotion.trim(),
          animationPrompt: animationPrompt?.trim(),
          characterIds: ids,
        ),
      );
    });
  }

  /// Fold [members] (the scene's characters) into ONE new group character: the
  /// server draws them together from their main images, the group is saved to
  /// this project, and the scene swaps the members for it. Costs one image.
  Future<Result<Scene>> combineSceneCharacters({
    required Scene scene,
    required Project project,
    required List<Character> members,
  }) {
    return _withState(() async {
      final group = await _createGroup(project, members);
      if (group case Err<Character>(:final failure)) {
        return Result.err(failure);
      }
      return _scenes.updateScene(
        _withGroup(scene, (group as Ok<Character>).value, members),
      );
    });
  }

  Scene _withGroup(Scene scene, Character group, List<Character> members) {
    final gone = {for (final c in members.take(5)) c.id};
    return scene.copyWith(
      characterIds: [
        group.id,
        for (final id in scene.characterIds)
          if (!gone.contains(id)) id,
      ],
    );
  }

  /// Draw [members] together (server, one image) and save the result as a new
  /// group character in [project].
  Future<Result<Character>> _createGroup(
    Project project,
    List<Character> members,
  ) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return const Result.err(AuthFailure('You must be signed in.'));
    }
    final picked = members.take(5).toList(); // the server's reference cap
    if (picked.length < 2) {
      return const Result.err(
        ValidationFailure('Pick at least two characters to combine.'),
      );
    }
    final imageless = [
      for (final c in picked)
        if (c.mainImage == null) c.name,
    ];
    if (imageless.isNotEmpty) {
      return Result.err(
        ValidationFailure(
          'Add an image for ${imageless.join(', ')} first — the group is '
          'drawn from their images.',
        ),
      );
    }
    // A unique '@Tag' (tags are unique across characters and locations).
    final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final places = ref.read(locationsStreamProvider).valueOrNull ?? const [];
    var name = picked.map((c) => c.name).join(' & ');
    if (name.length > 100) name = '${name.substring(0, 99)}…';
    var tag = Tag.make(name);
    for (
      var n = 2;
      tag.isEmpty ||
          tagConflict(tag: tag, characters: all, locations: places) != null;
      n++
    ) {
      tag = Tag.make('${name}Group$n');
      if (n > 20) {
        return const Result.err(
          ValidationFailure('Could not find a free @tag for the group.'),
        );
      }
    }
    String brief(String s) {
      final t = s.trim().replaceAll(RegExp(r'\s+'), ' ');
      return t.length > 160 ? '${t.substring(0, 160)}…' : t;
    }

    final info =
        'A group of ${picked.length} characters together: '
        '${[for (final c in picked) '${c.handle} (${brief(c.styleDna)})'].join('; ')}.';
    final gen = await ref
        .read(characterGenerationRepositoryProvider)
        .generate(
          name: name,
          prompt: info.length > 2000 ? info.substring(0, 2000) : info,
          imageModel: 'gemini-3-pro-image',
          projectId: project.id,
          kind: 'group',
          referenceImageUrls: [for (final c in picked) c.mainImage!.url],
        );
    if (gen case Err<GeneratedCharacter>(:final failure)) {
      return Result.err(failure);
    }
    final draft = (gen as Ok<GeneratedCharacter>).value;
    final now = DateTime.now();
    final created = await ref
        .read(characterRepositoryProvider)
        .createCharacter(
          Character(
            id: newCharacterId(),
            ownerId: uid,
            projectId: project.id,
            memberCharacterIds: [for (final c in picked) c.id],
            name: name,
            tag: tag,
            source: CharacterSource.aiGenerated,
            styleDna: info.length > 2000 ? info.substring(0, 2000) : info,
            lipSyncStyle:
                'Expressive actions, playful gestures, and clear reactions responding to the rhyme.',
            accentColor: '#2563EB',
            images: [
              CharacterImage(
                url: draft.referenceImageUrl,
                view: CharacterImageView.main,
              ),
            ],
            usedInProjects: 0,
            createdAt: now,
            updatedAt: now,
          ),
        );
    if (created case Err<Character>(:final failure)) {
      return Result.err(failure);
    }
    return Result.ok((created as Ok<Character>).value);
  }

  /// One click for the whole timeline: sync every scene's characters to what
  /// its prompt names, fill any blank camera move / animation prompt, and fold any scene with more characters than the video
  /// model can hold individually into a group character. Identical casts share
  /// one group (and an existing matching group is reused), so each distinct
  /// crowd costs one image at most.
  Future<Result<SceneFixOutcome>> fixScenes({
    required Project project,
    required List<Scene> scenes,
  }) {
    return _withState(() async {
      final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
      final plan = planSceneFixes(scenes, project, all);
      final made = <String, Character>{};
      var changed = 0;
      for (final fix in plan.fixes) {
        var ids = fix.characterIds;
        if (fix.groupKey != null) {
          var group = fix.reuseGroup ?? made[fix.groupKey];
          if (group == null) {
            final created = await _createGroup(project, fix.members);
            if (created case Err<Character>(:final failure)) {
              return Result.err(
                failure is ValidationFailure || changed == 0
                    ? failure
                    : ServerFailure(
                        'Fixed $changed scene(s), then stopped: '
                        '${failure.message}',
                      ),
              );
            }
            group = (created as Ok<Character>).value;
            made[fix.groupKey!] = group;
          }
          ids = [group.id, ...fix.keepIds];
        }
        final res = await _scenes.updateScene(
          fix.scene.withMotionDefaults().copyWith(characterIds: ids),
        );
        if (res case Err<Scene>(:final failure)) return Result.err(failure);
        changed++;
      }
      return Result.ok(
        SceneFixOutcome(scenesChanged: changed, groupsCreated: made.length),
      );
    });
  }

  /// Flip a scene's review-gate approval (the timeline is the source of truth).
  Future<Result<Scene>> toggleSceneApproval(Scene scene) {
    return _withState(
      () => _scenes.updateScene(
        scene.copyWith(sceneApproved: !scene.sceneApproved),
      ),
    );
  }

  /// Remove a scene's generated output: [frames] (draft + final), [clips]
  /// (16:9 + 9:16), or both. The scene plan itself is kept, and an approved
  /// scene loses its approval when its frames go.
  Future<Result<Scene>> clearSceneContent(
    Scene scene, {
    bool frames = false,
    bool clips = false,
  }) {
    return _withState(
      () => _scenes.updateScene(
        _cleared(scene, frames, clips),
        includeMedia: true, // explicit user delete
      ),
    );
  }

  /// [clearSceneContent] for every scene in [scenes]; returns how many changed.
  Future<Result<int>> clearAllGeneratedContent(
    List<Scene> scenes, {
    bool frames = true,
    bool clips = true,
  }) {
    return _withState(() async {
      var changed = 0;
      for (final s in scenes) {
        final next = _cleared(s, frames, clips);
        if (next == s) continue;
        final res = await _scenes.updateScene(next, includeMedia: true);
        if (res case Err<Scene>(:final failure)) return Result.err(failure);
        changed++;
      }
      return Result.ok(changed);
    });
  }

  Scene _cleared(Scene s, bool frames, bool clips) => s.copyWith(
    clearDraftFrame: frames,
    clearFinalFrame: frames,
    clearClip16x9: clips,
    clearClip9x16: clips,
    sceneApproved: frames ? false : null,
  );

  Future<Result<void>> delete(String id) {
    return _withState(() => _repo.deleteProject(id));
  }

  void _setMusicRun(String projectId, FrameRun? run) {
    final next = {...ref.read(musicRunsProvider)};
    run == null ? next.remove(projectId) : next[projectId] = run;
    ref.read(musicRunsProvider.notifier).state = next;
  }

  /// Save the creator's music prompt (no generation, no credits). Only the prompt
  /// is writable by the client; the audio is server-owned.
  Future<Result<void>> saveMusicPrompt(Project project, String prompt) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) return const Result.err(AuthFailure('Sign in first.'));
    return _music.savePrompt(project.id, uid, prompt);
  }

  /// Have the AI write the music prompt from every scene and the voice-overs. Text
  /// only: nothing is generated or saved (the caller shows it for the creator to
  /// edit). Costs ~1 credit, only when it succeeds.
  Future<Result<WrittenMusicPrompt>> writeMusicPrompt({
    required Project project,
    required List<Scene> scenes,
    Map<String, SceneVoiceover> voiceovers = const {},
  }) async {
    if (scenes.isEmpty &&
        project.concept.trim().isEmpty &&
        project.title.trim().isEmpty) {
      return const Result.err(
        ValidationFailure('Add a concept or some scenes first.'),
      );
    }
    _setMusicDrafting(project.id, true);
    try {
      return await _musicWriter.write(
        projectId: project.id,
        title: project.title,
        concept: project.concept,
        visualStyle: project.visualStyle,
        targetAge: project.targetAge,
        scenes: musicSceneBriefs(scenes, voiceovers),
      );
    } finally {
      _setMusicDrafting(project.id, false);
    }
  }

  void _setMusicDrafting(String projectId, bool on) {
    final next = {...ref.read(musicDraftingProvider)};
    on ? next.add(projectId) : next.remove(projectId);
    ref.read(musicDraftingProvider.notifier).state = next;
  }

  /// Delete the project's music (prompt + audio) — a deliberate user action.
  Future<Result<void>> deleteMusic(Project project) =>
      _music.deleteMusic(project.id);

  /// Save the prompt and generate the project's background music. The server
  /// attaches the audio to the music doc itself (so a closed app can't lose it);
  /// the live stream then shows it. Progress lands in [musicRunsProvider].
  Future<Result<GeneratedBackgroundMusic>> generateBackgroundMusic({
    required Project project,
    required String prompt,
    bool force = false,
  }) async {
    final text = canonicalMusicPrompt(prompt);
    if (text.isEmpty) {
      return const Result.err(ValidationFailure('Describe the music first.'));
    }
    if (text.length > kMaxMusicPromptChars) {
      return const Result.err(
        ValidationFailure(
          'Keep the music prompt under $kMaxMusicPromptChars characters.',
        ),
      );
    }
    _setMusicRun(
      project.id,
      const FrameRun(FrameRunStatus.running, tier: 'music'),
    );
    // Keep the prompt even if generation fails, so nothing typed is lost.
    final saved = await saveMusicPrompt(project, prompt);
    if (saved case Err<void>(:final failure)) {
      _setMusicRun(
        project.id,
        FrameRun(
          FrameRunStatus.failed,
          tier: 'music',
          message: failure.message,
        ),
      );
      return Result.err(failure);
    }
    final res = await _musicGen.generate(
      projectId: project.id,
      prompt: prompt,
      title: project.title,
      force: force,
    );
    _setMusicRun(project.id, switch (res) {
      Ok<GeneratedBackgroundMusic>() => null, // the live doc shows the result
      Err<GeneratedBackgroundMusic>(:final failure) => FrameRun(
        FrameRunStatus.failed,
        tier: 'music',
        message: failure.message,
      ),
    });
    return res;
  }

  void _setVoiceRun(String sceneId, FrameRun? run) {
    final next = {...ref.read(voiceoverRunsProvider)};
    run == null ? next.remove(sceneId) : next[sceneId] = run;
    ref.read(voiceoverRunsProvider.notifier).state = next;
  }

  /// Save the creator's voice-over script for [scene] (no generation, no
  /// credits). Only the script is writable by the client; audio is server-owned.
  Future<Result<void>> saveVoiceoverScript(Scene scene, String script) async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) return const Result.err(AuthFailure('Sign in first.'));
    return _voiceovers.saveScript(scene.projectId, uid, scene.id, script);
  }

  /// Delete every voice-over in [project] — part of "delete all generated content".
  Future<Result<void>> deleteAllVoiceovers(Project project) {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) {
      return Future.value(const Result.err(AuthFailure('Sign in first.')));
    }
    return _voiceovers.deleteAll(project.id, uid);
  }

  /// Delete one scene's voice-over (script + audio) — a deliberate user action.
  Future<Result<void>> deleteVoiceover(Scene scene) =>
      _voiceovers.deleteVoiceover(scene.projectId, scene.id);

  /// Remember the voice picked for [speaker] so it sounds the same in every scene.
  Future<Result<Project>> setSpeakerVoice(
    Project project,
    String speaker,
    String voice,
  ) {
    final next = {...project.voiceCast}
      ..removeWhere((k, _) => k.toLowerCase() == speaker.toLowerCase())
      ..[speaker] = voice;
    return _repo.updateProject(project.copyWith(voiceCast: next));
  }

  /// Validate, save and generate one scene's voice-over. The server attaches the
  /// audio to the scene's voice-over doc itself (so a closed app can't lose it);
  /// the live stream then shows it. Progress lands in [voiceoverRunsProvider].
  Future<Result<GeneratedSceneVoiceover>> generateSceneVoiceover({
    required Project project,
    required Scene scene,
    required String script,
    List<Character> characters = const [],
    bool force = false,
  }) async {
    final cast = voiceoverCastNames(scene, project, characters);
    final parsed = parseVoiceover(script, cast);
    if (!parsed.isValid) {
      return Result.err(ValidationFailure(parsed.error!));
    }
    _setVoiceRun(
      scene.id,
      const FrameRun(FrameRunStatus.running, tier: 'voiceover'),
    );
    // Keep the script even if generation fails, so nothing typed is lost.
    final saved = await saveVoiceoverScript(scene, script);
    if (saved case Err<void>(:final failure)) {
      _setVoiceRun(
        scene.id,
        FrameRun(
          FrameRunStatus.failed,
          tier: 'voiceover',
          message: failure.message,
        ),
      );
      return Result.err(failure);
    }
    final res = await _voiceGen.generate(
      projectId: project.id,
      sceneId: scene.id,
      script: script,
      cast: cast,
      voices: voicesForScene(project, scene, characters, parsed.speakers),
      sceneDurationSec: scene.durationSec,
      mood: sceneMood(scene),
      title: project.title,
      narrationMode: project.effectiveNarrationMode.wire,
      force: force,
    );
    _setVoiceRun(scene.id, switch (res) {
      Ok<GeneratedSceneVoiceover>() => null, // the live doc shows the result
      Err<GeneratedSceneVoiceover>(:final failure) => FrameRun(
        FrameRunStatus.failed,
        tier: 'voiceover',
        message: failure.message,
      ),
    });
    return res;
  }

  /// Draft a script from the narrator lines for every scene that has none, so the
  /// creator can review them. Scenes that already have a script are left alone.
  Future<Result<int>> draftAllVoiceoverScripts({
    required List<Scene> scenes,
    required Map<String, SceneVoiceover> voiceovers,
  }) async {
    var drafted = 0;
    for (final sc in scenes) {
      if ((voiceovers[sc.id]?.script ?? '').trim().isNotEmpty) continue;
      final draft = draftVoiceoverScript(sc);
      if (draft.isEmpty) continue;
      final res = await saveVoiceoverScript(sc, draft);
      if (res case Err<void>(:final failure)) return Result.err(failure);
      drafted++;
    }
    return Result.ok(drafted);
  }

  /// Lengthen scenes whose narration is longer than the clip will be, so the
  /// clip is made long enough for the voice-over instead of squeezing the audio
  /// later. Only scenes without a clip change (generated media is never touched
  /// by an edit); later scenes shift so the timeline stays contiguous. Returns
  /// how many scenes changed.
  Future<Result<int>> fitScenesToVoiceovers({
    required List<Scene> scenes,
    required Map<String, SceneVoiceover> voiceovers,
  }) async {
    final fits = planSceneFits(scenes, voiceovers);
    final changed = applySceneFits(scenes, fits);
    for (final s in changed) {
      final res = await _scenes.updateScene(s);
      if (res case Err<Scene>(:final failure)) return Result.err(failure);
    }
    return Result.ok(fits.where((f) => f.fixable).length);
  }

  /// Generate every voice-over that is still missing (or whose script changed
  /// since it was voiced), in scene order. Scenes with no valid script, or one
  /// already being generated, are skipped. Stops on a budget/auth/network/rate
  /// limit; a failure on one scene doesn't stop the rest.
  Future<Result<BatchFrameOutcome>> generateRemainingVoiceovers({
    required Project project,
    required List<Scene> scenes,
    required Map<String, SceneVoiceover> voiceovers,
    required List<Character> allCharacters,
  }) {
    return _withState(() async {
      final todo = remainingVoiceoverScenes(
        project: project,
        scenes: scenes,
        voiceovers: voiceovers,
        allCharacters: allCharacters,
      );
      for (final sc in todo) {
        _setVoiceRun(
          sc.id,
          const FrameRun(FrameRunStatus.queued, tier: 'voiceover'),
        );
      }
      _setBatch(BatchRun(label: 'voice-overs', total: todo.length));
      var done = 0;
      var failed = 0;
      String? stoppedAt;
      for (final sc in todo) {
        final res = await generateSceneVoiceover(
          project: project,
          scene: sc,
          script: voiceovers[sc.id]!.script,
          characters: sceneCastFor(sc, project, allCharacters),
        );
        switch (res) {
          case Ok<GeneratedSceneVoiceover>():
            done++;
          case Err<GeneratedSceneVoiceover>(:final failure):
            failed++;
            if (_isBatchFatal(failure)) stoppedAt = failure.message;
        }
        _setBatch(
          ref.read(batchRunProvider)?.copyWith(done: done, failed: failed),
        );
        if (stoppedAt != null) break;
      }
      for (final sc in todo) {
        if (ref.read(voiceoverRunsProvider)[sc.id]?.status ==
            FrameRunStatus.queued) {
          _setVoiceRun(sc.id, null);
        }
      }
      _setBatch(
        ref
            .read(batchRunProvider)
            ?.copyWith(
              done: done,
              failed: failed,
              finished: true,
              stoppedReason: stoppedAt,
            ),
      );
      return Result.ok(
        BatchFrameOutcome(
          total: todo.length,
          done: done,
          failed: failed,
          stoppedReason: stoppedAt,
        ),
      );
    });
  }

  Future<Result<T>> _withState<T>(Future<Result<T>> Function() action) async {
    // Auto-dispose notifiers are only `read` by sheets/buttons, so nothing
    // listens during the await; hold the provider alive until state is written.
    final link = ref.keepAlive();
    try {
      state = const AsyncLoading();
      final result = await action();
      state = result.fold(
        (f) => AsyncError(f, StackTrace.current),
        (_) => const AsyncData(null),
      );
      return result;
    } finally {
      link.close();
    }
  }
}

/// The one aspect ratio a project is built in: Shorts-targeted projects (a
/// Shorts project type, or vertical-only deliverables) are 9:16; everything
/// else is 16:9. Frames and "Direct" clips both follow it.
String primaryRatio(Project project) {
  if (project.projectType?.isShort ?? false) return '9:16';
  return project.deliverables.generate16x9 ? '16:9' : '9:16';
}

/// Ratios "Direct" / "Direct all" render — just the project's primary ratio, so
/// a regular video never gets an unwanted vertical cut (and a Short never a
/// widescreen one).
List<String> directAllRatios(Project project) => [primaryRatio(project)];

enum FrameRunStatus { queued, running, done, failed }

/// Live state of the last frame generation for one scene (in memory only).
class FrameRun {
  const FrameRun(this.status, {required this.tier, this.message});

  final FrameRunStatus status;
  final String tier; // 'draft' | 'final'
  final String? message;
}

/// Frame generation progress per scene id, shown on each scene card.
final frameRunsProvider = StateProvider<Map<String, FrameRun>>(
  (ref) => const {},
);

/// Clip generation progress per scene id (tier = the aspect ratio), shown on
/// each scene card next to the frame status.
final clipRunsProvider = StateProvider<Map<String, FrameRun>>(
  (ref) => const {},
);

/// Voice-over generation progress per scene id (tier = 'voiceover').
final voiceoverRunsProvider = StateProvider<Map<String, FrameRun>>(
  (ref) => const {},
);

/// Projects whose music prompt the AI is writing right now.
final musicDraftingProvider = StateProvider<Set<String>>((ref) => const {});

/// Background-music generation progress per project id (tier = 'music').
final musicRunsProvider = StateProvider<Map<String, FrameRun>>(
  (ref) => const {},
);

/// The voice-overs to lay on an export of [scenes], in timeline order: every scene
/// whose voice-over has audio. (The server fits each to its scene, and ignores
/// ones for scenes outside the cut, e.g. non-highlight scenes of a Short.)
List<AssemblyVoiceover> voiceoverMixInputs(
  List<Scene> scenes,
  Map<String, SceneVoiceover> voiceovers,
) => [
  for (final s in scenes)
    if (voiceovers[s.id] case final v? when v.hasAudio)
      AssemblyVoiceover(
        sceneId: s.id,
        url: v.url!,
        durationSec: v.durationSec ?? 0,
      ),
];

/// Names a scene's voice-over may use besides the Narrator: the characters on
/// its cast list (or the project's cast when it has none), as the frames and
/// clips use them.
List<String> voiceoverCastNames(
  Scene scene,
  Project project,
  List<Character> all,
) => [
  for (final c in sceneCastFor(scene, project, all))
    if (c.name.trim().isNotEmpty) c.name.trim(),
];

/// The voice for each of [speakers] in [scene]: the project-wide cast (creator
/// picks + stable defaults), so a character sounds the same in every scene.
Map<String, String> voicesForScene(
  Project project,
  Scene scene,
  List<Character> all,
  List<String> speakers,
) {
  final names = <String>{
    kNarrator,
    ...voiceoverCastNames(scene, project, all),
    ...speakers,
  }.toList();
  final cast = projectVoiceCast(names, chosen: project.voiceCast);
  return {for (final sp in speakers) sp: cast[sp] ?? kVoices.first};
}

/// Voice-overs are part of the Shorts flow for now (voiceover + music under the
/// clips); regular long-form projects keep their existing audio path.
///
/// A music-only story has no spoken words at all, so it has no voice-over step.
bool voiceoverEnabled(Project project) =>
    primaryRatio(project) == '9:16' && project.effectiveNarrationMode.hasSpeech;

/// Scenes whose voice-over still has to be generated: a valid saved script and
/// either no audio yet or a script edited since it was voiced. Scenes with no
/// script, an invalid one (unknown speaker…), or one being generated right now
/// are left out — the server would refuse a second concurrent run anyway.
List<Scene> remainingVoiceoverScenes({
  required Project project,
  required List<Scene> scenes,
  required Map<String, SceneVoiceover> voiceovers,
  required List<Character> allCharacters,
}) {
  final out = <Scene>[];
  for (final sc in scenes) {
    final v = voiceovers[sc.id];
    final script = (v?.script ?? '').trim();
    if (script.isEmpty || (v?.isGenerating() ?? false)) continue;
    final cast = voiceoverCastNames(sc, project, allCharacters);
    if (!parseVoiceover(script, cast).isValid) continue;
    if (v != null && v.hasAudio && !v.isOutdated(cast)) continue;
    out.add(sc);
  }
  return out;
}

/// Estimated credits to voice [speakers] speakers' lines in one scene (mirrors
/// the server: one voice = 2, two or more = one multi-speaker call = 4).
int voiceoverCredits(int speakers) => speakers >= 2 ? 4 : 2;

/// The scene's mood ("Mood: joyful, celebratory."), used as the default delivery.
String? sceneMood(Scene scene) => moodOfScene(scene);

/// Progress of the batch action in flight (or just finished): frames or clips.
class BatchRun {
  const BatchRun({
    required this.label,
    required this.total,
    this.done = 0,
    this.failed = 0,
    this.finished = false,
    this.stoppedReason,
  });

  final String label;
  final int total;
  final int done;
  final int failed;
  final bool finished;
  final String? stoppedReason;

  BatchRun copyWith({
    int? done,
    int? failed,
    bool? finished,
    String? stoppedReason,
  }) => BatchRun(
    label: label,
    total: total,
    done: done ?? this.done,
    failed: failed ?? this.failed,
    finished: finished ?? this.finished,
    stoppedReason: stoppedReason ?? this.stoppedReason,
  );
}

final batchRunProvider = StateProvider<BatchRun?>((ref) => null);

/// Outcome of "draft all frames".
class BatchFrameOutcome {
  const BatchFrameOutcome({
    required this.total,
    required this.done,
    this.failed = 0,
    this.stoppedReason,
  });

  final int total;
  final int done;

  /// Scenes that were tried and failed (the run continued past them).
  final int failed;

  /// Why it stopped early (null = every scene was processed).
  final String? stoppedReason;
}

/// Characters to send for [scene]'s frames/clips: the ones on its character
/// list plus any '@tagged' in its visual prompt, or — when the list is empty — the project's own cast, so a scene never
/// goes to the model without character references.
List<Character> sceneCastFor(
  Scene scene,
  Project project,
  List<Character> all,
) {
  final usable = usableCharacters(project.id, all);
  final cast = project.castCharacterIds.toSet();
  final byId = {for (final c in usable) c.id: c};
  final out = <Character>[];
  // The scene's own cast first (by id — unambiguous).
  for (final id in scene.characterIds) {
    final c = byId[id];
    if (c != null && !out.any((o) => o.id == c.id)) out.add(c);
  }
  out.addAll(
    taggedCharacters(
      Tag.extract(scene.visualPrompt),
      usable,
      projectId: project.id,
      preferIds: {...out.map((c) => c.id), ...cast},
      already: out,
    ),
  );
  if (out.isNotEmpty) return absorbGroupMembers(out);
  return absorbGroupMembers(usable.where((c) => cast.contains(c.id)).toList());
}

/// One scene's planned correction (see [planSceneFixes]).
class SceneFix {
  const SceneFix({
    required this.scene,
    required this.characterIds,
    this.members = const [],
    this.keepIds = const [],
    this.groupKey,
    this.reuseGroup,
  });

  final Scene scene;

  /// The cast ids to save when no group is involved.
  final List<String> characterIds;

  /// When [groupKey] is set: the characters to fold into a group (max 5), the
  /// extra ids kept alongside it, and an existing group to reuse if one
  /// already has exactly these members.
  final List<Character> members;
  final List<String> keepIds;
  final String? groupKey;
  final Character? reuseGroup;
}

class SceneFixPlan {
  const SceneFixPlan(this.fixes);

  final List<SceneFix> fixes;

  /// Distinct groups that must be drawn (each costs one image).
  int get newGroups => {
    for (final f in fixes)
      if (f.groupKey != null && f.reuseGroup == null) f.groupKey,
  }.length;

  bool get isEmpty => fixes.isEmpty;
}

class SceneFixOutcome {
  const SceneFixOutcome({
    required this.scenesChanged,
    required this.groupsCreated,
  });

  final int scenesChanged;
  final int groupsCreated;
}

/// What "fix my scenes" would change, without touching anything: scenes whose
/// saved cast differs from what generation will actually use, and scenes with
/// more characters than the video model holds individually
/// ([kOmniMaxCharacterRefs]) that need a group.
SceneFixPlan planSceneFixes(
  List<Scene> scenes,
  Project project,
  List<Character> all,
) {
  final usable = usableCharacters(project.id, all);
  final fixes = <SceneFix>[];
  for (final scene in scenes) {
    final cast = sceneCastFor(scene, project, all);
    if (cast.length > kOmniMaxCharacterRefs) {
      final members = cast.take(5).toList();
      final ids = members.map((c) => c.id).toSet();
      final key = (ids.toList()..sort()).join('|');
      final reuse = usable
          .where(
            (g) =>
                g.isGroup &&
                g.memberCharacterIds.length == ids.length &&
                g.memberCharacterIds.toSet().containsAll(ids),
          )
          .firstOrNull;
      fixes.add(
        SceneFix(
          scene: scene,
          characterIds: [for (final c in cast) c.id],
          members: members,
          keepIds: [for (final c in cast.skip(5)) c.id],
          groupKey: key,
          reuseGroup: reuse,
        ),
      );
    } else {
      final ids = cast.isEmpty
          ? scene.characterIds
          : [for (final c in cast) c.id];
      final castChanged =
          cast.isNotEmpty && !_sameList(ids, scene.characterIds);
      if (castChanged || scene.withMotionDefaults() != scene) {
        fixes.add(SceneFix(scene: scene, characterIds: ids));
      }
    }
  }
  return SceneFixPlan(fixes);
}

bool _sameList(List<String> a, List<String> b) =>
    a.length == b.length &&
    [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((e) => e);

/// Characters a project may use: Global ones and its own.
List<Character> usableCharacters(String projectId, List<Character> all) => [
  for (final c in all)
    if (c.isGlobal || c.projectId == projectId) c,
];

/// One character per '@tag' in [tags] (skipping any already in [already]).
/// Several characters can share a handle (a Global one and a project copy, or a
/// look of the same name), so prefer one in [preferIds], then the project's
/// own, then the first — never "whichever the stream listed first".
List<Character> taggedCharacters(
  List<String> tags,
  List<Character> usable, {
  required String projectId,
  Set<String> preferIds = const {},
  List<Character> already = const [],
}) {
  final out = <Character>[];
  for (final t in tags) {
    final key = Tag.key(t);
    final matches = usable.where((c) => Tag.key(c.handle) == key).toList();
    if (matches.isEmpty) continue;
    if (matches.any(
      (m) => already.any((a) => a.id == m.id) || out.any((o) => o.id == m.id),
    )) {
      continue;
    }
    out.add(
      matches.where((c) => preferIds.contains(c.id)).firstOrNull ??
          matches.where((c) => c.projectId == projectId).firstOrNull ??
          matches.first,
    );
  }
  return out;
}

/// A group image already shows its members, so drop any member that is listed
/// alongside its group — otherwise the model gets the same character twice and
/// the scene counts more characters than it really has.
List<Character> absorbGroupMembers(List<Character> cast) {
  final covered = {for (final c in cast) ...c.memberCharacterIds};
  return [
    for (final c in cast)
      if (!covered.contains(c.id)) c,
  ];
}

final projectStudioControllerProvider =
    AutoDisposeAsyncNotifierProvider<ProjectStudioController, void>(
      ProjectStudioController.new,
    );

/// Key a scene's saved settings by project + scene (scene ids like `scene_1`
/// repeat across projects).
String sceneKey(Scene s) => '${s.projectId}/${s.id}';

/// One scene's chosen model, remembered on this device (shared preferences).
/// `null` = use the project's default. [ready] completes once the saved value
/// has been read, so generation never races the load.
class SceneModelChoice extends StateNotifier<String?> {
  SceneModelChoice(this._key) : super(null) {
    ready = _load();
  }

  final String _key;
  late final Future<void> ready;

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getString(_key);
      if (mounted && state == null && saved != null) state = saved;
    } on Object {
      // Preferences unavailable (e.g. tests) — the choice just isn't restored.
    }
  }

  Future<void> choose(String? id) async {
    state = id;
    try {
      final prefs = await SharedPreferences.getInstance();
      id == null ? await prefs.remove(_key) : await prefs.setString(_key, id);
    } on Object {
      // Not persisted; still applies for this session.
    }
  }
}

/// The model picked for one scene's frames / clips (key: [sceneKey]).
final sceneImageModelProvider =
    StateNotifierProvider.family<SceneModelChoice, String?, String>(
      (ref, key) => SceneModelChoice('scene_image_model/$key'),
    );
final sceneVideoModelProvider =
    StateNotifierProvider.family<SceneModelChoice, String?, String>(
      (ref, key) => SceneModelChoice('scene_video_model/$key'),
    );

/// [id] if it is a model we still offer, else null (a saved id may be stale).
String? knownModel(String? id, List<ModelOption> options) =>
    options.any((o) => o.id == id) ? id : null;
