import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/sync/live_sync.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui_remote/ui_bundle.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/gender_picker.dart';
import '../auth/auth_controller.dart';
import '../lock/app_lock.dart';
import '../lock/lock_settings_screen.dart';
import 'server_sheet.dart';

final _notificationSettingsProvider = FutureProvider.autoDispose<Map<String, bool>>((ref) async {
  final r = await ref.watch(apiClientProvider).get<Json>('/me/notification-settings');
  return r.map((k, v) => MapEntry(k, v as bool));
});

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _editProfile(BuildContext context, WidgetRef ref, Me me) async {
    final name = TextEditingController(text: me.name);
    final email = TextEditingController(text: me.email ?? '');
    var gender = me.gender;
    await showAppSheet<void>(
      context,
      title: 'Профиль',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Имя')),
          const SizedBox(height: 12),
          StatefulBuilder(
            builder: (ctx, setSheet) => GenderPicker(value: gender, onChanged: (g) => setSheet(() => gender = g)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: email,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: 'Email (необязательно)'),
          ),
          const SizedBox(height: 16),
          BusyButton(
            label: 'Сохранить',
            onPressed: () async {
              if (name.text.trim().isEmpty) throw const ApiError('validation', 'Введите имя');
              await ref.read(authControllerProvider.notifier).updateProfile({
                'name': name.text.trim(),
                'email': email.text.trim(),
                'gender': gender,
              });
              if (ctx.mounted) Navigator.pop(ctx);
            },
          ),
        ],
      ),
    );
    name.dispose();
    email.dispose();
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final current = TextEditingController();
    final next = TextEditingController();
    await showAppSheet<void>(
      context,
      title: 'Сменить пароль',
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: current,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Текущий или временный пароль'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: next,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Новый пароль', helperText: 'Не короче 8 символов'),
          ),
          const SizedBox(height: 16),
          BusyButton(
            label: 'Сменить',
            onPressed: () async {
              if (next.text.length < 8) throw const ApiError('validation', 'Новый пароль — не короче 8 символов');
              await ref.read(authControllerProvider.notifier).changePassword(current.text, next.text);
              if (ctx.mounted) Navigator.pop(ctx);
              showMessage('Пароль изменён. На других устройствах нужно войти заново.');
            },
          ),
        ],
      ),
    );
    current.dispose();
    next.dispose();
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final password = TextEditingController();
    await showAppSheet<void>(
      context,
      title: 'Удалить аккаунт',
      builder: (ctx) {
        final c = ctx.colors;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Аккаунт удалится сразу и навсегда, восстановить его нельзя.\n\n'
              '• Удалятся имя, номер, email, «Моё» с расходами и доходами, ваши подписи и круги, где вы одни.\n'
              '• В семейных кругах покупки и долги останутся у остальных, вместо имени будет «Удалённый пользователь».\n'
              '• Если вы владелец круга, права перейдут администратору или самому давнему участнику.',
              style: TextStyle(color: c.muted, height: 1.35),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Пароль для подтверждения'),
            ),
            const SizedBox(height: 16),
            BusyButton(
              label: 'Удалить навсегда',
              onPressed: () async {
                if (password.text.isEmpty) throw const ApiError('validation', 'Введите пароль');
                await ref.read(authControllerProvider.notifier).deleteAccount(password.text);
                if (ctx.mounted) Navigator.pop(ctx);
                showMessage('Аккаунт удалён');
              },
            ),
          ],
        );
      },
    );
    password.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final me = ref.watch(authControllerProvider).valueOrNull;
    final mode = ref.watch(themeModeProvider);
    final notifications = ref.watch(_notificationSettingsProvider);
    if (me == null) return const Scaffold(body: LoadingView());

    Future<void> setTheme(ThemeMode m) async {
      await ref.read(themeModeProvider.notifier).set(m);
      try {
        await ref.read(apiClientProvider).patch<Json>('/me', {'theme': ThemeModeNotifier.name(m)});
      } catch (_) {
        // The local choice is what matters; the profile copy is best-effort.
      }
    }

    Future<void> toggle(String key, bool value) async {
      try {
        await ref.read(apiClientProvider).patch<Json>('/me/notification-settings', {key: value});
        ref.invalidate(_notificationSettingsProvider);
      } catch (e) {
        showError(e);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Профиль и настройки')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          CardBox(
            child: Row(
              children: [
                Avatar(letter: String.fromCharCode(me.name.runes.first).toUpperCase(), size: 56, seed: me.id),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(me.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                      Text(formatPhone(me.phone), style: TextStyle(color: c.muted)),
                      if (me.email != null) Text(me.email!, style: TextStyle(color: c.muted, fontSize: 13)),
                    ],
                  ),
                ),
                TextButton(onPressed: () => _editProfile(context, ref, me), child: const Text('Изменить')),
              ],
            ),
          ),
          const SectionLabel('Оформление'),
          Row(
            children: [
              for (final (m, label) in [
                (ThemeMode.system, 'Как в системе'),
                (ThemeMode.light, 'Светлая'),
                (ThemeMode.dark, 'Тёмная')
              ]) ...[
                Expanded(child: _ThemeTile(mode: m, label: label, selected: mode == m, onTap: () => setTheme(m))),
                if (m != ThemeMode.dark) const SizedBox(width: 8),
              ],
            ],
          ),
          if (me.isPlatformAdmin) ...[
            const SizedBox(height: 8),
            CardBox(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SwitchListTile(
                value: ref.watch(uiPreviewProvider),
                onChanged: (v) => ref.read(uiPreviewProvider.notifier).set(v),
                title: const Text('Черновик дизайна', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(
                  'Только на этом телефоне: последний черновик из админки вместо опубликованной версии',
                  style: TextStyle(color: c.muted, fontSize: 12.5),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const _DesignNow(),
          ],
          const SectionLabel('Уведомления'),
          notifications.when(
            loading: () => const Padding(padding: EdgeInsets.all(16), child: LoadingView()),
            error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(_notificationSettingsProvider)),
            data: (s) => CardBox(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final (key, title, sub) in const [
                    ('new_items', 'Новые товары в круге', 'Когда кто-то добавил в общий список'),
                    ('urgent_items', 'Срочные заявки', 'Когда кто-то добавил срочное'),
                    ('items_taken', 'Мои заявки взяли', 'Кто взял в работу'),
                    ('items_bought', 'Мои заявки купили', 'Когда покупка оформлена'),
                    ('join_requests', 'Заявки на вступление', 'Для владельца и администраторов'),
                    ('quiet_hours', 'Тихие часы', 'С 23:00 до 07:00 новые товары придут утром, срочные сразу'),
                  ])
                    SwitchListTile(
                      value: s[key] ?? true,
                      onChanged: (v) => toggle(key, v),
                      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(sub, style: TextStyle(color: c.muted, fontSize: 12.5)),
                    ),
                ],
              ),
            ),
          ),
          const SectionLabel('Подключение'),
          CardBox(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.dns_outlined),
                  title: const Text('Сервер', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle:
                      Text(ServerUrlNotifier.display(ref.watch(serverUrlProvider)), style: TextStyle(color: c.muted)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showServerSheet(context, ref),
                ),
                const _LiveStatusTile(),
              ],
            ),
          ),
          const SectionLabel('Безопасность'),
          CardBox(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_outline_rounded),
                  title: const Text('Вход в приложение', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(ref.watch(appLockProvider).kind.title, style: TextStyle(color: c.muted, fontSize: 12.5)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LockSettingsScreen())),
                ),
                ListTile(
                  leading: const Icon(Icons.password_rounded),
                  title: const Text('Сменить пароль', style: TextStyle(fontWeight: FontWeight.w700)),
                  onTap: () => _changePassword(context, ref),
                ),
                ListTile(
                  leading: Icon(Icons.devices_other_rounded, color: c.danger),
                  title:
                      Text('Выйти со всех устройств', style: TextStyle(color: c.danger, fontWeight: FontWeight.w800)),
                  subtitle: Text('Если телефон потерян или чужой', style: TextStyle(color: c.muted, fontSize: 12.5)),
                  onTap: () async {
                    if (!await confirm(context, title: 'Выйти со всех устройств?', ok: 'Выйти', danger: true)) return;
                    try {
                      await ref.read(authControllerProvider.notifier).logoutEverywhere();
                    } catch (e) {
                      showError(e);
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () => ref.read(authControllerProvider.notifier).logout(),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Выйти из аккаунта'),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: c.danger, minimumSize: const Size.fromHeight(46)),
            onPressed: () => _deleteAccount(context, ref),
            icon: const Icon(Icons.delete_forever_outlined),
            label: const Text('Удалить аккаунт'),
          ),
        ],
      ),
    );
  }
}

class _ThemeTile extends StatelessWidget {
  const _ThemeTile({required this.mode, required this.label, required this.selected, required this.onTap});

  final ThemeMode mode;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    const l = AppColors.light;
    const d = AppColors.dark;
    final (left, right) = switch (mode) {
      ThemeMode.system => (l, d),
      ThemeMode.light => (l, l),
      ThemeMode.dark => (d, d),
    };
    Widget half(AppColors p) => Expanded(
          child: Container(
            color: p.bg,
            padding: const EdgeInsets.all(6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(height: 14, decoration: BoxDecoration(color: p.acc, borderRadius: BorderRadius.circular(5))),
                const SizedBox(height: 5),
                Container(height: 8, decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(3))),
                const SizedBox(height: 5),
                Container(height: 8, decoration: BoxDecoration(color: p.line, borderRadius: BorderRadius.circular(3))),
              ],
            ),
          ),
        );
    return Material(
      color: c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.shape.cardLike(18)),
        side: BorderSide(color: selected ? c.acc : Colors.transparent, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.shape.cardLike(18)),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                    height: 72,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [half(left), half(right)])),
              ),
              const SizedBox(height: 8),
              Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Whether changes from other phones arrive at once (SSE stream) or only by the periodic check.
class _LiveStatusTile extends ConsumerWidget {
  const _LiveStatusTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final status = ref.watch(liveStatusProvider);
    final (icon, color, text) = switch (status.state) {
      LiveState.live => (Icons.bolt_rounded, c.acc, 'Работают: изменения приходят сразу'),
      LiveState.connecting => (Icons.sync_rounded, c.muted, 'Подключаюсь…'),
      LiveState.offline => (
          Icons.sync_problem_rounded,
          c.danger,
          'Нет соединения${status.reason == null ? '' : ': ${status.reason}'}. '
              'Пока проверяю изменения раз в ${LiveSync.fallbackPoll.inSeconds} с',
        ),
    };
    return ListTile(
      leading: Icon(icon, color: color),
      title: const Text('Живые обновления', style: TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(text, style: TextStyle(color: c.muted, fontSize: 12.5)),
    );
  }
}

/// Which design this phone shows right now, with a manual check (for admins testing the panel).
class _DesignNow extends ConsumerWidget {
  const _DesignNow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final bundle = ref.watch(uiBundleProvider);
    final String now;
    if (bundle.draft) {
      now = 'Черновик из админки (не опубликован)';
    } else if (bundle.revision == 0) {
      now = 'Встроенный: в админке ничего не опубликовано';
    } else {
      now = 'Опубликованная ревизия ${bundle.revision}';
    }
    return CardBox(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        title: const Text('Дизайн на телефоне', style: TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(now, style: TextStyle(color: c.muted, fontSize: 12.5)),
        trailing: IconButton(
          tooltip: 'Проверить сейчас',
          icon: const Icon(Icons.refresh_rounded),
          onPressed: () async {
            await ref.read(uiBundleProvider.notifier).refresh(force: true);
            showMessage('Дизайн проверен');
          },
        ),
      ),
    );
  }
}
