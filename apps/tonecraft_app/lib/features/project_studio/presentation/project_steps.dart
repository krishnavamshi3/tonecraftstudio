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
    blurb:
        'Plan the timeline and write each scene\'s prompts — then draw and '
        'approve its first frame.',
    icon: Icons.movie_creation_rounded,
  ),
  artifacts(
    path: 'artifacts',
    title: 'Artifacts',
    blurb:
        'Generate each scene\'s video clip, one by one or all at once — '
        'review, tweak the animation and camera, regenerate.',
    icon: Icons.video_library_rounded,
  ),
  music(
    path: 'music',
    title: 'Background music',
    blurb: 'Write a prompt from your scenes and make the music bed.',
    icon: Icons.library_music_rounded,
  ),
  export(
    path: 'export',
    title: 'Download & export',
    blurb:
        'Download every clip and audio file, the subtitles (.srt), and get '
        'the YouTube title, description, tags and thumbnail.',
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
/// Mirrors `voiceoverEnabled` (project_providers.dart): the Shorts flow, where
/// voice-overs and background music exist.
bool _isShortsLike(Project project) =>
    (project.projectType?.isShort ?? false) ||
    !project.deliverables.generate16x9;

class ProjectProgress {
  const ProjectProgress(this.project);

  final Project project;

  bool get songFlow => isSongFlow(project);

  /// The ordered steps this project goes through.
  bool get storyFlow => isStoryFlow(project);

  List<ProjectStep> get steps {
    final shorts = _isShortsLike(project);
    if (storyFlow) {
      // Cast first so the script can be validated against the real cast.
      return [
        ProjectStep.cast,
        ProjectStep.script,
        ProjectStep.scenes,
        ProjectStep.artifacts,
        if (shorts) ProjectStep.music,
        ProjectStep.export,
      ];
    }
    return [
      for (final s in ProjectStep.values)
        if ((s != ProjectStep.transcript || songFlow) &&
            (s != ProjectStep.music || shorts))
          s,
    ];
  }

  /// Artifacts, music and export are the generate-and-collect stages: always
  /// open once there are scenes, and never block (or count towards) progress,
  /// because the creator can stop after any clip and take what exists.
  static const _optional = {
    ProjectStep.artifacts,
    ProjectStep.music,
    ProjectStep.export,
  };

  /// The steps that must be completed in order (everything before Artifacts).
  List<ProjectStep> get requiredSteps => [
    for (final s in steps)
      if (!_optional.contains(s)) s,
  ];

  String title(ProjectStep step) {
    if (step == ProjectStep.script && songFlow) return 'Lyrics & audio';
    if (step == ProjectStep.script && storyFlow) return 'Script';
    if (step == ProjectStep.scenes && storyFlow) return 'Scenes';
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
      return 'Build scenes from the script, adjust their prompts, then draw '
          'and approve each first frame.';
    }
    if (step == ProjectStep.artifacts && _isShortsLike(project)) {
      return 'Generate each scene\'s video clip and voice-over, one by one or '
          'all at once — review, tweak the animation and camera, regenerate.';
    }
    if (step == ProjectStep.export && _isShortsLike(project)) {
      return 'Download every clip, voice-over and the music, the subtitles '
          '(.srt), and get the YouTube title, description, tags and thumbnail.';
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
      case ProjectStep.artifacts:
      case ProjectStep.music:
      case ProjectStep.export:
        return false; // optional stages — they never gate or complete progress
    }
  }

  /// The first step not yet completed, or null when everything is done.
  ProjectStep? get current {
    for (final s in requiredSteps) {
      if (!isDone(s)) return s;
    }
    return null;
  }

  /// A step is open when it is done or is the current one; later ones are locked.
  ///
  /// Export is the exception: it is never locked, so the creator can always
  /// download whatever is ready (and edit it elsewhere), even when generation
  /// stops part-way. Artifacts and music open as soon as there are scenes.
  bool isEnabled(ProjectStep step) {
    if (step == ProjectStep.export) return true;
    if (step == ProjectStep.artifacts || step == ProjectStep.music) {
      return isDone(ProjectStep.scenes);
    }
    final cur = current;
    return cur == null || isDone(step) || step == cur;
  }

  int get doneCount => requiredSteps.where(isDone).length;

  /// How many steps progress is measured over (the required ones).
  int get totalCount => requiredSteps.length;

  /// Why a locked step is locked (names the step the user must finish first).
  String lockedReason(ProjectStep step) {
    final cur = current;
    return cur == null ? '' : 'Complete “${title(cur)}” first';
  }
}
