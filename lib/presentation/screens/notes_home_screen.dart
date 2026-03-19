import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/observability/sync_telemetry.dart';
import '../../data/datasources/notes_remote_datasource.dart';
import '../providers/app_providers.dart';
import '../providers/notes_list_notifier.dart';
import '../services/connectivity_service.dart';

class NotesHomeScreen extends ConsumerStatefulWidget {
  const NotesHomeScreen({super.key});

  @override
  ConsumerState<NotesHomeScreen> createState() => _NotesHomeScreenState();
}

class _NotesHomeScreenState extends ConsumerState<NotesHomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(notesListProvider.notifier).bootstrap();
    });
  }

  @override
  Widget build(BuildContext context) {
    final notesAsync = ref.watch(notesListProvider);
    final connectivity = ref.watch(connectivityServiceProvider);
    final override = ref.watch(networkDebugOverrideProvider);
    final queueAsync = ref.watch(queueSizeProvider);
    final telemetry = ref.watch(syncTelemetryProvider);
    final remote = ref.watch(mockRemoteDataSourceProvider);

    ref.listen<AsyncValue<List<ConnectivityResult>>>(connectivityStreamProvider, (prev, next) {
      next.whenData((_) async {
        await ref.read(notesListProvider.notifier).reloadFromDb();
      });
    });

    ref.listen<NetworkDebugOverride>(networkDebugOverrideProvider, (prev, next) async {
      await ref.read(notesListProvider.notifier).reloadFromDb();
    });

    return Scaffold(
      appBar: AppBar(
        title: const Text('Offline-first Notes'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: _OnlineChip(
                debugOverride: override,
                connectivity: connectivity,
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _DebugPanel(
            remote: remote,
            telemetry: telemetry,
            queueAsync: queueAsync,
            onGoOffline: () => ref.read(networkDebugOverrideProvider.notifier).state =
                NetworkDebugOverride.forceOffline,
            onGoOnline: () =>
                ref.read(networkDebugOverrideProvider.notifier).state = NetworkDebugOverride.forceOnline,
            onResetOverride: () =>
                ref.read(networkDebugOverrideProvider.notifier).state = NetworkDebugOverride.none,
            onFailNext: () => remote.failNextRequest = true,
            onFlakyChanged: (v) => remote.flakyProbability = v,
            onForceSync: () async {
              final sync = await ref.read(syncManagerProvider.future);
              await sync.processQueueIfPossible();
              await ref.read(notesListProvider.notifier).reloadFromDb();
              ref.invalidate(queueSizeProvider);
            },
          ),
          Expanded(
            child: notesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, st) => Center(child: Text('Error: $e')),
              data: (notes) => FutureBuilder<bool>(
                future: ref.read(notesListProvider.notifier).cacheLooksStale(notes),
                builder: (context, snap) {
                  final stale = snap.data ?? false;
                  return RefreshIndicator(
                    onRefresh: () => ref.read(notesListProvider.notifier).refreshManual(),
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.only(bottom: 96),
                      children: [
                        if (stale)
                          const ListTile(
                            leading: Icon(Icons.schedule),
                            title: Text('Cache TTL exceeded (bonus)'),
                            subtitle: Text('Showing instant SQLite data; pull to refresh remote.'),
                          ),
                        if (notes.isEmpty)
                          const ListTile(
                            title: Text('No notes yet'),
                            subtitle: Text('Add one offline — it will queue for sync.'),
                          ),
                        ...notes.map(
                          (n) => Card(
                            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            child: ListTile(
                              title: Text(n.title),
                              subtitle: Text(n.body),
                              trailing: IconButton(
                                icon: Icon(n.isLiked ? Icons.star : Icons.star_border),
                                onPressed: () => ref.read(notesListProvider.notifier).toggleLike(n.id),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final titleCtrl = TextEditingController(text: 'Offline note');
          final bodyCtrl = TextEditingController(text: 'Queued via sync_manager');
          final ok = await showDialog<bool>(
            context: context,
            builder: (ctx) {
              return AlertDialog(
                title: const Text('Add note'),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Title')),
                    TextField(controller: bodyCtrl, decoration: const InputDecoration(labelText: 'Body')),
                  ],
                ),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
                ],
              );
            },
          );
          if (ok == true) {
            await ref.read(notesListProvider.notifier).addNote(
                  title: titleCtrl.text.trim().isEmpty ? 'Untitled' : titleCtrl.text.trim(),
                  body: bodyCtrl.text.trim().isEmpty ? '' : bodyCtrl.text.trim(),
                );
          }
        },
        icon: const Icon(Icons.add),
        label: const Text('Add note'),
      ),
    );
  }
}

class _OnlineChip extends StatelessWidget {
  const _OnlineChip({
    required this.debugOverride,
    required this.connectivity,
  });

  final NetworkDebugOverride debugOverride;
  final ConnectivityService connectivity;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: connectivity.isOnline(),
      builder: (context, snap) {
        final online = snap.data;
        final label = switch (debugOverride) {
          NetworkDebugOverride.forceOffline => 'FORCED OFFLINE',
          NetworkDebugOverride.forceOnline => 'FORCED ONLINE',
          NetworkDebugOverride.none => online == null ? '…' : (online ? 'Online' : 'Offline'),
        };
        final color = switch (debugOverride) {
          NetworkDebugOverride.forceOffline => Colors.red,
          NetworkDebugOverride.forceOnline => Colors.blue,
          NetworkDebugOverride.none => (online ?? true) ? Colors.green : Colors.red,
        };
        return Chip(
          label: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
          backgroundColor: color.withValues(alpha: 0.15),
          side: BorderSide(color: color.withValues(alpha: 0.35)),
        );
      },
    );
  }
}

class _DebugPanel extends StatefulWidget {
  const _DebugPanel({
    required this.remote,
    required this.telemetry,
    required this.queueAsync,
    required this.onGoOffline,
    required this.onGoOnline,
    required this.onResetOverride,
    required this.onFailNext,
    required this.onFlakyChanged,
    required this.onForceSync,
  });

  final MockNotesRemoteDataSource remote;
  final SyncTelemetry telemetry;
  final AsyncValue<int> queueAsync;
  final VoidCallback onGoOffline;
  final VoidCallback onGoOnline;
  final VoidCallback onResetOverride;
  final VoidCallback onFailNext;
  final ValueChanged<double> onFlakyChanged;
  final Future<void> Function() onForceSync;

  @override
  State<_DebugPanel> createState() => _DebugPanelState();
}

class _DebugPanelState extends State<_DebugPanel> {
  double flaky = 0;

  @override
  Widget build(BuildContext context) {
    final counters = widget.telemetry.snapshotCounters();
    final q = widget.queueAsync.maybeWhen(data: (v) => v, orElse: () => counters['queue_size']);

    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Debug controls (see console logs tagged offline_sync)',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton(onPressed: widget.onGoOffline, child: const Text('Go Offline')),
                OutlinedButton(onPressed: widget.onGoOnline, child: const Text('Go Online')),
                OutlinedButton(onPressed: widget.onResetOverride, child: const Text('Clear override')),
                OutlinedButton(onPressed: widget.onFailNext, child: const Text('Fail next request')),
                OutlinedButton(
                  onPressed: () => widget.onForceSync(),
                  child: const Text('Force process queue'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Queue (db): $q  •  success: ${counters['sync_success']}  •  '
                    'failure: ${counters['sync_failure']}  •  retry logs: ${counters['retry_logs']}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            Row(
              children: [
                const Text('Flaky probability'),
                Expanded(
                  child: Slider(
                    value: flaky,
                    onChanged: (v) {
                      setState(() => flaky = v);
                      widget.onFlakyChanged(v);
                    },
                  ),
                ),
                Text(flaky.toStringAsFixed(2)),
              ],
            ),
            const Text(
              'Try: Go Offline → Add note / Like → Go Online (or Clear override) → watch queue drain.\n'
              'Try: Fail next request while online to see one exponential retry, then queue retention.',
              style: TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
