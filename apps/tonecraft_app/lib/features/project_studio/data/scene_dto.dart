import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Maps a Firestore `/projects/{id}/scenes/{sceneId}` document to/from [Scene].
/// Keys + validation mirror firestore.rules `isValidScene`.
///
/// `isOptionalString` allows null, so the required-but-optional string fields
/// (singingCharacterId/reuseSourceSceneId/clipUrls) are written as null, matching
/// the director Function's JSON. `createdAt/updatedAt` are server timestamps.
class SceneDto {
  const SceneDto._();

  static Scene fromFirestore(String id, Map<String, dynamic> data) {
    return Scene(
      id: id,
      projectId: data['projectId'] as String? ?? '',
      ownerId: data['ownerId'] as String? ?? '',
      index: (data['index'] as num?)?.toInt() ?? 0,
      title: data['title'] as String? ?? '',
      startSec: (data['startSec'] as num?)?.toInt() ?? 0,
      endSec: (data['endSec'] as num?)?.toInt() ?? 0,
      durationSec: (data['durationSec'] as num?)?.toInt() ?? 0,
      lyrics: data['lyrics'] as String? ?? '',
      ideationNotes: data['ideationNotes'] as String? ?? '',
      sectionType: data['sectionType'] as String? ?? 'Verse',
      characterIds:
          (data['characterIds'] as List?)?.whereType<String>().toList(
            growable: false,
          ) ??
          const [],
      singingCharacterId: data['singingCharacterId'] as String?,
      locationTag: data['locationTag'] as String?,
      lipSyncIntensity:
          data['lipSyncIntensity'] as String? ?? 'action_response',
      visualPrompt: data['visualPrompt'] as String? ?? '',
      cameraMotion: data['cameraMotion'] as String? ?? '',
      animationPrompt: data['animationPrompt'] as String? ?? '',
      extendPreviousScene: data['extendPreviousScene'] as bool? ?? false,
      draftFrameUrl: data['draftFrameUrl'] as String?,
      draftFrameStatus: data['draftFrameStatus'] as String? ?? 'idle',
      finalFrameUrl: data['finalFrameUrl'] as String?,
      finalFrameStatus: data['finalFrameStatus'] as String? ?? 'idle',
      finalFrameSize: data['finalFrameSize'] as String?,
      repromptHistoryCount:
          (data['repromptHistoryCount'] as num?)?.toInt() ?? 0,
      isRecommendedShort: data['isRecommendedShort'] as bool? ?? false,
      shortReason: data['shortReason'] as String? ?? '',
      includeInShort: data['includeInShort'] as bool? ?? false,
      reuseSourceSceneId: data['reuseSourceSceneId'] as String?,
      sceneApproved: data['sceneApproved'] as bool? ?? false,
      clip16x9Url: data['clip16x9Url'] as String?,
      clip9x16Url: data['clip9x16Url'] as String?,
      videoInteractionId16x9: data['videoInteractionId16x9'] as String?,
      videoInteractionId9x16: data['videoInteractionId9x16'] as String?,
      status16x9: data['status16x9'] as String? ?? 'pending',
      status9x16: data['status9x16'] as String? ?? 'pending',
      updatedAt: _ts(data['updatedAt']),
    );
  }

  static DateTime? _ts(Object? v) =>
      v is Timestamp ? v.toDate() : (v is DateTime ? v : null);

  /// Parse a scene-plan map from the director Function (no ownerId/projectId/
  /// timestamps — the caller fills those in before persisting).
  static Scene fromPlan(Map<String, dynamic> p) {
    return fromFirestore(p['id'] as String? ?? '', p);
  }

  /// Full document for create. Includes every `hasAll` key the rules require.
  static Map<String, dynamic> toCreateMap(
    Scene s,
    String ownerUid,
    String projectId,
  ) {
    return {
      'id': s.id,
      'projectId': projectId,
      'ownerId': ownerUid,
      'index': s.index,
      'title': s.title,
      'startSec': s.startSec,
      'endSec': s.endSec,
      'durationSec': s.durationSec,
      'lyrics': s.lyrics,
      'ideationNotes': s.ideationNotes,
      'sectionType': s.sectionType,
      'characterIds': s.characterIds,
      'singingCharacterId': s.singingCharacterId,
      'locationTag': s.locationTag,
      'lipSyncIntensity': s.lipSyncIntensity,
      'visualPrompt': s.visualPrompt,
      'cameraMotion': s.cameraMotion,
      'animationPrompt': s.animationPrompt,
      'extendPreviousScene': s.extendPreviousScene,
      'draftFrameUrl': s.draftFrameUrl,
      'draftFrameStatus': s.draftFrameStatus,
      'finalFrameUrl': s.finalFrameUrl,
      'finalFrameStatus': s.finalFrameStatus,
      'finalFrameSize': s.finalFrameSize,
      'repromptHistoryCount': s.repromptHistoryCount,
      'isRecommendedShort': s.isRecommendedShort,
      'shortReason': s.shortReason,
      'includeInShort': s.includeInShort,
      'reuseSourceSceneId': s.reuseSourceSceneId,
      'sceneApproved': s.sceneApproved,
      // Video clip outputs (Phase 4): required present, null until rendered.
      'clip16x9Url': s.clip16x9Url,
      'clip9x16Url': s.clip9x16Url,
      'videoInteractionId16x9': s.videoInteractionId16x9,
      'videoInteractionId9x16': s.videoInteractionId9x16,
      'status16x9': s.status16x9,
      'status9x16': s.status9x16,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Mutable fields the rules allow on update (plus `updatedAt`).
  ///
  /// Generated media (frames, clips and their status) is written by the server
  /// the moment it is generated, so an ordinary edit must never touch it — a
  /// stale in-memory copy would otherwise overwrite or delete it. It is only
  /// included ([includeMedia]) for a deliberate user action: delete, rebuild.
  static Map<String, dynamic> toUpdateMap(
    Scene s, {
    bool includeMedia = false,
  }) {
    final map = <String, dynamic>{
      'index': s.index,
      'title': s.title,
      'startSec': s.startSec,
      'endSec': s.endSec,
      'durationSec': s.durationSec,
      'lyrics': s.lyrics,
      'ideationNotes': s.ideationNotes,
      'sectionType': s.sectionType,
      'characterIds': s.characterIds,
      'singingCharacterId': s.singingCharacterId,
      'locationTag': s.locationTag,
      'lipSyncIntensity': s.lipSyncIntensity,
      'visualPrompt': s.visualPrompt,
      'cameraMotion': s.cameraMotion,
      'animationPrompt': s.animationPrompt,
      'extendPreviousScene': s.extendPreviousScene,
      'isRecommendedShort': s.isRecommendedShort,
      'shortReason': s.shortReason,
      'includeInShort': s.includeInShort,
      'reuseSourceSceneId': s.reuseSourceSceneId,
      'sceneApproved': s.sceneApproved,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (includeMedia) {
      map.addAll({
        'draftFrameUrl': s.draftFrameUrl,
        'draftFrameStatus': s.draftFrameStatus,
        'finalFrameUrl': s.finalFrameUrl,
        'finalFrameStatus': s.finalFrameStatus,
        'finalFrameSize': s.finalFrameSize,
        'repromptHistoryCount': s.repromptHistoryCount,
        'clip16x9Url': s.clip16x9Url,
        'clip9x16Url': s.clip9x16Url,
        'videoInteractionId16x9': s.videoInteractionId16x9,
        'videoInteractionId9x16': s.videoInteractionId9x16,
        'status16x9': s.status16x9,
        'status9x16': s.status9x16,
      });
    }
    return map;
  }
}
