import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../circles/circle_switcher.dart';
import '../circles/circles_data.dart';
import '../family/circle_settings_sheet.dart';
import '../items/items_data.dart';
import 'category_sheets.dart';
import 'personal_data.dart';
import 'quick_buttons.dart';

/// «Ещё» в «Моё»: категории с лимитами, быстрые кнопки, бюджет, настройки.
class PersonalMoreScreen extends ConsumerWidget {
  const PersonalMoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final b = Theme.of(context).brightness;
    final circle = ref.watch(circleProvider);
    final cur = currencyLabel(circle.currency);
    final categories = ref.watch(categoriesProvider(circle.id)).valueOrNull ?? const <Category>[];
    final buttons = ref.watch(quickButtonsProvider(circle.id)).valueOrNull ?? const <QuickButton>[];

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text('Ещё', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
          ),
          SectionLabel(
            'Категории',
            trailing: TextButton.icon(
              onPressed: () => showCategorySheet(context, circle),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Новая'),
            ),
          ),
          CardBox(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                for (final cat in categories)
                  Builder(builder: (context) {
                    final s = categoryStyle(cat.icon, cat.color, b);
                    return ListTile(
                      onTap: () => showCategorySheet(context, circle, category: cat),
                      leading: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(color: s.bg, borderRadius: BorderRadius.circular(12)),
                        child: Icon(categoryIcon(cat.icon), color: s.fg, size: 20),
                      ),
                      title: Text(cat.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(
                        cat.monthlyLimit == null ? 'без лимита' : 'лимит ${formatMoney(cat.monthlyLimit, compact: true)} $cur в месяц',
                        style: TextStyle(color: c.muted, fontSize: 12.5),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                    );
                  }),
              ],
            ),
          ),
          SectionLabel(
            'Быстрые кнопки',
            trailing: buttons.length < 12
                ? TextButton.icon(
                    onPressed: () => showAddQuickButton(context, circle),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Новая'),
                  )
                : null,
          ),
          CardBox(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: buttons.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('Пока нет. Например: «Обед · 25», «Проездной · 3».', style: TextStyle(color: c.muted)),
                  )
                : Column(
                    children: [
                      for (final q in buttons)
                        ListTile(
                          title: Text(q.title, style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text('${formatMoney(q.amount, compact: true)} $cur', style: TextStyle(color: c.muted)),
                          trailing: IconButton(
                            tooltip: 'Убрать',
                            icon: Icon(Icons.delete_outline_rounded, color: c.muted),
                            onPressed: () async {
                              try {
                                await ref.read(personalRepositoryProvider).deleteQuickButton(circle.id, q.id);
                                ref.invalidate(quickButtonsProvider(circle.id));
                              } catch (e) {
                                showError(e);
                              }
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          const SectionLabel('Пространство'),
          CardBox(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: Icon(Icons.savings_outlined, color: c.accInk),
                  title: const Text('Бюджет на месяц', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(
                    circle.monthlyBudget == null ? 'не задан' : '${formatMoney(circle.monthlyBudget, compact: true)} $cur',
                    style: TextStyle(color: c.muted, fontSize: 12.5),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showCircleSettings(context, circle),
                ),
                ListTile(
                  leading: Icon(Icons.swap_horiz_rounded, color: c.accInk),
                  title: const Text('Перейти в семейный круг', style: TextStyle(fontWeight: FontWeight.w700)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showCircleSwitcher(context),
                ),
                ListTile(
                  leading: Icon(Icons.settings_outlined, color: c.accInk),
                  title: const Text('Профиль и настройки', style: TextStyle(fontWeight: FontWeight.w700)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push('/settings'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
