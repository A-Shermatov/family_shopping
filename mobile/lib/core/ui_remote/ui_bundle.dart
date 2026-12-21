import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers.dart';
import '../../features/auth/auth_controller.dart';
import 'theme_tokens.dart';
import 'ui_screen.dart';

/// What the server publishes for the app's look (GET /ui/bundle).
class UiBundle {
  const UiBundle({
    required this.revision,
    required this.theme,
    this.screens = const {},
    this.nav = const {},
    this.linkDomains = const [],
    this.preview = false,
    this.draft = false,
    this.texts = const {},
    this.notice,
    this.appUpdate,
    this.announcement,
  });

  /// The app's words changed in the admin panel, by key (see [uiText]).
  final Map<String, String> texts;

  /// A line above the bottom menu, e.g. about works on the server.
  final UiNotice? notice;

  /// Asks this app to update when its build is older.
  final UiAppUpdate? appUpdate;

  /// A screen shown once to each person. Kept as a block for its dates and conditions.
  final UiBlock? announcement;

  /// 0: nothing published, or no answer from the server yet.
  final int revision;
  final ThemeTokens theme;

  /// Screens the server lays out; a screen not here keeps the app's built-in layout.
  final Map<String, UiScreen> screens;

  /// Bottom menu by kind of circle (personal / family); a kind not here keeps the built-in menu.
  final Map<String, List<UiNavTab>> nav;

  /// Domains a banner or button may open (and their subdomains).
  final List<String> linkDomains;

  bool allowsLink(Uri uri) =>
      uri.scheme == 'https' && linkDomains.any((d) => uri.host == d || uri.host.endsWith('.$d'));

  /// A platform admin's view of the newest draft (Настройки → «Черновик дизайна»).
  final bool preview;

  /// In preview: an unpublished draft is shown (not the published version).
  final bool draft;

  static const builtIn = UiBundle(revision: 0, theme: ThemeTokens.builtIn);

  factory UiBundle.fromJson(Object? json, {bool preview = false}) {
    if (json is! Map) return builtIn;
    final revision = json['revision'];
    final screens = json['screens'];
    final nav = json['nav'];
    final domains = json['link_domains'];
    final texts = json['texts'];
    final announcement = json['announcement'];
    final personalNav = nav is Map ? UiNavTab.listFromJson(nav['personal'], personal: true) : null;
    final familyNav = nav is Map ? UiNavTab.listFromJson(nav['family'], personal: false) : null;
    return UiBundle(
      revision: revision is int ? revision : 0,
      theme: ThemeTokens.fromJson(json['theme']),
      screens: {
        if (screens is Map)
          for (final e in screens.entries)
            if (e.key is String && UiScreen.fromJson(e.value) != null) e.key as String: UiScreen.fromJson(e.value)!,
      },
      nav: {
        if (personalNav != null) 'personal': personalNav,
        if (familyNav != null) 'family': familyNav,
      },
      linkDomains: domains is List ? domains.whereType<String>().toList() : const [],
      preview: preview,
      draft: preview && json['draft'] == true,
      texts: {
        if (texts is Map)
          for (final e in texts.entries)
            if (e.key is String && e.value is String && (e.value as String).trim().isNotEmpty)
              e.key as String: e.value as String,
      },
      notice: UiNotice.fromJson(json['notice']),
      appUpdate: UiAppUpdate.fromJson(json['app_update']),
      announcement: announcement is Map
          ? UiBlock.fromJson({
              'id': announcement['id'],
              'type': 'banner',
              'props': {
                'title': announcement['title'],
                'text': announcement['text'],
                'button': announcement['button'],
                'image': announcement['image'],
              },
              'action': announcement['action'],
              'show': announcement['show'],
            })
          : null,
    );
  }
}

/// A line above the bottom menu on every screen (admin panel → «Дизайн» → «Тексты и прочее»).
class UiNotice {
  const UiNotice({required this.text, this.tone = 'warn', this.from, this.to, this.dismissible = true});

  final String text;
  final String tone;

  /// Exact times (UTC): the notice shows only in between.
  final DateTime? from, to;
  final bool dismissible;

  /// Ties «closed with ✕» to this very notice: a new text or time shows again.
  String get id => 'notice:${Object.hash(text, from, to)}';

  bool activeAt(DateTime now) => (from == null || !now.isBefore(from!)) && (to == null || now.isBefore(to!));

  static UiNotice? fromJson(Object? json) {
    if (json is! Map) return null;
    final text = json['text'];
    if (text is! String || text.trim().isEmpty) return null;
    final tone = json['tone'];
    return UiNotice(
      text: text,
      tone: tone is String ? tone : 'warn',
      from: json['from'] is String ? DateTime.tryParse(json['from'] as String) : null,
      to: json['to'] is String ? DateTime.tryParse(json['to'] as String) : null,
      dismissible: json['dismissible'] != false,
    );
  }
}

/// «Please update»: below [minBuild] the app can't be used, below [recommendedBuild] it only asks.
class UiAppUpdate {
  const UiAppUpdate({this.minBuild, this.recommendedBuild, required this.url, this.text});

  final int? minBuild, recommendedBuild;
  final Uri url;
  final String? text;

  bool requiredFor(int build) => minBuild != null && build < minBuild!;
  bool suggestedFor(int build) => !requiredFor(build) && recommendedBuild != null && build < recommendedBuild!;

  static UiAppUpdate? fromJson(Object? json) {
    if (json is! Map) return null;
    final url = json['url'] is String ? Uri.tryParse(json['url'] as String) : null;
    if (url == null || url.scheme != 'https') return null;
    final min = json['min_build'], rec = json['recommended_build'], text = json['text'];
    if (min is! int && rec is! int) return null;
    return UiAppUpdate(
      minBuild: min is int ? min : null,
      recommendedBuild: rec is int ? rec : null,
      url: url,
      text: text is String && text.trim().isNotEmpty ? text : null,
    );
  }
}

/// Downloads the bundle and keeps the last one on the phone.
///
/// Kept apart from the offline cache on purpose: that one is wiped on logout,
/// while the look should stay (the login screen uses it too). It is stored per
/// server, so switching servers in «Настройки → Сервер» doesn't carry a foreign theme.
class UiRepository {
  UiRepository(this._prefs, this._baseUrl, {Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
              headers: const {'ngrok-skip-browser-warning': '1'},
            ));

  final SharedPreferences _prefs;
  final String _baseUrl;
  final Dio _dio;

  static const _key = 'ui.bundle';

  Map<String, dynamic>? _stored() {
    final raw = _prefs.getString(_key);
    if (raw == null) return null;
    try {
      final data = (jsonDecode(raw) as Map).cast<String, dynamic>();
      return data['server'] == _baseUrl ? data : null;
    } catch (_) {
      return null;
    }
  }

  /// The last bundle saved for this server, or null.
  UiBundle? cached() {
    final stored = _stored();
    return stored == null ? null : UiBundle.fromJson(stored['body']);
  }

  /// A newer bundle from the server, or null when it is unchanged or unreachable.
  Future<UiBundle?> fetch() async {
    final etag = _stored()?['etag'] as String?;
    try {
      final r = await _dio.get<Object?>(
        '$_baseUrl/ui/bundle',
        options: Options(
          headers: {'X-UI-Schema': '$uiSchemaVersion', if (etag != null) 'If-None-Match': etag},
          validateStatus: (s) => s == 200 || s == 304,
          responseType: ResponseType.json,
        ),
      );
      if (r.statusCode == 304) return null;
      final body = r.data;
      if (body is! Map) return null;
      await _prefs.setString(
        _key,
        jsonEncode({'server': _baseUrl, 'etag': r.headers.value('etag'), 'body': body}),
      );
      return UiBundle.fromJson(body);
    } catch (e) {
      // Offline or an old server without /ui/bundle: keep what we have.
      debugPrint('UI bundle: $e');
      return null;
    }
  }
}

final uiRepositoryProvider = Provider<UiRepository>(
  (ref) => UiRepository(ref.watch(sharedPrefsProvider), ref.watch(serverUrlProvider)),
);

/// A platform admin can see the newest draft on their own phone before publishing it.
class UiPreviewNotifier extends Notifier<bool> {
  static const _key = 'ui.preview';

  @override
  bool build() {
    final admin = ref.watch(authControllerProvider.select((a) => a.valueOrNull?.isPlatformAdmin ?? false));
    return admin && (ref.watch(sharedPrefsProvider).getBool(_key) ?? false);
  }

  Future<void> set(bool on) async {
    await ref.read(sharedPrefsProvider).setBool(_key, on);
    ref.invalidateSelf();
  }
}

final uiPreviewProvider = NotifierProvider<UiPreviewNotifier, bool>(UiPreviewNotifier.new);

/// The look in use: the saved bundle at once, then whatever the server has.
class UiBundleNotifier extends Notifier<UiBundle> {
  static const _minInterval = Duration(seconds: 15);
  DateTime? _lastFetch;
  String? _lastBody;

  /// One request at a time. Two publications a second apart send two «ui» messages; with two
  /// requests in flight the older answer could arrive last and put the older design back.
  Future<void>? _running;
  bool _again = false;

  /// Bumped when the provider rebuilds (preview switched, another server): late answers are dropped.
  int _generation = 0;

  @override
  UiBundle build() {
    final repo = ref.watch(uiRepositoryProvider);
    ref.watch(uiPreviewProvider);
    _generation++;
    _lastFetch = null;
    _lastBody = null;
    _running = null;
    _again = false;
    scheduleMicrotask(refresh);
    return repo.cached() ?? UiBundle.builtIn;
  }

  /// Asks the server for a newer bundle (cheap: 304 when nothing changed).
  /// An ask during a request runs once more right after it, so the newest design always wins.
  Future<void> refresh({bool force = false}) {
    final now = DateTime.now();
    if (!force && _lastFetch != null && now.difference(_lastFetch!) < _minInterval) return _running ?? Future.value();
    _lastFetch = now;
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    final generation = _generation;
    late final Future<void> run;
    run = _loop(generation).whenComplete(() {
      if (identical(_running, run)) _running = null;
    });
    return _running = run;
  }

  Future<void> _loop(int generation) async {
    do {
      _again = false;
      await _fetchOnce(generation);
    } while (_again && generation == _generation);
  }

  Future<void> _fetchOnce(int generation) async {
    if (ref.read(uiPreviewProvider)) {
      try {
        final data = await ref.read(apiClientProvider).get<Map<String, dynamic>>('/platform-admin/ui/preview-bundle');
        if (generation != _generation) return;
        final body = jsonEncode(data);
        if (body != _lastBody) {
          _lastBody = body;
          state = UiBundle.fromJson(data, preview: true);
        }
      } catch (e) {
        debugPrint('UI preview: $e');
      }
      return;
    }
    final fresh = await ref.read(uiRepositoryProvider).fetch();
    if (fresh != null && generation == _generation) state = fresh;
  }
}

final uiBundleProvider = NotifierProvider<UiBundleNotifier, UiBundle>(UiBundleNotifier.new);

/// Words of the app the admin panel may change; [builtIn] when it doesn't.
String uiText(WidgetRef ref, String key, String builtIn) =>
    ref.watch(uiBundleProvider.select((b) => b.texts[key])) ?? builtIn;

/// The layout of one screen: the server's, or the app's own when the server sets none.
UiScreen uiScreen(WidgetRef ref, String key, UiScreen builtIn) =>
    ref.watch(uiBundleProvider.select((b) => b.screens[key])) ?? builtIn;
