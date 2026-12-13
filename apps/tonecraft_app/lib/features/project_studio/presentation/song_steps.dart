import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'project_providers.dart';

/// Song/rhyme step 1 — "Lyrics & audio". Two ways in, one output (lyrics AND an
/// audio file): bring your own lyrics/audio, or ideate lyrics with AI and then
/// generate the audio from them.
class SongLyricsAudioStep extends ConsumerStatefulWidget {
  const SongLyricsAudioStep({
    required this.project,
    required this.busy,
    required this.onUploadAudio,
    required this.onGenerateLyrics,
    required this.onGenerateSong,
    super.key,
  });

  final Project project;
  final bool busy;
  final VoidCallback onUploadAudio;
  final VoidCallback onGenerateLyrics;
  final VoidCallback onGenerateSong;

  @override
  ConsumerState<SongLyricsAudioStep> createState() =>
      _SongLyricsAudioStepState();
}

class _SongLyricsAudioStepState extends ConsumerState<SongLyricsAudioStep> {
  late final TextEditingController _lyrics;

  String get _saved => widget.project.scriptText?.trim() ?? '';

  @override
  void initState() {
    super.initState();
    _lyrics = TextEditingController(text: _saved);
  }

  @override
  void didUpdateWidget(covariant SongLyricsAudioStep old) {
    super.didUpdateWidget(old);
    // AI generation (or a save elsewhere) changed the stored lyrics: show them.
    if (old.project.scriptText != widget.project.scriptText &&
        _lyrics.text.trim() != _saved) {
      _lyrics.text = _saved;
    }
  }

  @override
  void dispose() {
    _lyrics.dispose();
    super.dispose();
  }

  bool get _dirty => _lyrics.text.trim() != _saved;

  Future<void> _pickLyricsFile() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['txt', 'md'],
      withData: true,
    );
    final bytes = picked?.files.single.bytes;
    if (bytes == null) return;
    setState(() => _lyrics.text = utf8.decode(bytes, allowMalformed: true));
    messenger.showSnackBar(
      const SnackBar(content: Text('Lyrics loaded — review, then Save.')),
    );
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .saveLyrics(widget.project, _lyrics.text);
    if (!mounted) return;
    switch (result) {
      case Ok<Project>():
        ref.invalidate(projectProvider(widget.project.id));
        messenger.showSnackBar(const SnackBar(content: Text('Lyrics saved.')));
      case Err<Project>(:final failure):
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = widget.busy;
    final audio = widget.project.audio;
    final hasLyrics = _saved.isNotEmpty;
    final ready = hasLyrics && audio != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepStatusBanner(
          ready: ready,
          text: ready
              ? 'Lyrics and audio are ready — continue to Transcript.'
              : 'This step needs both lyrics and an audio file. Upload them, '
                    'or let AI write the lyrics and then generate the audio.',
        ),
        const SizedBox(height: 20),
        Text('1 · Lyrics', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        TextField(
          controller: _lyrics,
          minLines: 8,
          maxLines: 16,
          maxLength: 12000,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            alignLabelWithHint: true,
            labelText: 'Lyrics',
            hintText:
                'Paste or type lyrics, upload a .txt, or generate with AI',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : _pickLyricsFile,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Upload lyrics file'),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : widget.onGenerateLyrics,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(hasLyrics ? 'Regenerate with AI' : 'Ideate with AI'),
            ),
            FilledButton.icon(
              onPressed: busy || !_dirty || _lyrics.text.trim().isEmpty
                  ? null
                  : _save,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Save lyrics'),
            ),
          ],
        ),
        const SizedBox(height: 28),
        Text('2 · Audio', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Card(
          child: ListTile(
            leading: const Icon(Icons.audiotrack_outlined),
            title: Text(audio?.originalName ?? 'No audio yet'),
            subtitle: Text(
              audio == null
                  ? 'Upload a track, or generate one from your saved lyrics.'
                  : '${audio.durationSec > 0 ? '${audio.durationSec.round()}s · ' : ''}${audio.mimeType}',
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: busy ? null : widget.onUploadAudio,
              icon: const Icon(Icons.upload_outlined),
              label: Text(audio == null ? 'Upload audio' : 'Replace audio'),
            ),
            OutlinedButton.icon(
              onPressed: busy || !hasLyrics || _dirty
                  ? null
                  : widget.onGenerateSong,
              icon: const Icon(Icons.library_music_outlined),
              label: const Text('Generate audio from lyrics'),
            ),
          ],
        ),
        if (hasLyrics && _dirty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Save your lyrics to generate audio from them.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: LinearProgressIndicator(),
          ),
      ],
    );
  }
}

/// Song/rhyme step 2 — "Transcript". Generates the timed ToneCraft Transcript
/// (lullaby / text / humming / instrumental with exact durations) from the
/// audio, and lets the creator edit it; edits are validated server-side.
class SongTranscriptStep extends ConsumerStatefulWidget {
  const SongTranscriptStep({
    required this.project,
    required this.busy,
    required this.onTranscribe,
    super.key,
  });

  final Project project;
  final bool busy;
  final VoidCallback onTranscribe;

  @override
  ConsumerState<SongTranscriptStep> createState() => _SongTranscriptStepState();
}

class _SongTranscriptStepState extends ConsumerState<SongTranscriptStep> {
  final _editor = TextEditingController();
  bool _editing = false;
  bool _checking = false;
  List<FormatIssue> _issues = const [];

  String get _text => widget.project.transcriptText ?? '';

  @override
  void dispose() {
    _editor.dispose();
    super.dispose();
  }

  Future<void> _validateAndSave() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _checking = true);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .saveTranscript(widget.project, _editor.text);
    if (!mounted) return;
    switch (result) {
      case Ok<FormatReport>(:final value):
        setState(() {
          _checking = false;
          _issues = value.issues;
          _editing = !value.valid;
        });
        if (value.valid) {
          ref.invalidate(projectProvider(widget.project.id));
          messenger.showSnackBar(
            const SnackBar(content: Text('Transcript valid and saved.')),
          );
        }
      case Err<FormatReport>(:final failure):
        setState(() => _checking = false);
        messenger.showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final project = widget.project;
    final busy = widget.busy || _checking;
    final hasTct = isTctText(_text);
    final List<TranscriptSegmentView> segments = hasTct
        ? parseTranscriptForDisplay(_text)
        : const [];

    if (project.audio == null) {
      return const StepStatusBanner(
        ready: false,
        text:
            'Add the lyrics and audio first — the transcript is built from '
            'the audio file.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepStatusBanner(
          ready: hasTct,
          text: hasTct
              ? '${segments.length} timed segments · ${_totalLabel(segments)}. '
                    'Continue to Characters, or edit below.'
              : _text.trim().isEmpty
              ? 'Generate the transcript to time every lullaby, text and '
                    'humming section of your audio.'
              : 'This transcript is in the old untimed format. Regenerate it '
                    'to get exact durations.',
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: busy ? null : widget.onTranscribe,
              icon: const Icon(Icons.subtitles_outlined),
              label: Text(
                hasTct ? 'Regenerate transcript' : 'Generate transcript',
              ),
            ),
            if (_text.trim().isNotEmpty)
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        _editing = !_editing;
                        _issues = const [];
                        if (_editing) _editor.text = _text;
                      }),
                icon: Icon(_editing ? Icons.close : Icons.edit_outlined),
                label: Text(_editing ? 'Cancel edit' : 'Edit'),
              ),
            if (_text.trim().isNotEmpty)
              IconButton(
                tooltip: 'Copy transcript',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  await Clipboard.setData(ClipboardData(text: _text));
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Transcript copied')),
                  );
                },
              ),
          ],
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: LinearProgressIndicator(),
          ),
        const SizedBox(height: 16),
        if (_editing) ...[
          TextField(
            controller: _editor,
            minLines: 10,
            maxLines: 20,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: const InputDecoration(
              labelText: 'ToneCraft transcript',
              alignLabelWithHint: true,
              helperText:
                  '[00:08.0-00:16.5] lullaby | Verse 1 | words…   '
                  '(kinds: lullaby, text, humming, instrumental)',
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: busy ? null : _validateAndSave,
            icon: const Icon(Icons.verified_outlined),
            label: const Text('Validate & save'),
          ),
          if (_issues.isNotEmpty) FormatIssueList(issues: _issues),
        ] else
          for (final s in segments) _SegmentTile(segment: s),
        if (!hasTct && _text.trim().isNotEmpty && !_editing)
          SelectableText(_text, style: theme.textTheme.bodyMedium),
      ],
    );
  }

  static String _totalLabel(List<TranscriptSegmentView> s) =>
      s.isEmpty ? '' : '${s.last.endSec.round()}s total';
}

class _SegmentTile extends StatelessWidget {
  const _SegmentTile({required this.segment});

  final TranscriptSegmentView segment;

  static String _t(double s) =>
      '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toStringAsFixed(1).padLeft(4, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (icon, color) = switch (segment.kind) {
      TranscriptKind.lullaby => (Icons.nightlight_round, scheme.primary),
      TranscriptKind.text => (
        Icons.record_voice_over_outlined,
        scheme.tertiary,
      ),
      TranscriptKind.humming => (Icons.graphic_eq, scheme.secondary),
      TranscriptKind.instrumental => (Icons.piano_outlined, scheme.outline),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(
          segment.text.isEmpty ? segment.section : segment.text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${segment.kind.label} · ${segment.section} · '
          '${_t(segment.startSec)}–${_t(segment.endSec)} '
          '(${segment.durationSec.toStringAsFixed(1)}s)',
        ),
      ),
    );
  }
}

class FormatIssueList extends StatelessWidget {
  const FormatIssueList({required this.issues, super.key});

  final List<FormatIssue> issues;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${issues.length} problem${issues.length == 1 ? '' : 's'} to fix',
            style: TextStyle(
              color: scheme.onErrorContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          for (final i in issues)
            Text('• $i', style: TextStyle(color: scheme.onErrorContainer)),
        ],
      ),
    );
  }
}

class StepStatusBanner extends StatelessWidget {
  const StepStatusBanner({required this.ready, required this.text, super.key});

  final bool ready;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ready ? scheme.primaryContainer : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            ready ? Icons.check_circle_outline : Icons.info_outline,
            color: ready ? scheme.primary : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}
