import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../../design_system/breakpoints.dart';
import '../providers/status_providers.dart';

/// Phase-0 reference screen: proves the full client slice (DI → data → domain →
/// presentation) and a responsive layout. Replaced by the real dashboard in Phase 2.
class StatusPage extends ConsumerWidget {
  const StatusPage({super.key});

  static const routePath = '/status';
  static const routeName = 'status';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(studioStatusProvider);
    final formFactor = Breakpoints.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('ToneCraft · Studio Status')),
      body: RefreshIndicator(
        onRefresh: () async => ref.refresh(studioStatusProvider.future),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: formFactor == FormFactor.compact ? 560 : 760,
            ),
            child: status.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => _StatusError(failure: e),
              data: (s) => _StatusView(status: s, formFactor: formFactor),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusView extends StatelessWidget {
  const _StatusView({required this.status, required this.formFactor});

  final StudioStatus status;
  final FormFactor formFactor;

  @override
  Widget build(BuildContext context) {
    final models = status.models;
    final tiles = <Widget>[
      _HealthTile(label: 'Gemini configured', ok: status.geminiConfigured),
      _HealthTile(label: 'FFmpeg available', ok: status.ffmpegAvailable),
    ];
    final modelRows = <({String label, String value})>[
      (label: 'Director agent', value: models.agent),
      (label: 'Transcription', value: models.transcription),
      (label: 'Planner', value: models.planner),
      (label: 'Draft image', value: models.draftImage),
      (label: 'Image', value: models.image),
      (label: 'Video', value: models.video),
    ];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Health tiles: row on wide screens, column on phones.
        if (formFactor == FormFactor.compact)
          ...tiles.map(
            (t) =>
                Padding(padding: const EdgeInsets.only(bottom: 12), child: t),
          )
        else
          Row(
            children: [
              for (final t in tiles)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: t,
                  ),
                ),
            ],
          ),
        const SizedBox(height: 16),
        Text('Active models', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Card(
          child: Column(
            children: [
              for (final r in modelRows)
                ListTile(
                  dense: true,
                  title: Text(r.label),
                  trailing: Text(
                    r.value,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HealthTile extends StatelessWidget {
  const _HealthTile({required this.label, required this.ok});

  final String label;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              ok ? Icons.check_circle : Icons.error_outline,
              color: ok ? Colors.green : scheme.error,
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(label)),
            Text(ok ? 'OK' : 'Off'),
          ],
        ),
      ),
    );
  }
}

class _StatusError extends StatelessWidget {
  const _StatusError({required this.failure});

  final Object failure;

  @override
  Widget build(BuildContext context) {
    final message = failure is Failure
        ? (failure as Failure).message
        : 'Something went wrong.';
    return ListView(
      children: [
        const SizedBox(height: 80),
        Icon(
          Icons.cloud_off,
          size: 48,
          color: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(height: 12),
        Text(message, textAlign: TextAlign.center),
      ],
    );
  }
}
