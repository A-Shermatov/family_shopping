import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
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
import '../ui_remote/ui_bundle.dart';

/// Whether the live connection is up, shown in settings («Подключение»).
enum LiveState { connecting, live, offline }

class LiveStatus {
  const LiveStatus(this.state, [this.reason]);

  final LiveState state;

  /// Why the socket is not up (last error), for the settings screen.
  final String? reason;
}

final liveStatusProvider = StateProvider<LiveStatus>((ref) => const LiveStatus(LiveState.connecting));

/// Keeps what's on screen fresh while the app is open.
///
/// Holds one WebSocket to the server; the server says which circle changed and
/// only that is reloaded — no polling while connected. If the socket can't be
/// opened (no internet, old server), it retries with a growing pause and, in the
/// meantime, checks a tiny version marker every 30 s. It also sends items that
/// were added without internet once the connection is back, and applies a
/// design published in the admin panel as soon as the server announces it.
class LiveSync extends ConsumerStatefulWidget {
  const LiveSync({super.key, required this.child});

  final Widget child;

  static const fallbackPoll = Duration(seconds: 30);
  static const ping = Duration(seconds: 25);

  /// The server answers {"type": "ready"} right after the token; no answer means a broken path.
  static const readyTimeout = Duration(seconds: 10);

  @override
  ConsumerState<LiveSync> createState() => _LiveSyncState();
}

class _LiveSyncState extends ConsumerState<LiveSync> with WidgetsBindingObserver {
  WebSocket? _socket;
  StreamSubscription<dynamic>? _socketSub;
  StreamSubscription<void>? _push;
  Timer? _reconnect;
  Timer? _poll;
  Timer? _readyTimer;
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
    _push = ref.read(pushServiceProvider).foreground.stream.listen((_) {
      _check();
      _checkDesign();
    });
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
    _readyTimer?.cancel();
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
    // Marked busy before the first await: initState, «back online» and «resumed»
    // can all call this at once, and two sockets would close each other.
    if (_connecting || _socket != null || _paused || !mounted) return;
    _connecting = true;
    WebSocket? socket;
    try {
      final tokens = await ref.read(tokenStorageProvider).read();
      if (tokens == null || !mounted || _paused) return;
      _setStatus(LiveState.connecting);
      final opened = socket = await WebSocket.connect(_url, headers: const {'ngrok-skip-browser-warning': '1'})
          .timeout(const Duration(seconds: 10));
      if (!mounted || _paused) {
        unawaited(opened.close());
        return;
      }
      opened.pingInterval = LiveSync.ping;
      _socket = opened;
      _socketSub = opened.listen(
        _onMessage,
        onDone: () => _onClosed(opened),
        onError: (Object e) => _onClosed(opened, error: e),
        cancelOnError: true,
      );
      opened.add(jsonEncode({'token': tokens.access}));
      _readyTimer?.cancel();
      _readyTimer = Timer(LiveSync.readyTimeout, () {
        if (_socket == opened && !_live) {
          debugPrint('LiveSync: no «ready» from the server, reconnecting');
          _onClosed(opened, error: 'сервер не подтвердил подключение');
        }
      });
    } catch (e) {
      debugPrint('LiveSync: cannot open $_url: $e');
      unawaited(socket?.close());
      _setStatus(LiveState.offline, _describe(e));
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  void _closeSocket() {
    _live = false;
    _readyTimer?.cancel();
    _socketSub?.cancel();
    _socketSub = null;
    _socket?.close();
    _socket = null;
  }

  void _setStatus(LiveState state, [String? reason]) {
    if (!mounted) return;
    final notifier = ref.read(liveStatusProvider.notifier);
    final current = notifier.state;
    if (current.state != state || current.reason != reason) notifier.state = LiveStatus(state, reason);
  }

  static String _describe(Object e) {
    if (e is TimeoutException) return 'сервер не ответил за 10 с';
    if (e is WebSocketException) return e.message;
    if (e is SocketException) return e.osError?.message ?? e.message;
    return e.toString();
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
        _readyTimer?.cancel();
        _setStatus(LiveState.live);
        _check(); // anything that changed before the socket was up
        ref.read(uiBundleProvider.notifier).refresh(); // and a design published meanwhile
      case 'ui':
        // A design was published in the admin panel (or, for admins, a draft saved): apply it now.
        if (msg['draft'] != true || ref.read(uiPreviewProvider)) {
          ref.read(uiBundleProvider.notifier).refresh(force: true);
        } else {
          _offerDraftPreview();
        }
      case 'changed':
        for (final id in (msg['circle_ids'] as List? ?? const [])) {
          refreshCircle(ref, id as int);
        }
        if (msg['circles'] == true) ref.invalidate(circlesProvider);
    }
  }

  Future<void> _onClosed(WebSocket socket, {Object? error}) async {
    // A late event from a socket that was already replaced must not close the new one.
    if (socket != _socket) return;
    final code = socket.closeCode;
    _closeSocket();
    if (!mounted || _paused) return;
    debugPrint('LiveSync: socket closed (code $code${error == null ? '' : ', $error'})');
    _setStatus(
      LiveState.offline,
      error != null
          ? _describe(error)
          : (code == 4401 ? 'вход устарел, обновляю' : 'соединение закрыто (код ${code ?? '—'})'),
    );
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
      if (!_live) {
        _check();
        _checkDesign(); // without the socket a new design would wait for the next app start
      }
    });
  }

  void _checkDesign() {
    if (mounted) ref.read(uiBundleProvider.notifier).refresh();
  }

  /// An admin saved a design draft, but this phone shows the published look: offer the draft.
  void _offerDraftPreview() {
    scaffoldMessengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: const Text('В админке сохранён черновик дизайна'),
        action: SnackBarAction(
          label: 'Показать',
          onPressed: () => ref.read(uiPreviewProvider.notifier).set(true),
        ),
      ));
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
