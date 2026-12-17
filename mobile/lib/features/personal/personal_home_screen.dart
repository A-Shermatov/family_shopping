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
import 'income_sheet.dart';
import 'personal_data.dart';
import 'quick_buttons.dart';
import 'quick_expense_sheet.dart';

/// «Моё»: месяц, остаток, быстрые кнопки, последние расходы и приходы.
class PersonalHomeScreen extends ConsumerWidget {
  const PersonalHomeScreen({super.key});

  Future<void> _delete(BuildContext context, WidgetRef ref, Circle circle, Expense e) async {
    if (!await confirm(context, title: 'Удалить расход ${formatMoney(e.amount, compact: true)}?', ok: 'Удалить', danger: true)) return;
    try {
      await ref.read(expensesRepositoryProvider).delete(circle.id, e.id);
      ref.invalidate(recentExpensesProvider(circle.id));
      ref.invalidate(incomeBalanceProvider(circle.id));
      ref.invalidate(spendingProvider);
    } catch (err) {
      showError(err);
    }
  }

  Future<void> _deleteIncome(BuildContext context, WidgetRef ref, Circle circle, Income i) async {
    if (!await confirm(context, title: 'Удалить приход +${formatMoney(i.amount, compact: true)}?', ok: 'Удалить', danger: true)) return;
    try {
      await ref.read(personalRepositoryProvider).deleteIncome(circle.id, i.id);
      ref.invalidate(recentIncomesProvider(circle.id));
      ref.invalidate(incomeBalanceProvider(circle.id));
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
    final incomes = ref.watch(recentIncomesProvider(circle.id)).valueOrNull ?? const <Income>[];
    final balance = ref.watch(incomeBalanceProvider(circle.id)).valueOrNull;

    final total = parseMoney(spending?.total) ?? 0;
    final budget = parseMoney(circle.monthlyBudget);
    // Expenses and incomes together, newest first, grouped by day.
    final entries = <_Entry>[
      for (final e in recent.take(30)) (at: e.spentAt, expense: e, income: null),
      for (final i in incomes.take(30)) (at: i.receivedAt, expense: null, income: i),
    ]..sort((a, b) => b.at.compareTo(a.at));
    final groups = <DateTime, List<_Entry>>{};
    for (final x in entries) {
      groups.putIfAbsent(DateTime(x.at.year, x.at.month, x.at.day), () => []).add(x);
    }

    return Scaffold(
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 84),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            FloatingActionButton.extended(
              heroTag: 'personal-income',
              backgroundColor: c.card,
              foregroundColor: c.accInk,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              onPressed: () => showIncomeSheet(context, circle: circle),
              icon: const Icon(Icons.south_west_rounded),
              label: const Text('Приход', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
            ),
            const SizedBox(width: 10),
            FloatingActionButton.extended(
              heroTag: 'personal-expense',
              backgroundColor: c.acc,
              foregroundColor: c.accFg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              onPressed: () => showQuickExpense(context, circle: circle),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Расход', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
            ),
          ],
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(spendingProvider);
            ref.invalidate(quickButtonsProvider(circle.id));
            ref.invalidate(recentExpensesProvider(circle.id));
            ref.invalidate(recentIncomesProvider(circle.id));
            ref.invalidate(incomeBalanceProvider(circle.id));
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
                            _HeroChip('Моё в семье · ${formatMoney(spending.familyShare, compact: true)}'),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              _BalanceCard(circle: circle, balance: balance),
              const SizedBox(height: 14),
              QuickButtonsGrid(circle: circle),
              const SizedBox(height: 14),
              if (recentAsync.hasError && recent.isEmpty)
                ErrorView(error: recentAsync.error!, onRetry: () => ref.invalidate(recentExpensesProvider(circle.id)))
              else if (entries.isEmpty && !recentAsync.isLoading)
                const EmptyView(
                  icon: Icons.receipt_long_outlined,
                  title: 'Записей пока нет',
                  subtitle: 'Нажмите «Расход», «Приход» или быструю кнопку',
                )
              else
                for (final entry in groups.entries) ...[
                  SectionLabel(_daySummary(entry.key, entry.value, cur)),
                  CardBox(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        for (final i in entry.value.map((x) => x.income).nonNulls)
                          _IncomeTile(income: i, onLongPress: () => _deleteIncome(context, ref, circle, i)),
                        for (final e in entry.value.map((x) => x.expense).nonNulls)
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

typedef _Entry = ({DateTime at, Expense? expense, Income? income});

String _daySummary(DateTime day, List<_Entry> list, String cur) {
  final spent = list.fold<double>(0, (s, x) => s + (parseMoney(x.expense?.amount) ?? 0));
  final came = list.fold<double>(0, (s, x) => s + (parseMoney(x.income?.amount) ?? 0));
  return [
    _dayLabel(day),
    if (spent > 0 || came == 0) '${formatMoney(spent, compact: true)} $cur',
    if (came > 0) '+${formatMoney(came, compact: true)} $cur',
  ].join(' · ');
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

/// «Моё»: what is left and the month's in and out. Before the first income it invites to add one.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.circle, required this.balance});

  final Circle circle;
  final IncomeBalance? balance;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cur = currencyLabel(circle.currency);
    final b = balance;
    if (b == null) return const SizedBox.shrink();
    if (!b.hasIncome) {
      return CardBox(
        padding: EdgeInsets.zero,
        child: ListTile(
          onTap: () => showIncomeSheet(context, circle: circle),
          leading: Icon(Icons.savings_outlined, color: c.accInk),
          title: const Text('Сколько у меня осталось?', style: TextStyle(fontWeight: FontWeight.w800)),
          subtitle: Text('Запишите приход — зарплату, подарок, долг — и тут будет остаток', style: TextStyle(color: c.muted, fontSize: 12.5)),
          trailing: Icon(Icons.add_rounded, color: c.accInk),
        ),
      );
    }
    final left = parseMoney(b.balance) ?? 0;
    return CardBox(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Остаток', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 13)),
                const SizedBox(height: 2),
                Text.rich(TextSpan(children: [
                  TextSpan(
                    text: '${left < 0 ? '−' : ''}${formatMoney(left.abs(), compact: true)}',
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: left < 0 ? c.danger : c.text),
                  ),
                  TextSpan(text: ' $cur', style: TextStyle(color: c.muted, fontSize: 14, fontWeight: FontWeight.w800)),
                ])),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text('В этом месяце', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12)),
              const SizedBox(height: 2),
              Text('+${formatMoney(b.monthIncome, compact: true)}', style: TextStyle(color: c.accInk, fontWeight: FontWeight.w800)),
              Text('−${formatMoney(b.monthSpent, compact: true)}', style: const TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
        ],
      ),
    );
  }
}

class _IncomeTile extends StatelessWidget {
  const _IncomeTile({required this.income, required this.onLongPress});

  final Income income;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final i = income;
    final s = categoryColors(i.source?.icon, Theme.of(context).brightness);
    return ListTile(
      onLongPress: onLongPress,
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: s.bg, borderRadius: BorderRadius.circular(12)),
        child: Icon(categoryIcon(i.source?.icon ?? 'wallet'), color: s.fg, size: 20),
      ),
      title: Text(i.label, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(
        [if (i.source != null && i.label != i.source!.name) i.source!.name, DateFormat.Hm('ru').format(i.receivedAt)].join(' · '),
        style: TextStyle(color: c.muted, fontSize: 12.5),
      ),
      trailing: Text('+${formatMoney(i.amount, compact: true)}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: c.accInk)),
    );
  }
}
