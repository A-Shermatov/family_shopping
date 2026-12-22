import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import 'app_lock.dart';
import 'lock_input.dart';

/// Настройки → «Вход в приложение»: PIN-код, пароль или графический ключ.
class LockSettingsScreen extends ConsumerWidget {
  const LockSettingsScreen({super.key});

  Future<void> _choose(BuildContext context, WidgetRef ref, LockKind kind) async {
    final lock = ref.read(appLockProvider);
    if (kind == lock.kind && kind != LockKind.none) return;
    // Changing or turning off an existing lock needs the current secret.
    if (lock.enabled && !await _confirmCurrent(context, ref, lock.kind)) return;
    if (!context.mounted) return;
    if (kind == LockKind.none) {
      await ref.read(appLockProvider.notifier).clear();
      showMessage('Защита входа выключена');
      return;
    }
    final secret = await Navigator.of(context).push<String>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _SetupScreen(kind: kind)),
    );
    if (secret == null) return;
    await ref.read(appLockProvider.notifier).set(kind, secret);
    showMessage('Защита входа включена: ${kind.title.toLowerCase()}');
  }

  Future<bool> _confirmCurrent(BuildContext context, WidgetRef ref, LockKind kind) async {
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _CheckScreen(kind: kind)),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final lock = ref.watch(appLockProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Вход в приложение')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(
            'Приложение будет спрашивать код при открытии, как банковское. '
            'Если в телефоне есть отпечаток или Face ID, можно входить и так. '
            'Код хранится только на этом телефоне.',
            style: TextStyle(color: c.muted),
          ),
          const SectionLabel('Чем открывать'),
          CardBox(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final (kind, icon) in const [
                  (LockKind.none, Icons.lock_open_rounded),
                  (LockKind.pin, Icons.pin_outlined),
                  (LockKind.password, Icons.password_rounded),
                  (LockKind.pattern, Icons.gesture_rounded),
                ])
                  ListTile(
                    leading: Icon(icon, color: lock.kind == kind ? c.accInk : c.muted),
                    title: Text(kind.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                    trailing: lock.kind == kind ? Icon(Icons.check_rounded, color: c.accInk) : null,
                    onTap: () => _choose(context, ref, kind),
                  ),
              ],
            ),
          ),
          if (lock.enabled && (ref.watch(biometricKindProvider).valueOrNull ?? BiometricKind.none) != BiometricKind.none) ...[
            const SizedBox(height: 12),
            CardBox(
              padding: EdgeInsets.zero,
              child: SwitchListTile(
                secondary: Icon(
                  ref.watch(biometricKindProvider).valueOrNull == BiometricKind.face
                      ? Icons.face_retouching_natural
                      : Icons.fingerprint_rounded,
                  color: c.accInk,
                ),
                title: Text(
                  ref.watch(biometricKindProvider).valueOrNull!.title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text('Открывать без кода; код остаётся запасным', style: TextStyle(color: c.muted, fontSize: 12.5)),
                value: lock.biometric,
                onChanged: (on) async {
                  // Turning it on: check the finger / face right away.
                  if (on && !await Biometrics.confirm('Подтвердите, чтобы включить')) return;
                  await ref.read(appLockProvider.notifier).setBiometric(on);
                },
              ),
            ),
          ],
          if (lock.enabled) ...[
            const SectionLabel('Спрашивать после сворачивания'),
            CardBox(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final entry in lockDelays.entries)
                    ListTile(
                      title: Text(entry.value, style: const TextStyle(fontWeight: FontWeight.w700)),
                      trailing: lock.delaySeconds == entry.key ? Icon(Icons.check_rounded, color: c.accInk) : null,
                      onTap: () => ref.read(appLockProvider.notifier).setDelay(entry.key),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: () async {
                if (!await _confirmCurrent(context, ref, lock.kind) || !context.mounted) return;
                final secret = await Navigator.of(context).push<String>(
                  MaterialPageRoute(fullscreenDialog: true, builder: (_) => _SetupScreen(kind: lock.kind)),
                );
                if (secret == null) return;
                await ref.read(appLockProvider.notifier).set(lock.kind, secret);
                showMessage('Сохранено');
              },
              icon: const Icon(Icons.edit_outlined),
              label: Text('Сменить ${lock.kind == LockKind.pattern ? 'графический ключ' : lock.kind == LockKind.pin ? 'PIN-код' : 'пароль'}'),
            ),
          ],
        ],
      ),
    );
  }
}

/// New secret: enter it twice.
class _SetupScreen extends StatefulWidget {
  const _SetupScreen({required this.kind});

  final LockKind kind;

  @override
  State<_SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<_SetupScreen> {
  String? _first;
  String? _error;
  int _round = 0;

  String get _noun => switch (widget.kind) {
        LockKind.pin => 'PIN-код из $pinLength цифр',
        LockKind.password => 'пароль (не короче 4 символов)',
        _ => 'графический ключ',
      };

  Future<void> _submit(String secret) async {
    if (_first == null) {
      setState(() {
        _first = secret;
        _error = null;
        _round++;
      });
      return;
    }
    if (secret != _first) {
      setState(() {
        _first = null;
        _error = 'Не совпало — попробуйте ещё раз';
        _round++;
      });
      return;
    }
    Navigator.of(context).pop(secret);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.kind.title)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: LockInput(
            key: ValueKey(_round),
            kind: widget.kind,
            title: _first == null ? 'Придумайте $_noun' : 'Повторите ещё раз',
            error: _error,
            onSubmit: _submit,
          ),
        ),
      ),
    );
  }
}

/// The current secret, before changing or turning off the lock.
class _CheckScreen extends ConsumerStatefulWidget {
  const _CheckScreen({required this.kind});

  final LockKind kind;

  @override
  ConsumerState<_CheckScreen> createState() => _CheckScreenState();
}

class _CheckScreenState extends ConsumerState<_CheckScreen> {
  String? _error;
  int _round = 0;

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    final until = lock.blockedUntil;
    final blocked = until != null && DateTime.now().isBefore(until);
    return Scaffold(
      appBar: AppBar(title: const Text('Подтвердите')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: LockInput(
            key: ValueKey(_round),
            kind: widget.kind,
            title: 'Введите текущий ${widget.kind == LockKind.pattern ? 'ключ' : widget.kind == LockKind.pin ? 'PIN-код' : 'пароль'}',
            enabled: !blocked,
            error: blocked ? 'Слишком много попыток, подождите' : _error,
            onSubmit: (secret) async {
              if (await ref.read(appLockProvider.notifier).unlock(secret)) {
                if (context.mounted) Navigator.of(context).pop(true);
              } else {
                setState(() {
                  _error = 'Неверно';
                  _round++;
                });
              }
            },
          ),
        ),
      ),
    );
  }
}
