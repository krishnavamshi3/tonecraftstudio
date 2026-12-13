import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../character_vault/presentation/character_mention.dart';
import '../../character_vault/presentation/character_providers.dart';
import 'ideation_session.dart';
import 'project_providers.dart';
import 'song_steps.dart' show FormatIssueList, StepStatusBanner;

/// A starter file in the ToneCraft Script Format (docs/FORMATS.md) using the
/// project's real cast, for creators who write the script elsewhere.
String storyScriptTemplate(String title, List<String> cast) {
  final a = cast.isNotEmpty ? cast.first : 'Luna';
  final b = cast.length > 1 ? cast[1] : a;
  return '''Type: storyscript
Version: 1
Title: ${title.isEmpty ? 'My Story' : title}
Language: en
Style: Warm cozy storybook narration
Cast: ${cast.isEmpty ? 'Luna, Milo' : cast.join(', ')}

[Scene 1: Opening]
Duration: 10
Mood: calm, wondering
Setting: Where and when the scene takes place
Characters: $a, $b
Camera: slow push-in, eye level
Audio: soft ukulele, crickets
Dialogue:
Narrator: One or two short narration sentences.
$a: "A short line of dialogue."
Action:
$a: waves hello [0-4]
$b: smiles and nods [4-10]
''';
}

/// How the creator is writing the script.
enum ScriptMode { ideate, manual }

/// Story step "Script". Two clearly separate paths, picked with chips:
///
/// * **Ideate** (preferred): the project already knows its title, concept and
///   cast, so the creator only adds their thoughts (tapping a character chip
///   tags them), the AI drafts the script, and they review / revise it.
/// * **Manual**: download the format template, upload a finished script file.
///
/// Either way the script is validated against the format and the project's
/// cast, and **Done** only saves a valid one — scenes are built from it.
class StoryScriptStep extends ConsumerStatefulWidget {
  const StoryScriptStep({required this.project, required this.busy, super.key});

  final Project project;
  final bool busy;

  @override
  ConsumerState<StoryScriptStep> createState() => _StoryScriptStepState();
}

class _StoryScriptStepState extends ConsumerState<StoryScriptStep> {
  late final TextEditingController _text;
  final _notes = TextEditingController();
  final _changes = TextEditingController();
  final _session = IdeationSession();
  ScriptMode _mode = ScriptMode.ideate;
  bool _working = false;
  FormatReport? _report;

  /// Name of the uploaded file in Manual mode (shown so it is clear what loaded).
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
    _text = TextEditingController(text: isTcsText(_saved) ? _saved : '');
  }

  @override
  void dispose() {
    _text.dispose();
    _notes.dispose();
    _changes.dispose();
    super.dispose();
  }

  bool get _dirty => _text.text.trim() != _saved;

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Insert [tag] at the cursor of the ideation notes (tagging a character).
  void _insertTag(String tag) {
    final sel = _notes.selection;
    final text = _notes.text;
    final at = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final before = text.substring(0, at);
    final needsSpace =
        before.isNotEmpty && !before.endsWith(' ') && !before.endsWith('\n');
    final insert = '${needsSpace ? ' ' : ''}$tag ';
    _notes.value = TextEditingValue(
      text: text.replaceRange(at, end, insert),
      selection: TextSelection.collapsed(offset: at + insert.length),
    );
    setState(() {});
  }

  Future<void> _downloadTemplate() async {
    final res = await ref
        .read(textFileSaverProvider)
        .save(
          filename: 'tonecraft-script-template.txt',
          text: storyScriptTemplate(widget.project.title, [
            for (final c in _cast) c.name,
          ]),
        );
    if (!mounted) return;
    if (res case Err<void>(:final failure)) _snack(failure.message);
  }

  Future<void> _pickFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['txt', 'md', 'tcs'],
      withData: true,
    );
    final file = picked?.files.single;
    final bytes = file?.bytes;
    if (file == null || bytes == null) return;
    setState(() {
      _text.text = utf8.decode(bytes, allowMalformed: true);
      _uploadedName = file.name;
      _report = null;
    });
    await _check(save: false);
  }

  /// Draft a script (or, with [revise], revise the one in the editor applying
  /// the typed changes). Concept and cast always come from the project.
  Future<void> _ideate({bool revise = false}) async {
    final cast = _cast;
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
        .ideateStoryScript(
          project: widget.project,
          userNotes: revise ? changes : (notes.isEmpty ? null : notes),
          currentScript: revise ? _text.text.trim() : null,
          cast: [
            for (final c in cast)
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
          _text.text = value.scriptText;
          _working = false;
          _session.record(
            revise ? changes : (notes.isEmpty ? 'First draft' : notes),
          );
          if (revise) _changes.clear();
        });
        await _check(save: false);
      case Err<GeneratedScript>(:final failure):
        setState(() => _working = false);
        _snack(failure.message);
    }
  }

  Future<void> _check({required bool save}) async {
    setState(() => _working = true);
    final ctl = ref.read(projectStudioControllerProvider.notifier);
    final res = save
        ? await ctl.saveScript(widget.project, _text.text, _cast)
        : await ctl.checkScript(
            _text.text,
            _cast,
            projectType: widget.project.projectType,
          );
    if (!mounted) return;
    switch (res) {
      case Ok<FormatReport>(:final value):
        setState(() {
          _working = false;
          _report = value;
        });
        if (save && value.valid) {
          ref.invalidate(projectProvider(widget.project.id));
          // The script may introduce characters/props the cast doesn't have yet.
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Script saved.'),
              action: SnackBarAction(
                label: 'Check cast for missing',
                onPressed: () =>
                    context.push('/projects/${widget.project.id}/cast'),
              ),
            ),
          );
        }
      case Err<FormatReport>(:final failure):
        setState(() => _working = false);
        _snack(failure.message);
    }
  }

  void _startOver() {
    setState(() {
      _text.clear();
      _changes.clear();
      _report = null;
      _uploadedName = null;
      _session.reset();
    });
  }

  @override
  Widget build(BuildContext context) {
    // Watch (not just read) so the cast tags appear once the vault loads.
    ref.watch(charactersStreamProvider);
    final cast = _cast;
    final busy = widget.busy || _working;
    final ready = isTcsText(_saved);

    if (widget.project.castCharacterIds.isEmpty) {
      return const StepStatusBanner(
        ready: false,
        text:
            'Cast your characters first — the script is validated against them.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StepStatusBanner(
          ready: ready && !_dirty,
          text: ready && !_dirty
              ? 'Script saved and valid — continue to Scenes & video.'
              : 'Choose how to write the script. Only a valid script can be '
                    'saved.',
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              avatar: const Icon(Icons.auto_awesome_outlined, size: 18),
              label: const Text('Ideate'),
              selected: _mode == ScriptMode.ideate,
              onSelected: (_) => setState(() => _mode = ScriptMode.ideate),
            ),
            ChoiceChip(
              avatar: const Icon(Icons.upload_file_outlined, size: 18),
              label: const Text('Manual'),
              selected: _mode == ScriptMode.manual,
              onSelected: (_) => setState(() => _mode = ScriptMode.manual),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_mode == ScriptMode.ideate)
          ..._ideateSection(cast, busy)
        else
          ..._manualSection(busy),
        if (_text.text.trim().isNotEmpty) ..._editorSection(busy),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
        ..._reportSection(),
      ],
    );
  }

  List<Widget> _ideateSection(List<Character> cast, bool busy) {
    final theme = Theme.of(context);
    final concept = widget.project.concept.trim();
    // Once there is a draft the revise box below takes over, so the first-draft
    // inputs (and a second 'generate') are not shown.
    if (_text.text.trim().isNotEmpty) return const [];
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
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Cast — tap to tag in your notes',
                style: theme.textTheme.labelSmall,
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final c in cast)
                    ActionChip(
                      label: Text(c.handle),
                      onPressed: busy ? null : () => _insertTag(c.handle),
                    ),
                ],
              ),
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
          minLines: 4,
          maxLines: 8,
          maxLength: 1200,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'Your thoughts on the script (optional)',
            hintText:
                'e.g. @Luna is shy at first; @Milo makes her laugh. Gentle '
                'ending with a lullaby under the moon…',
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
          label: const Text('Generate script'),
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> _manualSection(bool busy) {
    return [
      Text(
        'Write the script yourself in the ToneCraft format: download the '
        'template, fill it in, then upload it.',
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
            onPressed: busy ? null : _pickFile,
            icon: const Icon(Icons.upload_file_outlined),
            label: Text(
              _uploadedName == null ? 'Upload script file' : 'Replace file',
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

  /// The draft: review/edit it, ask the AI to revise it (Ideate), then Done.
  List<Widget> _editorSection(bool busy) {
    final ideate = _mode == ScriptMode.ideate;
    return [
      CharacterMention(
        controller: _text,
        projectId: widget.project.id,
        child: TextField(
          controller: _text,
          minLines: 12,
          maxLines: 28,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          onChanged: (_) => setState(() => _report = null),
          decoration: InputDecoration(
            labelText: ideate ? 'Review & edit the script' : 'Script',
            alignLabelWithHint: true,
          ),
        ),
      ),
      if (ideate) ...[
        const SizedBox(height: 12),
        IdeationRoundsNotice(
          session: _session,
          busy: busy,
          onCompact: () => setState(() {
            _session.compact();
            _changes.clear();
          }),
        ),
        if (!_session.exhausted) ...[
          const SizedBox(height: 12),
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
                labelText: 'Ask AI to change the script',
                hintText:
                    'e.g. Make scene 3 funnier, give Milo more lines, end with a lullaby…',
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
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton.icon(
            onPressed: busy || !_dirty ? null : () => _check(save: true),
            icon: const Icon(Icons.check_rounded),
            label: Text(_dirty ? 'Done' : 'Saved'),
          ),
          OutlinedButton.icon(
            onPressed: busy ? null : () => _check(save: false),
            icon: const Icon(Icons.rule_rounded),
            label: const Text('Check script'),
          ),
          TextButton(
            onPressed: busy ? null : _startOver,
            child: const Text('Start over'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _reportSection() {
    final report = _report;
    if (report == null) return const [];
    if (!report.valid) return [FormatIssueList(issues: report.issues)];
    return [
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Text(
          '✓ Valid · ${report.summary['sceneCount']} scenes · '
          '${report.summary['totalDurationSec']}s total'
          '${_dirty ? ' — tap “Done” to save it.' : ''}',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    ];
  }
}
