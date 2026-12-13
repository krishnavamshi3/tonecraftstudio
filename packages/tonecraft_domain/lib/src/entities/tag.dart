/// '@Tag' handles for characters and locations. Mirrors the server's
/// `domain/tags.py` so both sides derive identical tags.
class Tag {
  const Tag._();

  static final RegExp pattern = RegExp(r'^@[A-Za-z][A-Za-z0-9_]{0,39}$');
  static final RegExp _mention = RegExp(
    r'(?<![\w@])@([A-Za-z][A-Za-z0-9_]{0,39})',
  );
  static final RegExp _nonWord = RegExp(r'[^A-Za-z0-9]+');

  /// 'Living Room' -> '@LivingRoom'; '' when the name has no usable letters.
  static String make(String name) {
    final parts = name.trim().split(_nonWord).where((p) => p.isNotEmpty);
    final body = parts.map((p) => p[0].toUpperCase() + p.substring(1)).join();
    if (body.isEmpty || !RegExp(r'^[A-Za-z]').hasMatch(body)) return '';
    return '@${body.length > 40 ? body.substring(0, 40) : body}';
  }

  static bool isValid(String tag) => pattern.hasMatch(tag);

  /// Lower-cased key without '@', for case-insensitive comparison.
  static String key(String tag) =>
      tag.trim().replaceFirst(RegExp(r'^@+'), '').toLowerCase();

  /// Every distinct '@Tag' mentioned in [text], in order.
  static List<String> extract(String text) {
    final seen = <String>{};
    final out = <String>[];
    for (final m in _mention.allMatches(text)) {
      if (seen.add(m[1]!.toLowerCase())) out.add('@${m[1]}');
    }
    return out;
  }

  /// Mentions in [text] that are not in [known] (a set of [key]s).
  static List<String> unresolved(String text, Set<String> known) => [
    for (final t in extract(text))
      if (!known.contains(key(t))) t,
  ];
}
