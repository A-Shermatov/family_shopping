import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/offline.dart';
import '../../core/theme/app_theme.dart';
import '../circles/circles_data.dart';
import '../items/items_data.dart';

/// Tabs with the floating bottom bar from the mockup.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final circle = ref.watch(currentCircleProvider).valueOrNull;
    final myCount = circle == null || circle.isPersonal ? 0 : (ref.watch(myItemsProvider(circle.id)).valueOrNull?.length ?? 0);
    final online = ref.watch(onlineProvider);
    final pending = ref.watch(pendingItemsProvider).fold<int>(0, (n, p) => n + p.items.length);
    final personal = circle?.isPersonal ?? false;
    // (branch, icon, label): «Моё» has no shopping lists.
    final tabs = personal
        ? const [
            (0, Icons.home_outlined, 'Обзор'),
            (2, Icons.bar_chart_rounded, 'Отчёты'),
            (3, Icons.more_horiz_rounded, 'Ещё'),
          ]
        : const [
            (0, Icons.format_list_bulleted_rounded, 'Список'),
            (1, Icons.shopping_bag_outlined, 'Мой список'),
            (2, Icons.bar_chart_rounded, 'Отчёты'),
            (3, Icons.group_outlined, 'Круг'),
          ];
    if (personal && shell.currentIndex == 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) => shell.goBranch(0));
    }
    return Scaffold(
      body: shell,
      extendBody: true,
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!online || pending > 0)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: c.warn, borderRadius: BorderRadius.circular(99)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud_off_rounded, size: 16, color: c.warnInk),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        online
                            ? 'Отправляем сохранённое: $pending'
                            : pending > 0
                                ? 'Нет связи · ждут отправки: $pending'
                                : 'Нет связи · показаны сохранённые данные',
                        style: TextStyle(color: c.warnInk, fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
            Container(
          height: 70,
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: c.card,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [BoxShadow(color: c.shadow, blurRadius: 32, offset: const Offset(0, 12))],
          ),
          child: Row(
            children: [
              for (final (branch, icon, label) in tabs)
                Expanded(
                  child: _Tab(
                    icon: icon,
                    label: label,
                    selected: shell.currentIndex == branch,
                    badge: branch == 1 && myCount > 0 ? '$myCount' : null,
                    onTap: () => shell.goBranch(branch, initialLocation: branch == shell.currentIndex),
                  ),
                ),
            ],
          ),
        ),
          ],
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({required this.icon, required this.label, required this.selected, required this.onTap, this.badge});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = selected ? c.accInk : c.muted;
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: Material(
        color: selected ? c.accSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: fg, size: 22),
                  const SizedBox(height: 3),
                  Text(label, maxLines: 1, style: TextStyle(color: fg, fontSize: 11.5, fontWeight: FontWeight.w800)),
                ],
              ),
              if (badge != null)
                Positioned(
                  top: 4,
                  right: 16,
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 18),
                    height: 18,
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: c.warnDot, borderRadius: BorderRadius.circular(9)),
                    child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
