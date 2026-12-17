import 'dart:async';

import 'package:dio/dio.dart';

import '../storage/token_storage.dart';
import 'api_error.dart';

/// Dio with the access token attached and a single-flight refresh on 401.
///
/// When several requests fail with an expired token at once, only one
/// /auth/refresh is made; the others wait for it and are then retried.
class ApiClient {
  ApiClient(this._tokens, {required String baseUrl, required this.onSessionExpired, this.cache, this.onConnectivity})
      : _baseUrl = baseUrl,
        dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 20),
          contentType: Headers.jsonContentType,
          // Free ngrok tunnels show a warning page instead of the API without this.
          headers: const {'ngrok-skip-browser-warning': '1'},
        )) {
    dio.interceptors.add(InterceptorsWrapper(onRequest: _onRequest, onError: _onError));
  }

  final Dio dio;
  final TokenStorage _tokens;
  final void Function() onSessionExpired;
  final String _baseUrl;

  /// Last good GET answers, served when there is no connection.
  final OfflineCache? cache;

  /// Called with false when the server can't be reached and with true when it answers again.
  final void Function(bool online)? onConnectivity;
  Completer<bool>? _refreshing;

  static const _noAuthPaths = ['/auth/login', '/auth/register', '/auth/refresh', '/auth/request-code', '/auth/reset-password'];

  Future<void> _onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    if (!_noAuthPaths.contains(options.path)) {
      final tokens = await _tokens.read();
      if (tokens != null) options.headers['Authorization'] = 'Bearer ${tokens.access}';
    }
    handler.next(options);
  }

  Future<void> _onError(DioException error, ErrorInterceptorHandler handler) async {
    final response = error.response;
    final options = error.requestOptions;
    final code = _errorCode(response);
    final retriable = response?.statusCode == 401 &&
        (code == 'token_expired' || code == 'token_invalid') &&
        options.extra['retried'] != true &&
        !_noAuthPaths.contains(options.path);

    if (!retriable) {
      if (response?.statusCode == 401 && code == 'session_revoked') onSessionExpired();
      return handler.next(error);
    }

    final ok = await _refresh();
    if (!ok) {
      onSessionExpired();
      return handler.next(error);
    }
    try {
      options.extra['retried'] = true;
      final tokens = await _tokens.read();
      options.headers['Authorization'] = 'Bearer ${tokens!.access}';
      handler.resolve(await dio.fetch<dynamic>(options));
    } on DioException catch (e) {
      handler.next(e);
    }
  }

  Future<bool> _refresh() async {
    final running = _refreshing;
    if (running != null) return running.future;
    final completer = _refreshing = Completer<bool>();
    try {
      final tokens = await _tokens.read();
      if (tokens == null) {
        completer.complete(false);
      } else {
        final r = await dio.post<Map<String, dynamic>>('/auth/refresh', data: {'refresh_token': tokens.refresh});
        await _tokens.save(Tokens.fromJson(r.data!));
        completer.complete(true);
      }
    } catch (_) {
      completer.complete(false);
    } finally {
      _refreshing = null;
    }
    return completer.future;
  }

  static String? _errorCode(Response<dynamic>? response) {
    final data = response?.data;
    if (data is Map && data['error'] is Map) return (data['error'] as Map)['code'] as String?;
    return null;
  }

  // --- helpers that turn transport errors into ApiError -----------------------

  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    final key = _cacheKey(path, query);
    try {
      final data = await _wrap(() => dio.get<T>(path, queryParameters: query));
      if (key != null) await cache?.write(key, data);
      return data;
    } on ApiError catch (e) {
      if (e.code == 'network' && key != null) {
        final saved = cache?.read(key);
        if (saved is T) return saved;
      }
      rethrow;
    }
  }

  /// Lists, members, categories… are kept for offline use; the sync marker and auth are not.
  String? _cacheKey(String path, Map<String, dynamic>? query) {
    if (cache == null || !(path.startsWith('/circles') || path.startsWith('/me')) || path.endsWith('/sync')) return null;
    final q = (query?.entries.toList() ?? <MapEntry<String, dynamic>>[])..sort((a, b) => a.key.compareTo(b.key));
    return '$_baseUrl$path?${q.map((e) => '${e.key}=${e.value}').join('&')}';
  }

  Future<T> post<T>(String path, [Object? body]) => _wrap(() => dio.post<T>(path, data: body));

  Future<T> patch<T>(String path, [Object? body]) => _wrap(() => dio.patch<T>(path, data: body));

  Future<T> put<T>(String path, [Object? body]) => _wrap(() => dio.put<T>(path, data: body));

  Future<T> delete<T>(String path) => _wrap(() => dio.delete<T>(path));

  Future<T> _wrap<T>(Future<Response<T>> Function() call) async {
    try {
      final response = await call();
      onConnectivity?.call(true);
      return response.data as T;
    } catch (e) {
      final error = ApiError.from(e);
      onConnectivity?.call(error.code != 'network');
      throw error;
    }
  }
}


/// Storage for [ApiClient.cache] (implemented by the app's OfflineStore).
abstract interface class OfflineCache {
  Object? read(String key);
  Future<void> write(String key, Object? data);
}
