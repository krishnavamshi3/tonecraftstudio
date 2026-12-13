import 'package:flutter/material.dart';

/// Most AI rounds (first draft + revisions) in one ideation window.
const kMaxIdeationRounds = 10;

/// Tracks one ideation conversation. Every successful AI call (the first draft
/// or a revision) is a round; after [kMaxIdeationRounds] the creator compacts
/// the conversation: the latest script carries over as the starting point (each
/// revision already sends the full current script, so no context is lost) and
/// a fresh window with a fresh round budget opens.
class IdeationSession {
  int rounds = 0;

  /// 1 for the first window; +1 each time the conversation is compacted.
  int windows = 1;

  /// What the creator asked for in the current window (oldest first).
  final List<String> requests = [];

  /// Requests from earlier windows, now folded into the script.
  final List<String> carried = [];

  bool get exhausted => rounds >= kMaxIdeationRounds;
  int get remaining => kMaxIdeationRounds - rounds;

  void record(String request) {
    rounds++;
    requests.add(request);
  }

  /// Fold this window into the script and open a new one.
  void compact() {
    carried.addAll(requests);
    requests.clear();
    rounds = 0;
    windows++;
  }

  /// A brand-new ideation (the draft was discarded).
  void reset() {
    rounds = 0;
    windows = 1;
    requests.clear();
    carried.clear();
  }
}

/// Round counter, or — once the budget is spent — the prompt to compact the
/// conversation and open a new ideation window.
class IdeationRoundsNotice extends StatelessWidget {
  const IdeationRoundsNotice({
    required this.session,
    required this.onCompact,
    this.busy = false,
    super.key,
  });

  final IdeationSession session;
  final VoidCallback onCompact;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (session.exhausted) {
      return Card(
        color: theme.colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'You have used all $kMaxIdeationRounds ideation rounds',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'Compact the conversation to keep going: your latest version '
                'carries over as the starting point and you get '
                '$kMaxIdeationRounds fresh rounds. You can also edit it by '
                'hand and tap Done at any time.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: busy ? null : onCompact,
                icon: const Icon(Icons.compress_rounded),
                label: const Text('Compact & start new ideation'),
              ),
            ],
          ),
        ),
      );
    }
    final parts = [
      if (session.windows > 1)
        'Window ${session.windows} · ${session.carried.length} earlier '
            'requests compacted into the draft',
      if (session.rounds > 0)
        '${session.remaining} of $kMaxIdeationRounds rounds left',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(parts.join(' · '), style: theme.textTheme.bodySmall),
    );
  }
}
