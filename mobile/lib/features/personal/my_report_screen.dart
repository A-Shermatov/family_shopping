import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ui_remote/ui_blocks.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/ui_remote/ui_bundle.dart';
import '../auth/auth_controller.dart';
import '../circles/circles_data.dart';
import '../expenses/expenses_data.dart';
import 'category_report_screen.dart';
import 'personal_data.dart';

/// «Мои расходы»: личное по категориям (с лимитами) и моя часть в семейных кругах.
class MyReportScreen extends ConsumerStatefulWidget {
  const MyReportScreen({super.key, this.pushed = false});

  /// Opened from a family circle's reports (with a back button) rather than as a tab.
  final bool pushed;

  @override
  ConsumerState<MyReportScreen> createState() => _MyReportScreenState();
}

class _MyReportScreenState extends ConsumerState<MyReportScreen> {
  int _monthsBack = 0;
  bool _all = true;

  String? get _month {
    if (_monthsBack == 0) return null;
    final now = DateTime.now();
    final d = DateTime(now.year, now.month - _monthsBack);
    return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final b = Theme.of(context).brightness;
    final async = ref.watch(spendingProvider(_month));
    final circles = ref.watch(circlesProvider).valueOrNull ?? const <Circle>[];
    final personal = circles.where((x) => x.isPersonal).firstOrNull;
    final now = DateTime.now();
    final monthDate = DateTime(now.year, now.month - _monthsBack);
    final monthName = DateFormat('LLLL y', 'ru').format(monthDate);
    final monthLabel = monthName[0].toUpperCase() + monthName.substring(1);
    final meId = ref.watch(authControllerProvider).valueOrNull?.id;

    /// A category or a family circle, line by line for the month.
    void open(String title, Circle circle, PurchaseFilter base, {int? categoryId, String? note}) => pushOverMenu<void>(
          context,
          (_) => CategoryReportScreen(
            title: title,
            monthLabel: monthLabel,
            circle: circle,
            month: _month,
            monthDate: monthDate,
            base: base,
            categoryId: categoryId,
            note: note,
          ),
        );

    final body = async.when(
      loading: () => const LoadingView(),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(spendingProvider(_month))),
      data: (s) {
        final cur = currencyLabel(s.currency);
        final total = parseMoney(_all ? s.total : s.own) ?? 0;
        final prev = parseMoney(s.prevTotal) ?? 0;
        final change = prev > 0 && _all ? ((total - prev) / prev * 100).round() : null;
        final daysInMonth = DateTime(monthDate.year, monthDate.month + 1, 0).day;
        final lastDay = _monthsBack == 0 ? now.day : daysInMonth;
        final values = [for (var d = 1; d <= lastDay; d++) s.days[DateTime(monthDate.year, monthDate.month, d)] ?? 0.0];
        final maxDay = values.fold<double>(0, (m, v) => v > m ? v : m);
        final maxCat = s.categories.fold<double>(1, (m, x) => (parseMoney(x.spent) ?? 0) > m ? parseMoney(x.spent)! : m);

        return ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16, bottomClearance(context) + 32),
          children: [
            const UiSlot('reports_top'), // banners from the admin panel, if any
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Только личное')),
                ButtonSegment(value: true, label: Text('Всё моё + семья')),
              ],
              selected: {_all},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _all = v.first),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
              decoration: c.heroBox(context.shape.cardLike(24)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(_all ? 'Личное и доля в семье' : 'Только «Моё»',
                            style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w700, fontSize: 13)),
                      ),
                      if (change != null)
                        Text('${change > 0 ? '+' : ''}$change% к прошлому месяцу',
                            style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w700, fontSize: 12.5)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text.rich(TextSpan(children: [
                    TextSpan(text: formatMoney(total, compact: true), style: TextStyle(color: c.heroFg, fontSize: 34, fontWeight: FontWeight.w800)),
                    TextSpan(text: ' $cur', style: TextStyle(color: c.heroMuted, fontSize: 16, fontWeight: FontWeight.w800)),
                  ])),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 44,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < values.length; i++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 1),
                              child: Container(
                                height: maxDay == 0 ? 3 : 3 + 41 * values[i] / maxDay,
                                decoration: BoxDecoration(
                                  color: i == values.length - 1 ? c.heroFg : c.heroChip,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'В среднем ${formatMoney(lastDay == 0 ? 0 : (parseMoney(s.total) ?? 0) / lastDay, compact: true)} $cur в день (всё моё)',
                    style: TextStyle(color: c.heroMuted, fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                ],
              ),
            ),
            SectionLabel('По категориям', trailing: Text('нажмите — подробно и лимит', style: TextStyle(color: c.muted, fontSize: 12))),
            if (s.categories.isEmpty && (!_all || s.family.isEmpty))
              EmptyView(icon: Icons.pie_chart_outline_rounded, title: uiText(ref, 'my_report.empty_title', 'В этом месяце расходов нет'))
            else
              CardBox(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final cat in s.categories.where((x) => (parseMoney(x.spent) ?? 0) > 0 || x.limit != null))
                      _CategoryRow(
                        icon: cat.icon,
                        color: cat.color,
                        name: cat.name,
                        spent: parseMoney(cat.spent) ?? 0,
                        limit: parseMoney(cat.limit),
                        scale: maxCat,
                        currency: cur,
                        brightness: b,
                        onTap: personal == null
                            ? null
                            : () => open(
                                  cat.name,
                                  personal,
                                  cat.categoryId == null ? const PurchaseFilter(uncategorized: true) : PurchaseFilter(categoryId: cat.categoryId),
                                  categoryId: cat.categoryId,
                                ),
                      ),
                    if (_all)
                      for (final f in s.family)
                        _CategoryRow(
                          icon: null,
                          color: '#4A3FC4',
                          familyIcon: true,
                          name: f.$4 == 'share' ? 'Доля в «${f.$2}»' : 'Оплатил в «${f.$2}»',
                          spent: parseMoney(f.$3) ?? 0,
                          limit: null,
                          scale: maxCat,
                          currency: cur,
                          brightness: b,
                          onTap: () {
                            final circle = circles.where((x) => x.id == f.$1).firstOrNull;
                            if (circle == null) return;
                            final share = f.$4 == 'share';
                            open(
                              share ? 'Доля в «${f.$2}»' : 'Оплатил в «${f.$2}»',
                              circle,
                              // «Оплатил»: only what I paid; «Доля»: the circle's purchases my part comes from.
                              share && circle.canViewReports ? const PurchaseFilter() : PurchaseFilter(paidBy: meId),
                              note: share
                                  ? 'Ваша доля ${formatMoney(f.$3, compact: true)} $cur — это ваши траты «себе» и равная часть того, что делим. '
                                      '${circle.canViewReports ? 'Ниже все покупки круга за месяц.' : 'Ниже то, что оплатили вы.'}'
                                  : 'Всё, что вы оплатили в этом круге за месяц.',
                            );
                          },
                        ),
                  ],
                ),
              ),
            if (_all && s.family.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                child: Text(
                  'Где включено «Кто кому должен» — ваши траты «себе» плюс равная часть того, что делим. '
                  'Где выключено — просто то, что вы оплатили.',
                  style: TextStyle(color: c.muted, fontSize: 12),
                ),
              ),
          ],
        );
      },
    );

    final header = Row(
      children: [
        IconButton(
          tooltip: 'Предыдущий месяц',
          onPressed: () => setState(() => _monthsBack++),
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Expanded(
          child: Text(monthName[0].toUpperCase() + monthName.substring(1),
              textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        ),
        IconButton(
          tooltip: 'Следующий месяц',
          onPressed: _monthsBack == 0 ? null : () => setState(() => _monthsBack--),
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );

    if (widget.pushed) {
      return Scaffold(
        appBar: AppBar(title: const Text('Мои расходы'), bottom: PreferredSize(preferredSize: const Size.fromHeight(48), child: header)),
        body: RefreshIndicator(onRefresh: () => ref.refresh(spendingProvider(_month).future), child: body),
      );
    }
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('Мои расходы', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
            ),
          ),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: header),
          Expanded(child: RefreshIndicator(onRefresh: () => ref.refresh(spendingProvider(_month).future), child: body)),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.icon,
    required this.color,
    required this.name,
    required this.spent,
    required this.limit,
    required this.scale,
    required this.currency,
    required this.brightness,
    this.onTap,
    this.familyIcon = false,
  });

  final String? icon;
  final String? color;
  final String name;
  final double spent;
  final double? limit;
  final double scale;
  final String currency;
  final Brightness brightness;
  final VoidCallback? onTap;
  final bool familyIcon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = categoryStyle(icon, color, brightness);
    final full = limit != null && spent >= limit!;
    final near = limit != null && spent >= limit! * 0.8;
    final share = limit != null && limit! > 0 ? spent / limit! : spent / scale;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: s.bg, borderRadius: BorderRadius.circular(11)),
              child: Icon(familyIcon ? Icons.group_outlined : categoryIcon(icon), color: s.fg, size: 19),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
                      Text(
                        limit == null
                            ? '${formatMoney(spent, compact: true)} $currency'
                            : '${formatMoney(spent, compact: true)} / ${formatMoney(limit, compact: true)}',
                        style: TextStyle(fontWeight: FontWeight.w800, color: full ? c.danger : c.text),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: share.clamp(0, 1).toDouble(),
                      minHeight: 7,
                      backgroundColor: c.sunk,
                      color: full ? c.danger : (near ? c.warnInk : s.fg),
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
