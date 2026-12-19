import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'log_visit_screen.dart';
import 'visits.dart';

const _green = Color(0xff205845);
const _canvas = Color(0xfff7f8f3);

void main() => runApp(const FieldVisitsApp());

class FieldVisitsApp extends StatelessWidget {
  const FieldVisitsApp({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = ColorScheme.fromSeed(seedColor: _green, surface: _canvas);
    return MaterialApp(
      title: 'Field Visits',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: colors,
        scaffoldBackgroundColor: _canvas,
        appBarTheme: const AppBarTheme(
          backgroundColor: _canvas,
          surfaceTintColor: Colors.transparent,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: colors.surfaceContainerLowest,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      home: const TodayScreen(),
    );
  }
}

class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> with WidgetsBindingObserver {
  VisitStore? _store;
  VisitSync? _sync;
  Timer? _retryTimer;
  Timer? _midnightTimer;
  bool _foreground = true;
  bool _loading = true;
  bool _offline = false;
  bool _changingMode = false;
  bool _syncing = false;
  bool _retryRequested = false;
  int _pendingCount = 0;
  int _readVersion = 0;
  String? _error;
  List<Visit> _today = const [];

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    binding.addObserver(this);
    unawaited(_open());
  }

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final store = _store ?? await VisitStore.open();
      if (!mounted) {
        await store.close();
        return;
      }
      _store = store;
      _sync ??= VisitSync(store, DemoSyncEndpoint(store).upload);
      _startTimers();
      await _refresh();
      if (!mounted) return;
      unawaited(_trySync());
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not load visits from this phone.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _refresh() async {
    final store = _store;
    if (store == null) return;
    final version = ++_readVersion;
    final today = await store.today(DateTime.now());
    final pendingCount = (await store.pending()).length;
    final offline = await store.isOffline();
    if (!mounted || version != _readVersion) return;
    setState(() {
      _today = today;
      _pendingCount = pendingCount;
      _offline = offline;
      _error = null;
    });
  }

  Future<void> _trySync() async {
    final sync = _sync;
    if (!mounted || !_foreground || sync == null) return;
    if (_syncing) {
      _retryRequested = true;
      return;
    }
    setState(() => _syncing = true);
    try {
      await sync.run();
      await _refresh();
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Sync couldn’t finish. You can retry from this screen.';
        });
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
      final requested = _retryRequested;
      _retryRequested = false;
      if (requested && _foreground && mounted) unawaited(_trySync());
    }
  }

  void _startTimers() {
    _retryTimer?.cancel();
    _midnightTimer?.cancel();
    if (!_foreground || _store == null) return;
    _retryTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_pendingCount > 0 && !_syncing) unawaited(_trySync());
    });
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day + 1);
    _midnightTimer = Timer(midnight.difference(now), () {
      // Retry also refreshes the visible date, including an empty queue.
      unawaited(_trySync());
      _startTimers();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _startTimers();
    if (_foreground) unawaited(_trySync());
  }

  Future<void> _setOffline(bool offline) async {
    final store = _store;
    if (store == null || _changingMode) return;
    setState(() => _changingMode = true);
    try {
      await store.setOffline(offline);
      await _refresh();
      if (!offline) unawaited(_trySync());
    } catch (_) {
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        messenger.showSnackBar(
          const SnackBar(content: Text('Could not change demo mode.')),
        );
      }
    } finally {
      if (mounted) setState(() => _changingMode = false);
    }
  }

  Future<void> _logVisit() async {
    final store = _store;
    if (store == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => LogVisitScreen(store: store)),
    );
    if (!mounted || saved != true) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Visit saved on this phone.')));
    try {
      await _refresh();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Visit saved, but the list couldn’t refresh.');
      }
    }
    unawaited(_trySync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    _midnightTimer?.cancel();
    // This root screen and its database live for the life of the app.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final date = MaterialLocalizations.of(context).formatFullDate(now);
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            Icon(Icons.storefront_outlined, color: _green),
            SizedBox(width: 8),
            Text('Field Visits'),
          ],
        ),
      ),
      floatingActionButton: _store == null || _loading
          ? null
          : FloatingActionButton.extended(
              onPressed: _logVisit,
              icon: const Icon(Icons.add),
              label: const Text('Log visit'),
            ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _trySync,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        Text(date, style: theme.textTheme.labelLarge),
                        const SizedBox(height: 4),
                        Text(
                          'Today’s visits',
                          style: theme.textTheme.headlineLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_error case final error?)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _ErrorPanel(
                              message: error,
                              onRetry: _store == null ? _open : _trySync,
                            ),
                          ),
                        if (_store != null) ...[
                          _SyncPanel(
                            offline: _offline,
                            pendingCount: _pendingCount,
                            syncing: _syncing,
                            onRetry: _pendingCount > 0 && !_syncing
                                ? _trySync
                                : null,
                            onModeChanged: _changingMode ? null : _setOffline,
                          ),
                          const SizedBox(height: 22),
                          if (_today.isEmpty && _error == null)
                            const _EmptyState()
                          else
                            for (final visit in _today)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _VisitCard(visit: visit),
                              ),
                        ],
                      ],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _ErrorPanel extends StatelessWidget {
  const _ErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      tileColor: colors.errorContainer,
      textColor: colors.onErrorContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text(message),
      trailing: TextButton(onPressed: onRetry, child: const Text('Retry')),
    );
  }
}

class _SyncPanel extends StatelessWidget {
  const _SyncPanel({
    required this.offline,
    required this.pendingCount,
    required this.syncing,
    required this.onRetry,
    required this.onModeChanged,
  });

  final bool offline;
  final int pendingCount;
  final bool syncing;
  final VoidCallback? onRetry;
  final ValueChanged<bool>? onModeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final message = pendingCount == 0
        ? 'No visits waiting to sync'
        : pendingCount == 1
        ? '1 visit waiting to sync'
        : '$pendingCount visits waiting to sync';
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colors.secondaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 8, 8),
            child: Row(
              children: [
                if (syncing)
                  const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  Icon(
                    offline ? Icons.cloud_off_outlined : Icons.cloud_outlined,
                    color: colors.onSecondaryContainer,
                  ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    syncing ? 'Syncing visits…' : message,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onSecondaryContainer,
                    ),
                  ),
                ),
                TextButton(onPressed: onRetry, child: const Text('Retry now')),
              ],
            ),
          ),
          const Divider(height: 1, indent: 16, endIndent: 16),
          SwitchListTile(
            title: const Text('Simulate no signal'),
            subtitle: Text(
              offline ? 'Demo sync is offline' : 'Demo sync is online',
            ),
            value: offline,
            onChanged: onModeChanged,
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 34, horizontal: 8),
      child: Column(
        children: [
          const Icon(Icons.assignment_outlined, size: 38, color: _green),
          const SizedBox(height: 12),
          Text('No visits yet today', style: theme.textTheme.titleLarge),
          const SizedBox(height: 6),
          const Text(
            'Tap Log visit to add one, with or without signal.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _VisitCard extends StatelessWidget {
  const _VisitCard({required this.visit});

  final Visit visit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final time = TimeOfDay.fromDateTime(visit.createdAt.toLocal())
        .format(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              visit.shopName,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${visit.outcome} · $time'),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: visit.synced
                        ? colors.primaryContainer
                        : const Color(0xffffecc3),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    visit.synced ? 'Synced' : 'Pending',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: visit.synced
                          ? colors.onPrimaryContainer
                          : const Color(0xff653f00),
                    ),
                  ),
                ),
              ],
            ),
            if (visit.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(visit.note, style: theme.textTheme.bodyMedium),
              ),
          ],
        ),
      ),
    );
  }
}
