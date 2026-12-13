import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/asset_editor/asset_editor_view.dart';
import '../../../design_system/asset_editor/image_model_choice.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../character_vault/presentation/character_providers.dart';
import '../../character_vault/presentation/character_vault_page.dart'
    show pickCharacterImage;
import '../../project_studio/presentation/project_providers.dart';
import 'location_providers.dart';

/// Flow-style location editor (Home, Living Room, Lawn…) — same experience as
/// the character editor. `/locations/new` creates; `/locations/:id` edits.
class LocationEditorPage extends ConsumerStatefulWidget {
  const LocationEditorPage({
    super.key,
    required this.locationId,
    this.projectId,
  });

  static const routeBase = '/locations';
  static const newId = 'new';

  final String locationId;
  final String? projectId;

  static String pathFor(String id, {String? projectId}) =>
      '$routeBase/$id${projectId == null ? '' : '?project=$projectId'}';

  @override
  ConsumerState<LocationEditorPage> createState() => _LocationEditorPageState();
}

class _LocationEditorPageState extends ConsumerState<LocationEditorPage> {
  final _name = TextEditingController();
  final _info = TextEditingController();
  final _change = TextEditingController();
  late final String _id = widget.locationId == LocationEditorPage.newId
      ? newLocationId()
      : widget.locationId;
  Location? _existing;
  bool _loaded = false;
  String? _projectId;
  String? _imageUrl;
  final _history = <AssetVersion>[];

  /// Uploaded images the AI should resemble when generating (not saved).
  final _refs = <String>[];
  var _model = ImageModelChoice.flashLite;
  var _busy = false;
  String? _error;

  bool get _isNew => widget.locationId == LocationEditorPage.newId;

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

  void _hydrate(Location l) {
    _existing = l;
    _name.text = l.name;
    _info.text = l.description;
    _projectId = l.projectId;
    if (l.referenceImages.isNotEmpty) {
      _imageUrl = l.referenceImages.first;
      _history.add(AssetVersion(url: _imageUrl!, note: 'Saved image'));
    }
  }

  String get _tag => (_existing?.tag.isNotEmpty ?? false)
      ? _existing!.tag
      : Tag.make(_name.text);

  Future<void> _generate() async {
    final name = _name.text.trim();
    final change = _change.text.trim();
    final editing = _imageUrl != null && change.isNotEmpty;
    final prompt = _info.text.trim().isNotEmpty ? _info.text.trim() : change;
    if (name.isEmpty || (!editing && prompt.isEmpty)) {
      setState(
        () => _error = 'Add a name and a description (or a prompt) first.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await ref
        .read(characterGenerationRepositoryProvider)
        .generate(
          name: name,
          prompt: editing ? '' : prompt,
          imageModel: _model.id,
          projectId: _projectId,
          kind: 'location',
          baseImageUrl: editing ? _imageUrl : null,
          editInstruction: editing ? change : null,
          referenceImageUrls: List.of(_refs),
        );
    if (!mounted) return;
    setState(() {
      _busy = false;
      res.fold((f) => _error = f.message, (g) {
        _imageUrl = g.referenceImageUrl;
        _history.add(
          AssetVersion(
            url: g.referenceImageUrl,
            note: editing ? change : 'Generated from description',
          ),
        );
        _change.clear();
      });
    });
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
            .read(locationImageUploaderProvider)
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
            .read(locationImageUploaderProvider)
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
    if (_name.text.trim().isEmpty || _info.text.trim().isEmpty) {
      setState(() => _error = 'Name and description are required.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final res = await ref
        .read(locationControllerProvider.notifier)
        .save(
          existing: _existing,
          name: _name.text,
          description: _info.text,
          referenceImages: [if (_imageUrl != null) _imageUrl!],
          projectId: _projectId,
          characters:
              ref.read(charactersStreamProvider).valueOrNull ?? const [],
          locations: ref.read(locationsStreamProvider).valueOrNull ?? const [],
        );
    if (!mounted) return;
    setState(() => _busy = false);
    res.fold((f) => setState(() => _error = f.message), (_) {
      context.canPop() ? context.pop() : context.go('/locations');
    });
  }

  @override
  Widget build(BuildContext context) {
    final locations = ref.watch(locationsStreamProvider);
    if (!_loaded && !_isNew) {
      final found = locations.valueOrNull?.where((l) => l.id == _id);
      if (found != null && found.isNotEmpty) {
        _hydrate(found.first);
        _loaded = true;
      } else if (locations.hasValue) {
        return const Scaffold(body: Center(child: Text('Location not found.')));
      } else {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
    }
    final projects = ref.watch(projectsStreamProvider).valueOrNull ?? const [];
    final tag = _tag;
    final conflict = tag.isEmpty
        ? null
        : tagConflict(
            tag: tag,
            characters:
                ref.watch(charactersStreamProvider).valueOrNull ?? const [],
            locations: locations.valueOrNull ?? const [],
            exceptId: _id,
          );
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/locations'),
        ),
        title: Text(
          _name.text.trim().isEmpty ? 'New location' : _name.text.trim(),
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
        kindLabel: 'Location',
        name: _name,
        info: _info,
        changePrompt: _change,
        tag: tag,
        tagError: conflict,
        imageUrl: _imageUrl,
        history: _history,
        model: _model,
        onModelChanged: (m) => setState(() => _model = m),
        onGenerate: _generate,
        onUpload: _upload,
        referenceUrls: _refs,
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
