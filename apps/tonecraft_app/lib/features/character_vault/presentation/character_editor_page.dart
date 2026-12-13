import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/asset_editor/asset_editor_view.dart';
import '../../../design_system/asset_editor/image_model_choice.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../location_vault/presentation/location_providers.dart';
import '../../project_studio/presentation/project_providers.dart';
import 'character_providers.dart';
import 'character_vault_page.dart' show pickCharacterImage;

/// Flow-style character editor: name + info, hero image, "What do you want to
/// change?" with model selection, and a version history. `/vault/new` creates;
/// `/vault/:id` edits. `?project=<id>` pre-scopes a new character to a project.
/// `?from=<characterId>` on a new character develops a **variant** of that
/// character (e.g. Mimi in her kitchen outfit): it starts from the parent's
/// look and the "What do you want to change?" bar applies the new outfit.
class CharacterEditorPage extends ConsumerStatefulWidget {
  const CharacterEditorPage({
    super.key,
    required this.characterId,
    this.projectId,
    this.fromCharacterId,
  });

  static const routeBase = '/vault';
  static const newId = 'new';

  final String characterId; // 'new' or an existing id
  final String? projectId;

  /// New character only: the character to develop a variant from.
  final String? fromCharacterId;

  static String pathFor(String id, {String? projectId, String? fromId}) {
    final query = [
      if (projectId != null) 'project=$projectId',
      if (fromId != null) 'from=$fromId',
    ];
    return '$routeBase/$id${query.isEmpty ? '' : '?${query.join('&')}'}';
  }

  @override
  ConsumerState<CharacterEditorPage> createState() =>
      _CharacterEditorPageState();
}

class _CharacterEditorPageState extends ConsumerState<CharacterEditorPage> {
  final _name = TextEditingController();
  final _info = TextEditingController();
  final _change = TextEditingController();
  late final String _id = widget.characterId == CharacterEditorPage.newId
      ? newCharacterId()
      : widget.characterId;
  Character? _existing;

  /// The character a new variant extends (null for a plain character).
  Character? _parent;
  bool _loaded = false;
  String? _projectId;
  String? _imageUrl;
  final _history = <AssetVersion>[];

  /// Uploaded images the AI should resemble when generating (not saved).
  final _refs = <String>[];

  /// Characters this one is a group of (new characters only). Their main
  /// images become the generation references, so the group keeps each look.
  final _members = <Character>[];
  static const _maxMembers = 5;
  var _model = ImageModelChoice.flashLite;
  var _aiGenerated = false;
  var _busy = false;
  String? _error;

  bool get _isNew => widget.characterId == CharacterEditorPage.newId;

  bool get _isVariant => _isNew && widget.fromCharacterId != null;

  /// Start a variant from [parent]: its look is the base image, the name is a
  /// prefix the creator completes ("Mimi – Kitchen"), and the info carries over.
  void _hydrateVariant(Character parent) {
    _parent = parent;
    _name.text = '${parent.name} – ';
    _info.text = parent.styleDna;
    _imageUrl = parent.mainImage?.url;
    _aiGenerated = true;
    if (_imageUrl != null) {
      _history.add(
        AssetVersion(url: _imageUrl!, note: 'Original · ${parent.name}'),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _projectId = widget.projectId;
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _info.dispose();
    _change.dispose();
    super.dispose();
  }

  void _hydrate(Character c) {
    _existing = c;
    _name.text = c.name;
    _info.text = c.styleDna;
    _projectId = c.projectId;
    _imageUrl = c.mainImage?.url;
    _model = ImageModelChoice.flashLite;
    _aiGenerated = c.source == CharacterSource.aiGenerated;
    if (_imageUrl != null) {
      _history.add(AssetVersion(url: _imageUrl!, note: 'Saved image'));
    }
  }

  Future<void> _generate() async {
    final name = _name.text.trim();
    final change = _change.text.trim();
    final editing = _imageUrl != null && change.isNotEmpty;
    final prompt = _info.text.trim().isNotEmpty ? _info.text.trim() : change;
    if (name.isEmpty || (!editing && prompt.isEmpty)) {
      setState(
        () =>
            _error = 'Add a name and some character info (or a prompt) first.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final group = !editing && _members.isNotEmpty;
    final res = await ref
        .read(characterGenerationRepositoryProvider)
        .generate(
          name: name,
          kind: group ? 'group' : 'character',
          prompt: editing ? '' : prompt,
          imageModel: _model.id,
          projectId: _projectId,
          baseImageUrl: editing ? _imageUrl : null,
          editInstruction: editing ? change : null,
          referenceImageUrls: [
            if (group)
              for (final m in _members)
                if (m.mainImage != null) m.mainImage!.url,
            ..._refs,
          ].take(group ? _maxMembers : AssetEditorView.maxReferences).toList(),
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      res.fold((f) => _error = f.message, (g) {
        _imageUrl = g.referenceImageUrl;
        _aiGenerated = true;
        // A variant's info must describe the new look, since scenes are
        // prompted from it.
        if (_isVariant && editing) {
          _info.text = '${_info.text.trim()}\nOutfit/look: $change';
        }
        _history.add(
          AssetVersion(
            url: g.referenceImageUrl,
            note: editing ? change : 'Generated from info',
          ),
        );
        _change.clear();
      });
    });
  }

  Future<void> _pickMembers() async {
    final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final options = [
      for (final c in all)
        if (c.id != _id &&
            c.mainImage != null &&
            (c.isGlobal || c.projectId == _projectId))
          c,
    ];
    final picked = await showDialog<List<Character>>(
      context: context,
      builder: (_) => _GroupPickerDialog(
        options: options,
        selected: List.of(_members),
        max: _maxMembers,
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _members
        ..clear()
        ..addAll(picked);
      if (_members.isEmpty) return;
      final names = _members.map((m) => m.name).toList();
      if (_name.text.trim().isEmpty) _name.text = names.join(' & ');
      if (_info.text.trim().isEmpty) {
        _info.text =
            'A group of ${_members.length} characters together: '
            '${[for (final m in _members) '${m.handle} (${_brief(m.styleDna)})'].join('; ')}.';
      }
    });
  }

  static String _brief(String s) {
    final t = s.trim().replaceAll(RegExp(r'\s+'), ' ');
    return t.length > 160 ? '${t.substring(0, 160)}…' : t;
  }

  Widget _groupSection() {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          key: const ValueKey('group-pick'),
          onPressed: _busy ? null : _pickMembers,
          icon: const Icon(Icons.groups_2_outlined, size: 18),
          label: Text(
            _members.isEmpty
                ? 'Make a group from characters…'
                : 'Change group (${_members.length}/$_maxMembers)',
          ),
        ),
        if (_members.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final m in _members)
                  InputChip(
                    avatar: CircleAvatar(
                      backgroundImage: NetworkImage(m.mainImage!.url),
                    ),
                    label: Text(m.name),
                    onDeleted: _busy
                        ? null
                        : () => setState(() => _members.remove(m)),
                  ),
              ],
            ),
          ),
        if (_members.isNotEmpty)
          Text(
            'Generate draws these characters together as one new character.',
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }

  /// Upload an image as generation guidance (kept out of the saved images).
  Future<void> _addReference() async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null || _refs.length >= AssetEditorView.maxReferences) return;
    final picked = await pickCharacterImage(context, CharacterImageView.main);
    if (picked == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final prepared = await ref
        .read(characterImagePreparerProvider)
        .prepare(picked.bytes, CharacterImageView.main);
    final up = switch (prepared) {
      Ok<PreparedCharacterImage>(:final value) =>
        await ref
            .read(characterImageUploaderProvider)
            .upload(
              bytes: value.bytes,
              ownerId: uid,
              characterId: _id,
              view: CharacterImageView.main,
              contentType: value.contentType,
            ),
      Err<PreparedCharacterImage>(:final failure) => Result<String>.err(
        failure,
      ),
    };
    if (!mounted) return;
    setState(() {
      _busy = false;
      up.fold((f) => _error = f.message, _refs.add);
    });
  }

  Future<void> _upload() async {
    final uid = ref.read(authStateProvider).valueOrNull?.uid;
    if (uid == null) return;
    final picked = await pickCharacterImage(context, CharacterImageView.main);
    if (picked == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final prepared = await ref
        .read(characterImagePreparerProvider)
        .prepare(picked.bytes, CharacterImageView.main);
    final up = switch (prepared) {
      Ok<PreparedCharacterImage>(:final value) =>
        await ref
            .read(characterImageUploaderProvider)
            .upload(
              bytes: value.bytes,
              ownerId: uid,
              characterId: _id,
              view: CharacterImageView.main,
              contentType: value.contentType,
            ),
      Err<PreparedCharacterImage>(:final failure) => Result<String>.err(
        failure,
      ),
    };
    if (!mounted) return;
    setState(() {
      _busy = false;
      up.fold((f) => _error = f.message, (url) {
        _imageUrl = url;
        _history.add(AssetVersion(url: url, note: 'Uploaded'));
      });
    });
  }

  Future<void> _done() async {
    if (_isVariant && _imageUrl == _parent?.mainImage?.url) {
      setState(
        () => _error =
            'Describe the new outfit/look under "What do you want to change?" '
            'and generate it — or upload an image — before saving.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await ref
        .read(characterVaultControllerProvider.notifier)
        .saveFromEditor(
          id: _id,
          existing: _existing,
          name: _name.text,
          info: _info.text,
          projectId: _projectId,
          imageUrl: _imageUrl,
          aiGenerated: _aiGenerated,
          parentCharacterId: _parent?.id,
          memberCharacterIds: [for (final m in _members) m.id],
        );
    if (!mounted) return;
    setState(() => _busy = false);
    res.fold((f) => setState(() => _error = f.message), (_) {
      if (context.canPop()) {
        context.pop(_id);
      } else {
        context.go('/vault');
      }
    });
  }

  String? _tagError() {
    final tag = (_existing?.tag.isNotEmpty ?? false)
        ? _existing!.tag
        : Tag.make(_name.text);
    if (tag.isEmpty) return null;
    return tagConflict(
      tag: tag,
      characters: ref.watch(charactersStreamProvider).valueOrNull ?? const [],
      locations: ref.watch(locationsStreamProvider).valueOrNull ?? const [],
      exceptId: _id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final characters = ref.watch(charactersStreamProvider);
    if (!_loaded && _isVariant) {
      final found = characters.valueOrNull?.where(
        (c) => c.id == widget.fromCharacterId,
      );
      if (found != null && found.isNotEmpty) {
        _hydrateVariant(found.first);
        _loaded = true;
      } else if (characters.hasValue) {
        return const Scaffold(
          body: Center(child: Text('Original character not found.')),
        );
      } else {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
    }
    if (!_loaded && !_isNew) {
      final found = characters.valueOrNull?.where((c) => c.id == _id);
      if (found != null && found.isNotEmpty) {
        _hydrate(found.first);
        _loaded = true;
      } else if (characters.hasValue) {
        return const Scaffold(
          body: Center(child: Text('Character not found.')),
        );
      } else {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
    }
    final projects = ref.watch(projectsStreamProvider).valueOrNull ?? const [];
    final tag = (_existing?.tag.isNotEmpty ?? false)
        ? _existing!.tag
        : Tag.make(_name.text);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/vault'),
        ),
        title: Text(
          _name.text.trim().isEmpty
              ? 'New character'
              : _isVariant
              ? 'New version of ${_parent?.name ?? 'character'}'
              : _name.text.trim(),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _busy ? null : _done,
              child: const Text('Done'),
            ),
          ),
        ],
      ),
      body: AssetEditorView(
        kindLabel: 'Character',
        name: _name,
        info: _info,
        changePrompt: _change,
        tag: tag,
        tagError: _tagError(),
        imageUrl: _imageUrl,
        history: _history,
        model: _model,
        onModelChanged: (m) => setState(() => _model = m),
        onGenerate: _generate,
        onUpload: _upload,
        referenceUrls: _refs,
        extraSection: (_isNew && !_isVariant) ? _groupSection() : null,
        onAddReference: _addReference,
        onRemoveReference: (u) => setState(() => _refs.remove(u)),
        onSelectVersion: (v) => setState(() => _imageUrl = v.url),
        projectId: _projectId,
        projects: [for (final p in projects) ScopeProject(p.id, p.title)],
        onScopeChanged: (v) => setState(() => _projectId = v),
        scopeLocked: !_isNew,
        busy: _busy,
        errorText: _error,
      ),
    );
  }
}

/// Multi-select of the Global + project characters that make up a group.
class _GroupPickerDialog extends StatefulWidget {
  const _GroupPickerDialog({
    required this.options,
    required this.selected,
    required this.max,
  });

  final List<Character> options;
  final List<Character> selected;
  final int max;

  @override
  State<_GroupPickerDialog> createState() => _GroupPickerDialogState();
}

class _GroupPickerDialogState extends State<_GroupPickerDialog> {
  late final Set<String> _ids = {for (final c in widget.selected) c.id};

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Pick up to ${widget.max} characters'),
      content: SizedBox(
        width: 360,
        child: widget.options.isEmpty
            ? const Text('No characters with an image yet.')
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final c in widget.options)
                    CheckboxListTile(
                      key: ValueKey('group-opt-${c.id}'),
                      value: _ids.contains(c.id),
                      secondary: CircleAvatar(
                        backgroundImage: NetworkImage(c.mainImage!.url),
                      ),
                      title: Text(c.name),
                      subtitle: Text(
                        '${c.handle} · ${c.isGlobal ? 'Global' : 'This project'}',
                      ),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          if (_ids.length < widget.max) _ids.add(c.id);
                        } else {
                          _ids.remove(c.id);
                        }
                      }),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, [
            for (final c in widget.options)
              if (_ids.contains(c.id)) c,
          ]),
          child: const Text('Use these'),
        ),
      ],
    );
  }
}
