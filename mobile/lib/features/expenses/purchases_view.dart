import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/paging/paged.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../circles/circles_data.dart';
import 'expenses_data.dart';

/// «Что купили»: the bought items of a period with filters (goods / services, who paid, search)
/// and a grouped view («Молоко · 4 раза · 6 л · 72 смн»). [base] fixes a category or a person.
class PurchasesList extends ConsumerStatefulWidget {
  const PurchasesList({super.key, required this.circle, required this.range, this.base = const PurchaseFilter()});

  final Circle circle;
  final ReportRange range;
  final PurchaseFilter base;

  @override
  ConsumerState<PurchasesList> createState() => _PurchasesListState();
}

class _PurchasesListState extends ConsumerState<PurchasesList> {
  late PurchaseFilter _filter = widget.base;
  final _search = TextEditingController();
  bool _grouped = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _pickPerson() async {
    final members = await ref.read(membersProvider(widget.circle.id).future);
    if (!mounted) return;
    final picked = await showMenuSheet<int>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(leading: const Icon(Icons.groups_outlined), title: const Text('Все'), onTap: () => Navigator.pop(ctx, -1)),
          for (final m in members)
            ListTile(
              leading: Avatar(letter: m.user.initial, size: 32, seed: m.user.id),
              title: Text(m.user.displayName),
              onTap: () => Navigator.pop(ctx, m.user.id),
            ),
        ],
      ),
    );
    if (picked == null) return;
    setState(() => _filter = picked == -1 ? _filter.copyWith(clearPaidBy: true) : _filter.copyWith(paidBy: picked));
  }

  /// «N строк · без цены: M» and the total of every matching row.
  Widget _totals(Purchases p) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              [
                '${p.count} ${plural(p.count, 'строка', 'строки', 'строк')}',
                if (p.unpriced > 0) 'без цены: ${p.unpriced}',
              ].join(' · '),
              style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12.5),
            ),
          ),
          Text('${formatMoney(p.total)} ${currencyLabel(p.currency)}', style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _truncatedNote(Purchases p) => p.truncated
      ? Padding(
          padding: const EdgeInsets.all(8),
          child: Text('Показаны не все покупки: выберите период короче.', style: TextStyle(color: context.colors.muted)),
        )
      : const SizedBox.shrink();

  static const _empty = EmptyView(icon: Icons.shopping_bag_outlined, title: 'За период ничего не нашлось');

  /// Line by line, the next rows loading as the list is scrolled to its end.
  Widget _pagedView((int, ReportRange, PurchaseFilter) key) {
    final page = ref.watch(purchasesPagedProvider(key));
    final head = page.meta as Purchases?;
    void more() => ref.read(purchasesPagedProvider(key).notifier).loadMore();
    if (!page.loaded) {
      return page.error != null
          ? ErrorView(error: page.error!, onRetry: more)
          : const Padding(padding: EdgeInsets.all(24), child: LoadingView());
    }
    if (page.items.isEmpty || head == null) return _empty;
    final cur = currencyLabel(head.currency);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _totals(head),
        for (final r in page.items) PurchaseTile(row: r, cur: cur, onTap: () => showExpenseDetails(context, widget.circle, r.expenseId)),
        LoadMoreFooter(hasMore: page.hasMore, loading: page.loading, error: page.error, onLoadMore: more),
        if (!page.hasMore) _truncatedNote(head),
      ],
    );
  }

  /// Grouped by name: needs every row at once.
  Widget _groupedView((int, ReportRange, PurchaseFilter) key) {
    return ref.watch(purchasesProvider(key)).when(
          loading: () => const Padding(padding: EdgeInsets.all(24), child: LoadingView()),
          error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(purchasesProvider(key))),
          data: (p) {
            if (p.items.isEmpty) return _empty;
            final cur = currencyLabel(p.currency);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _totals(p),
                for (final g in groupPurchases(p.items)) _GroupTile(group: g, cur: cur),
                _truncatedNote(p),
              ],
            );
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final circle = widget.circle;
    final key = (circle.id, widget.range, _filter);
    final members = circle.canViewReports && !circle.isPersonal ? ref.watch(membersProvider(circle.id)).valueOrNull : null;
    final who = members?.where((m) => m.user.id == _filter.paidBy).map((m) => m.user.displayName).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _search,
          textInputAction: TextInputAction.search,
          onSubmitted: (v) => setState(() => _filter = _filter.copyWith(query: v)),
          decoration: InputDecoration(
            hintText: 'Найти: молоко, такси…',
            prefixIcon: const Icon(Icons.search_rounded),
            isDense: true,
            suffixIcon: _filter.query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Очистить',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(() {
                      _search.clear();
                      _filter = _filter.copyWith(query: '');
                    }),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (type, label) in [(null, 'Всё'), ('product', 'Товары'), ('service', 'Услуги')]) ...[
                ChoicePill(
                  label: label,
                  selected: _filter.itemType == type,
                  onTap: () => setState(
                    () => _filter = type == null ? _filter.copyWith(clearType: true) : _filter.copyWith(itemType: type),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              if (circle.canViewReports && !circle.isPersonal && widget.base.paidBy == null) ...[
                ChoicePill(label: who ?? 'Кто купил', selected: who != null, onTap: _pickPerson),
                const SizedBox(width: 6),
              ],
              ChoicePill(label: 'По названию', selected: _grouped, onTap: () => setState(() => _grouped = !_grouped)),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (_grouped) _groupedView(key) else _pagedView(key),
      ],
    );
  }
}

/// Bought items with the same name together: how many times, how much in all, the total.
class PurchaseGroup {
  PurchaseGroup(this.title);

  final String title;
  int times = 0;
  double total = 0;
  int unpriced = 0;

  /// Sum of quantities by unit: {'кг': 3.5}.
  final Map<String, double> quantities = {};

  String get quantityText => quantities.entries.map((e) => '${formatQuantity(e.value)} ${e.key}').join(' + ');
}

List<PurchaseGroup> groupPurchases(List<PurchaseRow> rows) {
  final groups = <String, PurchaseGroup>{};
  for (final r in rows) {
    final key = r.title.trim().toLowerCase();
    final g = groups.putIfAbsent(key, () => PurchaseGroup(r.title.trim()));
    g.times += 1;
    final amount = parseMoney(r.amount);
    if (amount == null) {
      g.unpriced += 1;
    } else {
      g.total += amount;
    }
    final q = parseMoney(r.quantity);
    if (q != null) {
      final unit = r.unit == null || r.unit!.trim().isEmpty ? 'шт' : r.unit!.trim();
      g.quantities[unit] = (g.quantities[unit] ?? 0) + q;
    }
  }
  return groups.values.toList()..sort((a, b) => b.total.compareTo(a.total));
}

class PurchaseTile extends StatelessWidget {
  const PurchaseTile({super.key, required this.row, required this.cur, this.onTap});

  final PurchaseRow row;
  final String cur;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final r = row;
    final title = r.isRest ? 'Остаток чека: ${r.title}' : r.title;
    final details = [
      if (r.amountText != null) r.amountText!,
      if (r.category != null) r.category!.name,
      formatDay(r.spentAt),
      if (r.paidBy != null) r.paidBy!.displayName,
      if (r.place != null) r.place!,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: c.card,
        borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
          onTap: onTap,
          leading: Icon(
            r.isRest ? Icons.receipt_long_outlined : (r.itemType == 'service' ? Icons.handyman_outlined : Icons.shopping_basket_outlined),
            color: r.isRest ? c.muted : c.accInk,
          ),
          title: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w700, color: r.isRest ? c.muted : c.text),
          ),
          subtitle: Text(details, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: c.muted, fontSize: 12)),
          trailing: Text(
            r.amount == null ? 'без цены' : '${formatMoney(r.amount, compact: true)} $cur',
            style: TextStyle(fontWeight: FontWeight.w800, color: r.amount == null ? c.muted : c.text),
          ),
        ),
      ),
    );
  }
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({required this.group, required this.cur});

  final PurchaseGroup group;
  final String cur;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final g = group;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: CardBox(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(g.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                  Text(
                    [
                      '${g.times} ${plural(g.times, 'раз', 'раза', 'раз')}',
                      if (g.quantities.isNotEmpty) g.quantityText,
                      if (g.unpriced > 0) 'без цены: ${g.unpriced}',
                    ].join(' · '),
                    style: TextStyle(color: c.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            Text(g.total > 0 ? '${formatMoney(g.total, compact: true)} $cur' : '—', style: const TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    );
  }
}

/// A screen with «Что купили» for one category or one person.
class PurchasesScreen extends StatelessWidget {
  const PurchasesScreen({super.key, required this.title, required this.subtitle, required this.circle, required this.range, required this.base});

  final String title;
  final String subtitle;
  final Circle circle;
  final ReportRange range;
  final PurchaseFilter base;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title),
            Text(subtitle, style: TextStyle(fontSize: 12.5, color: context.colors.muted, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, bottomClearance(context) + 24),
        children: [PurchasesList(circle: circle, range: range, base: base)],
      ),
    );
  }
}

/// A receipt in full: every line with quantity, price per unit, category and sum.
Future<void> showExpenseDetails(BuildContext context, Circle circle, int expenseId, {Expense? expense}) {
  return showAppSheet<void>(
    context,
    title: 'Покупка',
    builder: (_) => _ExpenseDetails(circle: circle, expenseId: expenseId, initial: expense),
  );
}

class _ExpenseDetails extends ConsumerWidget {
  const _ExpenseDetails({required this.circle, required this.expenseId, this.initial});

  final Circle circle;
  final int expenseId;
  final Expense? initial;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final async = initial != null ? AsyncValue.data(initial!) : ref.watch(expenseProvider((circle.id, expenseId)));
    return async.when(
      loading: () => const SizedBox(height: 160, child: LoadingView()),
      error: (e, _) => ErrorView(error: e, onRetry: () => ref.invalidate(expenseProvider((circle.id, expenseId)))),
      data: (e) {
        final cur = currencyLabel(e.currency);
        final priced = e.lines.fold<double>(0, (s, l) => s + (parseMoney(l.amount) ?? 0));
        final rest = (parseMoney(e.amount) ?? 0) - priced;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(e.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            const SizedBox(height: 2),
            Text(
              [formatDay(e.spentAt), if (e.place != null) e.place!, if (e.paidBy != null) e.paidBy!.displayName].join(' · '),
              style: TextStyle(color: c.muted, fontWeight: FontWeight.w600),
            ),
            if (e.category != null || e.note != null || e.hasReceipt) ...[
              const SizedBox(height: 6),
              Text(
                [
                  if (e.category != null) 'Категория: ${e.category!.name}',
                  if (e.hasReceipt) 'чек есть',
                  if (e.note != null) e.note!,
                ].join(' · '),
                style: TextStyle(color: c.muted),
              ),
            ],
            const SizedBox(height: 12),
            for (final l in e.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                          if (l.amountText != null || l.category != null)
                            Text(
                              [if (l.amountText != null) l.amountText!, if (l.category != null) l.category!.name].join(' · '),
                              style: TextStyle(color: c.muted, fontSize: 12.5),
                            ),
                        ],
                      ),
                    ),
                    Text(
                      l.amount == null ? 'без цены' : '${formatMoney(l.amount, compact: true)} $cur',
                      style: TextStyle(fontWeight: FontWeight.w800, color: l.amount == null ? c.muted : c.text),
                    ),
                  ],
                ),
              ),
            if (e.lines.isNotEmpty && rest >= 0.01)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(child: Text('Без цены по позициям', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700))),
                    Text('${formatMoney(rest, compact: true)} $cur', style: TextStyle(color: c.muted, fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            const Divider(height: 20),
            Row(
              children: [
                const Expanded(child: Text('Итого', style: TextStyle(fontWeight: FontWeight.w800))),
                Text('${formatMoney(e.amount)} $cur', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              ],
            ),
          ],
        );
      },
    );
  }
}
