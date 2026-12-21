import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/auth/auth_controller.dart';
import '../../features/circles/circles_data.dart';
import '../providers.dart';
import '../theme/app_theme.dart';
import 'theme_tokens.dart';
import 'ui_bundle.dart';
import 'ui_screen.dart';

/// Blocks that any screen can show: a banner, a line of text, a gap.
/// Screen-specific blocks (balance card, feed, …) live next to their screen.

/// Banners the person closed with ✕, by block id. Kept on the phone.
class DismissedBlocksNotifier extends Notifier<Set<String>> {
  static const _key = 'ui.dismissed';

  @override
  Set<String> build() => (ref.watch(sharedPrefsProvider).getStringList(_key) ?? const []).toSet();

  Future<void> dismiss(String id) async {
    final next = {...state, id};
    // A long-lived phone would collect ids forever: keep the last 50.
    final kept = next.toList().reversed.take(50).toList().reversed.toList();
    await ref.read(sharedPrefsProvider).setStringList(_key, kept);
    state = kept.toSet();
  }
}

final dismissedBlocksProvider = NotifierProvider<DismissedBlocksNotifier, Set<String>>(DismissedBlocksNotifier.new);

/// The person looking, for blocks meant only for some people.
UiViewer uiViewer(WidgetRef ref) {
  final circle = ref.watch(currentCircleProvider).valueOrNull;
  final me = ref.watch(authControllerProvider).valueOrNull;
  return UiViewer(role: circle?.role, circleKind: circle?.kind, signedUpAt: me?.createdAt);
}

/// The blocks of [screen] to show now: within their dates, meant for this person and not closed by them.
List<UiBlock> visibleBlocks(WidgetRef ref, UiScreen screen, {DateTime? now}) {
  final dismissed = ref.watch(dismissedBlocksProvider);
  final viewer = uiViewer(ref);
  final today = now ?? DateTime.now();
  return [
    for (final b in screen.blocks)
      if (b.visibleFor(viewer, today) && !(b.type == 'banner' && dismissed.contains(b.id))) b,
  ];
}

/// Runs what a banner or button asks for. Bottom sheets need the screen's own data, so the
/// screen opens them through [onSheet]; elsewhere they do nothing.
Future<void> runUiAction(BuildContext context, WidgetRef ref, UiAction action, {void Function(UiSheet sheet)? onSheet}) async {
  switch (action) {
    case UiSheet():
      onSheet?.call(action);
    case UiNavigate(route: '/settings'):
      context.push('/settings');
    case UiNavigate(:final route):
      context.go(route);
    case UiOpenUrl(:final uri):
      // Checked on the server too; a link outside the allowed domains is never opened.
      if (!ref.read(uiBundleProvider).allowsLink(uri)) return;
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) showMessage('Не удалось открыть ссылку');
  }
}

/// Banners and text the server places at the top of a screen («Список», «Отчёты»).
/// Shows nothing when there are none.
class UiSlot extends ConsumerWidget {
  const UiSlot(this.screenKey, {super.key, this.bottom = 12});

  final String screenKey;
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final screen = ref.watch(uiBundleProvider.select((b) => b.screens[screenKey]));
    if (screen == null) return const SizedBox.shrink();
    final blocks = visibleBlocks(ref, screen);
    if (blocks.isEmpty) return const SizedBox.shrink();
    void run(UiAction a) => runUiAction(context, ref, a);
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < blocks.length; i++) ...[
            if (i > 0) SizedBox(height: uiBlockGap(blocks[i].type)),
            switch (blocks[i].type) {
              'banner' => UiBannerBlock(block: blocks[i], onAction: run),
              'text' => UiTextBlock(block: blocks[i]),
              'spacer' => SizedBox(height: blocks[i].number('height', fallback: 12, max: 64).toDouble()),
              _ => const SizedBox.shrink(),
            },
          ],
        ],
      ),
    );
  }
}

({Color bg, Color fg}) _tone(AppColors c, String? tone) => switch (tone) {
      'warn' => (bg: c.warn, fg: c.warnInk),
      'carry' => (bg: c.carry, fg: c.carryInk),
      'danger' => (bg: c.dangerSoft, fg: c.danger),
      'neutral' => (bg: c.card, fg: c.text),
      _ => (bg: c.accSoft, fg: c.accInk),
    };

class UiBannerBlock extends ConsumerWidget {
  const UiBannerBlock({super.key, required this.block, required this.onAction});

  final UiBlock block;
  final void Function(UiAction action) onAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final title = block.text('title');
    if (title == null) return const SizedBox.shrink();
    final text = block.text('text');
    final button = block.text('button');
    final action = block.action;
    final icon = uiIcon(block.text('icon'));
    final gradient = UiGradient.fromJson(block.props['gradient']);
    final tone = gradient != null ? (bg: gradient.from, fg: gradient.foreground) : _tone(c, block.text('tone'));
    final dismissible = block.flag('dismissible', fallback: true);

    final content = Padding(
      padding: EdgeInsets.fromLTRB(14, 12, dismissible ? 4 : 14, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icon != null) ...[
            Padding(padding: const EdgeInsets.only(top: 1), child: Icon(icon, color: tone.fg, size: 22)),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: tone.fg, fontWeight: FontWeight.w800, fontSize: 15)),
                if (text != null) ...[
                  const SizedBox(height: 3),
                  Text(text, style: TextStyle(color: tone.fg, fontWeight: FontWeight.w600, fontSize: 13)),
                ],
                if (button != null && action != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: tone.fg,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => onAction(action),
                      child: Text(button),
                    ),
                  ),
              ],
            ),
          ),
          if (dismissible)
            IconButton(
              tooltip: 'Скрыть',
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, color: tone.fg, size: 20),
              onPressed: () => ref.read(dismissedBlocksProvider.notifier).dismiss(block.id),
            ),
        ],
      ),
    );

    final radius = BorderRadius.circular(context.shape.card);
    final tappable = action != null && button == null
        ? InkWell(borderRadius: radius, onTap: () => onAction(action), child: content)
        : content;
    if (gradient != null) {
      // Ink paints the gradient under the ripple, so a tap still shows.
      return Material(
        type: MaterialType.transparency,
        child: Ink(decoration: BoxDecoration(gradient: gradient.linear, borderRadius: radius), child: tappable),
      );
    }
    return Material(color: tone.bg, borderRadius: radius, child: tappable);
  }
}

class UiTextBlock extends StatelessWidget {
  const UiTextBlock({super.key, required this.block});

  final UiBlock block;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = block.text('text');
    if (text == null) return const SizedBox.shrink();
    final style = switch (block.text('style')) {
      'title' => const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
      'muted' => TextStyle(color: c.muted, fontSize: 13.5, fontWeight: FontWeight.w600),
      _ => const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    };
    return Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(text, style: style));
  }
}

/// Space above a block, so a server layout keeps the spacing of the built-in one.
double uiBlockGap(String type) => switch (type) {
      'month_spending' || 'circle_header' || 'banner' => 12,
      'balance_card' => 10,
      'spacer' => 0,
      _ => 14,
    };

/// The floating buttons a screen asks for.
class UiFabRow extends StatelessWidget {
  const UiFabRow({super.key, required this.buttons, required this.onAction, this.heroPrefix = 'ui-fab'});

  final List<UiFab> buttons;
  final void Function(UiAction action) onAction;
  final String heroPrefix;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < buttons.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          FloatingActionButton.extended(
            heroTag: '$heroPrefix-$i',
            backgroundColor: buttons[i].primary ? c.acc : c.card,
            foregroundColor: buttons[i].primary ? c.accFg : c.accInk,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            onPressed: () => onAction(buttons[i].action),
            icon: Icon(uiIcon(buttons[i].icon) ?? Icons.add_rounded),
            label: Text(buttons[i].label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
          ),
        ],
      ],
    );
  }
}
