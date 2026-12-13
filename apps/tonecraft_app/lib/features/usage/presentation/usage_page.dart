import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../design_system/app_shell.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../project_studio/presentation/project_providers.dart';

/// Account-wide credit usage: totals, spend per project (incl. the global
/// vaults) and every billed AI request, newest first. Source of truth is the
/// server-written append-only `/creditLedger`, scoped to the signed-in owner.
class UsagePage extends ConsumerStatefulWidget {
  const UsagePage({super.key});

  static const routePath = usagePath;
  static const routeName = 'usage';

  @override
  ConsumerState<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends ConsumerState<UsagePage> {
  String? _projectId; // null = all

  @override
  Widget build(BuildContext context) {
    final ledger = ref.watch(accountLedgerStreamProvider);
    final user = ref.watch(authStateProvider).valueOrNull;
    final theme = Theme.of(context);

    return AppShell(
      title: 'Usage & Credits',
      currentPath: UsagePage.routePath,
      body: ledger.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: Text(e is Failure ? e.message : 'Could not load usage.'),
        ),
        data: (all) {
          if (all.isEmpty) {
            return const Center(
              child: Text('No AI requests yet — charges appear here.'),
            );
          }
          final byProject = <String, _ProjectSpend>{};
          for (final e in all) {
            byProject
                .putIfAbsent(e.projectId, () => _ProjectSpend(e.projectTitle))
                .add(e.credits);
          }
          final entries = _projectId == null
              ? all
              : all.where((e) => e.projectId == _projectId).toList();
          final summary = CreditSummary.of(entries);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                '${summary.totalCredits} credits · '
                '~\$${summary.totalUsd.toStringAsFixed(2)}',
                style: theme.textTheme.headlineSmall,
              ),
              Text(
                '${summary.entryCount} request(s)'
                '${user != null ? ' by ${user.email}' : ''}',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  ChoiceChip(
                    label: Text('All (${all.length})'),
                    selected: _projectId == null,
                    onSelected: (_) => setState(() => _projectId = null),
                  ),
                  for (final p in byProject.entries)
                    ChoiceChip(
                      label: Text('${p.value.title} · ${p.value.credits} cr'),
                      selected: _projectId == p.key,
                      onSelected: (_) => setState(() => _projectId = p.key),
                    ),
                ],
              ),
              const Divider(height: 24),
              for (final e in entries)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    e.action.isEmpty ? 'Charge' : e.action,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${_fmt(e.createdAt)} · ${e.projectTitle} · ${e.model}'
                    '${user != null ? ' · ${user.email}' : ''}',
                  ),
                  trailing: Text('${e.credits} cr'),
                ),
            ],
          );
        },
      ),
    );
  }

  static String _fmt(DateTime d) {
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }
}

class _ProjectSpend {
  _ProjectSpend(this.title);
  final String title;
  int credits = 0;
  void add(int c) => credits += c;
}
