import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../character_vault/presentation/character_providers.dart';
import 'concept_template.dart';
import 'project_options.dart';

/// State behind [ConceptForm]: one text box per question, the picked
/// characters, and the new-character names. [compose] builds the single
/// concept string stored on the project.
class ConceptFormController extends ChangeNotifier {
  ConceptFormController([String initial = '']) {
    final data = ConceptData.parse(initial);
    _legacy = data.unlabeled;
    tags = [...data.tags];
    newCharacters.text = data.newCharacters;
    for (final e in data.fields.entries) {
      field(e.key).text = e.value;
    }
    newCharacters.addListener(notifyListeners);
  }

  final _fields = <String, TextEditingController>{};
  final newCharacters = TextEditingController();

  /// '@Tags' of existing characters picked for this project.
  List<String> tags = [];

  /// Ids of picked characters (known only for picks made in this session).
  final Map<String, String> idsByTag = {};

  /// Older free-form concept text, shown in the first question until edited.
  String _legacy = '';

  TextEditingController field(String key) => _fields.putIfAbsent(key, () {
    final c = TextEditingController();
    c.addListener(notifyListeners);
    return c;
  });

  /// Character ids to pre-cast (only characters picked in this session).
  List<String> get pickedIds => [
    for (final t in tags)
      if (idsByTag[t] != null) idsByTag[t]!,
  ];

  void addCharacters(Iterable<Character> chosen) {
    for (final c in chosen) {
      final tag = c.handle;
      if (!tags.contains(tag)) tags = [...tags, tag];
      idsByTag[tag] = c.id;
    }
    notifyListeners();
  }

  void removeTag(String tag) {
    tags = tags.where((t) => t != tag).toList();
    idsByTag.remove(tag);
    notifyListeners();
  }

  ConceptData _data(ProjectType type) {
    final fields = {for (final e in _fields.entries) e.key: e.value.text};
    // An older free-form concept lives in the first question until replaced.
    final firstKey = conceptSpecsFor(type).first.key;
    if (_legacy.isNotEmpty && (fields[firstKey] ?? '').trim().isEmpty) {
      fields[firstKey] = _legacy;
    }
    return ConceptData(
      fields: fields,
      tags: tags,
      newCharacters: newCharacters.text,
    );
  }

  String compose(ProjectType type) => _data(type).compose(type);

  /// Fill the first question from a legacy concept (call once after parse).
  void applyLegacy(ProjectType type) {
    if (_legacy.isEmpty) return;
    final c = field(conceptSpecsFor(type).first.key);
    if (c.text.trim().isEmpty) c.text = _legacy;
    _legacy = '';
  }

  int words(ProjectType type) => countWords(compose(type));

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    newCharacters.dispose();
    super.dispose();
  }
}

/// A short, focused form for the project concept: characters (type `@` or tap
/// "@ Add character" to pick from your vault; names that don't exist yet go in
/// a comma-separated list) plus the questions that fit the [type].
class ConceptForm extends ConsumerStatefulWidget {
  const ConceptForm({required this.controller, required this.type, super.key});

  final ConceptFormController controller;
  final ProjectType type;

  @override
  ConsumerState<ConceptForm> createState() => _ConceptFormState();
}

class _ConceptFormState extends ConsumerState<ConceptForm> {
  @override
  void initState() {
    super.initState();
    widget.controller.applyLegacy(widget.type);
  }

  Future<void> _pick() async {
    final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final chosen = await showCharacterPickerDialog(
      context,
      characters: [
        for (final c in all)
          if (c.isGlobal) c,
      ],
      selectedTags: widget.controller.tags,
    );
    if (chosen != null) widget.controller.addCharacters(chosen);
  }

  /// Typing '@' opens the picker instead of leaving a raw '@' in the text.
  void _onNewCharactersChanged(String value) {
    final c = widget.controller.newCharacters;
    final sel = c.selection;
    final at = sel.isValid ? sel.baseOffset : value.length;
    if (at > 0 && at <= value.length && value[at - 1] == '@') {
      c.value = TextEditingValue(
        text: value.replaceRange(at - 1, at, ''),
        selection: TextSelection.collapsed(offset: at - 1),
      );
      _pick();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ctl = widget.controller;
    // Keep the vault stream alive so the @ picker already has the characters.
    ref.watch(charactersStreamProvider);
    return ListenableBuilder(
      listenable: ctl,
      builder: (context, _) {
        final words = ctl.words(widget.type);
        final over = words > kConceptMaxWords;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Characters you have in mind',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final t in ctl.tags)
                  InputChip(label: Text(t), onDeleted: () => ctl.removeTag(t)),
                ActionChip(
                  avatar: const Icon(Icons.alternate_email, size: 16),
                  label: const Text('Add character'),
                  onPressed: _pick,
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: ctl.newCharacters,
              onChanged: _onNewCharactersChanged,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'New characters (comma separated)',
                hintText:
                    'e.g. Pip, Bella the owl — type @ to pick existing ones',
              ),
            ),
            for (final spec in conceptSpecsFor(widget.type)) ...[
              const SizedBox(height: 12),
              TextField(
                controller: ctl.field(spec.key),
                minLines: spec.minLines,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: spec.label,
                  hintText: spec.hint,
                  alignLabelWithHint: true,
                ),
              ),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  over
                      ? 'Over $kConceptMaxWords words ($words)'
                      : '$words / $kConceptMaxWords words',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: over ? theme.colorScheme.error : null,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Multi-select picker over [characters] (already tagged ones start checked).
/// Returns the characters ticked, or null when cancelled.
Future<List<Character>?> showCharacterPickerDialog(
  BuildContext context, {
  required List<Character> characters,
  List<String> selectedTags = const [],
}) {
  return showDialog<List<Character>>(
    context: context,
    builder: (_) => _CharacterPickerDialog(
      characters: characters,
      selectedTags: selectedTags,
    ),
  );
}

class _CharacterPickerDialog extends StatefulWidget {
  const _CharacterPickerDialog({
    required this.characters,
    required this.selectedTags,
  });

  final List<Character> characters;
  final List<String> selectedTags;

  @override
  State<_CharacterPickerDialog> createState() => _CharacterPickerDialogState();
}

class _CharacterPickerDialogState extends State<_CharacterPickerDialog> {
  late final Set<String> _picked = {
    for (final c in widget.characters)
      if (widget.selectedTags.contains(c.handle)) c.id,
  };
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final c in widget.characters)
        if (q.isEmpty ||
            c.name.toLowerCase().contains(q) ||
            c.handle.toLowerCase().contains(q))
          c,
    ];
    return AlertDialog(
      title: const Text('Choose characters'),
      content: SizedBox(
        width: 420,
        height: 360,
        child: widget.characters.isEmpty
            ? const Center(
                child: Text(
                  'No global characters yet — type new names in the box '
                  'instead, or create characters first.',
                  textAlign: TextAlign.center,
                ),
              )
            : Column(
                children: [
                  TextField(
                    autofocus: true,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search characters',
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final c in shown)
                          CheckboxListTile(
                            value: _picked.contains(c.id),
                            onChanged: (v) => setState(
                              () => v == true
                                  ? _picked.add(c.id)
                                  : _picked.remove(c.id),
                            ),
                            secondary: CircleAvatar(
                              backgroundImage: c.mainImage == null
                                  ? null
                                  : NetworkImage(c.mainImage!.url),
                              child: c.mainImage == null
                                  ? Text(
                                      c.name.isEmpty
                                          ? '?'
                                          : c.name[0].toUpperCase(),
                                    )
                                  : null,
                            ),
                            title: Text(c.name),
                            subtitle: Text(c.handle),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop([
            for (final c in widget.characters)
              if (_picked.contains(c.id)) c,
          ]),
          child: const Text('Add'),
        ),
      ],
    );
  }
}
