import 'package:equatable/equatable.dart';

/// A `generating` media status older than this is treated as a crashed run
/// (the server's claim window is the same).
const Duration kStaleGenerating = Duration(minutes: 10);

/// A planned scene in a project's timeline. Mirrors firestore.rules
/// `isValidScene`. Lives in the `/projects/{id}/scenes/{sceneId}` subcollection.
class Scene extends Equatable {
  const Scene({
    required this.id,
    required this.projectId,
    required this.ownerId,
    required this.index,
    required this.title,
    required this.startSec,
    required this.endSec,
    required this.durationSec,
    required this.lyrics,
    required this.sectionType,
    required this.characterIds,
    required this.lipSyncIntensity,
    required this.visualPrompt,
    required this.cameraMotion,
    required this.isRecommendedShort,
    required this.shortReason,
    required this.includeInShort,
    this.ideationNotes = '',
    this.animationPrompt = '',
    this.singingCharacterId,
    this.locationTag,
    this.extendPreviousScene = false,
    this.draftFrameUrl,
    this.draftFrameStatus = 'idle',
    this.finalFrameUrl,
    this.finalFrameStatus = 'idle',
    this.finalFrameSize,
    this.repromptHistoryCount = 0,
    this.reuseSourceSceneId,
    this.sceneApproved = false,
    this.clip16x9Url,
    this.clip9x16Url,
    this.videoInteractionId16x9,
    this.videoInteractionId9x16,
    this.status16x9 = 'pending',
    this.status9x16 = 'pending',
    this.updatedAt,
  });

  final String id;
  final String projectId;
  final String ownerId;
  final int index;
  final String title;
  final int startSec;
  final int endSec;
  final int durationSec;
  final String lyrics;
  final String ideationNotes;

  /// What moves in the clip, beat by beat (timed actions, who speaks, camera).
  /// Sent to the video model; see `buildAnimationPrompt`.
  final String animationPrompt;
  final String sectionType;
  final List<String> characterIds;
  final String? singingCharacterId;

  /// '@LivingRoom' — the library location this scene is set in (optional).
  final String? locationTag;
  final String lipSyncIntensity;
  final String visualPrompt;
  final String cameraMotion;
  final bool extendPreviousScene;
  final String? draftFrameUrl;
  final String draftFrameStatus;
  final String? finalFrameUrl;
  final String finalFrameStatus;
  final String? finalFrameSize;
  final int repromptHistoryCount;
  final bool isRecommendedShort;
  final String shortReason;
  final bool includeInShort;
  final String? reuseSourceSceneId;
  final bool sceneApproved;
  final String? clip16x9Url;
  final String? clip9x16Url;
  final String? videoInteractionId16x9;
  final String? videoInteractionId9x16;
  final String status16x9;
  final String status9x16;

  /// Last write to the scene doc (server timestamp). A `generating` status older
  /// than [kStaleGenerating] is a crashed run, not work in progress.
  final DateTime? updatedAt;

  /// A clip render for [aspectRatio] is in flight on the server right now.
  bool isClipGenerating(String aspectRatio, {DateTime? now}) =>
      (aspectRatio == '9:16' ? status9x16 : status16x9) == 'generating' &&
      _fresh(now);

  /// A frame render ('draft' | 'final') is in flight on the server right now.
  bool isFrameGenerating(String tier, {DateTime? now}) =>
      (tier == 'final' ? finalFrameStatus : draftFrameStatus) == 'generating' &&
      _fresh(now);

  bool _fresh(DateTime? now) {
    final at = updatedAt;
    if (at == null) return false; // unknown age: don't block on it
    return (now ?? DateTime.now()).difference(at) < kStaleGenerating;
  }

  bool get hasDraftFrame => (draftFrameUrl ?? '').isNotEmpty;
  bool get hasFinalFrame => (finalFrameUrl ?? '').isNotEmpty;
  bool get hasClip16x9 => (clip16x9Url ?? '').isNotEmpty;
  bool get hasClip9x16 => (clip9x16Url ?? '').isNotEmpty;

  Scene copyWith({
    String? title,
    int? startSec,
    int? endSec,
    int? durationSec,
    String? lyrics,
    String? visualPrompt,
    String? cameraMotion,
    String? animationPrompt,
    List<String>? characterIds,
    String? ownerId,
    String? locationTag,
    bool clearLocation = false,
    String? projectId,
    String? draftFrameUrl,
    String? draftFrameStatus,
    String? finalFrameUrl,
    String? finalFrameStatus,
    String? finalFrameSize,
    int? repromptHistoryCount,
    bool? sceneApproved,
    bool clearDraftFrame = false,
    bool clearFinalFrame = false,
    bool clearClip16x9 = false,
    bool clearClip9x16 = false,
    String? clip16x9Url,
    String? clip9x16Url,
    String? videoInteractionId16x9,
    String? videoInteractionId9x16,
    String? status16x9,
    String? status9x16,
    DateTime? updatedAt,
  }) {
    return Scene(
      id: id,
      projectId: projectId ?? this.projectId,
      ownerId: ownerId ?? this.ownerId,
      index: index,
      title: title ?? this.title,
      startSec: startSec ?? this.startSec,
      endSec: endSec ?? this.endSec,
      durationSec: durationSec ?? this.durationSec,
      lyrics: lyrics ?? this.lyrics,
      ideationNotes: ideationNotes,
      animationPrompt: animationPrompt ?? this.animationPrompt,
      sectionType: sectionType,
      characterIds: characterIds ?? this.characterIds,
      singingCharacterId: singingCharacterId,
      locationTag: clearLocation ? null : (locationTag ?? this.locationTag),
      lipSyncIntensity: lipSyncIntensity,
      visualPrompt: visualPrompt ?? this.visualPrompt,
      cameraMotion: cameraMotion ?? this.cameraMotion,
      extendPreviousScene: extendPreviousScene,
      draftFrameUrl: clearDraftFrame
          ? null
          : (draftFrameUrl ?? this.draftFrameUrl),
      draftFrameStatus: clearDraftFrame
          ? 'idle'
          : (draftFrameStatus ?? this.draftFrameStatus),
      finalFrameUrl: clearFinalFrame
          ? null
          : (finalFrameUrl ?? this.finalFrameUrl),
      finalFrameStatus: clearFinalFrame
          ? 'idle'
          : (finalFrameStatus ?? this.finalFrameStatus),
      finalFrameSize: clearFinalFrame
          ? null
          : (finalFrameSize ?? this.finalFrameSize),
      repromptHistoryCount: repromptHistoryCount ?? this.repromptHistoryCount,
      isRecommendedShort: isRecommendedShort,
      shortReason: shortReason,
      includeInShort: includeInShort,
      reuseSourceSceneId: reuseSourceSceneId,
      sceneApproved: sceneApproved ?? this.sceneApproved,
      clip16x9Url: clearClip16x9 ? null : (clip16x9Url ?? this.clip16x9Url),
      clip9x16Url: clearClip9x16 ? null : (clip9x16Url ?? this.clip9x16Url),
      videoInteractionId16x9: clearClip16x9
          ? null
          : (videoInteractionId16x9 ?? this.videoInteractionId16x9),
      videoInteractionId9x16: clearClip9x16
          ? null
          : (videoInteractionId9x16 ?? this.videoInteractionId9x16),
      status16x9: clearClip16x9 ? 'pending' : (status16x9 ?? this.status16x9),
      status9x16: clearClip9x16 ? 'pending' : (status9x16 ?? this.status9x16),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    projectId,
    ownerId,
    index,
    title,
    startSec,
    endSec,
    durationSec,
    lyrics,
    sectionType,
    characterIds,
    singingCharacterId,
    locationTag,
    lipSyncIntensity,
    visualPrompt,
    cameraMotion,
    animationPrompt,
    draftFrameUrl,
    draftFrameStatus,
    finalFrameUrl,
    finalFrameStatus,
    sceneApproved,
    clip16x9Url,
    clip9x16Url,
    videoInteractionId16x9,
    videoInteractionId9x16,
    status16x9,
    status9x16,
    isRecommendedShort,
    updatedAt,
  ];
}

/// Director memory seeded by a scene recommendation (mirrors isValidAgentMemory).
class ProjectMemory extends Equatable {
  const ProjectMemory({
    required this.worldBible,
    required this.characterContinuity,
    required this.storyArcSummary,
    this.userDirectives = '',
    this.sceneContinuityLog = '',
    this.version = 1,
  });

  final String worldBible;
  final String characterContinuity;
  final String storyArcSummary;
  final String userDirectives;
  final String sceneContinuityLog;
  final int version;

  /// This memory with the look & continuity bible set to [look] (the script's
  /// `Look:` line replaces whatever the director wrote). A blank [look] keeps
  /// the memory as is; a null memory becomes a fresh one holding just the bible.
  static ProjectMemory? withLook(ProjectMemory? memory, String look) {
    if (look.trim().isEmpty) return memory;
    return ProjectMemory(
      worldBible: look.trim(),
      characterContinuity: memory?.characterContinuity ?? '',
      storyArcSummary: memory?.storyArcSummary ?? '',
      userDirectives: memory?.userDirectives ?? '',
      sceneContinuityLog: memory?.sceneContinuityLog ?? '',
      version: memory?.version ?? 1,
    );
  }

  @override
  List<Object?> get props => [
    worldBible,
    characterContinuity,
    storyArcSummary,
    userDirectives,
    sceneContinuityLog,
    version,
  ];
}
