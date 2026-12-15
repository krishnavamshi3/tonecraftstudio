import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Maps a Firestore `/projects/{id}` document to/from the domain [Project].
/// Keys and validation mirror firestore.rules `isValidProject`.
///
/// Optional enum fields (vocalMode/productionFlow/entryMethod) are written ONLY
/// when set: the rules check `!(key in data) || value in [...]`, so writing a
/// null would fail the enum membership test.
class ProjectDto {
  const ProjectDto._();

  static Project fromFirestore(String id, Map<String, dynamic> data) {
    final audioMap = data['audio'];
    return Project(
      id: id,
      ownerId: data['ownerId'] as String? ?? '',
      title: data['title'] as String? ?? '',
      concept: data['concept'] as String? ?? '',
      visualStyle: data['visualStyle'] as String? ?? '',
      targetAge: data['targetAge'] as String? ?? '',
      vocalMode: VocalMode.fromWire(data['vocalMode'] as String?),
      narrationMode: NarrationMode.fromWire(data['narrationMode'] as String?),
      productionFlow: ProductionFlow.fromWire(
        data['productionFlow'] as String?,
      ),
      projectType: ProjectType.fromWire(data['projectType'] as String?),
      entryMethod: EntryMethod.fromWire(data['entryMethod'] as String?),
      castCharacterIds:
          (data['castCharacterIds'] as List?)?.whereType<String>().toList(
            growable: false,
          ) ??
          const [],
      castRoles: _castRolesFromMap(
        (data['castRoles'] as Map?)?.cast<String, dynamic>(),
      ),
      voiceCast: {
        for (final e in (data['voiceCast'] as Map? ?? const {}).entries)
          if (e.value is String) e.key as String: e.value as String,
      },
      creditBudget: (data['creditBudget'] as num?)?.toDouble(),
      scriptText: data['scriptText'] as String?,
      transcriptText: data['transcriptText'] as String?,
      audio: audioMap is Map<String, dynamic> ? _audioFromMap(audioMap) : null,
      deliverables: _deliverablesFromMap(
        (data['deliverables'] as Map?)?.cast<String, dynamic>() ?? const {},
      ),
      approvedForGeneration: data['approvedForGeneration'] as bool? ?? false,
      approvedAt: data['approvedAt'] as String?,
      sceneCount: (data['sceneCount'] as num?)?.toInt() ?? 0,
      agentMemory: _memoryFromMap(
        (data['agentMemory'] as Map?)?.cast<String, dynamic>(),
      ),
      outputs: _outputsFromMap(
        (data['outputs'] as Map?)?.cast<String, dynamic>(),
      ),
      createdAt: _ts(data['createdAt']),
      updatedAt: _ts(data['updatedAt']),
    );
  }

  /// Full document for create. Includes every `hasAll` key the rules require;
  /// server timestamps satisfy `createdAt/updatedAt == request.time`.
  static Map<String, dynamic> toCreateMap(Project p, String ownerUid) {
    final map = <String, dynamic>{
      'id': p.id,
      'ownerId': ownerUid,
      'title': p.title,
      'concept': p.concept,
      'visualStyle': p.visualStyle,
      'targetAge': p.targetAge,
      'castCharacterIds': p.castCharacterIds,
      'audio': p.audio == null ? null : _audioToMap(p.audio!),
      'deliverables': _deliverablesToMap(p.deliverables),
      'approvedForGeneration': p.approvedForGeneration,
      'approvedAt': p.approvedAt,
      'outputs': _outputsToMap(p.outputs),
      'sceneCount': p.sceneCount,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
    _putOptional(map, p);
    return map;
  }

  /// Mutable fields the rules allow on update (plus `updatedAt`). Unchanged
  /// values are harmless — Firestore's diff only flags keys that actually change.
  static Map<String, dynamic> toUpdateMap(Project p) {
    final map = <String, dynamic>{
      'title': p.title,
      'concept': p.concept,
      'visualStyle': p.visualStyle,
      'targetAge': p.targetAge,
      'castCharacterIds': p.castCharacterIds,
      'audio': p.audio == null ? null : _audioToMap(p.audio!),
      'deliverables': _deliverablesToMap(p.deliverables),
      'approvedForGeneration': p.approvedForGeneration,
      'approvedAt': p.approvedAt,
      'outputs': _outputsToMap(p.outputs),
      'sceneCount': p.sceneCount,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    _putOptional(map, p);
    return map;
  }

  static void _putOptional(Map<String, dynamic> map, Project p) {
    if (p.vocalMode != null) map['vocalMode'] = p.vocalMode!.wire;
    if (p.narrationMode != null) map['narrationMode'] = p.narrationMode!.wire;
    if (p.productionFlow != null) {
      map['productionFlow'] = p.productionFlow!.wire;
    }
    if (p.projectType != null) map['projectType'] = p.projectType!.wire;
    if (p.entryMethod != null) map['entryMethod'] = p.entryMethod!.wire;
    // Written only when non-empty: the rules validate it as an optional map.
    if (p.voiceCast.isNotEmpty) map['voiceCast'] = p.voiceCast;
    if (p.castRoles.isNotEmpty) {
      map['castRoles'] = {
        for (final e in p.castRoles.entries) e.key: e.value.wire,
      };
    }
    if (p.creditBudget != null) map['creditBudget'] = p.creditBudget;
    if (p.scriptText != null) map['scriptText'] = p.scriptText;
    if (p.transcriptText != null) map['transcriptText'] = p.transcriptText;
    if (p.agentMemory != null) {
      map['agentMemory'] = _memoryToMap(p.agentMemory!);
    }
  }

  static Map<String, CastRole> _castRolesFromMap(Map<String, dynamic>? m) {
    if (m == null) return const {};
    final out = <String, CastRole>{};
    m.forEach((id, v) {
      final role = CastRole.fromWire(v as String?);
      if (role != null) out[id] = role;
    });
    return out;
  }

  /// Director memory map for the project doc. Includes every key
  /// firestore.rules `isValidAgentMemory` requires; `updatedAt` is an ISO
  /// string (the rules want a string here, not a Firestore timestamp).
  static Map<String, dynamic> _memoryToMap(ProjectMemory m) {
    return {
      'worldBible': m.worldBible,
      'characterContinuity': m.characterContinuity,
      'storyArcSummary': m.storyArcSummary,
      'userDirectives': m.userDirectives,
      'sceneContinuityLog': m.sceneContinuityLog,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
      'version': m.version,
    };
  }

  static ProjectMemory? _memoryFromMap(Map<String, dynamic>? m) {
    if (m == null) return null;
    return ProjectMemory(
      worldBible: m['worldBible'] as String? ?? '',
      characterContinuity: m['characterContinuity'] as String? ?? '',
      storyArcSummary: m['storyArcSummary'] as String? ?? '',
      userDirectives: m['userDirectives'] as String? ?? '',
      sceneContinuityLog: m['sceneContinuityLog'] as String? ?? '',
      version: (m['version'] as num?)?.toInt() ?? 1,
    );
  }

  /// Exports map for the project doc. Keys are limited to `long16x9` +
  /// `short9x16` (firestore.rules `outputs`); only produced slots are written.
  static Map<String, dynamic> _outputsToMap(ProjectOutputs o) {
    final map = <String, dynamic>{};
    if (o.long16x9 != null) map['long16x9'] = _outputToMap(o.long16x9!);
    if (o.short9x16 != null) map['short9x16'] = _outputToMap(o.short9x16!);
    return map;
  }

  static Map<String, dynamic> _outputToMap(ProjectOutput o) {
    return {
      'url': o.url,
      'filename': o.filename,
      'durationSec': o.durationSec,
      'mode': o.mode,
      'renderedAt': o.renderedAt,
      'isAnimaticPreview': o.isAnimaticPreview,
    };
  }

  static ProjectOutputs _outputsFromMap(Map<String, dynamic>? o) {
    if (o == null) return const ProjectOutputs();
    return ProjectOutputs(
      long16x9: _outputFromMap(
        (o['long16x9'] as Map?)?.cast<String, dynamic>(),
      ),
      short9x16: _outputFromMap(
        (o['short9x16'] as Map?)?.cast<String, dynamic>(),
      ),
    );
  }

  static ProjectOutput? _outputFromMap(Map<String, dynamic>? o) {
    if (o == null) return null;
    final url = o['url'] as String?;
    if (url == null || url.isEmpty) return null;
    return ProjectOutput(
      url: url,
      filename: o['filename'] as String? ?? url.split('/').last,
      durationSec: (o['durationSec'] as num?)?.toInt() ?? 0,
      mode: o['mode'] as String? ?? '',
      renderedAt: o['renderedAt'] as String? ?? '',
      isAnimaticPreview: o['isAnimaticPreview'] as bool? ?? false,
    );
  }

  static Map<String, dynamic> _deliverablesToMap(Deliverables d) {
    return {
      'generate16x9': d.generate16x9,
      'generate9x16': d.generate9x16,
      'shortsMode': d.shortsMode.wire,
      'resolution': d.resolution.wire,
      'upscaleTo1080pWithFfmpeg': d.upscaleTo1080pWithFfmpeg,
      'burnSubtitles': d.burnSubtitles,
      'enableChorusReuse': d.enableChorusReuse,
      'imageModel': d.imageModel,
      'imageSize': d.imageSize,
      'videoModel': d.videoModel,
    };
  }

  static Deliverables _deliverablesFromMap(Map<String, dynamic> d) {
    return Deliverables(
      generate16x9: d['generate16x9'] as bool? ?? true,
      generate9x16: d['generate9x16'] as bool? ?? true,
      shortsMode: ShortsMode.fromWire(d['shortsMode'] as String?),
      resolution: VideoResolution.fromWire(d['resolution'] as String?),
      upscaleTo1080pWithFfmpeg: d['upscaleTo1080pWithFfmpeg'] as bool? ?? true,
      burnSubtitles: d['burnSubtitles'] as bool? ?? false,
      enableChorusReuse: d['enableChorusReuse'] as bool? ?? true,
      imageModel: d['imageModel'] as String? ?? 'gemini-3.1-flash-lite-image',
      imageSize: d['imageSize'] as String? ?? '1K',
      videoModel: d['videoModel'] as String? ?? 'gemini-omni-1.2-flash',
    );
  }

  static Map<String, dynamic> _audioToMap(AudioAsset a) {
    final map = <String, dynamic>{
      'id': a.id,
      'filename': a.filename,
      'originalName': a.originalName,
      'url': a.url,
      'durationSec': a.durationSec,
      'mimeType': a.mimeType,
    };
    if (a.sampleRate != null) map['sampleRate'] = a.sampleRate;
    if (a.channels != null) map['channels'] = a.channels;
    if (a.isSample != null) map['isSample'] = a.isSample;
    return map;
  }

  static AudioAsset _audioFromMap(Map<String, dynamic> a) {
    return AudioAsset(
      id: a['id'] as String? ?? '',
      filename: a['filename'] as String? ?? '',
      originalName: a['originalName'] as String? ?? '',
      url: a['url'] as String? ?? '',
      durationSec: (a['durationSec'] as num?)?.toDouble() ?? 0,
      mimeType: a['mimeType'] as String? ?? 'audio/mpeg',
      sampleRate: (a['sampleRate'] as num?)?.toInt(),
      channels: (a['channels'] as num?)?.toInt(),
      isSample: a['isSample'] as bool?,
    );
  }

  static DateTime _ts(Object? value) {
    if (value is Timestamp) return value.toDate();
    if (value is DateTime) return value;
    return DateTime.fromMillisecondsSinceEpoch(0);
  }
}
