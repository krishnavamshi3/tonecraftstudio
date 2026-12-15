import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../character_vault/presentation/character_providers.dart';
import '../../location_vault/presentation/location_providers.dart';
import 'project_providers.dart';

/// "Ideate the whole concept": the creator's rough idea, length and audio go in;
/// one package comes out to review and edit — refined concept, look & continuity
/// bible, scene outline and the cast/places the story needs. Only what the
/// creator accepts is saved (concept, look bible, outline); the script step then
/// follows it and every frame/clip prompt carries the look.
class IdeateCard extends ConsumerStatefulWidget {
  const IdeateCard({
    required this.project,
    required this.castNames,
    this.onSaved,
    super.key,
  });

  final Project project;
  final List<String> castNames;
  final VoidCallback? onSaved;

  @override
  ConsumerState<IdeateCard> createState() => _IdeateCardState();
}

class _IdeateCardState extends ConsumerState<IdeateCard> {
  late final _idea = TextEditingController(text: widget.project.concept);
  final _audio = TextEditingController();
  final _concept = TextEditingController();
  final _look = TextEditingController();
  int _seconds = 40;
  ConceptIdeation? _result;
  bool _working = false;

  @override
  void dispose() {
    _idea.dispose();
    _audio.dispose();
    _concept.dispose();
    _look.dispose();
    super.dispose();
  }

  void _snack(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _ideate() async {
    setState(() => _working = true);
    final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .ideateConcept(
          project: widget.project,
          idea: _idea.text,
          targetDurationSec: _seconds,
          audioNotes: _audio.text,
          castNames: widget.castNames,
          candidates: [
            for (final c in all)
              if (c.isGlobal && !widget.project.castCharacterIds.contains(c.id))
                c,
          ],
          places: [
            for (final l
                in ref.read(locationsStreamProvider).valueOrNull ?? const [])
              if (l.isGlobal || l.projectId == widget.project.id) l,
          ],
        );
    if (!mounted) return;
    switch (res) {
      case Ok<ConceptIdeation>(:final value):
        setState(() {
          _working = false;
          _result = value;
          _concept.text = value.concept;
          _look.text = value.look;
        });
      case Err<ConceptIdeation>(:final failure):
        setState(() => _working = false);
        _snack(failure.message);
    }
  }

  Future<void> _accept() async {
    final r = _result;
    if (r == null) return;
    setState(() => _working = true);
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .acceptIdeation(
          widget.project,
          concept: _concept.text,
          look: _look.text,
          outlineText: r.outlineText,
        );
    if (!mounted) return;
    switch (res) {
      case Ok<Project>():
        setState(() {
          _working = false;
          _result = null;
        });
        if (!r.cast.isEmpty) {
          ref.read(ideatedCastProvider(widget.project.id).notifier).state =
              r.cast;
        }
        widget.onSaved?.call();
        _snack(
          'Saved. Add the suggested characters and places below, then write '
          'the script — it will follow this outline and look.',
        );
      case Err<Project>(:final failure):
        setState(() => _working = false);
        _snack(failure.message);
    }
  }

  /// What is already saved on the project, so "Use this" visibly lands.
  List<Widget> _saved(ThemeData theme) {
    final look = widget.project.agentMemory?.worldBible.trim() ?? '';
    final outline = widget.project.agentMemory?.storyArcSummary.trim() ?? '';
    if (look.isEmpty && outline.isEmpty) return const [];
    Widget block(String label, String text) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelLarge),
          const SizedBox(height: 2),
          SelectableText(text, style: theme.textTheme.bodySmall),
        ],
      ),
    );
    return [
      const Divider(height: 28),
      Row(
        children: [
          Icon(Icons.check_circle, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text('Saved to this project', style: theme.textTheme.titleSmall),
        ],
      ),
      if (widget.project.concept.trim().isNotEmpty)
        block('Concept', widget.project.concept.trim()),
      if (look.isNotEmpty) block('Look & continuity', look),
      if (outline.isNotEmpty) block('Scene outline', outline),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final r = _result;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ideate the whole concept',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Give a rough idea, a length and the sound you want. You get one '
              'package to edit: the story, the look of the film, a scene '
              'outline and the cast.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _idea,
              minLines: 2,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Your idea',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<int>(
                    isExpanded: true,
                    initialValue: _seconds,
                    decoration: const InputDecoration(
                      labelText: 'Length',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final s in const [20, 30, 40, 60, 90, 120])
                        DropdownMenuItem(value: s, child: Text('$s seconds')),
                    ],
                    onChanged: (v) => setState(() => _seconds = v ?? 40),
                  ),
                ),
                SizedBox(
                  width: 320,
                  child: TextField(
                    controller: _audio,
                    decoration: const InputDecoration(
                      labelText: 'Audio (optional)',
                      hintText: 'e.g. soft lullaby, rain, narrator',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                FilledButton.icon(
                  onPressed: _working ? null : _ideate,
                  icon: _working
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(r == null ? 'Ideate' : 'Ideate again'),
                ),
              ],
            ),
            if (r == null) ..._saved(theme),
            if (r != null) ...[
              const Divider(height: 28),
              TextField(
                controller: _concept,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Concept',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _look,
                minLines: 3,
                maxLines: 8,
                maxLength: 1200,
                decoration: const InputDecoration(
                  labelText: 'Look & continuity (applies to every scene)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 6),
              Text('Scene outline', style: theme.textTheme.titleSmall),
              for (final (i, s) in r.outline.indexed)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${i + 1}. ${s.title}'),
                  subtitle: Text(
                    [
                      s.summary,
                      if (s.camera.isNotEmpty) 'Camera: ${s.camera}',
                      if (s.audio.isNotEmpty) 'Audio: ${s.audio}',
                    ].join('\n'),
                  ),
                  trailing: s.durationSec == null
                      ? null
                      : Text('${s.durationSec}s'),
                ),
              if (!r.cast.isEmpty) ...[
                const SizedBox(height: 6),
                Text('Cast & places', style: theme.textTheme.titleSmall),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final n in r.cast.newCharacters)
                      Chip(label: Text(n.name)),
                    for (final p in r.cast.newPlaces)
                      Chip(
                        avatar: const Icon(Icons.place_outlined, size: 16),
                        label: Text(p.name),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  FilledButton(
                    onPressed: _working ? null : _accept,
                    child: const Text('Use this'),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: _working
                        ? null
                        : () => setState(() => _result = null),
                    child: const Text('Discard'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
