import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_controller.dart';
import 'app_lock.dart';
import 'lock_input.dart';

/// Covers the app with the lock screen on start and when it comes back from the
/// background (after the chosen delay), like a banking app. While the app is in
/// the background its content is hidden from the recent-apps preview.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> with WidgetsBindingObserver {
  DateTime? _leftAt;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider);
    if (!lock.enabled) return;
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        if (!AppLockGuard.outside) {
          _leftAt ??= DateTime.now();
          if (!_hidden) setState(() => _hidden = true);
        }
      case AppLifecycleState.resumed:
        final left = _leftAt;
        _leftAt = null;
        if (left != null && DateTime.now().difference(left).inSeconds >= lock.delaySeconds) {
          ref.read(appLockProvider.notifier).lock();
        }
        if (_hidden) setState(() => _hidden = false);
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    final signedIn = ref.watch(authControllerProvider).valueOrNull != null;
    final Widget? over;
    if (!lock.loaded) {
      over = const _Cover(); // a moment at start, until we know whether a lock is set
    } else if (lock.enabled && signedIn && lock.locked) {
      // Its own navigator: the lock screen sits above the app's one, and needs dialogs and an overlay.
      over = Navigator(onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const LockScreen()));
    } else if (lock.enabled && _hidden) {
      over = const _Cover();
    } else {
      over = null;
    }
    return Stack(
      children: [
        // Hidden from TalkBack and taps while covered.
        ExcludeSemantics(excluding: over != null, child: widget.child),
        if (over != null) Positioned.fill(child: over),
      ],
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ColoredBox(
      color: c.bg,
      child: Center(child: Icon(Icons.lock_outline_rounded, size: 40, color: c.muted)),
    );
  }
}

/// «Введите PIN-код»: wrong tries are counted, then a pause, and after
/// [maxLockFailures] the app signs out on this phone.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String? _error;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final until = ref.read(appLockProvider).blockedUntil;
      if (until != null && mounted) setState(() {});
    });
    // Like a banking app: the fingerprint / Face ID prompt comes up by itself.
    WidgetsBinding.instance.addPostFrameCallback((_) => _biometric());
  }

  bool _asking = false;

  Future<void> _biometric() async {
    if (_asking || !mounted || !ref.read(appLockProvider).biometric) return;
    _asking = true;
    try {
      await ref.read(appLockProvider.notifier).unlockWithBiometrics();
    } finally {
      _asking = false;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _signOut() async {
    await ref.read(appLockProvider.notifier).clear();
    await ref.read(authControllerProvider.notifier).forgetLocalSession();
  }

  Future<void> _submit(String secret) async {
    final controller = ref.read(appLockProvider.notifier);
    if (await controller.unlock(secret)) return;
    final failures = ref.read(appLockProvider).failures;
    if (failures >= maxLockFailures) {
      showMessage('Слишком много неверных попыток — войдите заново');
      await _signOut();
      return;
    }
    final left = maxLockFailures - failures;
    if (mounted) setState(() => _error = 'Неверно. Осталось попыток: $left');
  }

  Future<void> _forgot() async {
    if (!await confirm(
      context,
      title: 'Забыли код?',
      text: 'Выйдем из аккаунта на этом телефоне. Войдите по номеру и паролю и задайте новый код.',
      ok: 'Выйти',
      danger: true,
    )) {
      return;
    }
    await _signOut();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lock = ref.watch(appLockProvider);
    final until = lock.blockedUntil;
    final wait = until == null ? 0 : until.difference(DateTime.now()).inSeconds + 1;
    final blocked = wait > 0;
    final title = switch (lock.kind) {
      LockKind.pin => 'Введите PIN-код',
      LockKind.password => 'Введите пароль',
      LockKind.pattern => 'Нарисуйте графический ключ',
      LockKind.none => '',
    };
    return Material(
      color: c.bg,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(color: c.accSoft, borderRadius: BorderRadius.circular(20)),
                  child: Icon(Icons.lock_outline_rounded, color: c.accInk, size: 32),
                ),
                const SizedBox(height: 16),
                LockInput(
                  kind: lock.kind,
                  title: title,
                  enabled: !blocked,
                  error: blocked ? 'Слишком много попыток. Подождите $wait с' : _error,
                  onSubmit: _submit,
                ),
                if (lock.biometric) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(220, 48)),
                    onPressed: _biometric,
                    icon: Icon(
                      ref.watch(biometricKindProvider).valueOrNull == BiometricKind.face
                          ? Icons.face_retouching_natural
                          : Icons.fingerprint_rounded,
                    ),
                    label: Text(switch (ref.watch(biometricKindProvider).valueOrNull) {
                      BiometricKind.face => 'Войти по Face ID',
                      BiometricKind.fingerprint => 'Войти по отпечатку',
                      _ => 'Войти по отпечатку или лицу',
                    }),
                  ),
                ],
                const SizedBox(height: 20),
                TextButton(onPressed: _forgot, child: const Text('Забыли? Выйти из аккаунта')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
