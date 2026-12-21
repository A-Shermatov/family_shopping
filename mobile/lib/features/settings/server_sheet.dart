import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/config.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../auth/auth_controller.dart';
import '../circles/circles_data.dart';

/// «Сервер»: where the app talks to. Checked before saving; changing it while
/// signed in logs out, because accounts live on a particular server.
Future<void> showServerSheet(BuildContext context, WidgetRef ref) {
  final current = ref.read(serverUrlProvider);
  final controller = TextEditingController(text: ServerUrlNotifier.display(current));
  return showAppSheet<void>(
    context,
    title: 'Сервер',
    builder: (ctx) {
      final c = ctx.colors;
      Future<void> save(String url) async {
        if (url.isEmpty) throw const ApiError('server_invalid', 'Введите адрес сервера');
        await ServerUrlNotifier.check(url);
        final sameServer = url == ref.read(serverUrlProvider);
        if (!sameServer) {
          final signedIn = ref.read(authControllerProvider).valueOrNull != null;
          if (signedIn) {
            if (!ctx.mounted) return;
            final ok = await confirm(
              ctx,
              title: 'Сменить сервер?',
              text: 'Вы выйдете из аккаунта: на другом сервере свои пользователи и круги.',
              ok: 'Сменить и выйти',
            );
            if (!ok) return;
            await ref.read(authControllerProvider.notifier).logout();
          }
          // A session saved for the old server means nothing on the new one,
          // even if we could not reach the old server to log out properly.
          await ref.read(tokenStorageProvider).clear();
          await ref.read(serverUrlProvider.notifier).set(url);
        }
        // Start over against this server (also gets the app off the error screen).
        ref.invalidate(authControllerProvider);
        ref.invalidate(circlesProvider);
        if (ctx.mounted) Navigator.pop(ctx);
        showMessage(sameServer ? 'Сервер отвечает' : 'Сервер: ${ServerUrlNotifier.display(url)}');
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Адрес, где запущен сервер приложения «Харид». Обычно его даёт администратор.',
            style: TextStyle(color: c.muted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            keyboardType: TextInputType.url,
            autocorrect: false,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Адрес сервера',
              hintText: 'family.example.com или http://192.168.1.10',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Без http:// используется https://. Путь /api/v1 добавится сам.',
            style: TextStyle(color: c.muted, fontSize: 12.5),
          ),
          const SizedBox(height: 16),
          BusyButton(
            label: 'Проверить и сохранить',
            onPressed: () => save(ServerUrlNotifier.normalize(controller.text)),
          ),
          if (current != AppConfig.apiBaseUrl) ...[
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => save(AppConfig.apiBaseUrl).catchError(showError),
              child: Text('Вернуть по умолчанию (${ServerUrlNotifier.display(AppConfig.apiBaseUrl)})'),
            ),
          ],
        ],
      );
    },
  );
}

/// Small "Сервер: host · Изменить" row for the sign-in screens.
class ServerRow extends ConsumerWidget {
  const ServerRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final url = ref.watch(serverUrlProvider);
    return Center(
      child: TextButton.icon(
        onPressed: () => showServerSheet(context, ref),
        icon: Icon(Icons.dns_outlined, size: 18, color: c.muted),
        label: Text(
          'Сервер: ${Uri.tryParse(url)?.authority ?? url}',
          style: TextStyle(color: c.muted, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}
