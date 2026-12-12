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
    required this.deliverables,
    required this.approvedForGeneration,
    required this.sceneCount,
    required this.createdAt,
    required this.updatedAt,
    this.vocalMode,
    this.productionFlow,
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
  final ProductionFlow? productionFlow;
  final EntryMethod? entryMethod;
  final List<String> castCharacterIds;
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

  Project copyWith({
    String? title,
    String? concept,
    String? visualStyle,
    String? targetAge,
    VocalMode? vocalMode,
    ProductionFlow? productionFlow,
    EntryMethod? entryMethod,
    List<String>? castCharacterIds,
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
      productionFlow: productionFlow ?? this.productionFlow,
      entryMethod: entryMethod ?? this.entryMethod,
      castCharacterIds: castCharacterIds ?? this.castCharacterIds,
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
    productionFlow,
    entryMethod,
    castCharacterIds,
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
