import 'package:equatable/equatable.dart';

import 'audio_asset.dart';
import 'deliverables.dart';
import 'project_output.dart';
import 'scene.dart';

/// Whether the song's vocals are offscreen, sung by on-screen characters, or mixed.
enum VocalMode {
  offscreenSinger('offscreen_singer'),
  onscreenCharacters('onscreen_characters'),
  mixed('mixed');

  const VocalMode(this.wire);
  final String wire;

  static VocalMode? fromWire(String? value) {
    if (value == null) return null;
    for (final m in VocalMode.values) {
      if (m.wire == value) return m;
    }
    return null;
  }
}

/// Who tells a story project's tale. Only meaningful for the story flow; the
/// song flow uses [VocalMode]. Wire strings mirror firestore.rules
/// `narrationMode` and the server's `narration_mode`.
enum NarrationMode {
  /// An off-screen narrator tells the story; characters never speak on camera.
  narratorOnly(
    'narrator_only',
    'Narrator only',
    'A narrator tells the story; characters act but never speak.',
  ),

  /// Characters speak on camera (lip-synced); no narrator.
  charactersSpeak(
    'characters_speak',
    'Characters speak',
    'Characters talk on camera, lip-synced. No narrator.',
  ),

  /// A narrator plus characters who speak on camera.
  mixed(
    'mixed',
    'Narrator + characters',
    'A narrator frames the story and characters also speak on camera.',
  ),

  /// No spoken words at all: the story is told visually over background music.
  musicOnly(
    'music_only',
    'Music only (no voice-over)',
    'No spoken words. The story is told through action and background music.',
  );

  const NarrationMode(this.wire, this.label, this.description);
  final String wire;
  final String label;
  final String description;

  /// Whether the project has any generated voice-over/speech at all.
  bool get hasSpeech => this != musicOnly;

  /// Whether an off-screen narrator voice is part of the story.
  bool get hasNarrator => this == narratorOnly || this == mixed;

  /// Whether characters speak on camera (lip-synced).
  bool get charactersSpeakOnCamera => this == charactersSpeak || this == mixed;

  static NarrationMode? fromWire(String? value) {
    if (value == null) return null;
    for (final m in NarrationMode.values) {
      if (m.wire == value) return m;
    }
    return null;
  }
}

/// What kind of piece the creator is making. Drives the production flow
/// (rhyme/song → lyrics pipeline, stories → voiceover pipeline) and the
/// target running time. Wire strings mirror firestore.rules `projectType`.
enum ProjectType {
  rhyme('rhyme', 'Nursery rhyme', 'Up to ~2 min', ProductionFlow.songLyrics),
  song('song', 'Song', 'Up to ~4 min', ProductionFlow.songLyrics),
  shortStory(
    'short_story',
    'Short story',
    '2–5 min',
    ProductionFlow.storyVoiceover,
  ),
  longStory(
    'long_story',
    'Long story',
    '5–10 min',
    ProductionFlow.storyVoiceover,
  ),
  // YouTube Shorts types: vertical 9:16 only, 20–120 s.
  rhymeShort(
    'rhyme_short',
    'NurseryRhyme-Short',
    '20–120 sec · 9:16',
    ProductionFlow.songLyrics,
    isShort: true,
  ),
  storyShort(
    'story_short',
    'StoryTelling-Short',
    '20–120 sec · 9:16',
    ProductionFlow.storyVoiceover,
    isShort: true,
  );

  const ProjectType(
    this.wire,
    this.label,
    this.durationHint,
    this.flow, {
    this.isShort = false,
  });
  final String wire;
  final String label;
  final String durationHint;
  final ProductionFlow flow;

  /// YouTube Shorts type: only 9:16 frames, running time within
  /// [shortMinDurationSec]–[shortMaxDurationSec].
  final bool isShort;

  static const int shortMinDurationSec = 20;
  static const int shortMaxDurationSec = 120;

  /// Why [seconds] of running time doesn't fit this type, or null when it does
  /// (or when the length is unknown, `<= 0`). Only Shorts types are limited.
  String? durationProblem(num seconds) {
    if (!isShort || seconds <= 0) return null;
    if (seconds >= shortMinDurationSec && seconds <= shortMaxDurationSec) {
      return null;
    }
    return 'A YouTube Short must run $shortMinDurationSec–$shortMaxDurationSec '
        'seconds; this runs ${seconds.round()}s.';
  }

  static ProjectType? fromWire(String? value) {
    if (value == null) return null;
    for (final t in ProjectType.values) {
      if (t.wire == value) return t;
    }
    return null;
  }
}

/// Which production pipeline a project follows.
enum ProductionFlow {
  songLyrics('song_lyrics'),
  storyVoiceover('story_voiceover');

  const ProductionFlow(this.wire);
  final String wire;

  static ProductionFlow? fromWire(String? value) {
    if (value == null) return null;
    for (final f in ProductionFlow.values) {
      if (f.wire == value) return f;
    }
    return null;
  }
}

/// How the creator seeded the project.
enum EntryMethod {
  fromScript('from_script'),
  fromSong('from_song');

  const EntryMethod(this.wire);
  final String wire;

  static EntryMethod? fromWire(String? value) {
    if (value == null) return null;
    for (final e in EntryMethod.values) {
      if (e.wire == value) return e;
    }
    return null;
  }
}

/// Casting role a character plays **within one project**. A character has no
/// intrinsic role; the same character can be the lead singer in one project and
/// a sidekick in another. Wire strings mirror firestore.rules `castRoles`.
enum CastRole {
  actionPerformer('Action Performer'),
  leadCharacter('Lead Character'),
  leadSinger('Lead Singer'),
  coStar('Co-Star'),
  narrator('Narrator'),
  sidekick('Sidekick');

  const CastRole(this.wire);

  /// The on-the-wire / Firestore string.
  final String wire;

  static CastRole? fromWire(String? value) {
    if (value == null) return null;
    for (final r in CastRole.values) {
      if (r.wire == value) return r;
    }
    return null;
  }
}

/// A nursery-rhyme video project. Mirrors legacy `StudioProject` and the
/// firestore.rules `isValidProject` blueprint. Scenes live in the
/// `/projects/{id}/scenes` subcollection (Phase 3), not on this entity.
class Project extends Equatable {
  const Project({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.concept,
    required this.visualStyle,
    required this.targetAge,
    required this.castCharacterIds,
    this.castRoles = const {},
    this.voiceCast = const {},
    required this.deliverables,
    required this.approvedForGeneration,
    required this.sceneCount,
    required this.createdAt,
    required this.updatedAt,
    this.vocalMode,
    this.narrationMode,
    this.productionFlow,
    this.projectType,
    this.entryMethod,
    this.creditBudget,
    this.scriptText,
    this.transcriptText,
    this.audio,
    this.approvedAt,
    this.agentMemory,
    this.outputs = const ProjectOutputs(),
  });

  final String id;
  final String ownerId;
  final String title;
  final String concept;
  final String visualStyle;
  final String targetAge;
  final VocalMode? vocalMode;

  /// Who tells a story (narrator / speaking characters / both / music only).
  /// Null on projects made before this existed: they behave as `mixed`.
  final NarrationMode? narrationMode;
  final ProductionFlow? productionFlow;
  final ProjectType? projectType;
  final EntryMethod? entryMethod;
  final List<String> castCharacterIds;

  /// Per-project role of each cast character (characterId -> role). A cast
  /// member without an entry has no assigned role.
  final Map<String, CastRole> castRoles;

  /// Voice-over voice the creator picked per speaker (name -> TTS voice), so a
  /// character sounds the same in every scene. Unlisted speakers get a stable
  /// default (`projectVoiceCast`).
  final Map<String, String> voiceCast;
  final double? creditBudget;
  final String? scriptText;
  final String? transcriptText;
  final AudioAsset? audio;
  final Deliverables deliverables;
  final bool approvedForGeneration;
  final String? approvedAt;
  final int sceneCount;
  final ProjectMemory? agentMemory;
  final ProjectOutputs outputs;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get hasAudio => audio != null;

  /// The narration mode in force: the stored one, else `mixed` (what every
  /// story did before the setting existed).
  NarrationMode get effectiveNarrationMode =>
      narrationMode ?? NarrationMode.mixed;

  Project copyWith({
    String? title,
    String? concept,
    String? visualStyle,
    String? targetAge,
    VocalMode? vocalMode,
    NarrationMode? narrationMode,
    ProductionFlow? productionFlow,
    ProjectType? projectType,
    EntryMethod? entryMethod,
    List<String>? castCharacterIds,
    Map<String, CastRole>? castRoles,
    Map<String, String>? voiceCast,
    double? creditBudget,
    String? scriptText,
    String? transcriptText,
    AudioAsset? audio,
    Deliverables? deliverables,
    bool? approvedForGeneration,
    String? approvedAt,
    int? sceneCount,
    ProjectMemory? agentMemory,
    ProjectOutputs? outputs,
    DateTime? updatedAt,
  }) {
    return Project(
      id: id,
      ownerId: ownerId,
      title: title ?? this.title,
      concept: concept ?? this.concept,
      visualStyle: visualStyle ?? this.visualStyle,
      targetAge: targetAge ?? this.targetAge,
      vocalMode: vocalMode ?? this.vocalMode,
      narrationMode: narrationMode ?? this.narrationMode,
      productionFlow: productionFlow ?? this.productionFlow,
      projectType: projectType ?? this.projectType,
      entryMethod: entryMethod ?? this.entryMethod,
      castCharacterIds: castCharacterIds ?? this.castCharacterIds,
      castRoles: castRoles ?? this.castRoles,
      voiceCast: voiceCast ?? this.voiceCast,
      creditBudget: creditBudget ?? this.creditBudget,
      scriptText: scriptText ?? this.scriptText,
      transcriptText: transcriptText ?? this.transcriptText,
      audio: audio ?? this.audio,
      deliverables: deliverables ?? this.deliverables,
      approvedForGeneration:
          approvedForGeneration ?? this.approvedForGeneration,
      approvedAt: approvedAt ?? this.approvedAt,
      sceneCount: sceneCount ?? this.sceneCount,
      agentMemory: agentMemory ?? this.agentMemory,
      outputs: outputs ?? this.outputs,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  List<Object?> get props => [
    id,
    ownerId,
    title,
    concept,
    visualStyle,
    targetAge,
    vocalMode,
    narrationMode,
    productionFlow,
    projectType,
    entryMethod,
    castCharacterIds,
    castRoles,
    voiceCast,
    creditBudget,
    scriptText,
    transcriptText,
    audio,
    deliverables,
    approvedForGeneration,
    approvedAt,
    sceneCount,
    agentMemory,
    outputs,
    createdAt,
    updatedAt,
  ];
}
