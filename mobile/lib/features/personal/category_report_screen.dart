import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../expenses/expenses_data.dart';
import '../expenses/purchases_view.dart';
import 'category_sheets.dart';
import 'personal_data.dart';

/// The whole local month of [monthDate] as a report period.
ReportRange monthRange(DateTime monthDate) =>
    ReportRange(ReportPeriod.custom, DateTime(monthDate.year, monthDate.month), DateTime(monthDate.year, monthDate.month + 1));

/// «Мои расходы» → a category or a family circle: what was spent there in the month,
/// line by line (date, what, sum, who paid). For a category of «Моё» its limit is set here too.
class CategoryReportScreen extends StatelessWidget {
  const CategoryReportScreen({
    super.key,
    required this.title,
    required this.monthLabel,
    required this.circle,
    required this.month,
    required this.monthDate,
    required this.base,
    this.categoryId,
    this.note,
  });

  final String title;
  final String monthLabel;

  /// The circle whose expenses are listed: «Моё» or a family circle.
  final Circle circle;

  /// `YYYY-MM` for «Мои расходы» (null — this month).
  final String? month;
  final DateTime monthDate;
  final PurchaseFilter base;

  /// A category of «Моё» (its limit can be set here).
  final int? categoryId;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(monthLabel, style: TextStyle(fontSize: 12.5, color: c.muted, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, bottomClearance(context) + 24),
        children: [
          if (categoryId != null && circle.isPersonal) ...[
            _LimitCard(circle: circle, month: month, categoryId: categoryId!),
            const SizedBox(height: 10),
          ],
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(note!, style: TextStyle(color: c.muted, fontSize: 12.5)),
            ),
          PurchasesList(circle: circle, range: monthRange(monthDate), base: base),
        ],
      ),
    );
  }
}

/// Spent this month against the category's limit, with a button to set or change it.
class _LimitCard extends ConsumerWidget {
  const _LimitCard({required this.circle, required this.month, required this.categoryId});

  final Circle circle;
  final String? month;
  final int categoryId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final s = ref.watch(spendingProvider(month)).valueOrNull;
    final cat = s?.categories.where((x) => x.categoryId == categoryId).firstOrNull;
    final cur = currencyLabel(s?.currency ?? circle.currency);
    final spent = parseMoney(cat?.spent) ?? 0;
    final limit = parseMoney(cat?.limit);
    final full = limit != null && spent >= limit;
    return CardBox(
      color: full ? c.warn : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  limit == null
                      ? 'Потрачено ${formatMoney(spent, compact: true)} $cur, лимита нет'
                      : 'Потрачено ${formatMoney(spent, compact: true)} из ${formatMoney(limit, compact: true)} $cur',
                  style: TextStyle(fontWeight: FontWeight.w800, color: full ? c.warnInk : c.text),
                ),
              ),
              TextButton.icon(
                key: const Key('category-limit'),
                onPressed: () => editCategoryById(context, ref, circle, categoryId),
                icon: const Icon(Icons.tune_rounded, size: 18),
                label: Text(limit == null ? 'Задать лимит' : 'Лимит'),
              ),
            ],
          ),
          if (limit != null && limit > 0) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (spent / limit).clamp(0, 1).toDouble(),
                minHeight: 8,
                backgroundColor: c.sunk,
                color: full ? c.danger : (spent >= limit * .8 ? c.warnInk : c.acc),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              full ? 'Перерасход ${formatMoney(spent - limit, compact: true)} $cur' : 'Осталось ${formatMoney(limit - spent, compact: true)} $cur',
              style: TextStyle(color: full ? c.warnInk : c.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }
}
