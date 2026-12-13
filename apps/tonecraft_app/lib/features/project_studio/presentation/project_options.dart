import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Maximum words allowed in a project's concept.
const kConceptMaxWords = 2000;

/// Visual style choices (stored as the label string in `visualStyle`).
const kVisualStyles = <String>[
  '3D Stop-Motion Felt Storybook',
  'Pixar-style 3D Animation',
  '2D Cartoon',
  'Watercolor Storybook',
  'Paper Cut-out Collage',
  'Claymation',
  'Anime / Studio Ghibli-inspired',
  'Flat Vector Motion Graphics',
  'Crayon & Hand-drawn Doodle',
  'Realistic Cinematic',
];

/// Target-age choices (stored as the label string in `targetAge`).
const kTargetAges = <String>[
  'Babies 0–2 yrs',
  'Toddlers 2–5 yrs',
  'Kids 5–8 yrs',
  'Tweens 8–12 yrs',
  'Family / All ages',
];

/// What video frames to produce. Maps onto [Deliverables]; "audio only" turns
/// both video outputs off.
enum FrameTarget {
  wide('Wide cinematic (16:9)', true, false),
  short('Short (9:16)', false, true),
  both('Both (16:9 + 9:16)', true, true),
  audioOnly('Only audio', false, false);

  const FrameTarget(this.label, this.generate16x9, this.generate9x16);
  final String label;
  final bool generate16x9;
  final bool generate9x16;

  Deliverables applyTo(Deliverables d) =>
      d.copyWith(generate16x9: generate16x9, generate9x16: generate9x16);

  static FrameTarget fromDeliverables(Deliverables d) {
    for (final t in FrameTarget.values) {
      if (t.generate16x9 == d.generate16x9 &&
          t.generate9x16 == d.generate9x16) {
        return t;
      }
    }
    return FrameTarget.both;
  }
}

int countWords(String text) =>
    text.trim().isEmpty ? 0 : text.trim().split(RegExp(r'\s+')).length;

/// A labelled dropdown over [options]. A [value] not in [options] (e.g. a
/// free-text style saved before dropdowns existed) is kept as an extra item so
/// editing never silently rewrites it.
class OptionDropdown extends StatelessWidget {
  const OptionDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String value;
  final List<String> options;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final items = [
      if (value.isNotEmpty && !options.contains(value)) value,
      ...options,
    ];
    return DropdownButtonFormField<String>(
      initialValue: value.isEmpty ? null : value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final o in items)
          DropdownMenuItem(
            value: o,
            child: Text(o, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

/// Multiline concept input capped at [kConceptMaxWords] words, with a live word
/// counter and a copy-to-clipboard icon.
class ConceptField extends StatelessWidget {
  const ConceptField({super.key, required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final words = countWords(value.text);
        final over = words > kConceptMaxWords;
        return TextField(
          controller: controller,
          minLines: 5,
          maxLines: 12,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(
            labelText: 'Concept',
            hintText: 'Describe the story, song idea, mood, moral…',
            alignLabelWithHint: true,
            counterText: '$words / $kConceptMaxWords words',
            counterStyle: over
                ? TextStyle(color: Theme.of(context).colorScheme.error)
                : null,
            errorText: over ? 'Concept is over $kConceptMaxWords words.' : null,
            suffixIcon: IconButton(
              tooltip: 'Copy concept',
              icon: const Icon(Icons.copy_rounded),
              onPressed: value.text.isEmpty
                  ? null
                  : () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await Clipboard.setData(ClipboardData(text: value.text));
                      messenger.showSnackBar(
                        const SnackBar(content: Text('Concept copied')),
                      );
                    },
            ),
          ),
        );
      },
    );
  }
}

/// Project-type picker showing each type's target running time.
class ProjectTypeDropdown extends StatelessWidget {
  const ProjectTypeDropdown({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final ProjectType value;
  final ValueChanged<ProjectType> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<ProjectType>(
      initialValue: value,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Project type'),
      items: [
        for (final t in ProjectType.values)
          DropdownMenuItem(
            value: t,
            child: Text('${t.label} · ${t.durationHint}'),
          ),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

/// Who tells the story: narrator, speaking characters, both, or music only.
/// Shown for story project types only.
class NarrationModeDropdown extends StatelessWidget {
  const NarrationModeDropdown({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final NarrationMode value;
  final ValueChanged<NarrationMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<NarrationMode>(
          initialValue: value,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Who tells the story'),
          items: [
            for (final m in NarrationMode.values)
              DropdownMenuItem(value: m, child: Text(m.label)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, left: 12),
          child: Text(
            value.description,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Frame-target picker (16:9, 9:16, both, audio only).
class FrameTargetDropdown extends StatelessWidget {
  const FrameTargetDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    this.locked = false,
  });

  final FrameTarget value;
  final ValueChanged<FrameTarget> onChanged;

  /// Shorts project types are 9:16 only, so the picker is shown but disabled.
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<FrameTarget>(
      key: ValueKey(value),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Target video frames',
        helperText: locked ? 'Shorts are always vertical 9:16' : null,
      ),
      items: [
        for (final t in FrameTarget.values)
          DropdownMenuItem(value: t, child: Text(t.label)),
      ],
      onChanged: locked
          ? null
          : (v) {
              if (v != null) onChanged(v);
            },
    );
  }
}
