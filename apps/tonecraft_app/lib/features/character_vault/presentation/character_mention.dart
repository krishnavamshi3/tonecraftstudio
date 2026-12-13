import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../location_vault/presentation/location_providers.dart';
import '../../project_studio/presentation/concept_form.dart'
    show showMentionPickerDialog;
import 'character_providers.dart';

/// Wrap any text field so typing `@` opens the character picker and the chosen
/// characters are inserted as `@Tag`s at the cursor. Works everywhere a creator
/// writes about characters (concept, script, lyrics, director notes…).
///
/// ```dart
/// CharacterMention(controller: c, child: TextField(controller: c))
/// ```
///
/// An `@` only triggers when it starts a word (start of text or after
/// whitespace), so e-mail-like text and already-typed tags are left alone.
class CharacterMention extends ConsumerStatefulWidget {
  const CharacterMention({
    required this.controller,
    required this.child,
    this.projectId,
    super.key,
  });

  final TextEditingController controller;
  final Widget child;

  /// Also offer this project's own (non-global) characters.
  final String? projectId;

  @override
  ConsumerState<CharacterMention> createState() => _CharacterMentionState();
}

class _CharacterMentionState extends ConsumerState<CharacterMention> {
  late String _previous = widget.controller.text;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant CharacterMention old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onChanged);
      widget.controller.addListener(_onChanged);
      _previous = widget.controller.text;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    final c = widget.controller;
    final text = c.text;
    final sel = c.selection;
    final typedOne = text.length == _previous.length + 1;
    final at = sel.isValid && sel.isCollapsed ? sel.baseOffset : -1;
    final isTrigger =
        !_opening &&
        typedOne &&
        at > 0 &&
        text[at - 1] == '@' &&
        (at == 1 || RegExp(r'\s').hasMatch(text[at - 2])) &&
        (at == text.length || RegExp(r'\s').hasMatch(text[at]));
    if (!isTrigger) {
      _previous = text;
      return;
    }
    // Take the '@' out, then let the creator pick who to mention.
    final cleaned = text.replaceRange(at - 1, at, '');
    _previous = cleaned;
    c.value = TextEditingValue(
      text: cleaned,
      selection: TextSelection.collapsed(offset: at - 1),
    );
    _pick(at - 1);
  }

  Future<void> _pick(int offset) async {
    _opening = true;
    final all = ref.read(charactersStreamProvider).valueOrNull ?? const [];
    final pid = widget.projectId;
    final places = ref.read(locationsStreamProvider).valueOrNull ?? const [];
    final chosen = await showMentionPickerDialog(
      context,
      characters: [
        for (final ch in all)
          if (ch.isGlobal || (pid != null && ch.projectId == pid)) ch,
      ],
      locations: [
        for (final l in places)
          if (l.isGlobal || (pid != null && l.projectId == pid)) l,
      ],
    );
    _opening = false;
    if (chosen == null || chosen.isEmpty || !mounted) return;
    _insert(chosen, offset);
  }

  void _insert(List<String> chosen, int fallbackOffset) {
    final c = widget.controller;
    final text = c.text;
    final sel = c.selection;
    final at = (sel.isValid ? sel.baseOffset : fallbackOffset).clamp(
      0,
      text.length,
    );
    final needsSpace = at > 0 && !RegExp(r'\s').hasMatch(text[at - 1]);
    final insert = '${needsSpace ? ' ' : ''}${chosen.join(' ')} ';
    final next = text.replaceRange(at, at, insert);
    _previous = next;
    c.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: at + insert.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Keep the vault stream alive so the picker already has the characters.
    ref.watch(charactersStreamProvider);
    ref.watch(locationsStreamProvider);
    return widget.child;
  }
}
