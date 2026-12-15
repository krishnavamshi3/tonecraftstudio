import 'lyrics_row.dart';
import 'scene.dart';
import 'scene_motion.dart';

/// One spoken line of a ToneCraft script scene (`Name: "text"`).
class ScriptDialogue {
  const ScriptDialogue({
    required this.speaker,
    required this.text,
    this.delivery = '',
  });

  final String speaker;
  final String text;

  /// How the line is said ("warm, slow"); '' when the script gives none.
  final String delivery;

  bool get isNarrator => speaker.toLowerCase() == 'narrator';
}

/// What a character does, optionally within [startSec]–[endSec] of the scene.
class ScriptAction {
  const ScriptAction({
    required this.character,
    required this.action,
    this.startSec,
    this.endSec,
  });

  final String character;
  final String action;
  final double? startSec;
  final double? endSec;
}

/// A validated scene from a ToneCraft Script (TCS v1, docs/FORMATS.md), as
/// returned by the server's `validate_format`.
class ScriptScene {
  const ScriptScene({
    required this.number,
    required this.title,
    required this.durationSec,
    required this.mood,
    required this.characters,
    required this.camera,
    this.setting = '',
    this.location = '',
    this.audio = '',
    this.enter = '',
    this.exit = '',
    this.transition = '',
    this.dialogue = const [],
    this.actions = const [],
  });

  final int number;
  final String title;
  final double durationSec;
  final String mood;
  final String setting;

  /// '@LivingRoom' from the script's `Location:` field ('' when absent).
  final String location;
  final List<String> characters;
  final String camera;
  final String audio;

  /// First and last frame of the scene, and how it hands over to the next one
  /// (`cut`, `crossfade`, `match-cut`, `continuous`; '' when unspecified).
  final String enter;
  final String exit;
  final String transition;
  final List<ScriptDialogue> dialogue;
  final List<ScriptAction> actions;
}

/// Most characters a scene attaches individually before groups take over.
const maxIndividualCharacters = 4;

/// Replaces members with their group while [ids] exceeds
/// [maxIndividualCharacters]. Each round picks the group covering the most
/// remaining ids (needs ≥ 2 so a group never swaps one-for-one), keeping the
/// group's position at its first member's place. A group already in [ids]
/// absorbs its members first. Order and uniqueness are preserved.
List<String> collapseToGroups(
  List<String> ids,
  Map<String, List<String>> groups,
) {
  var out = [...ids];
  // A group the scene already names covers its own members.
  for (final e in groups.entries) {
    if (out.contains(e.key)) {
      out = [
        for (final id in out)
          if (id == e.key || !e.value.contains(id)) id,
      ];
    }
  }
  final used = <String>{};
  while (out.length > maxIndividualCharacters) {
    String? best;
    var bestCover = 1;
    for (final e in groups.entries) {
      if (used.contains(e.key) || out.contains(e.key)) continue;
      final cover = e.value.where(out.contains).length;
      if (cover > bestCover) {
        best = e.key;
        bestCover = cover;
      }
    }
    if (best == null) break;
    used.add(best);
    final members = groups[best]!;
    final firstAt = out.indexWhere(members.contains);
    final next = <String>[];
    for (final (i, id) in out.indexed) {
      if (i == firstAt) next.add(best);
      if (!members.contains(id)) next.add(id);
    }
    out = next;
  }
  return out;
}

String _clip(String s, int max) => s.length <= max ? s : s.substring(0, max);

String _t(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

/// Turns validated script scenes into timeline [Scene]s — deterministic, no AI,
/// 0 credits. Each scene carries everything the video model needs for video +
/// speech with lip sync: a visual prompt (setting, mood, who does what and
/// when), the spoken lines (`lyrics`), audio direction (`ideationNotes`), the
/// camera direction and the characters involved.
///
/// [characterIdsByName] maps lower-cased character names to vault ids; names
/// without an id (e.g. the Narrator) are simply not cast on camera.
///
/// A scene with more than [maxIndividualCharacters] characters is attached by
/// group instead: [groups] maps a group character's id to its member ids, and
/// the group that covers the most of the scene's characters replaces them
/// (repeated until the scene fits, or no group covers at least two).
List<Scene> scenesFromScript({
  required String projectId,
  required String ownerId,
  required List<ScriptScene> scenes,
  required Map<String, String> characterIdsByName,
  Map<String, List<String>> groups = const {},
}) {
  String? idOf(String name) => characterIdsByName[name.trim().toLowerCase()];

  final out = <Scene>[];
  var cursor = 0;
  for (final (i, s) in scenes.indexed) {
    final dur = s.durationSec.ceil().clamp(1, 600);
    // A `continuous` hand-off continues the previous clip natively (one
    // unbroken motion). The video model extends by at most 10 s a turn.
    final extend =
        i > 0 && scenes[i - 1].transition == 'continuous' && dur <= 10;
    final ids = collapseToGroups(
      {
        for (final n in s.characters)
          if (idOf(n) != null) idOf(n)!,
      }.toList(),
      groups,
    );
    final onCamera = s.dialogue.where((d) => !d.isNarrator).toList();
    final speaker = onCamera.isEmpty ? null : idOf(onCamera.first.speaker);

    final visual = StringBuffer();
    if (s.setting.isNotEmpty) visual.write('${s.setting}. ');
    visual.write('Mood: ${s.mood}. ');
    for (final a in s.actions) {
      final when = a.startSec == null
          ? ''
          : ' (${_t(a.startSec!)}–${_t(a.endSec ?? s.durationSec)}s)';
      visual.write('${a.character} ${a.action}$when. ');
    }
    if (s.actions.isEmpty && s.characters.isNotEmpty) {
      visual.write('Featuring ${s.characters.join(', ')}.');
    }

    final notes = [
      if (s.audio.isNotEmpty) 'Audio: ${s.audio}',
      'Mood: ${s.mood}',
    ].join('. ');

    out.add(
      Scene(
        id: 'scene_${i + 1}',
        projectId: projectId,
        ownerId: ownerId,
        index: i + 1,
        title: _clip(s.title, 200),
        startSec: cursor,
        endSec: cursor + dur,
        durationSec: dur,
        lyrics: _clip(
          [
            for (final d in s.dialogue)
              formatLyricsRow(d.speaker, d.text, cue: d.delivery),
          ].join('\n'),
          2000,
        ),
        ideationNotes: _clip(notes, 1500),
        sectionType: scenes.length > 1 && i == 0
            ? 'Intro'
            : scenes.length > 1 && i == scenes.length - 1
            ? 'Outro'
            : 'Verse',
        characterIds: ids.take(10).toList(),
        singingCharacterId: speaker,
        locationTag: s.location.isEmpty ? null : s.location,
        extendPreviousScene: extend,
        lipSyncIntensity: onCamera.isEmpty ? 'action_response' : 'speaking',
        visualPrompt: _clip(visual.toString().trim(), 2000),
        cameraMotion: _clip(cameraOrDefault(s.camera), 400),
        animationPrompt: _clip(
          buildAnimationPrompt(
            durationSec: dur,
            beats: [
              for (final a in s.actions)
                '${a.startSec == null ? '0' : _t(a.startSec!)}–'
                    '${_t(a.endSec ?? s.durationSec)}s: ${a.character} ${a.action}',
            ],
            speech: [
              for (final d in s.dialogue)
                (speaker: d.speaker, text: d.text, isNarrator: d.isNarrator),
            ],
            mood: s.mood,
            camera: s.camera,
            // An extended clip starts where the previous one ended.
            opening: extend ? '' : _clip(s.enter, 300),
            closing: _clip(s.exit, 300),
          ),
          1500,
        ),
        isRecommendedShort: i == 0,
        shortReason: i == 0
            ? 'Opening scene — strong hook for 9:16 Shorts'
            : '',
        includeInShort: i == 0,
      ),
    );
    cursor += dur;
  }
  return out;
}

/// True when [text] is in the ToneCraft Script Format v1 (vs legacy story text
/// or lyrics). Only validated scripts are stored, so this marks "script ready".
bool isTcsText(String text) =>
    text.trimLeft().startsWith('Type: storyscript') &&
    RegExp(r'^Version:\s*1\s*$', multiLine: true).hasMatch(text);

/// The script's one-line `Look:` header (the project's look & continuity
/// bible), or '' when absent. Only the header counts, never scene text.
String scriptLook(String text) {
  final head = text.split(RegExp(r'^\[Scene', multiLine: true)).first;
  final m = RegExp(r'^Look:[ \t]*(.+)$', multiLine: true).firstMatch(head);
  final look = m?.group(1)?.trim() ?? '';
  return look.length > 1200 ? look.substring(0, 1200) : look;
}
