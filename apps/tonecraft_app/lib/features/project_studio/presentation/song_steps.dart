import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../character_vault/presentation/character_mention.dart';
import '../../character_vault/presentation/character_providers.dart';
import 'ideation_session.dart';
import 'project_providers.dart';
import 'story_steps.dart' show ScriptMode;

/// Song/rhyme step 1 — "Lyrics & audio". Output is BOTH lyrics and an audio
/// file. The lyrics have two clearly separate paths (chips):
///
/// * **Ideate** (preferred): the project already knows its title and concept,
///   so the creator just adds their thoughts, the AI drafts the lyrics, and they
///   review / revise them.
/// * **Manual**: download the lyrics template, upload a finished file.
///
/// **Done** saves the lyrics; the audio is then uploaded or generated from them.
class SongLyricsAudioStep extends ConsumerStatefulWidget {
  const SongLyricsAudioStep({
    required this.project,
    required this.busy,
    required this.onUploadAudio,
    required this.onGenerateSong,
    super.key,
  });

  final Project project;
  final bool busy;
  final VoidCallback onUploadAudio;
  final VoidCallback onGenerateSong;

  @override
  ConsumerState<SongLyricsAudioStep> createState() =>
      _SongLyricsAudioStepState();
}

/// A starter lyrics file in the ToneCraft lyric format, for creators who write
/// the lyrics elsewhere.
String lyricsTemplate(String title, List<String> cast) {
  final names = cast.isEmpty ? 'Luna, Milo' : cast.join(', ');
  return '''Type: lyric
Title: ${title.isEmpty ? 'My Nursery Rhyme' : title}
Style: Cheerful toddler nursery rhyme, warm acoustic xylophone, soft ukulele

[Opening Music]
Characters: $names
Singer: Off-Screen
Action: A welcoming visual moment while the opening melody plays.

[Verse 1]
Characters: $names
Singer: Off-Screen
Lyrics:
Two short, catchy rhyming lines for kids to sing along.
Action: A joyful action that matches the lyrics.

[Chorus]
Characters: $names
Singer: Off-Screen
Lyrics:
The repeating hook, one or two lines.
Action: A playful action.
''';
}

class _SongLyricsAudioStepState extends ConsumerState<SongLyricsAudioStep> {
  late final TextEditingController _lyrics;
  final _notes = TextEditingController();
  final _changes = TextEditingController();
  final _session = IdeationSession();
  ScriptMode _mode = ScriptMode.ideate;
  bool _working = false;
  String? _uploadedName;

  String get _saved => widget.project.scriptText?.trim() ?? '';

  List<Character> get _cast {
    final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    return [
      for (final c in all)
        if (widget.project.castCharacterIds.contains(c.id)) c,
    ];
  }

  @override
  void initState() {
    super.initState();
    _lyrics = TextEditingController(text: _saved);
  }

  @override
  void didUpdateWidget(covariant SongLyricsAudioStep old) {
    super.didUpdateWidget(old);
    // A save elsewhere changed the stored lyrics: show them.
    if (old.project.scriptText != widget.project.scriptText &&
        _lyrics.text.trim() != _saved) {
      _lyrics.text = _saved;
    }
  }

  @override
  void dispose() {
    _lyrics.dispose();
    _notes.dispose();
    _changes.dispose();
    super.dispose();
  }

  bool get _dirty => _lyrics.text.trim() != _saved;

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _downloadTemplate() async {
    final res = await ref
        .read(textFileSaverProvider)
        .save(
          filename: 'tonecraft-lyrics-template.txt',
          text: lyricsTemplate(widget.project.title, [
            for (final c in _cast) c.name,
          ]),
        );
    if (!mounted) return;
    if (res case Err<void>(:final failure)) _snack(failure.message);
  }

  Future<void> _pickLyricsFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['txt', 'md'],
      withData: true,
    );
    final file = picked?.files.single;
    final bytes = file?.bytes;
    if (file == null || bytes == null) return;
    setState(() {
      _lyrics.text = utf8.decode(bytes, allowMalformed: true);
      _uploadedName = file.name;
    });
    _snack('Lyrics loaded — review, then tap Done.');
  }

  /// Draft lyrics (or revise the editor's with [revise]). Not saved until Done.
  Future<void> _ideate({bool revise = false}) async {
    final changes = _changes.text.trim();
    final notes = _notes.text.trim();
    if (revise && changes.isEmpty) {
      _snack('Describe what to change first.');
      return;
    }
    if (_session.exhausted) {
      _snack('Compact the conversation to continue ideating.');
      return;
    }
    setState(() => _working = true);
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .ideateLyrics(
          project: widget.project,
          userNotes: revise ? changes : (notes.isEmpty ? null : notes),
          currentLyrics: revise ? _lyrics.text.trim() : null,
          cast: [
            for (final c in _cast)
              ScriptCastMember(
                name: c.name,
                role: widget.project.castRoles[c.id]?.wire ?? 'Character',
                styleDna: c.styleDna,
                tag: c.handle,
              ),
          ],
        );
    if (!mounted) return;
    switch (res) {
      case Ok<GeneratedScript>(:final value):
        setState(() {
          _lyrics.text = value.scriptText;
          _working = false;
          _session.record(
            revise ? changes : (notes.isEmpty ? 'First draft' : notes),
          );
          if (revise) _changes.clear();
        });
      case Err<GeneratedScript>(:final failure):
        setState(() => _working = false);
        _snack(failure.message);
    }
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

  List<Widget> _ideateSection(bool busy) {
    // Once there is a draft the revise box takes over; no second 'generate'.
    if (_lyrics.text.trim().isNotEmpty) return const [];
    final theme = Theme.of(context);
    final concept = widget.project.concept.trim();
    final cast = _cast;
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('The AI already knows', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(
                [
                  widget.project.title,
                  if (concept.isNotEmpty) concept,
                ].join(' — '),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
              if (cast.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final c in cast)
                      ActionChip(
                        label: Text(c.handle),
                        onPressed: busy
                            ? null
                            : () => setState(
                                () => _notes.text =
                                    '${_notes.text} ${c.handle} '.trimLeft(),
                              ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 12),
      CharacterMention(
        controller: _notes,
        projectId: widget.project.id,
        child: TextField(
          controller: _notes,
          minLines: 3,
          maxLines: 6,
          maxLength: 1200,
          decoration: const InputDecoration(
            labelText: 'Your thoughts on the lyrics (optional)',
            hintText:
                'e.g. Gentle lullaby, repeat “twinkle” in the chorus, end with '
                'a yawn…',
            alignLabelWithHint: true,
          ),
        ),
      ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: busy ? null : () => _ideate(),
          icon: const Icon(Icons.auto_awesome_outlined),
          label: const Text('Generate lyrics'),
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> _manualSection(bool busy) {
    return [
      Text(
        'Write the lyrics yourself: download the template, fill it in, then '
        'upload it.',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          OutlinedButton.icon(
            onPressed: busy ? null : _downloadTemplate,
            icon: const Icon(Icons.download_outlined),
            label: const Text('Download template (.txt)'),
          ),
          FilledButton.tonalIcon(
            onPressed: busy ? null : _pickLyricsFile,
            icon: const Icon(Icons.upload_file_outlined),
            label: Text(
              _uploadedName == null ? 'Upload lyrics file' : 'Replace file',
            ),
          ),
        ],
      ),
      if (_uploadedName != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Loaded: $_uploadedName',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      const SizedBox(height: 16),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Watch (not just read) so the cast tags appear once the vault loads.
    ref.watch(charactersStreamProvider);
    final busy = widget.busy || _working;
    final audio = widget.project.audio;
    final hasLyrics = _saved.isNotEmpty;
    final ready = hasLyrics && audio != null;
    final ideate = _mode == ScriptMode.ideate;
    final hasText = _lyrics.text.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepStatusBanner(
          ready: ready,
          text: ready
              ? 'Lyrics and audio are ready — continue to Transcript.'
              : 'This step needs both lyrics and an audio file. Write the '
                    'lyrics (Ideate or Manual), then upload or generate the '
                    'audio.',
        ),
        const SizedBox(height: 20),
        Text('1 · Lyrics', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              avatar: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('Ideate'),
              selected: ideate,
              onSelected: (_) => setState(() => _mode = ScriptMode.ideate),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.upload_file_outlined, size: 18),
              label: const Text('Manual'),
              selected: !ideate,
              onSelected: (_) => setState(() => _mode = ScriptMode.manual),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ...(ideate ? _ideateSection(busy) : _manualSection(busy)),
        if (hasText) ...[
          CharacterMention(
            controller: _lyrics,
            projectId: widget.project.id,
            child: TextField(
              controller: _lyrics,
              minLines: 8,
              maxLines: 16,
              maxLength: 12000,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                alignLabelWithHint: true,
                labelText: ideate ? 'Review & edit the lyrics' : 'Lyrics',
              ),
            ),
          ),
          if (ideate) ...[
            const SizedBox(height: 8),
            IdeationRoundsNotice(
              session: _session,
              busy: busy,
              onCompact: () => setState(() {
                _session.compact();
                _changes.clear();
              }),
            ),
            if (!_session.exhausted) ...[
              const SizedBox(height: 8),
              CharacterMention(
                controller: _changes,
                projectId: widget.project.id,
                child: TextField(
                  controller: _changes,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 600,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Ask AI to change the lyrics',
                    hintText:
                        'e.g. Make the chorus shorter, add a yawning line…',
                    alignLabelWithHint: true,
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: busy || _changes.text.trim().isEmpty
                      ? null
                      : () => _ideate(revise: true),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Revise with AI'),
                ),
              ),
            ],
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: busy || !_dirty ? null : _save,
                icon: const Icon(Icons.check_rounded),
                label: Text(_dirty ? 'Done' : 'Saved'),
              ),
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        _lyrics.clear();
                        _changes.clear();
                        _uploadedName = null;
                        _session.reset();
                      }),
                child: const Text('Start over'),
              ),
            ],
          ),
        ],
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
