import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/offline.dart';
import '../../core/providers.dart';
import '../../core/push/push_service.dart';
import '../../core/storage/token_storage.dart';
import '../lock/app_lock.dart';

/// The signed-in user, or null. Everything else in the app depends on this.
class AuthController extends AsyncNotifier<Me?> {
  ApiClient get _api => ref.read(apiClientProvider);
  TokenStorage get _tokens => ref.read(tokenStorageProvider);

  @override
  Future<Me?> build() async {
    final tokens = await _tokens.read();
    if (tokens == null) return null;
    try {
      final me = await _loadMe();
      ref.read(pushServiceProvider).registerDevice();
      return me;
    } on ApiError catch (e) {
      if (e.status == 401 || e.status == 403) {
        await _tokens.clear();
        return null;
      }
      rethrow;
    }
  }

  Future<Me> _loadMe() async {
    final me = Me.fromJson(await _api.get<Map<String, dynamic>>('/me'));
    ref.read(themeModeProvider.notifier).applyFromProfile(me.theme);
    return me;
  }

  /// Sends an SMS code. Returns the number normalised by the server (+992…).
  Future<String> requestCode(String phone, {required bool register}) async {
    final r = await _api.post<Map<String, dynamic>>(
      '/auth/request-code',
      {'phone': phone, 'purpose': register ? 'register' : 'reset_password'},
    );
    return r['phone'] as String;
  }

  Future<void> register({
    required String phone,
    String? code,
    required String name,
    required String password,
    String? email,
    String? gender,
  }) async {
    final r = await _api.post<Map<String, dynamic>>('/auth/register', {
      'phone': phone,
      if (code != null && code.isNotEmpty) 'code': code,
      'name': name,
      'password': password,
      if (email != null && email.isNotEmpty) 'email': email,
      if (gender != null) 'gender': gender,
    });
    await _signedIn(Tokens.fromJson(r));
  }

  Future<void> login(String phone, String password) async {
    final r = await _api.post<Map<String, dynamic>>('/auth/login', {'phone': phone, 'password': password});
    await _signedIn(Tokens.fromJson(r));
  }

  Future<void> resetPassword({required String phone, required String code, required String newPassword}) async {
    await _api.post<Map<String, dynamic>>(
      '/auth/reset-password',
      {'phone': phone, 'code': code, 'new_password': newPassword},
    );
    await login(phone, newPassword);
  }

  Future<void> _signedIn(Tokens tokens) async {
    await _tokens.save(tokens);
    state = AsyncData(await _loadMe());
    ref.read(pushServiceProvider).registerDevice();
  }

  /// Changes the password; the server ends other sessions and returns fresh tokens.
  Future<void> changePassword(String oldPassword, String newPassword) async {
    final r = await _api.post<Map<String, dynamic>>(
      '/auth/change-password',
      {'old_password': oldPassword, 'new_password': newPassword},
    );
    await _tokens.save(Tokens.fromJson(r));
  }

  Future<void> updateProfile(Map<String, dynamic> fields) async {
    final me = Me.fromJson(await _api.patch<Map<String, dynamic>>('/me', fields));
    state = AsyncData(me);
  }

  Future<void> logout() async {
    await ref.read(pushServiceProvider).unregisterDevice();
    final tokens = await _tokens.read();
    if (tokens != null) {
      try {
        await _api.post<Map<String, dynamic>>('/auth/logout', {'refresh_token': tokens.refresh});
      } catch (_) {
        // Logging out locally is what matters.
      }
    }
    await _tokens.clear();
    await ref.read(offlineStoreProvider).clear();
    await ref.read(appLockProvider.notifier).clear();
    state = const AsyncData(null);
  }

  Future<void> logoutEverywhere() async {
    await ref.read(pushServiceProvider).unregisterDevice();
    await _api.post<Map<String, dynamic>>('/auth/logout-all');
    await _tokens.clear();
    await ref.read(offlineStoreProvider).clear();
    await ref.read(appLockProvider.notifier).clear();
    state = const AsyncData(null);
  }

  /// Deletes the account and personal data on the server for good, then signs out here.
  Future<void> deleteAccount(String password) async {
    await _api.post<Map<String, dynamic>>('/auth/delete-account', {'password': password});
    await _tokens.clear();
    await ref.read(offlineStoreProvider).clear();
    await ref.read(appLockProvider.notifier).clear();
    state = const AsyncData(null);
    // The server already dropped this phone's push token; this only stops listening for new ones.
    try {
      await ref.read(pushServiceProvider).unregisterDevice();
    } catch (_) {}
  }

  /// Called by the API client when the refresh token no longer works.
  Future<void> sessionExpired() async {
    if (state.valueOrNull == null) return;
    await _tokens.clear();
    await ref.read(offlineStoreProvider).clear();
    await ref.read(appLockProvider.notifier).clear();
    state = const AsyncData(null);
    showMessage('Сессия завершена, войдите снова');
  }

  void retry() => ref.invalidateSelf();

  /// Forget the saved session on this phone without calling the server
  /// (used when the server can't be reached at all).
  Future<void> forgetLocalSession() async {
    await _tokens.clear();
    await ref.read(offlineStoreProvider).clear();
    await ref.read(appLockProvider.notifier).clear();
    state = const AsyncData(null);
  }
}

final authControllerProvider = AsyncNotifierProvider<AuthController, Me?>(AuthController.new);

/// What the server expects at sign-up: an SMS code, or not (no SMS gateway yet).
class AuthConfig {
  const AuthConfig({required this.phoneVerification, required this.smsAvailable});

  final bool phoneVerification;
  final bool smsAvailable;
}

final authConfigProvider = FutureProvider<AuthConfig>((ref) async {
  final r = await ref.watch(apiClientProvider).get<Map<String, dynamic>>('/auth/config');
  return AuthConfig(
    phoneVerification: r['phone_verification'] as bool,
    smsAvailable: r['sms_available'] as bool,
  );
});
