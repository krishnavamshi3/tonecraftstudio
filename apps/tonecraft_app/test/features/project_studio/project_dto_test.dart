import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_app/features/project_studio/data/project_dto.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

Project _project({
  VocalMode? vocalMode,
  NarrationMode? narrationMode,
  EntryMethod? entryMethod,
  AudioAsset? audio,
}) {
  final now = DateTime(2026, 1, 1);
  return Project(
    id: 'proj_abc123',
    ownerId: 'uid-1',
    title: 'Twinkle Twinkle',
    concept: 'A sleepy owl under the stars',
    visualStyle: '3D Stop-Motion Felt Storybook',
    targetAge: 'Toddlers 2–5 yrs',
    vocalMode: vocalMode,
    narrationMode: narrationMode,
    entryMethod: entryMethod,
    castCharacterIds: const [],
    audio: audio,
    deliverables: const Deliverables(),
    approvedForGeneration: false,
    sceneCount: 0,
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  group('ProjectDto.toCreateMap', () {
    test('includes every key the rules require on create', () {
      final map = ProjectDto.toCreateMap(_project(), 'uid-1');
      // isValidProject hasAll(...)
      for (final key in [
        'id',
        'ownerId',
        'title',
        'concept',
        'visualStyle',
        'targetAge',
        'castCharacterIds',
        'audio',
        'deliverables',
        'approvedForGeneration',
        'approvedAt',
        'outputs',
        'sceneCount',
        'createdAt',
        'updatedAt',
      ]) {
        expect(map.containsKey(key), isTrue, reason: 'missing $key');
      }
      expect(map['ownerId'], 'uid-1');
      expect(map['audio'], isNull);
      expect(map['approvedAt'], isNull);
      expect(map['outputs'], isEmpty);
      expect(map['createdAt'], isA<FieldValue>());
      expect(map['updatedAt'], isA<FieldValue>());
    });

    test('omits optional enum keys when null (rules reject a null enum)', () {
      final map = ProjectDto.toCreateMap(_project(), 'uid-1');
      expect(map.containsKey('vocalMode'), isFalse);
      expect(map.containsKey('narrationMode'), isFalse);
      expect(map.containsKey('entryMethod'), isFalse);
    });

    test('writes optional enums as wire strings when set', () {
      final map = ProjectDto.toCreateMap(
        _project(vocalMode: VocalMode.mixed, entryMethod: EntryMethod.fromSong),
        'uid-1',
      );
      expect(map['vocalMode'], 'mixed');
      expect(map['entryMethod'], 'from_song');
    });

    test('deliverables map carries the seven required flags', () {
      final map = ProjectDto.toCreateMap(_project(), 'uid-1');
      final d = map['deliverables'] as Map<String, dynamic>;
      for (final key in [
        'generate16x9',
        'generate9x16',
        'shortsMode',
        'resolution',
        'upscaleTo1080pWithFfmpeg',
        'burnSubtitles',
        'enableChorusReuse',
      ]) {
        expect(d.containsKey(key), isTrue, reason: 'missing $key');
      }
      expect(d['shortsMode'], 'reframe_highlights');
      expect(d['resolution'], '720p');
    });
  });

  group('ProjectDto.toUpdateMap', () {
    test('only contains rules-allowed mutable keys', () {
      final map = ProjectDto.toUpdateMap(
        _project(entryMethod: EntryMethod.fromSong),
      );
      const allowed = {
        'title',
        'concept',
        'visualStyle',
        'targetAge',
        'vocalMode',
        'productionFlow',
        'entryMethod',
        'castCharacterIds',
        'creditBudget',
        'agentMemory',
        'scriptText',
        'transcriptText',
        'audio',
        'deliverables',
        'approvedForGeneration',
        'approvedAt',
        'outputs',
        'sceneCount',
        'updatedAt',
      };
      for (final key in map.keys) {
        expect(allowed.contains(key), isTrue, reason: '$key not rules-allowed');
      }
      // never lets the client rewrite identity/owner/timestamps-of-record
      expect(map.containsKey('id'), isFalse);
      expect(map.containsKey('ownerId'), isFalse);
      expect(map.containsKey('createdAt'), isFalse);
    });
  });

  group('ProjectDto narrationMode', () {
    test('is written only when set and round-trips', () {
      final map = ProjectDto.toCreateMap(
        _project(narrationMode: NarrationMode.musicOnly),
        'uid-1',
      );
      expect(map['narrationMode'], 'music_only');
      map['createdAt'] = Timestamp.fromDate(DateTime(2026, 1, 1));
      map['updatedAt'] = Timestamp.fromDate(DateTime(2026, 1, 1));
      final decoded = ProjectDto.fromFirestore('proj_abc123', map);
      expect(decoded.narrationMode, NarrationMode.musicOnly);
    });
  });

  group('ProjectDto.fromFirestore', () {
    test('round-trips audio + deliverables + optional enums', () {
      final map = ProjectDto.toCreateMap(
        _project(
          vocalMode: VocalMode.onscreenCharacters,
          audio: const AudioAsset(
            id: 'aud_1',
            filename: 'song.mp3',
            originalName: 'My Song.mp3',
            url: 'https://cdn/song.mp3',
            durationSec: 42,
            mimeType: 'audio/mpeg',
          ),
        ),
        'uid-1',
      );
      // Firestore would stamp timestamps; simulate for decode.
      map['createdAt'] = Timestamp.fromDate(DateTime(2026, 1, 1));
      map['updatedAt'] = Timestamp.fromDate(DateTime(2026, 1, 1));

      final decoded = ProjectDto.fromFirestore('proj_abc123', map);
      expect(decoded.vocalMode, VocalMode.onscreenCharacters);
      expect(decoded.hasAudio, isTrue);
      expect(decoded.audio!.durationSec, 42);
      expect(decoded.deliverables.shortsMode, ShortsMode.reframeHighlights);
      expect(decoded.deliverables.resolution, VideoResolution.p720);
    });
  });

  group('ProjectDto agentMemory', () {
    const memory = ProjectMemory(
      worldBible: 'A felt world where stars hum.',
      characterContinuity: 'Luna keeps her blue scarf.',
      storyArcSummary: 'Bedtime journey.',
      userDirectives: 'Keep it gentle.',
      sceneContinuityLog: 'S1 sets the night.',
      version: 2,
    );

    test('is omitted when null (optional field, not in hasAll)', () {
      final map = ProjectDto.toUpdateMap(_project());
      expect(map.containsKey('agentMemory'), isFalse);
    });

    test('writes every isValidAgentMemory key with an ISO updatedAt', () {
      final map = ProjectDto.toUpdateMap(
        _project().copyWith(agentMemory: memory),
      );
      final mem = map['agentMemory'] as Map<String, dynamic>;
      for (final key in [
        'worldBible',
        'characterContinuity',
        'storyArcSummary',
        'userDirectives',
        'sceneContinuityLog',
        'updatedAt',
        'version',
      ]) {
        expect(mem.containsKey(key), isTrue, reason: 'missing $key');
      }
      // The rules want a string updatedAt here, not a Firestore timestamp.
      expect(mem['updatedAt'], isA<String>());
      expect(DateTime.tryParse(mem['updatedAt'] as String), isNotNull);
      expect(mem['version'], 2);
    });

    test('round-trips through fromFirestore', () {
      final map = ProjectDto.toCreateMap(
        _project().copyWith(agentMemory: memory),
        'uid-1',
      );
      final decoded = ProjectDto.fromFirestore('proj_abc123', map);
      expect(decoded.agentMemory?.worldBible, 'A felt world where stars hum.');
      expect(
        decoded.agentMemory?.characterContinuity,
        'Luna keeps her blue scarf.',
      );
      expect(decoded.agentMemory?.version, 2);
    });
  });

  group('ProjectDto outputs', () {
    const output = ProjectOutput(
      url: 'https://store/outputs/long16x9.mp4',
      filename: 'long16x9.mp4',
      durationSec: 24,
      mode: '16:9 YouTube Long Master',
      renderedAt: '2026-12-11T00:00:00Z',
    );

    test('empty outputs serialize to an empty map (rules require present)', () {
      final map = ProjectDto.toCreateMap(_project(), 'uid-1');
      expect(map['outputs'], isA<Map<String, dynamic>>());
      expect((map['outputs'] as Map).isEmpty, isTrue);
    });

    test('writes only produced slots (hasOnly long16x9/short9x16)', () {
      final map = ProjectDto.toUpdateMap(
        _project().copyWith(outputs: const ProjectOutputs(long16x9: output)),
      );
      final outputs = map['outputs'] as Map<String, dynamic>;
      expect(outputs.keys, ['long16x9']);
      expect((outputs['long16x9'] as Map)['durationSec'], 24);
    });

    test('round-trips through fromFirestore', () {
      final map = ProjectDto.toCreateMap(
        _project().copyWith(outputs: const ProjectOutputs(short9x16: output)),
        'uid-1',
      );
      final decoded = ProjectDto.fromFirestore('proj_abc123', map);
      expect(decoded.outputs.long16x9, isNull);
      expect(decoded.outputs.short9x16?.url, output.url);
      expect(decoded.outputs.short9x16?.mode, '16:9 YouTube Long Master');
    });
  });
}
