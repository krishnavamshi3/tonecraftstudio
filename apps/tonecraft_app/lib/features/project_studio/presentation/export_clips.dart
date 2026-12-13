import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../data/clip_downloader.dart';

String _slug(String s) {
  final slug = s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return slug.isEmpty ? 'project' : slug;
}

/// `<project>_<suffix>` — the file name every export of this project shares.
String exportFilename(String projectTitle, String suffix) =>
    '${_slug(projectTitle)}_$suffix';

/// Every generated clip of [scenes] (both aspect ratios), in timeline order,
/// named `<project>_sceneNN_16x9.mp4` so they sort correctly in an editor.
List<ClipFile> readyClipFiles(List<Scene> scenes, String projectTitle) {
  final base = _slug(projectTitle);
  final sorted = [...scenes]..sort((a, b) => a.index.compareTo(b.index));
  return [
    for (final s in sorted) ...[
      if (s.hasClip16x9)
        ClipFile(
          url: s.clip16x9Url!,
          filename:
              '${base}_scene${s.index.toString().padLeft(2, '0')}_16x9.mp4',
          label: 'Scene ${s.index} · 16:9',
        ),
      if (s.hasClip9x16)
        ClipFile(
          url: s.clip9x16Url!,
          filename:
              '${base}_scene${s.index.toString().padLeft(2, '0')}_9x16.mp4',
          label: 'Scene ${s.index} · 9:16',
        ),
    ],
  ];
}

const _audioMimes = {
  'mp3': 'audio/mpeg',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
  'opus': 'audio/ogg',
  'm4a': 'audio/mp4',
  'aac': 'audio/aac',
  'flac': 'audio/flac',
};

/// The file extension a generated audio URL carries (the TTS and music models
/// both return MP3 by default, so that is the fallback).
String audioExtension(String url) {
  final path = Uri.tryParse(url)?.path ?? '';
  final dot = path.lastIndexOf('.');
  final ext = dot < 0 ? '' : path.substring(dot + 1).toLowerCase();
  return _audioMimes.containsKey(ext) ? ext : 'mp3';
}

/// Every generated voice-over (timeline order) and the background music, named
/// `<project>_sceneNN_voiceover.mp3` / `<project>_music.mp3`, so they drop into a
/// video editor alongside the clips. Scenes without voice-over audio are left out.
List<ClipFile> readyAudioFiles({
  required List<Scene> scenes,
  required Map<String, SceneVoiceover> voiceovers,
  required ProjectMusic? music,
  required String projectTitle,
}) {
  final base = _slug(projectTitle);
  final sorted = [...scenes]..sort((a, b) => a.index.compareTo(b.index));
  return [
    for (final s in sorted)
      if (voiceovers[s.id] case final v? when v.hasAudio)
        ClipFile(
          url: v.url!,
          filename:
              '${base}_scene${s.index.toString().padLeft(2, '0')}_voiceover'
              '.${audioExtension(v.url!)}',
          label: 'Scene ${s.index} · voice-over',
          mimeType: _audioMimes[audioExtension(v.url!)]!,
        ),
    if (music != null && music.hasAudio)
      ClipFile(
        url: music.url!,
        filename: '${base}_music.${audioExtension(music.url!)}',
        label: 'Background music',
        mimeType: _audioMimes[audioExtension(music.url!)]!,
      ),
  ];
}
