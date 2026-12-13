import 'package:tonecraft_domain/tonecraft_domain.dart';

/// One free-text question in the concept form (e.g. "Mood & music").
class ConceptSectionSpec {
  const ConceptSectionSpec(
    this.key,
    this.label,
    this.hint, {
    this.minLines = 2,
    this.targetWords,
  });

  final String key;
  final String label;
  final String hint;
  final int minLines;

  /// Suggested length in words (a nudge with a live counter, never a block).
  final int? targetWords;
}

/// About how long the story/song overview should be.
const kOverviewWords = 200;

ConceptSectionSpec _overview(String noun, String hint) => ConceptSectionSpec(
  'overview',
  '$noun overview (about $kOverviewWords words)',
  hint,
  minLines: 6,
  targetWords: kOverviewWords,
);

/// Labels written into the stored concept text. The concept stays a single
/// string on the project (so the AI prompts and Firestore are unchanged) — the
/// form just composes it from, and parses it back into, these labelled lines.
const kConceptLabels = <String, String>{
  'overview': 'Overview',
  'characters': 'Characters',
  'newCharacters': 'New characters',
  'places': 'Places',
  'newPlaces': 'New places',
  'idea': 'Idea',
  'mood': 'Mood & music',
  'premise': 'Premise',
  'setting': 'Setting',
  'moral': 'Moral',
  'ending': 'Ending',
  'hook': 'Hook',
};

/// The questions to ask for [type], so creators fill in a few focused boxes
/// instead of staring at one empty concept field. Characters (and the
/// audience, which is the target-age picker) are handled separately.
List<ConceptSectionSpec> conceptSpecsFor(ProjectType type) {
  switch (type) {
    case ProjectType.rhyme:
      return [
        _overview(
          'Song',
          'Tell the whole rhyme in your own words: who is in it, what happens '
              'verse by verse, the feeling and the ending.',
        ),
        ConceptSectionSpec(
          'idea',
          'What is the rhyme about?',
          'e.g. A little star learning to shine, counting stars before bed',
          minLines: 3,
        ),
        ConceptSectionSpec(
          'mood',
          'Mood & music style',
          'e.g. gentle lullaby, soft ukulele, sing-along',
        ),
        ConceptSectionSpec(
          'moral',
          'What should kids learn? (optional)',
          'e.g. it is okay to be sleepy; counting to five',
        ),
      ];
    case ProjectType.rhymeShort:
      return [
        _overview(
          'Song',
          'Tell the whole short rhyme in your own words: the hook, what '
              'happens, the feeling and the ending.',
        ),
        ConceptSectionSpec(
          'hook',
          'Opening hook (first 3 seconds)',
          'e.g. A tiny star wobbles out of the sky',
        ),
        ConceptSectionSpec(
          'idea',
          'What is the rhyme about?',
          'e.g. Counting stars before bed — short and catchy',
          minLines: 3,
        ),
        ConceptSectionSpec(
          'mood',
          'Mood & music style',
          'e.g. bouncy, bright, sing-along',
        ),
      ];
    case ProjectType.song:
      return [
        _overview(
          'Song',
          'Tell the whole song in your own words: who sings it, what each '
              'verse and the chorus are about, the feeling and the ending.',
        ),
        ConceptSectionSpec(
          'idea',
          'Theme of the song',
          'e.g. A cozy rainy day with friends',
          minLines: 3,
        ),
        ConceptSectionSpec(
          'mood',
          'Genre & mood',
          'e.g. warm acoustic pop, upbeat chorus',
        ),
        ConceptSectionSpec(
          'moral',
          'Message (optional)',
          'e.g. friends make every day brighter',
        ),
      ];
    case ProjectType.shortStory:
    case ProjectType.longStory:
      return [
        _overview(
          'Story',
          'Tell the whole story in your own words: who is in it, what '
              'happens from beginning to end, and how it feels.',
        ),
        ConceptSectionSpec(
          'premise',
          'Premise — what happens?',
          'e.g. Luna the owl is afraid of the dark until she meets a firefly',
          minLines: 3,
        ),
        ConceptSectionSpec(
          'setting',
          'Setting',
          'e.g. a moonlit forest at bedtime',
        ),
        ConceptSectionSpec(
          'moral',
          'Moral (optional)',
          'e.g. courage is being scared and trying anyway',
        ),
        ConceptSectionSpec(
          'ending',
          'Ending (optional)',
          'e.g. Luna falls asleep happy under the stars',
        ),
      ];
    case ProjectType.storyShort:
      return [
        _overview(
          'Story',
          'Tell the whole short story in your own words: the hook, what '
              'happens and how it ends.',
        ),
        ConceptSectionSpec(
          'hook',
          'Opening hook (first 3 seconds)',
          'e.g. Luna hears a tiny voice in the dark',
        ),
        ConceptSectionSpec(
          'premise',
          'Premise — what happens?',
          'e.g. A shy owl makes a glowing new friend',
          minLines: 3,
        ),
        ConceptSectionSpec(
          'moral',
          'Moral (optional)',
          'e.g. new friends can be found anywhere',
        ),
      ];
  }
}

/// The structured pieces of a concept.
class ConceptData {
  const ConceptData({
    this.fields = const {},
    this.tags = const [],
    this.newCharacters = '',
    this.placeTags = const [],
    this.newPlaces = '',
    this.unlabeled = '',
  });

  /// Section key → text (see [conceptSpecsFor]).
  final Map<String, String> fields;

  /// '@Tags' of existing characters the creator picked.
  final List<String> tags;

  /// Comma-separated names of characters that don't exist yet (no '@').
  final String newCharacters;

  /// '@Tags' of existing places (locations) the creator picked.
  final List<String> placeTags;

  /// Comma-separated names of places that don't exist yet (no '@').
  final String newPlaces;

  /// Text found before any label — a legacy free-form concept.
  final String unlabeled;

  /// The stored concept text for [type]: one `Label: value` entry per filled
  /// section (sections the type doesn't ask for are dropped).
  String compose(ProjectType type) {
    final keys = [for (final s in conceptSpecsFor(type)) s.key];
    final lines = <String>[];
    void add(String key, String value) {
      final v = value.trim();
      if (v.isNotEmpty) lines.add('${kConceptLabels[key]}: $v');
    }

    add('characters', tags.join(', '));
    add('newCharacters', _cleanList(newCharacters));
    add('places', placeTags.join(', '));
    add('newPlaces', _cleanList(newPlaces));
    for (final k in keys) {
      add(k, fields[k] ?? '');
    }
    return lines.join('\n');
  }

  /// Parse stored concept text. Unlabelled text (an older, free-form concept)
  /// is kept in [unlabeled] so nothing the creator wrote is lost.
  static ConceptData parse(String text) {
    final byLabel = {
      for (final e in kConceptLabels.entries) e.value.toLowerCase(): e.key,
    };
    final fields = <String, StringBuffer>{};
    final unlabeled = StringBuffer();
    StringBuffer? current;
    for (final line in text.split('\n')) {
      final i = line.indexOf(':');
      final key = i > 0
          ? byLabel[line.substring(0, i).trim().toLowerCase()]
          : null;
      if (key != null) {
        current = fields.putIfAbsent(key, StringBuffer.new);
        if (current.isNotEmpty) current.write('\n');
        current.write(line.substring(i + 1).trim());
      } else if (current != null) {
        current.write('\n$line');
      } else {
        if (unlabeled.isNotEmpty) unlabeled.write('\n');
        unlabeled.write(line);
      }
    }
    String take(String k) => fields.remove(k)?.toString().trim() ?? '';
    final tags = Tag.extract(take('characters'));
    final newChars = take('newCharacters');
    final placeTags = Tag.extract(take('places'));
    final newPlaces = take('newPlaces');
    return ConceptData(
      fields: {
        for (final e in fields.entries) e.key: e.value.toString().trim(),
      },
      tags: tags,
      newCharacters: newChars,
      placeTags: placeTags,
      newPlaces: newPlaces,
      unlabeled: unlabeled.toString().trim(),
    );
  }

  static String _cleanList(String raw) => raw
      .split(RegExp(r'[,\n]'))
      .map((s) => s.trim().replaceFirst(RegExp(r'^@+'), ''))
      .where((s) => s.isNotEmpty)
      .join(', ');
}
