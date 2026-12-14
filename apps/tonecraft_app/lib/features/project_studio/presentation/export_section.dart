import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/video/inline_video_player.dart';
import '../../character_vault/presentation/character_providers.dart';
import '../data/clip_downloader.dart';
import 'export_captions.dart';
import 'export_clips.dart';
import 'project_providers.dart';
import 'youtube_publish_card.dart';

/// Uploading to YouTube is switched off for now. The code is kept and tested;
/// flip this (and enable it on the server) to bring the Publish card back.
const kYoutubePublishEnabled = false;

/// The last step: take everything out of the app. Every clip and audio file as a
/// download, one subtitle file (.srt) for the whole video, and the YouTube
/// title / description / tags and a thumbnail to upload with. Joining video and
/// audio is left to the creator's own editor — the app does not merge them.
class ExportSection extends ConsumerStatefulWidget {
  const ExportSection({required this.project, super.key});

  final Project project;

  @override
  ConsumerState<ExportSection> createState() => _ExportSectionState();
}

class _ExportSectionState extends ConsumerState<ExportSection> {
  bool _downloading = false;
  bool _writing = false;
  bool _hasDetails = false;
  String? _thumbSceneId;

  final _title = TextEditingController();
  final _description = TextEditingController();
  final _tags = TextEditingController();
  final _hashtags = TextEditingController();
  final _thumbText = TextEditingController();

  @override
  void initState() {
    super.initState();
    // The thumbnail preview redraws as its text is edited.
    _thumbText.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _tags.dispose();
    _hashtags.dispose();
    _thumbText.dispose();
    super.dispose();
  }

  Project get _project => widget.project;

  YoutubeMetadata get _metadata => YoutubeMetadata(
    title: _title.text.trim(),
    description: _description.text.trim(),
    tags: [
      for (final t in _tags.text.split(','))
        if (t.trim().isNotEmpty) t.trim(),
    ],
    hashtags: [
      for (final t in _hashtags.text.split(RegExp(r'\s+')))
        if (t.trim().isNotEmpty) t.trim(),
    ],
    thumbnailText: _thumbText.text.trim(),
  );

  void _toast(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _download(List<ClipFile> files) async {
    setState(() => _downloading = true);
    final result = await ref.read(clipDownloaderProvider).save(files);
    if (!mounted) return;
    setState(() => _downloading = false);
    if (result case Err<void>(:final failure)) _toast(failure.message);
  }

  Future<void> _saveText(String filename, String text) async {
    final result = await ref
        .read(textFileSaverProvider)
        .save(filename: filename, text: text);
    if (!mounted) return;
    if (result case Err<void>(:final failure)) _toast(failure.message);
  }

  Future<void> _copy(String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _toast('$label copied.');
  }

  Future<void> _write(
    List<Scene> scenes,
    Map<String, SceneVoiceover> voiceovers,
  ) async {
    setState(() => _writing = true);
    final characters =
        ref.read(charactersStreamProvider).valueOrNull ?? const <Character>[];
    final res = await ref
        .read(youtubeMetadataWriterRepositoryProvider)
        .write(
          projectId: _project.id,
          title: _project.title,
          concept: _project.concept,
          visualStyle: _project.visualStyle,
          targetAge: _project.targetAge,
          isShort: voiceoverEnabled(_project),
          totalSeconds: scenes.fold<int>(0, (a, s) => a + s.durationSec),
          characters: [
            for (final c in characters)
              if (_project.castCharacterIds.contains(c.id)) c.name,
          ],
          scenes: youtubeSceneBriefs(scenes, voiceovers),
        );
    if (!mounted) return;
    switch (res) {
      case Ok<WrittenYoutubeMetadata>(:final value):
        final m = value.metadata;
        setState(() {
          _writing = false;
          _hasDetails = true;
          _title.text = m.title;
          _description.text = m.description;
          _tags.text = m.tagsLine;
          _hashtags.text = m.hashtags.join(' ');
          _thumbText.text = m.thumbnailText;
        });
      case Err<WrittenYoutubeMetadata>(:final failure):
        setState(() => _writing = false);
        _toast(failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final project = _project;
    final scenes =
        ref.watch(scenesStreamProvider(project.id)).valueOrNull ??
        const <Scene>[];
    // Voice-overs and music exist only in the Shorts flow; the stream is cheap
    // either way, and scene lines are the captions' source for other projects.
    final shorts = voiceoverEnabled(project);
    final voiceovers =
        ref.watch(voiceoversStreamProvider(project.id)).valueOrNull ??
        const <String, SceneVoiceover>{};
    final music = shorts
        ? ref.watch(musicStreamProvider(project.id)).valueOrNull
        : null;
    final clips = readyClipFiles(scenes, project.title);
    final audio = shorts
        ? readyAudioFiles(
            scenes: scenes,
            voiceovers: voiceovers,
            music: music,
            projectTitle: project.title,
          )
        : const <ClipFile>[];
    final srt = buildSrt(scenes, voiceovers);
    final cues = srt.isEmpty ? 0 : '\n\n'.allMatches(srt.trim()).length + 1;
    final outputs = project.outputs;

    final framed = [
      for (final s in [...scenes]..sort((a, b) => a.index.compareTo(b.index)))
        if (_frameOf(s) != null) s,
    ];
    final thumbScene = framed.isEmpty
        ? null
        : framed.firstWhere(
            (s) => s.id == _thumbSceneId,
            orElse: () => framed.first,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Video editing is left to you — download the files below and join '
          'them in your own editor.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 20),
        // ---- clips -----------------------------------------------------
        Text('Download clips', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          clips.isEmpty
              ? 'No generated clips yet. Generate a scene’s video in Artifacts '
                    'and it appears here to download.'
              : 'Each scene is its own file, named in timeline order.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (clips.isNotEmpty) ...[
          FilledButton.icon(
            onPressed: _downloading ? null : () => _download(clips),
            icon: const Icon(Icons.download_rounded, size: 18),
            label: Text('Download all (${clips.length})'),
          ),
          const SizedBox(height: 4),
          for (final c in clips)
            _FileTile(
              icon: Icons.movie_outlined,
              file: c,
              onDownload: _downloading ? null : () => _download([c]),
            ),
        ],
        // ---- audio -----------------------------------------------------
        if (shorts) ...[
          const SizedBox(height: 24),
          Text('Download audio', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            audio.isEmpty
                ? 'No voice-overs or music yet. Generate them and the files '
                      'appear here to download.'
                : 'Each scene\'s voice-over and the background music as '
                      'separate files.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (audio.isNotEmpty) ...[
            FilledButton.icon(
              key: const ValueKey('download-all-audio'),
              onPressed: _downloading ? null : () => _download(audio),
              icon: const Icon(Icons.download_rounded, size: 18),
              label: Text('Download all audio (${audio.length})'),
            ),
            const SizedBox(height: 4),
            for (final a in audio)
              _FileTile(
                icon: Icons.audiotrack_outlined,
                file: a,
                onDownload: _downloading ? null : () => _download([a]),
              ),
          ],
        ],
        // ---- subtitles -------------------------------------------------
        const SizedBox(height: 24),
        Text('Subtitles (.srt)', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          srt.isEmpty
              ? 'No spoken lines yet — scenes with lyrics or a voice-over '
                    'script become captions.'
              : 'One subtitle file for every video, in timeline order — '
                    '$cues caption${cues == 1 ? '' : 's'} timed across the '
                    'scenes. Upload it to YouTube or load it in your editor.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          key: const ValueKey('download-srt'),
          onPressed: srt.isEmpty
              ? null
              : () => _saveText(
                  '${exportFilename(project.title, 'subtitles')}.srt',
                  srt,
                ),
          icon: const Icon(Icons.subtitles_outlined, size: 18),
          label: const Text('Download subtitles (.srt)'),
        ),
        // ---- YouTube ---------------------------------------------------
        const SizedBox(height: 24),
        Text('YouTube title & description', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          'An AI-written, search-friendly title, description and tags to paste '
          'into YouTube. Edit anything before you copy it.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          key: const ValueKey('write-youtube'),
          onPressed: _writing || scenes.isEmpty
              ? null
              : () => _write(scenes, voiceovers),
          icon: _writing
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.auto_awesome_outlined, size: 18),
          label: Text(
            _writing
                ? 'Writing…'
                : _hasDetails
                ? 'Write again (AI)'
                : 'Write with AI',
          ),
        ),
        if (scenes.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Plan some scenes first.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (_hasDetails) ...[
          const SizedBox(height: 12),
          _CopyField(
            fieldKey: const ValueKey('youtube-title'),
            label: 'Title',
            controller: _title,
            maxLength: 100,
            onCopy: () => _copy('Title', _title.text.trim()),
          ),
          const SizedBox(height: 12),
          _CopyField(
            fieldKey: const ValueKey('youtube-description'),
            label: 'Description',
            controller: _description,
            maxLength: 5000,
            minLines: 5,
            maxLines: 14,
            onCopy: () =>
                _copy('Description', _metadata.descriptionWithHashtags),
          ),
          const SizedBox(height: 12),
          _CopyField(
            fieldKey: const ValueKey('youtube-hashtags'),
            label: 'Hashtags (added under the description)',
            controller: _hashtags,
            onCopy: () => _copy('Hashtags', _hashtags.text.trim()),
          ),
          const SizedBox(height: 12),
          _CopyField(
            fieldKey: const ValueKey('youtube-tags'),
            label: 'Tags (comma separated)',
            controller: _tags,
            minLines: 2,
            maxLines: 4,
            onCopy: () => _copy('Tags', _metadata.tagsLine),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: const ValueKey('download-upload-sheet'),
            onPressed: () => _saveText(
              '${exportFilename(project.title, 'youtube')}.txt',
              _metadata.toUploadSheet(),
            ),
            icon: const Icon(Icons.description_outlined, size: 18),
            label: const Text('Download as a text file'),
          ),
        ],
        // ---- thumbnail -------------------------------------------------
        const SizedBox(height: 24),
        Text('Thumbnail', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          thumbScene == null
              ? 'Draw a scene’s first frame in Scenes and pick it here as the '
                    'thumbnail.'
              : 'Pick the most eye-catching first frame and a short hook. Save '
                    'the frame, then add the hook text in any image editor — '
                    'big, high-contrast words get the most clicks.',
          style: theme.textTheme.bodySmall,
        ),
        if (thumbScene != null) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 64,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final s in framed)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      key: ValueKey('thumb-pick-${s.id}'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setState(() => _thumbSceneId = s.id),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            width: 2,
                            color: s.id == thumbScene.id
                                ? theme.colorScheme.primary
                                : Colors.transparent,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: AspectRatio(
                            aspectRatio: 16 / 9,
                            child: Image.network(
                              _frameOf(s)!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const ColoredBox(color: Colors.black12),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: shorts ? 220 : 520),
            child: _ThumbnailPreview(
              url: _frameOf(thumbScene)!,
              text: _thumbText.text.trim(),
              aspectRatio: shorts ? 9 / 16 : 16 / 9,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const ValueKey('thumbnail-text'),
            controller: _thumbText,
            maxLength: 30,
            decoration: const InputDecoration(
              labelText: 'Thumbnail hook (a few big words)',
              helperText: 'Write the details above for an AI suggestion',
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              FilledButton.tonalIcon(
                key: const ValueKey('download-thumbnail'),
                onPressed: _downloading
                    ? null
                    : () => _download([
                        ClipFile(
                          url: _frameOf(thumbScene)!,
                          filename:
                              '${exportFilename(project.title, 'thumbnail')}'
                              '.${_imageExtension(_frameOf(thumbScene)!)}',
                          label: 'Thumbnail',
                          mimeType:
                              'image/${_imageExtension(_frameOf(thumbScene)!) == 'png' ? 'png' : 'jpeg'}',
                        ),
                      ]),
                icon: const Icon(Icons.image_outlined, size: 18),
                label: const Text('Download thumbnail image'),
              ),
              if (_thumbText.text.trim().isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () =>
                      _copy('Thumbnail text', _thumbText.text.trim()),
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  label: const Text('Copy hook'),
                ),
            ],
          ),
        ],
        // ---- publish to YouTube ---------------------------------------------
        if (kYoutubePublishEnabled &&
            !outputs.isEmpty &&
            outputs.short9x16?.isAnimaticPreview != true &&
            outputs.long16x9?.isAnimaticPreview != true) ...[
          const SizedBox(height: 24),
          YoutubePublishCard(
            projectId: project.id,
            outputs: outputs,
            title: () => _title.text,
            description: () => _metadata.descriptionWithHashtags,
            tags: () => _metadata.tags,
          ),
        ],
        // ---- earlier exports ---------------------------------------------
        if (!outputs.isEmpty) ...[
          const SizedBox(height: 24),
          Text('Earlier stitched videos', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (outputs.long16x9 != null)
            _OutputCard(output: outputs.long16x9!, label: '16:9 YouTube'),
          if (outputs.short9x16 != null)
            _OutputCard(output: outputs.short9x16!, label: '9:16 Short'),
        ],
      ],
    );
  }
}

/// The scene's first frame (final preferred, else the draft), or null.
String? _frameOf(Scene s) {
  if (s.finalFrameUrl?.isNotEmpty == true) return s.finalFrameUrl;
  if (s.draftFrameUrl?.isNotEmpty == true) return s.draftFrameUrl;
  return null;
}

String _imageExtension(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
  if (path.endsWith('.png')) return 'png';
  if (path.endsWith('.webp')) return 'webp';
  return 'jpg';
}

class _FileTile extends StatelessWidget {
  const _FileTile({
    required this.icon,
    required this.file,
    required this.onDownload,
  });

  final IconData icon;
  final ClipFile file;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(file.label),
      subtitle: Text(file.filename),
      trailing: IconButton(
        tooltip: 'Download ${file.label}',
        icon: const Icon(Icons.download_rounded),
        onPressed: onDownload,
      ),
    );
  }
}

class _CopyField extends StatelessWidget {
  const _CopyField({
    required this.fieldKey,
    required this.label,
    required this.controller,
    required this.onCopy,
    this.maxLength,
    this.minLines = 1,
    this.maxLines = 2,
  });

  final Key fieldKey;
  final String label;
  final TextEditingController controller;
  final VoidCallback onCopy;
  final int? maxLength;
  final int minLines;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return TextField(
      key: fieldKey,
      controller: controller,
      minLines: minLines,
      maxLines: maxLines,
      maxLength: maxLength,
      decoration: InputDecoration(
        labelText: label,
        alignLabelWithHint: true,
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          tooltip: 'Copy $label',
          icon: const Icon(Icons.copy_outlined),
          onPressed: onCopy,
        ),
      ),
    );
  }
}

/// A scene frame with the hook text over it — how the thumbnail will read.
class _ThumbnailPreview extends StatelessWidget {
  const _ThumbnailPreview({
    required this.url,
    required this.text,
    required this.aspectRatio,
  });

  final String url;
  final String text;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: aspectRatio,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              url,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) =>
                  const ColoredBox(color: Colors.black12),
            ),
            if (text.isNotEmpty) ...[
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Color(0xCC000000)],
                    stops: [0.45, 1],
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Text(
                  text.toUpperCase(),
                  key: const ValueKey('thumbnail-overlay'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    height: 1.05,
                    shadows: [Shadow(blurRadius: 6, color: Colors.black87)],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A video stitched by an earlier version of the app — still playable.
class _OutputCard extends StatelessWidget {
  const _OutputCard({required this.output, required this.label});

  final ProjectOutput output;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isPlayableVideoUrl(output.url))
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: InlineVideoPlayer(
                url: output.url,
                aspectRatio: label.contains('9:16') ? 9 / 16 : 16 / 9,
              ),
            ),
          ListTile(
            leading: const Icon(Icons.ondemand_video_outlined),
            title: Text(label, style: theme.textTheme.titleSmall),
            subtitle: Text(
              '${output.durationSec}s · ${output.filename}',
              style: theme.textTheme.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: IconButton(
              tooltip: 'Copy link',
              icon: const Icon(Icons.copy_outlined),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: output.url));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Export link copied.')),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
