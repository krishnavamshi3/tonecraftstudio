import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../character_vault/presentation/character_mention.dart';
import '../../character_vault/presentation/character_providers.dart';
import '../../location_vault/presentation/location_providers.dart';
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
    placeTags = [...data.placeTags];
    newPlaces.text = data.newPlaces;
    for (final e in data.fields.entries) {
      field(e.key).text = e.value;
    }
    newCharacters.addListener(notifyListeners);
    newPlaces.addListener(notifyListeners);
  }

  final _fields = <String, TextEditingController>{};
  final newCharacters = TextEditingController();
  final newPlaces = TextEditingController();

  /// '@Tags' of existing places picked for this project.
  List<String> placeTags = [];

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

  void addPlaces(Iterable<Location> chosen) {
    for (final l in chosen) {
      if (l.tag.isNotEmpty && !placeTags.contains(l.tag)) {
        placeTags = [...placeTags, l.tag];
      }
    }
    notifyListeners();
  }

  void removePlace(String tag) {
    placeTags = placeTags.where((t) => t != tag).toList();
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
      placeTags: placeTags,
      newPlaces: newPlaces.text,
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
    newPlaces.dispose();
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

  Future<void> _pickPlaces() async {
    final all = ref.read(locationsStreamProvider).valueOrNull ?? const [];
    final chosen = await showLocationPickerDialog(
      context,
      locations: [
        for (final l in all)
          if (l.isGlobal) l,
      ],
      selectedTags: widget.controller.placeTags,
    );
    if (chosen != null) widget.controller.addPlaces(chosen);
  }

  /// Typing '@' in the new-places box opens the place picker.
  void _onNewPlacesChanged(String value) {
    final c = widget.controller.newPlaces;
    final sel = c.selection;
    final at = sel.isValid ? sel.baseOffset : value.length;
    if (at > 0 && at <= value.length && value[at - 1] == '@') {
      c.value = TextEditingValue(
        text: value.replaceRange(at - 1, at, ''),
        selection: TextSelection.collapsed(offset: at - 1),
      );
      _pickPlaces();
    }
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
    ref.watch(locationsStreamProvider);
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
            const SizedBox(height: 16),
            Text('Places you have in mind', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final t in ctl.placeTags)
                  InputChip(
                    avatar: const Icon(Icons.place_outlined, size: 16),
                    label: Text(t),
                    onDeleted: () => ctl.removePlace(t),
                  ),
                ActionChip(
                  avatar: const Icon(Icons.add_location_alt_outlined, size: 16),
                  label: const Text('Add place'),
                  onPressed: _pickPlaces,
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: ctl.newPlaces,
              onChanged: _onNewPlacesChanged,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'New places (comma separated)',
                hintText:
                    'e.g. Mimi\'s kitchen, the moonlit garden — type @ to pick '
                    'existing ones',
              ),
            ),
            for (final spec in conceptSpecsFor(widget.type)) ...[
              const SizedBox(height: 12),
              CharacterMention(
                controller: ctl.field(spec.key),
                child: TextField(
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
              ),
              if (spec.targetWords != null)
                _TargetWordsCounter(
                  controller: ctl.field(spec.key),
                  target: spec.targetWords!,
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

/// One row in a picker dialog.
class _PickItem {
  const _PickItem({
    required this.id,
    required this.name,
    required this.tag,
    required this.group,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String tag;

  /// Section header shown above the row ('' for none).
  final String group;
  final String? imageUrl;
}

_PickItem _charItem(Character c) => _PickItem(
  id: c.id,
  name: c.name,
  tag: c.handle,
  group: 'Characters',
  imageUrl: c.mainImage?.url,
);

_PickItem _placeItem(Location l) => _PickItem(
  id: l.id,
  name: l.name,
  tag: l.tag,
  group: 'Places',
  imageUrl: l.referenceImages.isEmpty ? null : l.referenceImages.first,
);

/// Multi-select picker over [characters] (already tagged ones start checked).
/// Returns the characters ticked, or null when cancelled.
Future<List<Character>?> showCharacterPickerDialog(
  BuildContext context, {
  required List<Character> characters,
  List<String> selectedTags = const [],
}) async {
  final ids = await _showPicker(
    context,
    title: 'Choose characters',
    emptyText:
        'No global characters yet — type new names in the box instead, or '
        'create characters first.',
    items: [for (final c in characters) _charItem(c)],
    selectedTags: selectedTags,
  );
  if (ids == null) return null;
  return [
    for (final c in characters)
      if (ids.contains(c.id)) c,
  ];
}

/// Multi-select picker over [locations]; returns the places ticked.
Future<List<Location>?> showLocationPickerDialog(
  BuildContext context, {
  required List<Location> locations,
  List<String> selectedTags = const [],
}) async {
  final ids = await _showPicker(
    context,
    title: 'Choose places',
    emptyText:
        'No global places yet — type new names in the box instead, or create '
        'places first.',
    items: [for (final l in locations) _placeItem(l)],
    selectedTags: selectedTags,
  );
  if (ids == null) return null;
  return [
    for (final l in locations)
      if (ids.contains(l.id)) l,
  ];
}

/// `@` mention picker: characters AND places in one list. Returns the chosen
/// '@Tags' in list order, or null when cancelled.
Future<List<String>?> showMentionPickerDialog(
  BuildContext context, {
  required List<Character> characters,
  List<Location> locations = const [],
}) async {
  final items = [
    for (final c in characters) _charItem(c),
    for (final l in locations) _placeItem(l),
  ];
  final ids = await _showPicker(
    context,
    title: locations.isEmpty
        ? 'Choose characters'
        : 'Mention a character or place',
    emptyText: 'No characters or places yet — create some first.',
    items: items,
    selectedTags: const [],
  );
  if (ids == null) return null;
  return [
    for (final i in items)
      if (ids.contains(i.id) && i.tag.isNotEmpty) i.tag,
  ];
}

Future<Set<String>?> _showPicker(
  BuildContext context, {
  required String title,
  required String emptyText,
  required List<_PickItem> items,
  required List<String> selectedTags,
}) {
  return showDialog<Set<String>>(
    context: context,
    builder: (_) => _PickerDialog(
      title: title,
      emptyText: emptyText,
      items: items,
      selectedTags: selectedTags,
    ),
  );
}

class _PickerDialog extends StatefulWidget {
  const _PickerDialog({
    required this.title,
    required this.emptyText,
    required this.items,
    required this.selectedTags,
  });

  final String title;
  final String emptyText;
  final List<_PickItem> items;
  final List<String> selectedTags;

  @override
  State<_PickerDialog> createState() => _PickerDialogState();
}

class _PickerDialogState extends State<_PickerDialog> {
  late final Set<String> _picked = {
    for (final i in widget.items)
      if (widget.selectedTags.contains(i.tag)) i.id,
  };
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final i in widget.items)
        if (q.isEmpty ||
            i.name.toLowerCase().contains(q) ||
            i.tag.toLowerCase().contains(q))
          i,
    ];
    final multiGroup = {for (final i in widget.items) i.group}.length > 1;
    String? lastGroup;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        height: (MediaQuery.sizeOf(context).height * 0.6).clamp(320.0, 560.0),
        child: widget.items.isEmpty
            ? Center(child: Text(widget.emptyText, textAlign: TextAlign.center))
            : Column(
                children: [
                  TextField(
                    autofocus: true,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search',
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final i in shown) ...[
                          if (multiGroup && i.group != lastGroup)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                              child: Text(
                                lastGroup = i.group,
                                style: Theme.of(context).textTheme.labelLarge,
                              ),
                            ),
                          CheckboxListTile(
                            value: _picked.contains(i.id),
                            onChanged: (v) => setState(
                              () => v == true
                                  ? _picked.add(i.id)
                                  : _picked.remove(i.id),
                            ),
                            secondary: CircleAvatar(
                              backgroundImage: i.imageUrl == null
                                  ? null
                                  : NetworkImage(i.imageUrl!),
                              child: i.imageUrl == null
                                  ? Text(
                                      i.name.isEmpty
                                          ? '?'
                                          : i.name[0].toUpperCase(),
                                    )
                                  : null,
                            ),
                            title: Text(i.name),
                            subtitle: Text(i.tag),
                          ),
                        ],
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
          onPressed: () => Navigator.of(context).pop(_picked),
          child: const Text('Add'),
        ),
      ],
    );
  }
}

/// "N / about 200 words": a gentle length guide under a free-text answer. It
/// never blocks saving; it only turns to a warning colour when far past target.
class _TargetWordsCounter extends StatelessWidget {
  const _TargetWordsCounter({required this.controller, required this.target});

  final TextEditingController controller;
  final int target;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final n = controller.text
            .trim()
            .split(RegExp(r'\s+'))
            .where((w) => w.isNotEmpty)
            .length;
        final over = n > target * 1.5;
        return Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(top: 4, right: 4),
            child: Text(
              n == 0
                  ? 'Aim for about $target words'
                  : over
                  ? '$n words — a bit long, about $target works best'
                  : '$n / about $target words',
              style: theme.textTheme.bodySmall?.copyWith(
                color: over ? theme.colorScheme.error : null,
              ),
            ),
          ),
        );
      },
    );
  }
}
