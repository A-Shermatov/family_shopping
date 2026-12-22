import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// How the app is unlocked, like in a banking app.
enum LockKind { none, pin, password, pattern }

extension LockKindText on LockKind {
  String get title => switch (this) {
        LockKind.none => 'Выключена',
        LockKind.pin => 'PIN-код',
        LockKind.password => 'Пароль',
        LockKind.pattern => 'Графический ключ',
      };
}

/// When to ask again after the app was in the background.
const lockDelays = <int, String>{0: 'Сразу', 30: 'Через 30 секунд', 60: 'Через 1 минуту', 300: 'Через 5 минут'};

/// After this many wrong tries in a row the app signs out on this phone.
const maxLockFailures = 10;

class AppLockState {
  const AppLockState({
    this.loaded = false,
    this.kind = LockKind.none,
    this.delaySeconds = 0,
    this.locked = false,
    this.failures = 0,
    this.blockedUntil,
    this.biometric = false,
  });

  /// Also open by fingerprint / face (when the phone has it).
  final bool biometric;
  final bool loaded;
  final LockKind kind;
  final int delaySeconds;
  final bool locked;
  final int failures;
  final DateTime? blockedUntil;

  bool get enabled => kind != LockKind.none;

  AppLockState copyWith({
    bool? loaded,
    LockKind? kind,
    int? delaySeconds,
    bool? locked,
    int? failures,
    DateTime? blockedUntil,
    bool clearBlock = false,
    bool? biometric,
  }) =>
      AppLockState(
        biometric: biometric ?? this.biometric,
        loaded: loaded ?? this.loaded,
        kind: kind ?? this.kind,
        delaySeconds: delaySeconds ?? this.delaySeconds,
        locked: locked ?? this.locked,
        failures: failures ?? this.failures,
        blockedUntil: clearBlock ? null : (blockedUntil ?? this.blockedUntil),
      );
}

/// PBKDF2-HMAC-SHA256: the secret itself is never stored, only this.
String hashSecret(String secret, String salt, {int iterations = 20000}) {
  final hmac = Hmac(sha256, utf8.encode(secret));
  var u = hmac.convert([...base64.decode(salt), 0, 0, 0, 1]).bytes;
  final out = List<int>.of(u);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < out.length; j++) {
      out[j] ^= u[j];
    }
  }
  return base64.encode(out);
}

String _hashIsolate(List<String> args) => hashSecret(args[0], args[1]);

/// Pause before the next try: a few free tries, then longer and longer.
Duration lockPenalty(int failures) {
  if (failures < 5) return Duration.zero;
  return Duration(seconds: [30, 60, 120, 300, 600][(failures - 5).clamp(0, 4)]);
}

class AppLockController extends Notifier<AppLockState> {
  static const _kKind = 'app_lock_kind';
  static const _kHash = 'app_lock_hash';
  static const _kSalt = 'app_lock_salt';
  static const _kDelay = 'app_lock_delay';
  static const _kFailures = 'app_lock_failures';
  static const _kBlocked = 'app_lock_blocked_until';
  static const _kBiometric = 'app_lock_biometric';

  final _storage = const FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  @override
  AppLockState build() {
    _load();
    return const AppLockState();
  }

  Future<void> _load() async {
    try {
      final kind = LockKind.values.asNameMap()[await _storage.read(key: _kKind)] ?? LockKind.none;
      final delay = int.tryParse(await _storage.read(key: _kDelay) ?? '') ?? 0;
      final failures = int.tryParse(await _storage.read(key: _kFailures) ?? '') ?? 0;
      final blocked = DateTime.tryParse(await _storage.read(key: _kBlocked) ?? '');
      final biometric = await _storage.read(key: _kBiometric) == '1';
      // Started from scratch: locked straight away.
      state = AppLockState(
        loaded: true,
        kind: kind,
        delaySeconds: delay,
        locked: kind != LockKind.none,
        failures: failures,
        blockedUntil: blocked,
        biometric: biometric,
      );
    } catch (e) {
      debugPrint('AppLock: cannot read settings: $e');
      state = const AppLockState(loaded: true);
    }
  }

  void lock() {
    if (state.enabled) state = state.copyWith(locked: true);
  }

  /// Checks the secret. true — unlocked; false — wrong (counts towards the pause).
  Future<bool> unlock(String secret) async {
    final blocked = state.blockedUntil;
    if (blocked != null && DateTime.now().isBefore(blocked)) return false;
    final salt = await _storage.read(key: _kSalt);
    final hash = await _storage.read(key: _kHash);
    if (salt == null || hash == null) {
      state = state.copyWith(locked: false);
      return true;
    }
    final ok = await compute(_hashIsolate, [secret, salt]) == hash;
    if (ok) {
      await _storage.delete(key: _kFailures);
      await _storage.delete(key: _kBlocked);
      state = state.copyWith(locked: false, failures: 0, clearBlock: true);
      return true;
    }
    final failures = state.failures + 1;
    final penalty = lockPenalty(failures);
    final until = penalty == Duration.zero ? null : DateTime.now().add(penalty);
    await _storage.write(key: _kFailures, value: '$failures');
    if (until != null) await _storage.write(key: _kBlocked, value: until.toIso8601String());
    state = state.copyWith(failures: failures, blockedUntil: until, clearBlock: until == null);
    return false;
  }

  /// Turns the lock on (or changes the secret / its kind).
  Future<void> set(LockKind kind, String secret, {int? delaySeconds}) async {
    final rnd = Random.secure();
    final salt = base64.encode(List<int>.generate(16, (_) => rnd.nextInt(256)));
    final hash = await compute(_hashIsolate, [secret, salt]);
    await _storage.write(key: _kSalt, value: salt);
    await _storage.write(key: _kHash, value: hash);
    await _storage.write(key: _kKind, value: kind.name);
    final delay = delaySeconds ?? state.delaySeconds;
    await _storage.write(key: _kDelay, value: '$delay');
    await _storage.delete(key: _kFailures);
    await _storage.delete(key: _kBlocked);
    state = state.copyWith(kind: kind, delaySeconds: delay, locked: false, failures: 0, clearBlock: true);
  }

  Future<void> setBiometric(bool on) async {
    await _storage.write(key: _kBiometric, value: on ? '1' : '0');
    state = state.copyWith(biometric: on);
  }

  /// Unlocked by the phone's fingerprint / face check (doesn't touch the code's failure count).
  Future<bool> unlockWithBiometrics() async {
    if (!state.biometric) return false;
    final ok = await Biometrics.confirm('Откройте «Харид»');
    if (ok) state = state.copyWith(locked: false);
    return ok;
  }

  Future<void> setDelay(int seconds) async {
    await _storage.write(key: _kDelay, value: '$seconds');
    state = state.copyWith(delaySeconds: seconds);
  }

  /// Off — after signing out, or from settings once the current secret was entered.
  Future<void> clear() async {
    for (final k in [_kKind, _kHash, _kSalt, _kDelay, _kFailures, _kBlocked, _kBiometric]) {
      await _storage.delete(key: k);
    }
    state = const AppLockState(loaded: true);
  }
}

final appLockProvider = NotifierProvider<AppLockController, AppLockState>(AppLockController.new);

/// Camera, sharing, a link in the browser: leaving the app for these doesn't lock it.
class AppLockGuard {
  AppLockGuard._();

  static bool outside = false;
  static Timer? _reset;

  static Future<T> run<T>(Future<T> Function() action) async {
    _reset?.cancel();
    outside = true;
    try {
      return await action();
    } finally {
      // The «resumed» event may come a moment after the action finishes.
      _reset = Timer(const Duration(seconds: 2), () => outside = false);
    }
  }
}

/// What the phone offers: fingerprint, face, or nothing.
enum BiometricKind { none, fingerprint, face, any }

extension BiometricKindText on BiometricKind {
  String get title => switch (this) {
        BiometricKind.fingerprint => 'Отпечаток пальца',
        BiometricKind.face => 'Face ID',
        BiometricKind.any => 'Отпечаток или лицо',
        BiometricKind.none => '',
      };
}

class Biometrics {
  Biometrics._();

  static final _auth = LocalAuthentication();

  /// Which biometrics are set up on this phone (none if there is no sensor or nothing enrolled).
  static Future<BiometricKind> available() async {
    try {
      if (!await _auth.isDeviceSupported() || !await _auth.canCheckBiometrics) return BiometricKind.none;
      final types = await _auth.getAvailableBiometrics();
      if (types.isEmpty) return BiometricKind.none;
      final face = types.contains(BiometricType.face);
      final finger = types.contains(BiometricType.fingerprint);
      if (face && !finger) return BiometricKind.face;
      if (finger && !face) return BiometricKind.fingerprint;
      return BiometricKind.any; // Android often reports only «strong» / «weak»
    } catch (e) {
      debugPrint('Biometrics: $e');
      return BiometricKind.none;
    }
  }

  /// Shows the system fingerprint / Face ID prompt. false — cancelled or not recognised.
  static Future<bool> confirm(String reason) async {
    try {
      return await AppLockGuard.run(
        () => _auth.authenticate(
          localizedReason: reason,
          options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true),
        ),
      );
    } catch (e) {
      debugPrint('Biometrics: $e');
      return false;
    }
  }
}

final biometricKindProvider = FutureProvider<BiometricKind>((ref) => Biometrics.available());
