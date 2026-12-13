import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../project_studio/presentation/project_providers.dart';
import 'usage_page.dart';

/// Compact "credits used so far" strip for the top of the dashboard, with a
/// button into the full [UsagePage]. Reads our own append-only ledger.
class UsageSummaryCard extends ConsumerWidget {
  const UsageSummaryCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ledger = ref.watch(accountLedgerStreamProvider);
    final summary = ledger.valueOrNull == null
        ? null
        : CreditSummary.of(ledger.value!);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.bolt, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: summary == null
                    ? Text(
                        ledger.hasError
                            ? 'Usage unavailable'
                            : 'Loading usage…',
                        style: theme.textTheme.bodyMedium,
                      )
                    : Text(
                        '${summary.totalCredits} credits used · '
                        '~\$${summary.totalUsd.toStringAsFixed(2)} · '
                        '${summary.entryCount} AI request(s)',
                        style: theme.textTheme.titleSmall,
                      ),
              ),
              TextButton(
                onPressed: () => context.push(UsagePage.routePath),
                child: const Text('Details'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
