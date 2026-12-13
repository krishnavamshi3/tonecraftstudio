import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../character_vault/presentation/character_providers.dart';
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

/// Story step "Script": write it with AI, or upload/paste a script in the
/// ToneCraft format. It is validated against the format and the project's cast,
/// and only a valid script is saved — scenes are built from it.
class StoryScriptStep extends ConsumerStatefulWidget {
  const StoryScriptStep({required this.project, required this.busy, super.key});

  final Project project;
  final bool busy;

  @override
  ConsumerState<StoryScriptStep> createState() => _StoryScriptStepState();
}

class _StoryScriptStepState extends ConsumerState<StoryScriptStep> {
  late final TextEditingController _text;
  final _changes = TextEditingController();
  bool _working = false;
  FormatReport? _report;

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
    _changes.dispose();
    super.dispose();
  }

  bool get _dirty => _text.text.trim() != _saved;

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _pickFile() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['txt', 'md', 'tcs'],
      withData: true,
    );
    final bytes = picked?.files.single.bytes;
    if (bytes == null) return;
    setState(() {
      _text.text = utf8.decode(bytes, allowMalformed: true);
      _report = null;
    });
    await _check(save: false);
  }

  /// First ideation (no script yet) or a re-ideation: when the editor already
  /// holds a script, the AI revises it applying the typed changes. Cast and
  /// concept always come from the project's own characters.
  Future<void> _ideate({bool revise = false}) async {
    final cast = _cast;
    final changes = _changes.text.trim();
    if (revise && changes.isEmpty) {
      _snack('Describe what to change first.');
      return;
    }
    setState(() => _working = true);
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .ideateStoryScript(
          project: widget.project,
          userNotes: revise ? changes : null,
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
          _snack('Script valid and saved.');
        }
      case Err<FormatReport>(:final failure):
        setState(() => _working = false);
        _snack(failure.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cast = _cast;
    final busy = widget.busy || _working;
    final report = _report;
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
              : 'Ideate the script with AI, or upload a ToneCraft script file. '
                    'Only a valid script can be saved.',
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: busy ? null : () => _ideate(),
              icon: const Icon(Icons.auto_awesome_outlined),
              label: Text(
                _text.text.trim().isEmpty
                    ? 'Ideate with AI'
                    : 'Start over with AI',
              ),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : _pickFile,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Upload script file'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(
                    text: storyScriptTemplate(widget.project.title, [
                      for (final c in cast) c.name,
                    ]),
                  ),
                );
                _snack(
                  'Script format template copied — paste it into your editor.',
                );
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copy format template'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _text,
          minLines: 12,
          maxLines: 28,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          onChanged: (_) => setState(() => _report = null),
          decoration: const InputDecoration(
            labelText: 'ToneCraft script',
            alignLabelWithHint: true,
            hintText: 'Type: storyscript\nVersion: 1\n…',
          ),
        ),
        if (_text.text.trim().isNotEmpty) ...[
          const SizedBox(height: 12),
          TextField(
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
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: busy || _changes.text.trim().isEmpty
                  ? null
                  : () => _ideate(revise: true),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Re-ideate with changes'),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: busy || _text.text.trim().isEmpty
                  ? null
                  : () => _check(save: false),
              icon: const Icon(Icons.rule_rounded),
              label: const Text('Check script'),
            ),
            FilledButton.icon(
              onPressed: busy || _text.text.trim().isEmpty || !_dirty
                  ? null
                  : () => _check(save: true),
              icon: const Icon(Icons.verified_outlined),
              label: const Text('Validate & save'),
            ),
          ],
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
        if (report != null && report.valid)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              '✓ Valid · ${report.summary['sceneCount']} scenes · '
              '${report.summary['totalDurationSec']}s total'
              '${_dirty ? ' — tap “Validate & save” to keep it.' : ''}',
              style: theme.textTheme.bodyMedium,
            ),
          ),
        if (report != null && !report.valid)
          FormatIssueList(issues: report.issues),
      ],
    );
  }
}
