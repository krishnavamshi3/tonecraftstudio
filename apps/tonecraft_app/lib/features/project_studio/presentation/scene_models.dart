import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../character_vault/presentation/character_providers.dart';
import '../../location_vault/presentation/location_providers.dart';
import '../../../design_system/confirm_dialog.dart';
import 'project_providers.dart';
import 'scene_references.dart';

/// What [scene] sends to the models, derived the same way generation does.
SceneInputs sceneInputsFor(
  Scene scene,
  Project project,
  List<Character> characters,
  List<Location> places,
  Scene? previous,
) {
  final cast = sceneCastFor(scene, project, characters);
  final place = sceneLocationFor(scene, project, places);
  return SceneInputs(
    characters: cast.length,
    groups: cast.where((c) => c.isGroup).length,
    hasLocationImage: place?.referenceImages.isNotEmpty ?? false,
    hasPreviousFrame:
        (previous?.finalFrameUrl ?? previous?.draftFrameUrl ?? '').isNotEmpty,
    durationSec: scene.durationSec,
    extendsPrevious: scene.extendPreviousScene,
    tier: scene.hasDraftFrame ? 'final' : 'draft',
  );
}

/// Per-scene image + video model pickers with the studio's recommendation for
/// what is going into this scene. The choice applies to this scene's next
/// frames and clips.
class SceneModelPicker extends ConsumerWidget {
  const SceneModelPicker({
    required this.scene,
    required this.project,
    required this.previousScene,
    super.key,
  });

  final Scene scene;
  final Project project;
  final Scene? previousScene;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final chars = ref.watch(charactersStreamProvider).valueOrNull ?? const [];
    final places = ref.watch(locationsStreamProvider).valueOrNull ?? const [];
    final advice = adviseSceneModels(
      sceneInputsFor(scene, project, chars, places, previousScene),
    );
    final key = sceneKey(scene);
    final image =
        knownModel(
          ref.watch(sceneImageModelProvider(key)),
          kImageModelOptions,
        ) ??
        project.deliverables.imageModel;
    final video =
        knownModel(
          ref.watch(sceneVideoModelProvider(key)),
          kVideoModelOptions,
        ) ??
        project.deliverables.videoModel;
    final imageOk = image == advice.imageModelId;
    final videoOk = video == advice.videoModelId;

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _ModelDropdown(
                key: ValueKey('image-model-${scene.id}'),
                label: 'Image model',
                value: image,
                options: kImageModelOptions,
                recommended: advice.imageModelId,
                onChanged: (v) =>
                    ref.read(sceneImageModelProvider(key).notifier).choose(v),
              ),
              _ModelDropdown(
                key: ValueKey('video-model-${scene.id}'),
                label: 'Video model',
                value: video,
                options: kVideoModelOptions,
                recommended: advice.videoModelId,
                onChanged: (v) =>
                    ref.read(sceneVideoModelProvider(key).notifier).choose(v),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _AdviceLine(
            icon: imageOk
                ? Icons.check_circle_outline
                : Icons.lightbulb_outline,
            text: imageOk
                ? 'Image: ${advice.imageReason}'
                : 'Best image model: ${_label(advice.imageModelId)}. '
                      '${advice.imageReason}',
            action: imageOk
                ? null
                : TextButton(
                    key: ValueKey('use-image-${scene.id}'),
                    onPressed: () => ref
                        .read(sceneImageModelProvider(key).notifier)
                        .choose(advice.imageModelId),
                    child: const Text('Use'),
                  ),
          ),
          _AdviceLine(
            icon: videoOk
                ? Icons.check_circle_outline
                : Icons.lightbulb_outline,
            text: videoOk
                ? 'Video: ${advice.videoReason}'
                : 'Best video model: ${_label(advice.videoModelId)}. '
                      '${advice.videoReason}',
            action: videoOk
                ? null
                : TextButton(
                    key: ValueKey('use-video-${scene.id}'),
                    onPressed: () => ref
                        .read(sceneVideoModelProvider(key).notifier)
                        .choose(advice.videoModelId),
                    child: const Text('Use'),
                  ),
          ),
          for (final w in advice.warnings)
            _AdviceLine(
              icon: Icons.warning_amber_rounded,
              text: w,
              color: theme.colorScheme.error,
            ),
          if (advice.suggestGroup)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: FilledButton.tonalIcon(
                key: ValueKey('combine-group-${scene.id}'),
                onPressed: () => _combine(context, ref, chars),
                icon: const Icon(Icons.groups_2_outlined, size: 18),
                label: Text(
                  'Combine ${sceneCastFor(scene, project, chars).length} '
                  'characters into a group',
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _combine(
    BuildContext context,
    WidgetRef ref,
    List<Character> chars,
  ) async {
    final members = sceneCastFor(scene, project, chars).take(5).toList();
    final names = members.map((m) => m.name).join(', ');
    final ok = await confirmAction(
      context,
      title: 'Combine into one group?',
      message:
          'Draws $names together as ONE new group character for this project '
          '(about 5 credits) and uses it in this scene instead of them '
          'individually, so every one stays consistent.',
      confirmLabel: 'Combine',
      destructive: false,
    );
    if (!ok || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      const SnackBar(content: Text('Creating the group image…')),
    );
    final res = await ref
        .read(projectStudioControllerProvider.notifier)
        .combineSceneCharacters(
          scene: scene,
          project: project,
          members: members,
        );
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(switch (res) {
          Ok<Scene>() => 'Group created and applied to scene ${scene.index}.',
          Err<Scene>(:final failure) => failure.message,
        }),
      ),
    );
  }

  static String _label(String id) =>
      [
        ...kImageModelOptions,
        ...kVideoModelOptions,
      ].where((m) => m.id == id).map((m) => m.label).firstOrNull ??
      id;
}

class _ModelDropdown extends StatelessWidget {
  const _ModelDropdown({
    required this.label,
    required this.value,
    required this.options,
    required this.recommended,
    required this.onChanged,
    super.key,
  });

  final String label;
  final String value;
  final List<ModelOption> options;
  final String recommended;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    // A stored id that is no longer offered stays visible rather than crashing.
    final known = options.any((o) => o.id == value);
    return SizedBox(
      width: 230,
      child: DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        isDense: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [
          if (!known) DropdownMenuItem(value: value, child: Text(value)),
          for (final o in options)
            DropdownMenuItem(
              value: o.id,
              child: Text(
                '${o.label}${o.id == recommended ? '  ★' : ''} · ${o.note}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

class _AdviceLine extends StatelessWidget {
  const _AdviceLine({
    required this.icon,
    required this.text,
    this.action,
    this.color,
  });

  final IconData icon;
  final String text;
  final Widget? action;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
          if (action != null) action!,
        ],
      ),
    );
  }
}
