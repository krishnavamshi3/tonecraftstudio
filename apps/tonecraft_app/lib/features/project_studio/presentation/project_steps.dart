import 'package:flutter/material.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// The ordered production steps of a project. Each opens its own page, and only
/// the first incomplete step (plus the ones already done) is enabled.
enum ProjectStep {
  script(
    path: 'script',
    title: 'Audio & script',
    blurb: 'Upload the track and write the lyrics or story.',
    icon: Icons.music_note_rounded,
  ),
  transcript(
    path: 'transcript',
    title: 'Transcript',
    blurb: 'Time every lullaby, text and humming section of the audio.',
    icon: Icons.subtitles_rounded,
  ),
  cast(
    path: 'cast',
    title: 'Characters',
    blurb: 'Pick who stars in this project and their roles.',
    icon: Icons.groups_rounded,
  ),
  scenes(
    path: 'scenes',
    title: 'Scenes',
    blurb: 'Plan the timeline, direct and generate every scene.',
    icon: Icons.movie_creation_rounded,
  ),
  export(
    path: 'export',
    title: 'Download & export',
    blurb:
        'Download your generated clips any time, or stitch the final videos.',
    icon: Icons.ios_share_rounded,
  );

  const ProjectStep({
    required this.path,
    required this.title,
    required this.blurb,
    required this.icon,
  });

  final String path;
  final String title;
  final String blurb;
  final IconData icon;

  static ProjectStep? fromPath(String? path) {
    for (final s in ProjectStep.values) {
      if (s.path == path) return s;
    }
    return null;
  }
}

/// Whether [project] follows the rhyme/song pipeline (lyrics + audio, then a
/// timed transcript). Legacy projects without a type fall back to their
/// production flow; anything else keeps the original four-step flow.
bool isSongFlow(Project project) {
  final type = project.projectType;
  if (type != null) return type.flow == ProductionFlow.songLyrics;
  return project.productionFlow == ProductionFlow.songLyrics;
}

/// Whether [project] follows the story pipeline (cast → ToneCraft script →
/// scenes generated from the script, each with its own speech audio → export).
bool isStoryFlow(Project project) {
  final type = project.projectType;
  if (type != null) return type.flow == ProductionFlow.storyVoiceover;
  return project.productionFlow == ProductionFlow.storyVoiceover;
}

/// Pure progress logic for the overview, kept widget-free so it is unit-tested.
class ProjectProgress {
  const ProjectProgress(this.project);

  final Project project;

  bool get songFlow => isSongFlow(project);

  /// The ordered steps this project goes through.
  bool get storyFlow => isStoryFlow(project);

  List<ProjectStep> get steps {
    if (storyFlow) {
      // Cast first so the script can be validated against the real cast.
      return const [
        ProjectStep.cast,
        ProjectStep.script,
        ProjectStep.scenes,
        ProjectStep.export,
      ];
    }
    return [
      for (final s in ProjectStep.values)
        if (s != ProjectStep.transcript || songFlow) s,
    ];
  }

  String title(ProjectStep step) {
    if (step == ProjectStep.script && songFlow) return 'Lyrics & audio';
    if (step == ProjectStep.script && storyFlow) return 'Script';
    if (step == ProjectStep.scenes && storyFlow) return 'Scenes & video';
    return step.title;
  }

  String blurb(ProjectStep step) {
    if (step == ProjectStep.script && songFlow) {
      return 'Upload or ideate the lyrics, then upload or generate the audio.';
    }
    if (step == ProjectStep.script && storyFlow) {
      return 'Write it with AI or upload a ToneCraft script — it is validated '
          'before scenes are made.';
    }
    if (step == ProjectStep.scenes && storyFlow) {
      return 'Build scenes from the script, adjust them, then generate each '
          'scene\'s video with speech and lip sync.';
    }
    return step.blurb;
  }

  bool isDone(ProjectStep step) {
    switch (step) {
      case ProjectStep.script:
        final hasScript = project.scriptText?.trim().isNotEmpty ?? false;
        // Song flow's output is BOTH lyrics and an audio file.
        if (storyFlow) return isTcsText(project.scriptText ?? '');
        return songFlow
            ? hasScript && project.hasAudio
            : project.hasAudio || hasScript;
      case ProjectStep.transcript:
        return isTctText(project.transcriptText ?? '');
      case ProjectStep.cast:
        return project.castCharacterIds.isNotEmpty;
      case ProjectStep.scenes:
        return project.sceneCount > 0;
      case ProjectStep.export:
        return !project.outputs.isEmpty;
    }
  }

  /// The first step not yet completed, or null when everything is done.
  ProjectStep? get current {
    for (final s in steps) {
      if (!isDone(s)) return s;
    }
    return null;
  }

  /// A step is open when it is done or is the current one; later ones are locked.
  ///
  /// Export is the exception: it is optional and never locked, so the creator
  /// can always download whatever clips are ready (and edit them elsewhere),
  /// even when generation stops part-way or the stitched export is unavailable.
  bool isEnabled(ProjectStep step) {
    if (step == ProjectStep.export) return true;
    final cur = current;
    return cur == null || isDone(step) || step == cur;
  }

  int get doneCount => steps.where(isDone).length;

  /// Why a locked step is locked (names the step the user must finish first).
  String lockedReason(ProjectStep step) {
    final cur = current;
    return cur == null ? '' : 'Complete “${title(cur)}” first';
  }
}
