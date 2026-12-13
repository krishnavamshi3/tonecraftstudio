import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import 'project_steps.dart';

/// Modern project overview: a hero summary plus one card per production step.
/// Every step opens its own page; only the step the creator needs to fill next
/// (and those already done) are enabled, the rest stay locked below it.
class ProjectOverview extends StatelessWidget {
  const ProjectOverview({required this.project, super.key});

  final Project project;

  String _base() => '/projects/${project.id}';

  @override
  Widget build(BuildContext context) {
    final progress = ProjectProgress(project);
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width > 860 ? (width - 760) / 2 : 16.0;

    return ListView(
      padding: EdgeInsets.fromLTRB(horizontal, 8, horizontal, 32),
      children: [
        _Hero(
          project: project,
          progress: progress,
          onEdit: () => context.push('${_base()}/details'),
        ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 12),
          child: Text(
            'Production steps',
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        for (final (i, step) in progress.steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _StepCard(
              index: i + 1,
              step: step,
              summary: _summary(step, progress),
              title: progress.title(step),
              done: progress.isDone(step),
              current: progress.current == step,
              enabled: progress.isEnabled(step),
              lockedReason: progress.lockedReason(step),
              onTap: () => context.push('${_base()}/${step.path}'),
            ),
          ),
        const SizedBox(height: 4),
        _CreditsTile(onTap: () => context.push('${_base()}/credits')),
      ],
    );
  }

  String _summary(ProjectStep step, ProjectProgress progress) {
    switch (step) {
      case ProjectStep.script:
        if (progress.storyFlow) {
          return isTcsText(project.scriptText ?? '')
              ? 'Script validated'
              : progress.blurb(step);
        }
        final audio = project.audio?.originalName;
        final hasScript = project.scriptText?.trim().isNotEmpty ?? false;
        final parts = [if (audio != null) audio, if (hasScript) 'Script ready'];
        return parts.isEmpty ? progress.blurb(step) : parts.join(' · ');
      case ProjectStep.transcript:
        return isTctText(project.transcriptText ?? '')
            ? '${parseTranscriptForDisplay(project.transcriptText!).length} timed segments'
            : step.blurb;
      case ProjectStep.cast:
        final n = project.castCharacterIds.length;
        return n == 0 ? step.blurb : '$n character${n == 1 ? '' : 's'} cast';
      case ProjectStep.scenes:
        final n = project.sceneCount;
        return n == 0 ? step.blurb : '$n scene${n == 1 ? '' : 's'} planned';
      case ProjectStep.export:
        final o = project.outputs;
        final n = (o.long16x9 != null ? 1 : 0) + (o.short9x16 != null ? 1 : 0);
        return n == 0 ? step.blurb : '$n video${n == 1 ? '' : 's'} exported';
    }
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.project,
    required this.progress,
    required this.onEdit,
  });

  final Project project;
  final ProjectProgress progress;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final total = progress.steps.length;
    final done = progress.doneCount;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primary, scheme.tertiary],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  project.title,
                  style: text.headlineSmall?.copyWith(
                    color: scheme.onPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton.filledTonal(
                tooltip: 'Edit details',
                onPressed: onEdit,
                icon: const Icon(Icons.tune_rounded),
              ),
            ],
          ),
          if (project.concept.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              project.concept,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: text.bodyMedium?.copyWith(
                color: scheme.onPrimary.withValues(alpha: 0.85),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _HeroChip(
                icon: Icons.palette_outlined,
                label: project.visualStyle,
              ),
              _HeroChip(
                icon: Icons.child_care_outlined,
                label: project.targetAge,
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: done / total,
                    minHeight: 8,
                    backgroundColor: scheme.onPrimary.withValues(alpha: 0.25),
                    valueColor: AlwaysStoppedAnimation(scheme.onPrimary),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '$done / $total',
                style: text.labelLarge?.copyWith(
                  color: scheme.onPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroChip extends StatelessWidget {
  const _HeroChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.onPrimary.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.onPrimary),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(color: scheme.onPrimary),
          ),
        ],
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({
    required this.index,
    required this.step,
    required this.title,
    required this.summary,
    required this.done,
    required this.current,
    required this.enabled,
    required this.lockedReason,
    required this.onTap,
  });

  final int index;
  final ProjectStep step;
  final String title;
  final String summary;
  final bool done;
  final bool current;
  final bool enabled;
  final String lockedReason;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final Color bg = current
        ? scheme.primaryContainer
        : enabled
        ? scheme.surfaceContainerLow
        : scheme.surfaceContainerLowest;
    final Color border = current
        ? scheme.primary
        : scheme.outlineVariant.withValues(alpha: enabled ? 0.6 : 0.3);
    final Color fg = enabled
        ? scheme.onSurface
        : scheme.onSurface.withValues(alpha: 0.4);

    return Semantics(
      button: true,
      enabled: enabled,
      label: '$title. ${enabled ? summary : lockedReason}',
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: border, width: current ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                _Badge(
                  step: step,
                  done: done,
                  current: current,
                  enabled: enabled,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              '$index. $title',
                              style: text.titleMedium?.copyWith(
                                color: fg,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (current) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: scheme.primary,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                'Next up',
                                style: text.labelSmall?.copyWith(
                                  color: scheme.onPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        enabled ? summary : lockedReason,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall?.copyWith(
                          color: enabled
                              ? scheme.onSurfaceVariant
                              : scheme.onSurface.withValues(alpha: 0.4),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  enabled
                      ? Icons.arrow_forward_ios_rounded
                      : Icons.lock_outline,
                  size: enabled ? 16 : 18,
                  color: fg,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.step,
    required this.done,
    required this.current,
    required this.enabled,
  });

  final ProjectStep step;
  final bool done;
  final bool current;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Color bg = done
        ? scheme.tertiaryContainer
        : current
        ? scheme.primary
        : scheme.surfaceContainerHighest;
    final Color fg = done
        ? scheme.onTertiaryContainer
        : current
        ? scheme.onPrimary
        : scheme.onSurfaceVariant.withValues(alpha: enabled ? 1 : 0.5);
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Icon(done ? Icons.check_rounded : step.icon, color: fg),
    );
  }
}

class _CreditsTile extends StatelessWidget {
  const _CreditsTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      leading: Icon(Icons.toll_outlined, color: scheme.onSurfaceVariant),
      title: const Text('Credits & usage'),
      subtitle: const Text('Cost estimate and spending history'),
      trailing: const Icon(Icons.chevron_right_rounded),
    );
  }
}
