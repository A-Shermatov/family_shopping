import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui_remote/ui_blocks.dart';
import '../../core/ui_remote/ui_bundle.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../circles/circles_data.dart';
import '../family/circle_settings_sheet.dart';
import '../family/family_data.dart';
import '../items/items_data.dart';
import '../lock/app_lock.dart';
import '../personal/my_report_screen.dart';
import '../../core/paging/paged.dart';
import 'expenses_data.dart';
import 'purchases_view.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  ReportRange _range = ReportRange.of(ReportPeriod.month);

  /// The list under the summary: receipts or every bought item («Что купили»).
  bool _items = false;

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
      initialDateRange: DateTimeRange(start: _range.from, end: _range.to.subtract(const Duration(days: 1))),
    );
    if (picked == null) return;
    setState(() => _range = ReportRange(
          ReportPeriod.custom,
          picked.start,
          DateTime(picked.end.year, picked.end.month, picked.end.day + 1),
        ));
  }

  Future<void> _export(Circle circle) async {
    try {
      final csv = await ref.read(expensesRepositoryProvider).exportCsv(circle.id, _range.from, _range.to);
      await AppLockGuard.run(
        () => Share.shareXFiles(
          [XFile.fromData(utf8.encode(csv), mimeType: 'text/csv', name: 'расходы_${circle.name}.csv')],
          subject: 'Расходы: ${circle.name}',
        ),
      );
    } catch (e) {
      showError(e);
    }
  }

  String get _rangeLabel => switch (_range.period) {
        ReportPeriod.day => 'Сегодня',
        ReportPeriod.week => 'Последние 7 дней',
        ReportPeriod.month => formatMonth(_range.from),
        ReportPeriod.custom => '${formatDate(_range.from)} — ${formatDate(_range.to.subtract(const Duration(days: 1)))}',
      };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final cur = currencyLabel(circle.currency);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(budgetProvider(circle.id));
            ref.invalidate(reportSummaryProvider((circle.id, _range)));
            ref.invalidate(purchasesProvider);
            ref.invalidate(purchasesPagedProvider);
            await ref.read(expensesListProvider((circle.id, _range)).notifier).reload();
          },
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 14, 16, bottomClearance(context) + 32),
            children: [
              Row(
                children: [
                  const Expanded(child: Text('Отчёты', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.4))),
                  if (circle.canViewReports)
                    TextButton.icon(
                      onPressed: () => _export(circle),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('CSV'),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              const UiSlot('reports_top'), // banners from the admin panel, if any
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: c.sunk, borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
                child: Row(
                  children: [
                    for (final (p, label) in [(ReportPeriod.day, 'День'), (ReportPeriod.week, 'Неделя'), (ReportPeriod.month, 'Месяц')])
                      Expanded(
                        child: _Seg(label: label, selected: _range.period == p, onTap: () => setState(() => _range = ReportRange.of(p))),
                      ),
                    IconButton(
                      tooltip: 'Выбрать даты',
                      onPressed: _pickRange,
                      icon: Icon(Icons.date_range_rounded, color: _range.period == ReportPeriod.custom ? c.accInk : c.text),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: CardBox(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: Icon(Icons.account_balance_wallet_outlined, color: context.colors.accInk),
                    title: const Text('Мои расходы', style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: const Text('Личное + моя доля во всех кругах'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => pushOverMenu<void>(context, (_) => const MyReportScreen(pushed: true)),
                  ),
                ),
              ),
              if (circle.canViewReports) _BudgetCard(circle: circle),
              if (circle.canViewReports)
                _Summary(circle: circle, range: _range, label: _rangeLabel, cur: cur)
              else
                CardBox(
                  color: c.sunk,
                  child: Text(
                    'Общая статистика круга доступна владельцу и тем, кому он её открыл. Ниже — ваши расходы.',
                    style: TextStyle(color: c.muted),
                  ),
                ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: c.sunk, borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
                child: Row(
                  children: [
                    Expanded(child: _Seg(label: 'Чеки', selected: !_items, onTap: () => setState(() => _items = false))),
                    Expanded(child: _Seg(label: 'Что купили', selected: _items, onTap: () => setState(() => _items = true))),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (_items) PurchasesList(key: ValueKey(_range), circle: circle, range: _range) else _ExpensesList(circle: circle, range: _range),
            ],
          ),
        ),
      ),
    );
  }
}

class _Summary extends ConsumerWidget {
  const _Summary({required this.circle, required this.range, required this.label, required this.cur});

  final Circle circle;
  int get circleId => circle.id;
  final ReportRange range;
  final String label;
  final String cur;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final async = ref.watch(reportSummaryProvider((circleId, range)));
    return async.when(
      loading: () => const SizedBox(height: 160, child: LoadingView()),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(reportSummaryProvider((circleId, range)))),
      data: (r) {
        final total = parseMoney(r.total) ?? 0;
        final goods = parseMoney(r.product) ?? 0;
        final services = parseMoney(r.service) ?? 0;
        final maxCat = r.byCategory.fold<double>(1, (m, x) => (parseMoney(x.total) ?? 0) > m ? parseMoney(x.total)! : m);
        const palette = [Color(0xFF4C7BE0), Color(0xFF2BA3A3), Color(0xFF8E5BE0), Color(0xFFE06A45), Color(0xFFE0A030), Color(0xFF3BA55C)];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: c.heroBox(context.shape.cardLike(24)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(label, style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w700))),
                      Text('${r.count} расх.', style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('${formatMoney(total)} $cur', style: TextStyle(color: c.heroFg, fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -.5)),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: SizedBox(
                      height: 10,
                      child: Row(
                        children: [
                          if (goods > 0) Expanded(flex: (goods * 100).round(), child: Container(color: c.heroFg)),
                          if (services > 0) Expanded(flex: (services * 100).round(), child: Container(color: const Color(0xFFF5B862))),
                          if (goods + services < total)
                            Expanded(flex: ((total - goods - services) * 100).round(), child: Container(color: c.heroChip)),
                          if (total == 0) Expanded(child: Container(color: c.heroChip)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _Legend(color: c.heroFg, text: 'Товары · ${_pct(goods, total)}', fg: c.heroFg),
                      const Spacer(),
                      _Legend(color: const Color(0xFFF5B862), text: 'Услуги · ${_pct(services, total)}', fg: c.heroFg),
                    ],
                  ),
                ],
              ),
            ),
            if (r.byCategory.isNotEmpty) ...[
              const SizedBox(height: 10),
              CardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('По категориям', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text('Нажмите на категорию, чтобы увидеть, что купили', style: TextStyle(color: c.muted, fontSize: 12)),
                    const SizedBox(height: 8),
                    for (final (i, x) in r.byCategory.indexed)
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => pushOverMenu<void>(
                          context,
                          (_) => PurchasesScreen(
                            title: x.label,
                            subtitle: '$label · ${formatMoney(x.total, compact: true)} $cur',
                            circle: circle,
                            range: range,
                            base: x.id == null ? const PurchaseFilter(uncategorized: true) : PurchaseFilter(categoryId: x.id),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2, bottom: 9),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Container(
                                      width: 9,
                                      height: 9,
                                      decoration: BoxDecoration(color: palette[i % palette.length], borderRadius: BorderRadius.circular(3))),
                                  const SizedBox(width: 7),
                                  Expanded(child: Text(x.label, style: const TextStyle(fontWeight: FontWeight.w600))),
                                  Text(
                                    '${_pct(parseMoney(x.total) ?? 0, total)} · ',
                                    style: TextStyle(color: c.muted, fontWeight: FontWeight.w600, fontSize: 12.5),
                                  ),
                                  Text(formatMoney(x.total, compact: true), style: const TextStyle(fontWeight: FontWeight.w800)),
                                  Icon(Icons.chevron_right_rounded, size: 18, color: c.muted),
                                ],
                              ),
                              const SizedBox(height: 5),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: (parseMoney(x.total) ?? 0) / maxCat,
                                  minHeight: 7,
                                  backgroundColor: c.sunk,
                                  color: palette[i % palette.length],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (r.byPlace.isNotEmpty) ...[
              const SizedBox(height: 10),
              CardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Где покупали', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    const SizedBox(height: 6),
                    for (final (i, p) in r.byPlace.take(5).indexed)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Container(
                              width: 24,
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(color: c.accSoft, borderRadius: BorderRadius.circular(7)),
                              child: Text('${i + 1}', style: TextStyle(color: c.accInk, fontWeight: FontWeight.w800, fontSize: 12)),
                            ),
                            const SizedBox(width: 10),
                            Expanded(child: Text(p.label, style: const TextStyle(fontWeight: FontWeight.w600))),
                            Text(formatMoney(p.total, compact: true), style: const TextStyle(fontWeight: FontWeight.w800)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
            if (r.byMember.isNotEmpty) ...[
              const SizedBox(height: 10),
              CardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Кто сколько потратил', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 16,
                      runSpacing: 12,
                      children: [
                        for (final m in r.byMember)
                          InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: m.person == null
                                ? null
                                : () => pushOverMenu<void>(
                                      context,
                                      (_) => PurchasesScreen(
                                        title: m.label,
                                        subtitle: '$label · ${formatMoney(m.total, compact: true)} $cur',
                                        circle: circle,
                                        range: range,
                                        base: PurchaseFilter(paidBy: m.person!.id),
                                      ),
                                    ),
                            child: SizedBox(
                              width: 72,
                              child: Column(
                                children: [
                                  Avatar(letter: m.person?.initial ?? '?', size: 38, seed: m.person?.id ?? 0),
                                  const SizedBox(height: 4),
                                  Text(m.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
                                  Text(formatMoney(m.total, compact: true), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  static String _pct(double part, double total) => total <= 0 ? '0%' : '${(part / total * 100).round()}%';
}

class _ExpensesList extends ConsumerWidget {
  const _ExpensesList({required this.circle, required this.range});

  final Circle circle;
  final ReportRange range;

  Future<void> _delete(BuildContext context, WidgetRef ref, Expense e) async {
    if (!await confirm(context, title: 'Удалить расход?', text: 'Его позиции вернутся в общий список.', ok: 'Удалить', danger: true)) return;
    try {
      await ref.read(expensesRepositoryProvider).delete(circle.id, e.id);
      ref.invalidate(expensesListProvider);
      ref.invalidate(reportSummaryProvider);
      invalidateItems(ref, circle.id);
      showMessage('Расход удалён');
    } catch (err) {
      showError(err);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final key = (circle.id, range);
    final page = ref.watch(expensesListProvider(key));
    final list = page.items;
    if (!page.loaded) {
      return page.error != null
          ? ErrorView(error: page.error!, onRetry: () => ref.read(expensesListProvider(key).notifier).loadMore())
          : const Padding(padding: EdgeInsets.all(24), child: LoadingView());
    }
    return list.isEmpty
          ? EmptyView(icon: Icons.receipt_long_outlined, title: uiText(ref, 'reports.empty_title', 'Расходов за период нет'))
          : Column(
              children: [
                for (final e in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: c.card,
                      borderRadius: BorderRadius.circular(context.shape.cardLike(18)),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(18))),
                        onTap: () => showExpenseDetails(context, circle, e.id, expense: e),
                        onLongPress: () => _delete(context, ref, e),
                        leading: Avatar(letter: e.paidBy?.initial ?? '?', seed: e.paidBy?.id ?? 0),
                        title: Text(e.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                          [formatDay(e.spentAt), if (e.place != null) e.place!, if (e.paidBy != null) e.paidBy!.displayName].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.muted, fontSize: 12.5),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (e.hasReceipt) Icon(Icons.receipt_outlined, size: 16, color: c.muted),
                            const SizedBox(width: 4),
                            Text('${formatMoney(e.amount, compact: true)} ${currencyLabel(e.currency)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                          ],
                        ),
                      ),
                    ),
                  ),
                // The next receipts as the list is scrolled to its end.
                LoadMoreFooter(
                  hasMore: page.hasMore,
                  loading: page.loading,
                  error: page.error,
                  onLoadMore: () => ref.read(expensesListProvider(key).notifier).loadMore(),
                ),
              ],
            );
  }
}

class _Seg extends StatelessWidget {
  const _Seg({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: selected ? c.acc : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: SizedBox(
          height: 40,
          child: Center(
            child: Text(label, style: TextStyle(color: selected ? c.accFg : c.text, fontWeight: selected ? FontWeight.w800 : FontWeight.w600)),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text, required this.fg});

  final Color color;
  final String text;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 6),
        Text(text, style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 12.5)),
      ],
    );
  }
}


/// This month against the circle's budget (local month, set by the owner).
class _BudgetCard extends ConsumerWidget {
  const _BudgetCard({required this.circle});

  final Circle circle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final b = ref.watch(budgetProvider(circle.id)).valueOrNull;
    final cur = currencyLabel(circle.currency);
    if (b == null) return const SizedBox.shrink();
    final limit = b.budgetValue;
    if (limit == null || limit <= 0) {
      if (!circle.isOwner) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(46)),
          onPressed: () => showCircleSettings(context, circle),
          icon: const Icon(Icons.savings_outlined),
          label: Text('Задать бюджет на месяц · потрачено ${formatMoney(b.spent, compact: true)} $cur'),
        ),
      );
    }
    final share = b.spentValue / limit;
    final over = share >= 1;
    final warn = share >= .8;
    final left = limit - b.spentValue;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: CardBox(
        color: over ? c.warn : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Бюджет месяца', style: TextStyle(fontWeight: FontWeight.w800, color: over ? c.warnInk : c.text)),
                ),
                Text(
                  '${formatMoney(b.spent, compact: true)} / ${formatMoney(limit, compact: true)} $cur',
                  style: TextStyle(fontWeight: FontWeight.w800, color: over ? c.warnInk : c.text),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: share.clamp(0, 1).toDouble(),
                minHeight: 10,
                backgroundColor: c.sunk,
                color: over ? c.danger : (warn ? c.warnInk : c.acc),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              over
                  ? 'Перерасход ${formatMoney(-left, compact: true)} $cur'
                  : 'Осталось ${formatMoney(left, compact: true)} $cur · ${(share * 100).round()}%',
              style: TextStyle(color: over ? c.warnInk : c.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
