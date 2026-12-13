import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../data/clip_downloader.dart';

String _slug(String s) {
  final slug = s
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return slug.isEmpty ? 'project' : slug;
}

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
