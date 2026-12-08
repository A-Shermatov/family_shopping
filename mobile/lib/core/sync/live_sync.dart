import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/circles/circles_data.dart';
import '../../features/expenses/expenses_data.dart';
import '../../features/family/family_data.dart';
import '../../features/items/items_data.dart';
import '../api/api_error.dart';
import '../offline.dart';
import '../providers.dart';
import '../push/push_service.dart';

/// Keeps what's on screen fresh while the app is open.
///
/// Every few seconds it asks the server for a short version string of the
/// current circle; only when it changes are the lists reloaded. It also sends
/// items that were added without internet once the connection is back.
class LiveSync extends ConsumerStatefulWidget {
  const LiveSync({super.key, required this.child});

  final Widget child;

  static const interval = Duration(seconds: 4);

  @override
  ConsumerState<LiveSync> createState() => _LiveSyncState();
}

class _LiveSyncState extends ConsumerState<LiveSync> with WidgetsBindingObserver {
  Timer? _timer;
  StreamSubscription<void>? _push;
  final Map<int, String> _versions = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
    _push = ref.read(pushServiceProvider).foreground.stream.listen((_) => _tick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _push?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _start();
      _tick();
    } else if (state == AppLifecycleState.paused) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(LiveSync.interval, (_) => _tick());
  }

  Future<void> _tick() async {
    if (_busy || !mounted) return;
    final circleId = ref.read(currentCircleProvider).valueOrNull?.id;
    if (circleId == null) return;
    _busy = true;
    try {
      await _flushPending();
      final version = await ref.read(familyRepositoryProvider).syncVersion(circleId);
      final previous = _versions[circleId];
      _versions[circleId] = version;
      if (previous != null && previous != version) refreshCircle(ref, circleId);
    } catch (_) {
      // Offline or server hiccup: the API client already flipped the online flag.
    } finally {
      _busy = false;
    }
  }

  Future<void> _flushPending() async {
    final pending = ref.read(pendingItemsProvider);
    if (pending.isEmpty) return;
    final repo = ref.read(itemsRepositoryProvider);
    var sent = 0;
    for (final batch in pending) {
      try {
        await repo.createBatch(batch.circleId, batch.items);
        sent += batch.items.length;
        await ref.read(pendingItemsProvider.notifier).remove(batch.id);
        refreshCircle(ref, batch.circleId);
      } on ApiError catch (e) {
        if (e.code == 'network') return; // still offline — try later
        // The server refused it (e.g. the category was removed): don't retry forever.
        await ref.read(pendingItemsProvider.notifier).remove(batch.id);
        showMessage('Не удалось отправить сохранённые позиции: ${e.message}');
      }
    }
    if (sent > 0) showMessage('Отправлено позиций, добавленных без связи: $sent');
  }

  @override
  Widget build(BuildContext context) {
    // Back online: sync right away instead of waiting for the next tick.
    ref.listen(onlineProvider, (was, now) {
      if (was == false && now) _tick();
    });
    return widget.child;
  }
}

/// Reload everything that shows data of this circle.
void refreshCircle(WidgetRef ref, int circleId) {
  ref.invalidate(sharedItemsProvider(circleId));
  ref.invalidate(myItemsProvider(circleId));
  ref.invalidate(membersProvider(circleId));
  ref.invalidate(joinRequestsProvider(circleId));
  ref.invalidate(myInviteProvider(circleId));
  ref.invalidate(circlesProvider);
  ref.invalidate(suggestionsProvider(circleId));
  ref.invalidate(recurringProvider(circleId));
  ref.invalidate(budgetProvider(circleId));
  ref.invalidate(balancesProvider(circleId));
  ref.invalidate(reportSummaryProvider);
  ref.invalidate(expensesListProvider);
}
