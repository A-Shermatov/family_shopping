import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../circles/circle_switcher.dart';
import '../circles/circles_data.dart';
import '../expenses/expenses_data.dart';
import 'personal_data.dart';
import 'quick_buttons.dart';
import 'quick_expense_sheet.dart';

/// «Моё»: месяц, быстрые кнопки и последние расходы.
class PersonalHomeScreen extends ConsumerWidget {
  const PersonalHomeScreen({super.key});

  Future<void> _delete(BuildContext context, WidgetRef ref, Circle circle, Expense e) async {
    if (!await confirm(context, title: 'Удалить расход ${formatMoney(e.amount, compact: true)}?', ok: 'Удалить', danger: true)) return;
    try {
      await ref.read(expensesRepositoryProvider).delete(circle.id, e.id);
      ref.invalidate(recentExpensesProvider(circle.id));
      ref.invalidate(spendingProvider);
    } catch (err) {
      showError(err);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final b = Theme.of(context).brightness;
    final circle = ref.watch(circleProvider);
    final cur = currencyLabel(circle.currency);
    final spending = ref.watch(spendingProvider(null)).valueOrNull;
    final recentAsync = ref.watch(recentExpensesProvider(circle.id));
    final recent = recentAsync.valueOrNull ?? const <Expense>[];

    final total = parseMoney(spending?.total) ?? 0;
    final budget = parseMoney(circle.monthlyBudget);
    final groups = <DateTime, List<Expense>>{};
    for (final e in recent.take(30)) {
      final d = DateTime(e.spentAt.year, e.spentAt.month, e.spentAt.day);
      groups.putIfAbsent(d, () => []).add(e);
    }

    return Scaffold(
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 84),
        child: FloatingActionButton.extended(
          backgroundColor: c.acc,
          foregroundColor: c.accFg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          onPressed: () => showQuickExpense(context, circle: circle),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Расход', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(spendingProvider);
            ref.invalidate(quickButtonsProvider(circle.id));
            ref.invalidate(recentExpensesProvider(circle.id));
            await ref.read(recentExpensesProvider(circle.id).future);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 170),
            children: [
              Row(
                children: [
                  Material(
                    color: c.card,
                    shape: const StadiumBorder(),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => showCircleSwitcher(context),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: c.accSoft,
                              child: Icon(Icons.account_balance_wallet_outlined, size: 17, color: c.accInk),
                            ),
                            const SizedBox(width: 8),
                            const Text('Моё', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                            const SizedBox(width: 4),
                            const Icon(Icons.expand_more_rounded, size: 20),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(_monthName(DateTime.now()), style: TextStyle(color: c.muted, fontWeight: FontWeight.w800)),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
                decoration: BoxDecoration(color: c.hero, borderRadius: BorderRadius.circular(24)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Потрачено в этом месяце', style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(height: 6),
                    Text.rich(TextSpan(children: [
                      TextSpan(text: formatMoney(total, compact: true), style: TextStyle(color: c.heroFg, fontSize: 34, fontWeight: FontWeight.w800)),
                      TextSpan(text: ' $cur', style: TextStyle(color: c.heroMuted, fontSize: 16, fontWeight: FontWeight.w800)),
                    ])),
                    if (budget != null && budget > 0) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: (total / budget).clamp(0, 1).toDouble(),
                          minHeight: 9,
                          backgroundColor: c.heroChip,
                          color: total > budget ? c.warnDot : c.heroFg,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        total > budget
                            ? 'Перерасход ${formatMoney(total - budget, compact: true)} $cur из ${formatMoney(budget, compact: true)}'
                            : 'Осталось ${formatMoney(budget - total, compact: true)} $cur из ${formatMoney(budget, compact: true)}',
                        style: TextStyle(color: c.heroFg, fontWeight: FontWeight.w700, fontSize: 12.5),
                      ),
                    ],
                    if (spending != null) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          _HeroChip('Личное · ${formatMoney(spending.own, compact: true)}'),
                          if ((parseMoney(spending.familyShare) ?? 0) > 0)
                            _HeroChip('Моя доля в семье · ${formatMoney(spending.familyShare, compact: true)}'),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              QuickButtonsGrid(circle: circle),
              const SizedBox(height: 14),
              if (recentAsync.hasError && recent.isEmpty)
                ErrorView(error: recentAsync.error!, onRetry: () => ref.invalidate(recentExpensesProvider(circle.id)))
              else if (recent.isEmpty && !recentAsync.isLoading)
                const EmptyView(
                  icon: Icons.receipt_long_outlined,
                  title: 'Расходов пока нет',
                  subtitle: 'Нажмите «Расход» или быструю кнопку',
                )
              else
                for (final entry in groups.entries) ...[
                  SectionLabel('${_dayLabel(entry.key)} · ${formatMoney(entry.value.fold<double>(0, (s, e) => s + (parseMoney(e.amount) ?? 0)), compact: true)} $cur'),
                  CardBox(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (final e in entry.value)
                          Builder(builder: (context) {
                            final cat = e.category;
                            final s = categoryStyle(cat?.icon, cat?.color, b);
                            return ListTile(
                              onLongPress: () => _delete(context, ref, circle, e),
                              leading: Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(color: s.bg, borderRadius: BorderRadius.circular(12)),
                                child: Icon(categoryIcon(cat?.icon), color: s.fg, size: 20),
                              ),
                              title: Text(e.title ?? cat?.name ?? 'Расход', style: const TextStyle(fontWeight: FontWeight.w800)),
                              subtitle: Text(
                                [if (cat != null && e.title != cat.name) cat.name, DateFormat.Hm('ru').format(e.spentAt)].join(' · '),
                                style: TextStyle(color: c.muted, fontSize: 12.5),
                              ),
                              trailing: Text('−${formatMoney(e.amount, compact: true)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                            );
                          }),
                      ],
                    ),
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

String _monthName(DateTime d) {
  final m = DateFormat('LLLL', 'ru').format(d);
  return m.isEmpty ? m : m[0].toUpperCase() + m.substring(1);
}

String _dayLabel(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  if (d == today) return 'Сегодня';
  if (d == today.subtract(const Duration(days: 1))) return 'Вчера';
  return DateFormat('d MMMM, EEEE', 'ru').format(d);
}

class _HeroChip extends StatelessWidget {
  const _HeroChip(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: c.heroChip, borderRadius: BorderRadius.circular(99)),
      child: Text(text, style: TextStyle(color: c.heroFg, fontWeight: FontWeight.w700, fontSize: 12)),
    );
  }
}
