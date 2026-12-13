import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/app_shell.dart';
import '../../../design_system/confirm_dialog.dart';
import '../../usage/presentation/usage_summary_card.dart';
import 'concept_form.dart';
import 'project_options.dart';
import 'project_providers.dart';

/// Project Studio home: the creator's nursery-rhyme projects. Phase 2 covers
/// create / list / delete; audio, transcription and scripts build on this.
class ProjectStudioPage extends ConsumerWidget {
  const ProjectStudioPage({super.key});

  static const routePath = '/projects';
  static const routeName = 'projects';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final projectsAsync = ref.watch(projectsStreamProvider);

    return AppShell(
      title: 'Projects',
      currentPath: routePath,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('New project'),
      ),
      body: projectsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(e is Failure ? e.message : 'Could not load projects.'),
        ),
        data: (projects) {
          if (projects.isEmpty) return const _EmptyStudio();
          // Flow columns by available width so cards keep a readable size from
          // phone (1 col) through tablet to a wide desktop/web window (4+).
          return Column(
            children: [
              const UsageSummaryCard(),
              Expanded(child: _grid(projects)),
            ],
          );
        },
      ),
    );
  }

  Widget _grid(List<Project> projects) {
    return GridView.builder(
      padding: const EdgeInsets.all(16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 380,
        mainAxisExtent: 184,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
      ),
      itemCount: projects.length,
      itemBuilder: (context, i) => _ProjectCard(project: projects[i]),
    );
  }

  Future<void> _openCreateSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // Center + cap the sheet on tablet/web instead of a full-width strip.
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => const _CreateProjectSheet(),
    );
  }
}

class _ProjectCard extends ConsumerWidget {
  const _ProjectCard({required this.project});

  final Project project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push('/projects/${project.id}'),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      project.title,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Delete',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _confirmDelete(context, ref),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                project.concept.isEmpty
                    ? 'No concept yet — tap to add audio, script or ideas.'
                    : project.concept,
                style: theme.textTheme.bodySmall,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const Spacer(),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  if (project.projectType != null)
                    _Chip(
                      label: project.projectType!.label,
                      icon: Icons.category_outlined,
                    ),
                  _Chip(
                    label: project.visualStyle,
                    icon: Icons.palette_outlined,
                  ),
                  if (project.hasAudio)
                    const _Chip(
                      label: 'Audio',
                      icon: Icons.music_note_outlined,
                    ),
                  _Chip(
                    label: '${project.sceneCount} scenes',
                    icon: Icons.movie_outlined,
                  ),
                  if (project.approvedForGeneration)
                    const _Chip(
                      label: 'Approved',
                      icon: Icons.verified_outlined,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final ok = await confirmAction(
      context,
      title: 'Delete project?',
      message: '“${project.title}” will be permanently removed.',
      confirmLabel: 'Delete',
    );
    if (!ok) return;
    await ref.read(projectStudioControllerProvider.notifier).delete(project.id);
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelSmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyStudio extends StatelessWidget {
  const _EmptyStudio();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.auto_awesome_motion_outlined, size: 48),
            const SizedBox(height: 12),
            Text('No projects yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Text(
              'Create a project to turn a nursery rhyme into a video.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

/// Create-project form: title, type, concept, visual style, target age, frame
/// target and optional credit budget. Everything else is filled in step by step
/// on the project page the creator lands on straight away.
class _CreateProjectSheet extends ConsumerStatefulWidget {
  const _CreateProjectSheet();

  @override
  ConsumerState<_CreateProjectSheet> createState() =>
      _CreateProjectSheetState();
}

class _CreateProjectSheetState extends ConsumerState<_CreateProjectSheet> {
  final _title = TextEditingController();
  final _concept = ConceptFormController();
  final _budget = TextEditingController();
  ProjectType _type = ProjectType.rhyme;
  NarrationMode _narration = NarrationMode.narratorOnly;
  String _visualStyle = kVisualStyles.first;
  String _targetAge = kTargetAges[1];
  FrameTarget _frames = FrameTarget.both;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _concept.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_concept.words(_type) > kConceptMaxWords) {
      setState(() => _error = 'Concept is over $kConceptMaxWords words.');
      return;
    }
    final budgetText = _budget.text.trim();
    final budget = budgetText.isEmpty ? null : double.tryParse(budgetText);
    if (budgetText.isNotEmpty && (budget == null || budget < 0)) {
      setState(() => _error = 'Credit budget must be a positive number.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final router = GoRouter.of(context);
    final navigator = Navigator.of(context);
    final result = await ref
        .read(projectStudioControllerProvider.notifier)
        .create(
          title: _title.text,
          concept: _concept.compose(_type),
          castCharacterIds: _concept.pickedIds,
          visualStyle: _visualStyle,
          targetAge: _targetAge,
          projectType: _type,
          narrationMode: _narration,
          deliverables: _frames.applyTo(const Deliverables()),
          creditBudget: budget,
        );
    if (!mounted) return;
    switch (result) {
      case Ok<Project>(:final value):
        navigator.pop();
        router.push('/projects/${value.id}');
      case Err<Project>(:final failure):
        setState(() {
          _saving = false;
          _error = failure.message;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + insets),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('New project', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Title',
              hintText: 'e.g. Twinkle Twinkle Little Star',
            ),
          ),
          const SizedBox(height: 12),
          ProjectTypeDropdown(
            value: _type,
            onChanged: (v) => setState(() {
              _type = v;
              if (v.isShort) _frames = FrameTarget.short;
            }),
          ),
          if (_type.flow == ProductionFlow.storyVoiceover) ...[
            const SizedBox(height: 12),
            NarrationModeDropdown(
              value: _narration,
              onChanged: (v) => setState(() => _narration = v),
            ),
          ],
          const SizedBox(height: 12),
          OptionDropdown(
            label: 'Audience (target age)',
            value: _targetAge,
            options: kTargetAges,
            onChanged: (v) => setState(() => _targetAge = v),
          ),
          const SizedBox(height: 16),
          ConceptForm(controller: _concept, type: _type),
          const SizedBox(height: 12),
          OptionDropdown(
            label: 'Visual style',
            value: _visualStyle,
            options: kVisualStyles,
            onChanged: (v) => setState(() => _visualStyle = v),
          ),
          const SizedBox(height: 12),
          FrameTargetDropdown(
            locked: _type.isShort,
            value: _frames,
            onChanged: (v) => setState(() => _frames = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _budget,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Credit budget (optional)',
              hintText: 'Cap total credits for this project — blank for none',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _saving ? null : _submit,
            child: _saving
                ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Create project'),
          ),
        ],
      ),
    );
  }
}
