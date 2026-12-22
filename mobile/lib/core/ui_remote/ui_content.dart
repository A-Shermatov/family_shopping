import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/circles/circles_data.dart';
import '../providers.dart';
import '../theme/app_theme.dart';
import 'ui_blocks.dart';
import 'ui_bundle.dart';
import 'ui_screen.dart';
import '../../features/lock/app_lock.dart';

/// What the admin panel says beyond the look: a notice about works, «please update»
/// and a one-time announcement (admin panel → «Дизайн» → «Тексты и прочее»).

/// This app's build number (versionCode on Android). Null when the platform can't tell.
final appBuildProvider = FutureProvider<int?>((ref) async {
  try {
    return int.tryParse((await PackageInfo.fromPlatform()).buildNumber);
  } catch (_) {
    return null;
  }
});

/// The time, once a minute: a notice with an end time disappears by itself.
final minuteClockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(minutes: 1), (_) => DateTime.now());
});

({Color bg, Color fg}) _noticeColors(AppColors c, String tone) => switch (tone) {
      'danger' => (bg: c.dangerSoft, fg: c.danger),
      'accent' => (bg: c.accSoft, fg: c.accInk),
      'neutral' => (bg: c.card, fg: c.text),
      _ => (bg: c.warn, fg: c.warnInk),
    };

/// The notice above the bottom menu; nothing when there is none, it is out of its time or closed.
class UiNoticeBar extends ConsumerWidget {
  const UiNoticeBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notice = ref.watch(uiBundleProvider.select((b) => b.notice));
    if (notice == null) return const SizedBox.shrink();
    final now = ref.watch(minuteClockProvider).valueOrNull ?? DateTime.now();
    if (!notice.activeAt(now.toUtc())) return const SizedBox.shrink();
    if (ref.watch(dismissedBlocksProvider).contains(notice.id)) return const SizedBox.shrink();
    final colors = _noticeColors(context.colors, notice.tone);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: EdgeInsets.fromLTRB(14, 8, notice.dismissible ? 4 : 14, 8),
      decoration: BoxDecoration(color: colors.bg, borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
      child: Row(
        children: [
          Icon(Icons.campaign_outlined, size: 18, color: colors.fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(notice.text, style: TextStyle(color: colors.fg, fontWeight: FontWeight.w700, fontSize: 13)),
          ),
          if (notice.dismissible)
            IconButton(
              tooltip: 'Скрыть',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, size: 18, color: colors.fg),
              onPressed: () => ref.read(dismissedBlocksProvider.notifier).dismiss(notice.id),
            ),
        ],
      ),
    );
  }
}

Future<void> _openUpdate(UiAppUpdate update) async {
  if (!await AppLockGuard.run(() => launchUrl(update.url, mode: LaunchMode.externalApplication))) {
    showMessage('Не удалось открыть ссылку');
  }
}

/// In front of the whole app when this build is older than the admin panel's minimum.
class UiUpdateGate extends ConsumerWidget {
  const UiUpdateGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(uiBundleProvider.select((b) => b.appUpdate));
    final build = ref.watch(appBuildProvider).valueOrNull;
    if (update == null || build == null || !update.requiredFor(build)) return child;
    return UpdateRequiredScreen(update: update);
  }
}

class UpdateRequiredScreen extends StatelessWidget {
  const UpdateRequiredScreen({super.key, required this.update});

  final UiAppUpdate update;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.system_update_rounded, size: 64, color: c.acc),
              const SizedBox(height: 20),
              const Text(
                'Обновите приложение',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text(
                update.text ?? 'Эта версия больше не поддерживается. Установите новую, чтобы продолжить.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 15),
              ),
              const SizedBox(height: 28),
              FilledButton.icon(
                onPressed: () => _openUpdate(update),
                icon: const Icon(Icons.download_rounded),
                label: const Text('Обновить'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows, once each, the admin panel's announcement and a suggestion to update.
/// Sits inside the tabs, so the announcement's button can open them.
class UiPrompts extends ConsumerStatefulWidget {
  const UiPrompts({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<UiPrompts> createState() => _UiPromptsState();
}

class _UiPromptsState extends ConsumerState<UiPrompts> {
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  Future<void> _check() async {
    if (!mounted || _showing) return;
    final bundle = ref.read(uiBundleProvider);
    final dismissed = ref.read(dismissedBlocksProvider);

    final announcement = bundle.announcement;
    if (announcement != null && !dismissed.contains('announce:${announcement.id}') && _meantForMe(announcement)) {
      _showing = true;
      await ref.read(dismissedBlocksProvider.notifier).dismiss('announce:${announcement.id}');
      if (mounted) await _announce(announcement);
      _showing = false;
      return _check(); // an update suggestion may wait behind it
    }

    final update = bundle.appUpdate;
    final build = ref.read(appBuildProvider).valueOrNull;
    final key = 'update:${update?.recommendedBuild}';
    if (update != null && build != null && update.suggestedFor(build) && !dismissed.contains(key)) {
      _showing = true;
      await ref.read(dismissedBlocksProvider.notifier).dismiss(key);
      if (mounted) await _suggestUpdate(update);
      _showing = false;
    }
  }

  bool _meantForMe(UiBlock block) {
    final circle = ref.read(currentCircleProvider).valueOrNull;
    final me = ref.read(authControllerProvider).valueOrNull;
    // Conditions on the circle wait until it is known.
    if ((block.roles != null || block.circleKinds != null) && circle == null) return false;
    final viewer = UiViewer(role: circle?.role, circleKind: circle?.kind, signedUpAt: me?.createdAt);
    return block.visibleFor(viewer, DateTime.now());
  }

  Future<void> _announce(UiBlock block) {
    final c = context.colors;
    final text = block.text('text');
    final button = block.text('button');
    final action = block.action;
    final image = uiImageKey(block.props['image']);
    final stats = ref.read(uiStatsProvider.notifier)..view('announcement', block.id);
    return showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(block.text('title') ?? ''),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (image != null) ...[
                UiImage(image, height: 160, borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
                const SizedBox(height: 12),
              ],
              if (text != null) Text(text, style: TextStyle(color: c.text)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(action != null && button != null ? 'Закрыть' : 'Понятно')),
          if (action != null && button != null)
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                stats.tap('announcement', block.id);
                runUiAction(context, ref, action);
              },
              child: Text(button),
            ),
        ],
      ),
    );
  }

  Future<void> _suggestUpdate(UiAppUpdate update) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Есть новая версия'),
          content: Text(update.text ?? 'Установите новую версию приложения: в ней исправления и новое.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Позже')),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _openUpdate(update);
              },
              child: const Text('Обновить'),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    // A new announcement or update arriving while the app is open (published on the fly).
    ref.listen(uiBundleProvider.select((b) => (b.announcement?.id, b.appUpdate?.recommendedBuild)), (_, __) => _check());
    ref.listen(appBuildProvider, (_, __) => _check());
    ref.listen(currentCircleProvider, (_, __) => _check());
    return widget.child;
  }
}
