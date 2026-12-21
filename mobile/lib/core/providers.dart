import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/auth/auth_controller.dart';
import 'api/api_client.dart';
import 'api/api_error.dart';
import 'config.dart';
import 'offline.dart';
import 'storage/token_storage.dart';

/// Overridden in main() with the instance loaded before runApp.
final sharedPrefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError());

final tokenStorageProvider = Provider<TokenStorage>((ref) => TokenStorage());

/// API address chosen in the app («Сервер»), or the build-time default.
class ServerUrlNotifier extends Notifier<String> {
  static const _key = 'server_url';

  @override
  String build() => ref.watch(sharedPrefsProvider).getString(_key) ?? AppConfig.apiBaseUrl;

  bool get isDefault => state == AppConfig.apiBaseUrl;

  /// "family.example.com" -> "https://family.example.com/api/v1"
  /// "http://192.168.1.10" -> "http://192.168.1.10/api/v1"
  static String normalize(String input) {
    var url = input.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    if (url.isEmpty) return url;
    if (!url.startsWith('http://') && !url.startsWith('https://')) url = 'https://$url';
    if (url.endsWith('/api')) url = '$url/v1';
    if (!url.endsWith('/api/v1')) url = '$url/api/v1';
    return url;
  }

  /// Address without the /api/v1 tail, for display.
  static String display(String url) => url.replaceFirst(RegExp(r'/api/v1$'), '');

  /// Makes sure a Family Shopping server answers at [url] (GET /auth/config).
  static Future<void> check(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasAuthority) {
      throw const ApiError('server_invalid', 'Неверный адрес сервера');
    }
    final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 6), receiveTimeout: const Duration(seconds: 8)));
    try {
      final r = await dio.get<Object?>('$url/auth/config');
      final data = r.data;
      if (data is! Map || !data.containsKey('phone_verification')) {
        throw const ApiError('server_wrong', 'По этому адресу отвечает не сервер приложения «Харид»');
      }
    } on DioException catch (e) {
      final hint = url.startsWith('http://') ? ' Для http:// в Android нужен usesCleartextTraffic.' : '';
      throw ApiError('server_unreachable', 'Сервер не отвечает (${e.response?.statusCode ?? e.type.name}).$hint');
    } finally {
      dio.close();
    }
  }

  Future<void> set(String url) async {
    state = url;
    await ref.read(sharedPrefsProvider).setString(_key, url);
  }

  Future<void> reset() async {
    state = AppConfig.apiBaseUrl;
    await ref.read(sharedPrefsProvider).remove(_key);
  }
}

final serverUrlProvider = NotifierProvider<ServerUrlNotifier, String>(ServerUrlNotifier.new);

final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    ref.watch(tokenStorageProvider),
    baseUrl: ref.watch(serverUrlProvider),
    onSessionExpired: () => ref.read(authControllerProvider.notifier).sessionExpired(),
    cache: ref.watch(offlineStoreProvider),
    onConnectivity: (online) {
      final state = ref.read(onlineProvider.notifier);
      if (state.state != online) state.state = online;
    },
  );
});

/// Messages from anywhere (push in foreground, background errors) go here.
final scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

void showMessage(String text) {
  scaffoldMessengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Theme: system / light / dark, stored on the device (and mirrored to the profile).
class ThemeModeNotifier extends Notifier<ThemeMode> {
  static const _key = 'theme_mode';

  @override
  ThemeMode build() => _parse(ref.watch(sharedPrefsProvider).getString(_key));

  static ThemeMode _parse(String? v) => switch (v) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  static String name(ThemeMode m) => switch (m) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(sharedPrefsProvider).setString(_key, name(mode));
  }

  void applyFromProfile(String value) {
    if (ref.read(sharedPrefsProvider).getString(_key) == null) state = _parse(value);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);
