/// Pure-Dart domain model for ToneCraft.
///
/// Entities and repository ports that mirror the API contract
/// (see docs/API_CONTRACT.md). No Flutter, no infrastructure imports.
library;

export 'src/entities/access.dart';
export 'src/entities/allowed_user.dart';
export 'src/entities/audio_asset.dart';
export 'src/entities/auth_user.dart';
export 'src/entities/character.dart';
export 'src/entities/location.dart';
export 'src/entities/tag.dart';
export 'src/entities/character_image_policy.dart';
export 'src/entities/credit.dart';
export 'src/entities/credit_ledger_entry.dart';
export 'src/entities/deliverables.dart';
export 'src/entities/project.dart';
export 'src/entities/project_output.dart';
export 'src/entities/project_music.dart';
export 'src/entities/scene.dart';
export 'src/entities/scene_beat_grid.dart';
export 'src/entities/scene_model_advice.dart';
export 'src/entities/lyrics_row.dart';
export 'src/entities/scene_motion.dart';
export 'src/entities/script_scene.dart';
export 'src/entities/studio_status.dart';
export 'src/entities/transcript_view.dart';
export 'src/entities/voiceover.dart';
export 'src/entities/voiceover_fit.dart';
export 'src/entities/youtube_metadata.dart';
export 'src/entities/youtube_publish.dart';
export 'src/repositories/allowlist_repository.dart';
export 'src/repositories/assembly_repository.dart';
export 'src/repositories/auth_repository.dart';
export 'src/repositories/character_image_processor.dart';
export 'src/repositories/character_repository.dart';
export 'src/repositories/location_repository.dart';
export 'src/repositories/audio_repository.dart';
export 'src/repositories/format_repository.dart';
export 'src/repositories/frame_repository.dart';
export 'src/repositories/ledger_repository.dart';
export 'src/repositories/music_repository.dart';
export 'src/repositories/project_repository.dart';
export 'src/repositories/scene_repository.dart';
export 'src/repositories/script_repository.dart';
export 'src/repositories/cast_suggestion_repository.dart';
export 'src/repositories/ideation_repository.dart';
export 'src/repositories/studio_repository.dart';
export 'src/repositories/transcript_repository.dart';
export 'src/repositories/video_repository.dart';
export 'src/repositories/voiceover_repository.dart';
export 'src/repositories/youtube_metadata_repository.dart';
export 'src/repositories/youtube_publish_repository.dart';
