import 'package:flutter/foundation.dart' show mergeSort;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/paging/paged.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui_remote/ui_blocks.dart';
import '../../core/ui_remote/ui_bundle.dart';
import '../../core/ui_remote/ui_screen.dart';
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

  /// Runs a button or banner action the server set (only whitelisted routes, sheets and links).
  void _run(BuildContext context, WidgetRef ref, Circle circle, UiAction action) {
    runUiAction(context, ref, action, onSheet: (sheet) {
      switch (sheet.name) {
        case 'income':
          showIncomeSheet(context, circle: circle);
        case 'quick_expense':
          showQuickExpense(context, circle: circle);
      }
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final circle = ref.watch(circleProvider);
    // The layout comes from the server (admin panel → «Дизайн»), or is the built-in one.
    final screen = uiScreen(ref, 'personal_home', UiScreen.personalHome);
    final blocks = visibleBlocks(ref, screen);
    void run(UiAction a) => _run(context, ref, circle, a);

    return Scaffold(
      floatingActionButton: screen.fab.isEmpty
          ? null
          : Padding(
              padding: EdgeInsets.only(bottom: fabLift(context)),
              child: UiFabRow(buttons: screen.fab, onAction: run, heroPrefix: 'personal'),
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
            await ref.read(spendingProvider(null).future);
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomClearance(context) + 80),
            children: [
              for (var i = 0; i < blocks.length; i++) ...[
                if (i > 0) SizedBox(height: uiBlockGap(blocks[i].type)),
                ..._block(context, ref, circle, blocks[i], run),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _block(BuildContext context, WidgetRef ref, Circle circle, UiBlock block, void Function(UiAction) run) {
    switch (block.type) {
      case 'circle_header':
        return [_header(context)];
      case 'month_spending':
        return [
          _hero(
            context,
            ref,
            circle,
            showBudget: block.flag('show_budget', fallback: true),
            showChips: block.flag('show_chips', fallback: true),
          ),
        ];
      case 'balance_card':
        return [_BalanceCard(circle: circle, balance: ref.watch(incomeBalanceProvider(circle.id)).valueOrNull)];
      case 'quick_buttons':
        return [QuickButtonsGrid(circle: circle)];
      case 'feed':
        return _feed(context, ref, circle);
      case 'banner':
        return [UiBannerBlock(block: block, onAction: run)];
      case 'text':
        return [UiTextBlock(block: block)];
      case 'spacer':
        return [SizedBox(height: block.number('height', fallback: 12, max: 64).toDouble())];
    }
    return const [];
  }

  Widget _header(BuildContext context) {
    final c = context.colors;
    return Row(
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
    );
  }

  Widget _hero(BuildContext context, WidgetRef ref, Circle circle, {required bool showBudget, required bool showChips}) {
    final c = context.colors;
    final cur = currencyLabel(circle.currency);
    final spending = ref.watch(spendingProvider(null)).valueOrNull;
    final total = parseMoney(spending?.total) ?? 0;
    final budget = parseMoney(circle.monthlyBudget);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: c.heroBox(context.shape.cardLike(24)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Потрачено в этом месяце', style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 6),
          Text.rich(TextSpan(children: [
            TextSpan(text: formatMoney(total, compact: true), style: TextStyle(color: c.heroFg, fontSize: 34, fontWeight: FontWeight.w800)),
            TextSpan(text: ' $cur', style: TextStyle(color: c.heroMuted, fontSize: 16, fontWeight: FontWeight.w800)),
          ])),
          if (showBudget && budget != null && budget > 0) ...[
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
          if (showChips && spending != null) ...[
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
    );
  }

  /// «Расходы» and «Приходы» as two tabs, each newest operation first, grouped by day,
  /// loading the next page as the end comes into view.
  List<Widget> _feed(BuildContext context, WidgetRef ref, Circle circle) {
    final incomes = ref.watch(personalFeedIncomesProvider);
    return [
      SegmentSwitch(
        labels: const ['Расходы', 'Приходы'],
        selected: incomes ? 1 : 0,
        onSelect: (i) => ref.read(personalFeedIncomesProvider.notifier).state = i == 1,
      ),
      const SizedBox(height: 4),
      if (incomes)
        ..._pagedDays<Income>(
          context,
          ref,
          page: ref.watch(recentIncomesProvider(circle.id)),
          notifier: () => ref.read(recentIncomesProvider(circle.id).notifier),
          at: (i) => i.receivedAt,
          amount: (i) => i.amount,
          sign: '+',
          cur: currencyLabel(circle.currency),
          empty: EmptyView(
            icon: Icons.savings_outlined,
            title: uiText(ref, 'personal_home.empty_incomes_title', 'Приходов пока нет'),
            subtitle: uiText(ref, 'personal_home.empty_incomes_text', 'Нажмите «Приход», чтобы записать зарплату или подарок'),
          ),
          tile: (i) => _IncomeTile(income: i, onLongPress: () => _deleteIncome(context, ref, circle, i)),
        )
      else
        ..._pagedDays<Expense>(
          context,
          ref,
          page: ref.watch(recentExpensesProvider(circle.id)),
          notifier: () => ref.read(recentExpensesProvider(circle.id).notifier),
          at: (e) => e.spentAt,
          amount: (e) => e.amount,
          sign: '',
          cur: currencyLabel(circle.currency),
          empty: EmptyView(
            icon: Icons.receipt_long_outlined,
            title: uiText(ref, 'personal_home.empty_title', 'Записей пока нет'),
            subtitle: uiText(ref, 'personal_home.empty_text', 'Нажмите «Расход», «Приход» или быструю кнопку'),
          ),
          tile: (e) => _ExpenseTile(expense: e, onLongPress: () => _delete(context, ref, circle, e)),
        ),
    ];
  }

  List<Widget> _pagedDays<T>(
    BuildContext context,
    WidgetRef ref, {
    required PagedState<T> page,
    required PagedNotifier<T, int> Function() notifier,
    required DateTime Function(T) at,
    required String? Function(T) amount,
    required String sign,
    required String cur,
    required Widget empty,
    required Widget Function(T) tile,
  }) {
    if (!page.loaded) {
      return [
        page.error != null
            ? ErrorView(error: page.error!, onRetry: () => notifier().loadMore())
            : const Padding(padding: EdgeInsets.all(24), child: LoadingView()),
      ];
    }
    if (page.items.isEmpty) return [empty];
    return [
      for (final day in groupByDay(page.items, at).entries) ...[
        SectionLabel(_daySummary(day.key, [for (final x in day.value) amount(x)], sign, cur)),
        CardBox(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [for (final x in day.value) tile(x)]),
        ),
      ],
      LoadMoreFooter(hasMore: page.hasMore, loading: page.loading, error: page.error, onLoadMore: () => notifier().loadMore()),
    ];
  }
}

/// Days newest first, and within a day the latest operation first (ties keep the server's order).
Map<DateTime, List<T>> groupByDay<T>(List<T> items, DateTime Function(T) at) {
  final sorted = [...items];
  mergeSort(sorted, compare: (a, b) => at(b).compareTo(at(a)));
  final groups = <DateTime, List<T>>{};
  for (final x in sorted) {
    final t = at(x);
    groups.putIfAbsent(DateTime(t.year, t.month, t.day), () => []).add(x);
  }
  return groups;
}

class _ExpenseTile extends StatelessWidget {
  const _ExpenseTile({required this.expense, required this.onLongPress});

  final Expense expense;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final e = expense;
    final cat = e.category;
    final s = categoryStyle(cat?.icon, cat?.color, Theme.of(context).brightness);
    return ListTile(
      onLongPress: onLongPress,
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
  }
}

String _monthName(DateTime d) {
  final m = DateFormat('LLLL', 'ru').format(d);
  return m.isEmpty ? m : m[0].toUpperCase() + m.substring(1);
}

String _daySummary(DateTime day, List<String?> amounts, String sign, String cur) {
  final total = amounts.fold<double>(0, (s, a) => s + (parseMoney(a) ?? 0));
  return '${_dayLabel(day)} · $sign${formatMoney(total, compact: true)} $cur';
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
          subtitle:
              Text('Запишите приход — зарплату, подарок, долг — и тут будет остаток', style: TextStyle(color: c.muted, fontSize: 12.5)),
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
      trailing:
          Text('+${formatMoney(i.amount, compact: true)}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: c.accInk)),
    );
  }
}
