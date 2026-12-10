import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'package:tonecraft_app/features/status/data/dtos/studio_status_dto.dart';

void main() {
  group('StudioStatusDto', () {
    test('maps a well-formed status payload to the domain entity', () {
      final json = {
        'geminiConfigured': true,
        'ffmpegAvailable': false,
        'models': {
          'agent': 'gemini-3.5-flash-lite',
          'transcription': 'gemini-3.5-flash-lite',
          'planner': 'gemini-3.5-flash-lite',
          'draftImage': 'gemini-3.1-flash-lite-image',
          'image': 'gemini-3.1-flash-lite-image',
          'video': 'gemini-omni-1.2-flash',
        },
      };

      final status = StudioStatusDto.fromJson(json).toDomain();

      expect(status, isA<StudioStatus>());
      expect(status.geminiConfigured, isTrue);
      expect(status.ffmpegAvailable, isFalse);
      expect(status.isOperational, isTrue);
      expect(status.models.video, 'gemini-omni-1.2-flash');
    });

    test('is resilient to missing fields (defaults, no throw)', () {
      final status = StudioStatusDto.fromJson(const {}).toDomain();
      expect(status.geminiConfigured, isFalse);
      expect(status.isOperational, isFalse);
      expect(status.models.agent, 'unknown');
    });
  });

  group('Result', () {
    test('fold routes ok and err branches', () {
      const Result<int> ok = Result.ok(3);
      const Result<int> err = Result.err(ValidationFailure('bad'));
      expect(ok.fold((_) => -1, (v) => v), 3);
      expect(err.fold((f) => f.message, (_) => 'x'), 'bad');
    });
  });
}
