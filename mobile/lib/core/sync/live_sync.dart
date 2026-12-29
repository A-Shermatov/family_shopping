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

  /// Why the stream is not up (last error), for the settings screen.
  final String? reason;
}

final liveStatusProvider = StateProvider<LiveStatus>((ref) => const LiveStatus(LiveState.connecting));

/// Keeps what's on screen fresh while the app is open.
///
/// Listens to one Server-Sent Events stream (GET /events, plain HTTP); the
/// server says which circle changed and only that is reloaded — no polling
/// while connected. If the stream can't be opened (no internet, old server),
/// it retries with a growing pause and, in the meantime, checks a tiny version
/// marker every 30 s. It also sends items that were added without internet
/// once the connection is back, and applies a design published in the admin
/// panel as soon as the server announces it.
class LiveSync extends ConsumerStatefulWidget {
  const LiveSync({super.key, required this.child});

  final Widget child;

  static const fallbackPoll = Duration(seconds: 30);

  /// The server writes a keep-alive every 25 s; silence this long means a dead connection.
  static const silence = Duration(seconds: 60);

  @override
  ConsumerState<LiveSync> createState() => _LiveSyncState();
}

class _LiveSyncState extends ConsumerState<LiveSync> with WidgetsBindingObserver {
  HttpClient? _http;
  StreamSubscription<String>? _streamSub;
  StreamSubscription<void>? _push;
  Timer? _reconnect;
  Timer? _poll;
  Timer? _watchdog;
  int _attempt = 0;
  int _generation = 0;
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
    _closeStream();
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
      // In the background: no stream, no timers — push notifications cover it.
      _paused = true;
      _reconnect?.cancel();
      _poll?.cancel();
      _closeStream();
    }
  }

  // --- event stream ---------------------------------------------------------------

  Uri get _url => Uri.parse('${ref.read(serverUrlProvider)}/events');

  Future<void> _connect() async {
    // Marked busy before the first await: initState, «back online» and «resumed»
    // can all call this at once, and two streams would be opened.
    if (_connecting || _http != null || _paused || !mounted) return;
    _connecting = true;
    final generation = ++_generation;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final tokens = await ref.read(tokenStorageProvider).read();
      if (tokens == null || !mounted || _paused) {
        http.close(force: true);
        return;
      }
      _setStatus(LiveState.connecting);
      _http = http;
      final request = await http.getUrl(_url);
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer ${tokens.access}')
        ..set(HttpHeaders.acceptHeader, 'text/event-stream')
        ..set(HttpHeaders.cacheControlHeader, 'no-cache')
        ..set('ngrok-skip-browser-warning', '1');
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (generation != _generation || !mounted || _paused) {
        http.close(force: true);
        return;
      }
      if (response.statusCode == 401) {
        unawaited(response.drain<void>().catchError((_) {}));
        // Not awaited: _connect must finish (and clear _connecting) before the reconnect.
        unawaited(_onClosed(generation, expired: true));
        return;
      }
      if (response.statusCode != 200) {
        unawaited(response.drain<void>().catchError((_) {}));
        unawaited(_onClosed(generation, error: 'сервер ответил ${response.statusCode}'));
        return;
      }
      final data = <String>[];
      _kickWatchdog(generation);
      _streamSub = response.transform(utf8.decoder).transform(const LineSplitter()).listen(
        (line) {
          _kickWatchdog(generation);
          if (line.isEmpty) {
            // A blank line ends one event.
            if (data.isNotEmpty) _onMessage(data.join('\n'));
            data.clear();
          } else if (line.startsWith('data:')) {
            data.add(line.substring(5).trimLeft());
          }
          // «: ping» keep-alives and «retry:» need nothing else.
        },
        onDone: () => _onClosed(generation),
        onError: (Object e) => _onClosed(generation, error: e),
        cancelOnError: true,
      );
    } catch (e) {
      debugPrint('LiveSync: cannot open $_url: $e');
      if (generation == _generation) {
        _closeStream();
        _setStatus(LiveState.offline, _describe(e));
        _scheduleReconnect();
      }
    } finally {
      _connecting = false;
    }
  }

  void _kickWatchdog(int generation) {
    _watchdog?.cancel();
    _watchdog = Timer(LiveSync.silence, () {
      if (generation == _generation) _onClosed(generation, error: 'нет данных от сервера');
    });
  }

  void _closeStream() {
    _live = false;
    _watchdog?.cancel();
    _streamSub?.cancel();
    _streamSub = null;
    _http?.close(force: true);
    _http = null;
  }

  void _setStatus(LiveState state, [String? reason]) {
    if (!mounted) return;
    final notifier = ref.read(liveStatusProvider.notifier);
    final current = notifier.state;
    if (current.state != state || current.reason != reason) notifier.state = LiveStatus(state, reason);
  }

  static String _describe(Object e) {
    if (e is TimeoutException) return 'сервер не ответил за 10 с';
    // The system's own texts are in English; say it plainly.
    if (e is SocketException) return 'сервер недоступен';
    if (e is HttpException || e is WebSocketException) return 'сервер не принял соединение';
    return 'соединение прервалось';
  }

  void _onMessage(String raw) {
    Map<String, dynamic> msg;
    try {
      msg = (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {
      return;
    }
    switch (msg['type']) {
      case 'ready':
        _live = true;
        _attempt = 0;
        _setStatus(LiveState.live);
        _check(); // anything that changed before the stream was up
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

  /// The stream ended. The server ends it when the access token runs out (and
  /// answers 401 to an expired one): refresh the token and reconnect at once.
  Future<void> _onClosed(int generation, {Object? error, bool expired = false}) async {
    // A late event from a stream that was already replaced must not close the new one.
    if (generation != _generation) return;
    final wasLive = _live;
    _closeStream();
    if (!mounted || _paused) return;
    debugPrint('LiveSync: stream closed${error == null ? '' : ' ($error)'}');
    if (expired || (error == null && wasLive)) {
      // Token expired, or the server closed a healthy stream (token lifetime, restart):
      // any authenticated call refreshes the token, then reconnect at once.
      _setStatus(LiveState.connecting, expired ? 'вход устарел, обновляю' : null);
      try {
        await ref.read(apiClientProvider).get<Map<String, dynamic>>('/me');
        _attempt = 0;
        unawaited(_connect());
        return;
      } catch (_) {
        // Signed out or offline: the usual back-off below.
      }
    }
    _setStatus(LiveState.offline, error == null ? 'соединение закрыто' : _describe(error));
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
        _checkDesign(); // without the stream a new design would wait for the next app start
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
    // Another server chosen in settings: drop the old stream.
    ref.listen(serverUrlProvider, (_, __) {
      _generation++;
      _closeStream();
      _attempt = 0;
      _connect();
    });
    return widget.child;
  }
}

/// Reload everything that shows data of this circle.
void refreshCircle(WidgetRef ref, int circleId) {
  ref.invalidate(sharedItemsProvider(circleId));
  ref.invalidate(sharedSummaryProvider(circleId));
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
