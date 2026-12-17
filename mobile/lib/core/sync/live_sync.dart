import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/circles/circles_data.dart';
import '../../features/expenses/expenses_data.dart';
import '../../features/family/family_data.dart';
import '../../features/items/items_data.dart';
import '../../features/personal/personal_data.dart';
import '../api/api_error.dart';
import '../offline.dart';
import '../providers.dart';
import '../push/push_service.dart';

/// Keeps what's on screen fresh while the app is open.
///
/// Holds one WebSocket to the server; the server says which circle changed and
/// only that is reloaded — no polling while connected. If the socket can't be
/// opened (no internet, old server), it retries with a growing pause and, in the
/// meantime, checks a tiny version marker every 30 s. It also sends items that
/// were added without internet once the connection is back.
class LiveSync extends ConsumerStatefulWidget {
  const LiveSync({super.key, required this.child});

  final Widget child;

  static const fallbackPoll = Duration(seconds: 30);
  static const ping = Duration(seconds: 25);

  @override
  ConsumerState<LiveSync> createState() => _LiveSyncState();
}

class _LiveSyncState extends ConsumerState<LiveSync> with WidgetsBindingObserver {
  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  StreamSubscription<void>? _push;
  Timer? _reconnect;
  Timer? _poll;
  int _attempt = 0;
  bool _connecting = false;
  bool _live = false;
  bool _paused = false;
  bool _busy = false;
  final Map<int, String> _versions = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _push = ref.read(pushServiceProvider).foreground.stream.listen((_) => _check());
    _connect();
    _startPolling();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _push?.cancel();
    _closeSocket();
    _reconnect?.cancel();
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _paused = false;
      _attempt = 0;
      _connect();
      _startPolling();
      _check(); // catch up on what happened while we were in the background
    } else if (state == AppLifecycleState.paused) {
      // In the background: no socket, no timers — push notifications cover it.
      _paused = true;
      _reconnect?.cancel();
      _poll?.cancel();
      _closeSocket();
    }
  }

  // --- socket ------------------------------------------------------------------

  String get _url {
    final base = ref.read(serverUrlProvider);
    return '${base.replaceFirst(RegExp('^http'), 'ws')}/ws';
  }

  Future<void> _connect() async {
    if (_connecting || _socket != null || _paused || !mounted) return;
    final tokens = await ref.read(tokenStorageProvider).read();
    if (tokens == null) return;
    _connecting = true;
    try {
      final socket = await WebSocket.connect(_url, headers: const {'ngrok-skip-browser-warning': '1'})
          .timeout(const Duration(seconds: 10));
      socket.pingInterval = LiveSync.ping;
      socket.add(jsonEncode({'token': tokens.access}));
      _socket = socket;
      _socketSub = socket.listen(_onMessage, onDone: _onClosed, onError: (_) => _onClosed(), cancelOnError: true);
    } catch (_) {
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void _closeSocket() {
    _live = false;
    _socketSub?.cancel();
    _socketSub = null;
    _socket?.close();
    _socket = null;
  }

  void _onMessage(dynamic raw) {
    Map<String, dynamic> msg;
    try {
      msg = (jsonDecode(raw as String) as Map).cast<String, dynamic>();
    } catch (_) {
      return;
    }
    switch (msg['type']) {
      case 'ready':
        _live = true;
        _attempt = 0;
        _check(); // anything that changed before the socket was up
      case 'changed':
        for (final id in (msg['circle_ids'] as List? ?? const [])) {
          refreshCircle(ref, id as int);
        }
        if (msg['circles'] == true) ref.invalidate(circlesProvider);
    }
  }

  Future<void> _onClosed() async {
    final code = _socket?.closeCode;
    _closeSocket();
    if (!mounted || _paused) return;
    if (code == 4401) {
      // Access token expired: any authenticated call refreshes it, then reconnect at once.
      try {
        await ref.read(apiClientProvider).get<Map<String, dynamic>>('/me');
        _attempt = 0;
        unawaited(_connect());
        return;
      } catch (_) {
        // Signed out or offline: the usual back-off below.
      }
    }
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_paused || !mounted) return;
    _reconnect?.cancel();
    final seconds = [2, 5, 10, 30, 60][_attempt.clamp(0, 4)];
    _attempt++;
    _reconnect = Timer(Duration(seconds: seconds), _connect);
  }

  // --- fallback check ----------------------------------------------------------

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(LiveSync.fallbackPoll, (_) {
      if (!_live) _check();
    });
  }

  /// One cheap version check of the current circle (+ send what was queued offline).
  Future<void> _check() async {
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
    // Back online: reconnect and catch up right away instead of waiting for the back-off.
    ref.listen(onlineProvider, (was, now) {
      if (was == false && now) {
        _attempt = 0;
        _connect();
        _check();
      }
    });
    // Another server chosen in settings: drop the old socket.
    ref.listen(serverUrlProvider, (_, __) {
      _closeSocket();
      _attempt = 0;
      _connect();
    });
    return widget.child;
  }
}

/// Reload everything that shows data of this circle.
void refreshCircle(WidgetRef ref, int circleId) {
  ref.invalidate(sharedItemsProvider(circleId));
  ref.invalidate(myItemsProvider(circleId));
  ref.invalidate(categoriesProvider(circleId));
  ref.invalidate(quickButtonsProvider(circleId));
  ref.invalidate(recentExpensesProvider(circleId));
  ref.invalidate(recentIncomesProvider(circleId));
  ref.invalidate(incomeSourcesProvider(circleId));
  ref.invalidate(incomeBalanceProvider(circleId));
  ref.invalidate(spendingProvider);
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
