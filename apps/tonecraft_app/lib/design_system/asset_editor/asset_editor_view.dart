import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MaxLengthEnforcement;

import '../breakpoints.dart';
import 'image_model_choice.dart';

/// One generated (or uploaded) image in the editor's session history.
class AssetVersion {
  const AssetVersion({required this.url, required this.note});

  final String url;

  /// The prompt/instruction that produced it ("Uploaded" for uploads).
  final String note;
}

/// A project the asset can be scoped to.
class ScopeProject {
  const ScopeProject(this.id, this.title);

  final String id;
  final String title;
}

/// Flow-style editor shared by characters and locations: name + info on the
/// left, the hero image in the middle, version history on the right and a
/// "What do you want to change?" bar with model selection underneath.
/// Pure presentation — the host page owns state and persistence.
/// Max characters of character/location info the backend accepts.
const int kAssetInfoMaxLength = 2000;

class AssetEditorView extends StatelessWidget {
  const AssetEditorView({
    super.key,
    required this.kindLabel,
    required this.name,
    required this.info,
    required this.changePrompt,
    required this.tag,
    required this.tagError,
    required this.imageUrl,
    required this.history,
    required this.model,
    required this.onModelChanged,
    required this.onGenerate,
    required this.onUpload,
    this.referenceUrls = const [],
    this.onAddReference,
    this.onRemoveReference,
    required this.onSelectVersion,
    required this.projectId,
    required this.projects,
    required this.onScopeChanged,
    required this.scopeLocked,
    required this.busy,
    this.errorText,
    this.onNameChanged,
    this.extraSection,
  });

  final String kindLabel; // 'Character' | 'Location'
  final TextEditingController name;
  final TextEditingController info;
  final TextEditingController changePrompt;
  final String tag; // '@Mimi' preview ('' when the name has no usable letters)
  final String? tagError;
  final String? imageUrl;
  final List<AssetVersion> history;
  final ImageModelChoice model;
  final ValueChanged<ImageModelChoice> onModelChanged;
  final VoidCallback onGenerate;
  final VoidCallback onUpload;

  /// Images the AI should resemble when generating (guidance only — not the
  /// saved image). Null callbacks hide the feature.
  final List<String> referenceUrls;
  final VoidCallback? onAddReference;
  final ValueChanged<String>? onRemoveReference;

  /// Most reference images one generation can use (matches the server).
  static const int maxReferences = 3;
  final ValueChanged<AssetVersion> onSelectVersion;

  /// null => Global; else the id of the project the asset is local to.
  final String? projectId;
  final List<ScopeProject> projects;
  final ValueChanged<String?> onScopeChanged;

  /// Existing assets keep their scope here; moving them uses the Move page.
  final bool scopeLocked;
  final bool busy;
  final String? errorText;
  final ValueChanged<String>? onNameChanged;

  /// Optional block under the tag line (e.g. the character group picker).
  final Widget? extraSection;

  @override
  Widget build(BuildContext context) {
    final wide = Breakpoints.of(context) != FormFactor.compact;
    final left = _InfoPane(view: this);
    final center = _HeroPane(view: this);
    final right = _HistoryPane(view: this);
    if (!wide) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          center,
          const SizedBox(height: 16),
          left,
          const SizedBox(height: 16),
          right,
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 340, child: SingleChildScrollView(child: left)),
          const SizedBox(width: 24),
          Expanded(child: SingleChildScrollView(child: center)),
          const SizedBox(width: 24),
          SizedBox(width: 240, child: right),
        ],
      ),
    );
  }
}

class _InfoPane extends StatelessWidget {
  const _InfoPane({required this.view});

  final AssetEditorView view;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: view.name,
          onChanged: view.onNameChanged,
          style: t.textTheme.headlineSmall,
          decoration: InputDecoration(
            labelText: '${view.kindLabel} name',
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(Icons.alternate_email, size: 16),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                view.tagError ??
                    (view.tag.isEmpty
                        ? 'Tag appears here once you type a name'
                        : 'Use ${view.tag} in scripts and prompts'),
                style: t.textTheme.bodySmall?.copyWith(
                  color: view.tagError != null ? t.colorScheme.error : null,
                ),
              ),
            ),
          ],
        ),
        if (view.extraSection != null) ...[
          const SizedBox(height: 12),
          view.extraSection!,
        ],
        const SizedBox(height: 16),
        TextField(
          controller: view.info,
          minLines: 8,
          maxLines: 14,
          // Mirrors firestore.rules (`styleDna` / `description` <= 2000). Not
          // enforced on input so pasted text is never silently cut; the counter
          // turns red and saving shows an explicit error instead.
          maxLength: kAssetInfoMaxLength,
          maxLengthEnforcement: MaxLengthEnforcement.none,
          decoration: InputDecoration(
            labelText: '${view.kindLabel} info',
            alignLabelWithHint: true,
            helperText:
                'The studio agent uses this to craft scenes with your ${view.kindLabel.toLowerCase()}.',
            helperMaxLines: 2,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        Text('Available in', style: t.textTheme.labelLarge),
        const SizedBox(height: 8),
        DropdownButtonFormField<String?>(
          initialValue: view.projectId,
          isExpanded: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('Global — every project'),
            ),
            for (final p in view.projects)
              DropdownMenuItem<String?>(
                value: p.id,
                child: Text(
                  'Only in: ${p.title}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: view.scopeLocked ? null : view.onScopeChanged,
        ),
        if (view.scopeLocked)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'To change scope, use Global Characters → Move to global.',
              style: t.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _HeroPane extends StatelessWidget {
  const _HeroPane({required this.view});

  final AssetEditorView view;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final url = view.imageUrl;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          // Cap the hero so the prompt bar stays on screen on short windows.
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 460),
            child: AspectRatio(
              aspectRatio: view.kindLabel == 'Location' ? 16 / 9 : 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(20),
                child: ColoredBox(
                  color: t.colorScheme.surfaceContainerHighest,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (url != null)
                        Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const Center(
                            child: Icon(Icons.broken_image_outlined),
                          ),
                        )
                      else
                        Center(
                          child: Text(
                            'No image yet — describe it and generate, or upload one.',
                            textAlign: TextAlign.center,
                            style: t.textTheme.bodyMedium,
                          ),
                        ),
                      if (view.busy)
                        ColoredBox(
                          color: Colors.black38,
                          child: const Center(
                            child: CircularProgressIndicator(),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (view.errorText != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              view.errorText!,
              style: TextStyle(color: t.colorScheme.error),
            ),
          ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: view.changePrompt,
                  enabled: !view.busy,
                  minLines: 1,
                  maxLines: 3,
                  onSubmitted: (_) => view.onGenerate(),
                  decoration: InputDecoration(
                    hintText: url == null
                        ? 'Describe the ${view.kindLabel.toLowerCase()} to generate'
                        : 'What do you want to change?',
                    border: InputBorder.none,
                  ),
                ),
                if (view.onAddReference != null &&
                    view.referenceUrls.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final r in view.referenceUrls)
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: Image.network(
                                  r,
                                  width: 56,
                                  height: 56,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const SizedBox(
                                    width: 56,
                                    height: 56,
                                    child: Icon(Icons.broken_image_outlined),
                                  ),
                                ),
                              ),
                              Positioned(
                                top: -8,
                                right: -8,
                                child: InkWell(
                                  key: ValueKey('remove-ref-$r'),
                                  onTap: view.busy
                                      ? null
                                      : () => view.onRemoveReference?.call(r),
                                  child: const CircleAvatar(
                                    radius: 10,
                                    child: Icon(Icons.close, size: 12),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        Padding(
                          padding: const EdgeInsets.only(top: 18),
                          child: Text(
                            'Reference — the AI will resemble these',
                            style: t.textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton.outlined(
                      tooltip:
                          'Upload an image (use it as the ${view.kindLabel.toLowerCase()} image)',
                      onPressed: view.busy ? null : view.onUpload,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                    ),
                    if (view.onAddReference != null)
                      OutlinedButton.icon(
                        onPressed:
                            view.busy ||
                                view.referenceUrls.length >=
                                    AssetEditorView.maxReferences
                            ? null
                            : view.onAddReference,
                        icon: const Icon(Icons.image_search_outlined),
                        label: Text(
                          'Add reference image (${view.referenceUrls.length}/${AssetEditorView.maxReferences})',
                        ),
                      ),
                    DropdownButton<ImageModelChoice>(
                      value: view.model,
                      underline: const SizedBox.shrink(),
                      onChanged: view.busy
                          ? null
                          : (m) => m == null ? null : view.onModelChanged(m),
                      items: [
                        for (final m in ImageModelChoice.all)
                          DropdownMenuItem(
                            value: m,
                            child: Text('${m.label} · ${m.credits1k} cr'),
                          ),
                      ],
                    ),
                    FilledButton.icon(
                      onPressed: view.busy ? null : view.onGenerate,
                      icon: const Icon(Icons.auto_awesome),
                      label: Text(url == null ? 'Generate' : 'Apply change'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _HistoryPane extends StatelessWidget {
  const _HistoryPane({required this.view});

  final AssetEditorView view;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (view.history.isEmpty) {
      return Text(
        'Versions you generate show up here. Tap one to make it the main image.',
        style: t.textTheme.bodySmall,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('History', style: t.textTheme.labelLarge),
        const SizedBox(height: 8),
        for (final v in view.history.reversed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: view.busy ? null : () => view.onSelectVersion(v),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: v.url == view.imageUrl
                        ? t.colorScheme.primary
                        : Colors.transparent,
                    width: 2,
                  ),
                ),
                padding: const EdgeInsets.all(4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(
                        v.url,
                        height: 110,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox(
                          height: 110,
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
                      child: Text(
                        v.note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
