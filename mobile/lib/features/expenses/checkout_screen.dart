import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../circles/circles_data.dart';
import '../items/item_details_sheet.dart';
import '../items/items_data.dart';
import '../items/my_list_screen.dart';
import 'expenses_data.dart';
import 'line_amount.dart';
import '../lock/app_lock.dart';

class _Extra {
  _Extra(this.circleId);

  /// The circle this purchase without a request is written to (for its reports).
  int circleId;
  final title = TextEditingController();
  final price = TextEditingController();
  bool shared = true;

  /// Quantity, price per unit and category, when entered in its window.
  LineAmount? amount;

  bool get isFilled => title.text.trim().isNotEmpty || price.text.trim().isNotEmpty;

  void dispose() {
    title.dispose();
    price.dispose();
  }
}

/// «Оформление покупки»: tick what was bought, add unplanned purchases,
/// where and when — the rest of my items go back to the shared list.
///
/// «Мой список» covers all my family circles, so one trip may make an expense in
/// several circles: each one gets its own lines, total and category.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  static const _placesKey = 'recent_places';

  final Map<int, bool> _checked = {};
  final Map<int, TextEditingController> _prices = {};

  /// Quantity, unit, price per unit and category of the lines where they were entered in their window.
  final Map<int, LineAmount> _lineAmounts = {};
  final List<_Extra> _extras = [];
  final _place = TextEditingController();
  final _note = TextEditingController();
  DateTime _spentAt = DateTime.now();
  XFile? _receipt;

  /// «Итого по чеку» and the category, per circle.
  final Map<int, TextEditingController> _amounts = {};
  final Map<int, int> _categoryIds = {};

  /// «Кто кому должен»: which lines are split in the circle (default: all but my own wishes).
  final Map<int, bool> _lineShared = {};

  bool _sharedItem(Item item) => _lineShared[item.id] ?? !item.isPersonal;

  bool _isChecked(Item item) => _checked[item.id] ?? true;

  TextEditingController _amountFor(int circleId) => _amounts.putIfAbsent(circleId, TextEditingController.new);

  bool _amountEdited(int circleId) => (_amounts[circleId]?.text.trim() ?? '').isNotEmpty;

  @override
  void dispose() {
    for (final c in [..._prices.values, ..._amounts.values]) {
      c.dispose();
    }
    for (final e in _extras) {
      e.dispose();
    }
    _place.dispose();
    _note.dispose();
    super.dispose();
  }

  List<String> get _recentPlaces => ref.read(sharedPrefsProvider).getStringList(_placesKey) ?? const [];

  Future<void> _rememberPlace(String place) async {
    if (place.isEmpty) return;
    final list = [place, ..._recentPlaces.where((p) => p != place)].take(6).toList();
    await ref.read(sharedPrefsProvider).setStringList(_placesKey, list);
  }

  TextEditingController _priceFor(Item item) =>
      _prices.putIfAbsent(item.id, () => TextEditingController(text: item.price == null ? '' : formatMoney(item.price, compact: true)));

  LineAmount _lineAmountFor(Item item) =>
      _lineAmounts[item.id] ??
      LineAmount(
        quantity: parseMoney(item.quantity),
        unit: item.unit,
        unitPrice: parseMoney(item.unitPrice),
        sum: parseMoney(_priceFor(item).text),
        categoryId: item.category?.id,
      );

  List<Category> _categoriesOf(int circleId) => ref.read(categoriesProvider(circleId)).valueOrNull ?? const <Category>[];

  /// The receipt's own category in this circle, which takes the items without their own.
  String? _receiptCategory(int circleId) =>
      _categoriesOf(circleId).where((x) => x.id == _categoryIds[circleId]).map((x) => x.name).firstOrNull;

  String? _categoryLabel(int circleId, int? categoryId) =>
      categoryId == null ? null : _categoriesOf(circleId).where((x) => x.id == categoryId).map((x) => x.name).firstOrNull;

  Future<void> _editAmount(Circle circle, Item item) async {
    final result = await showLineAmountSheet(
      context,
      title: item.title,
      initial: _lineAmountFor(item),
      currency: circle.currency,
      askedQty: parseMoney(item.quantity),
      askedUnit: item.unit,
      personal: item.isPersonal,
      categories: _categoriesOf(circle.id),
      receiptCategory: _receiptCategory(circle.id),
    );
    if (result == null || !mounted) return;
    setState(() {
      _lineAmounts[item.id] = result;
      _priceFor(item).text = result.sum == null ? '' : formatMoney(result.sum, compact: true);
    });
  }

  Future<void> _editExtraAmount(String currency, _Extra x) async {
    final result = await showLineAmountSheet(
      context,
      title: x.title.text.trim().isEmpty ? 'Без заявки' : x.title.text.trim(),
      initial: x.amount ?? LineAmount(sum: parseMoney(x.price.text)),
      currency: currency,
      categories: _categoriesOf(x.circleId),
      receiptCategory: _receiptCategory(x.circleId),
    );
    if (result == null || !mounted) return;
    setState(() {
      x.amount = result;
      x.price.text = result.sum == null ? '' : formatMoney(result.sum, compact: true);
    });
  }

  /// A sum typed by hand no longer matches the price per unit: keep the quantity, drop the unit price.
  LineAmount? _afterSumTyped(LineAmount? a, String text) {
    if (a?.unitPrice == null) return a;
    if (parseMoney(text) == lineSum(a!.unitPrice!, a.quantity)) return a;
    return a.withSum(parseMoney(text));
  }

  /// «2 кг × 15 · Фрукты · остаток 1 кг вернётся» under a line; a tap opens the item's window.
  String _amountNote(Circle circle, Item item) {
    final a = _lineAmounts[item.id];
    final line = a ?? _lineAmountFor(item);
    final label = line.label;
    final category = line.categorySet ? _categoryLabel(circle.id, line.categoryId) : item.category?.name;
    final left = a == null ? null : restOf(askedQty: parseMoney(item.quantity), askedUnit: item.unit, qty: a.quantity, unit: a.unit);
    return [
      if (label == null && category == null) 'кол-во, цена, категория',
      if (label != null) label,
      if (category != null) category,
      if (left != null && a?.rest == RestChoice.keep) 'остаток ${formatQuantity(left)} ${unitLabel(item.unit)} вернётся',
      if (left != null && a?.rest == RestChoice.close) 'остаток закрыт',
    ].join(' · ');
  }

  /// Sum of the prices of what was bought for this circle.
  double _subtotal(int circleId, List<MyEntry> mine, {bool sharedOnly = false}) {
    var sum = 0.0;
    for (final e in mine) {
      if (e.circle.id == circleId && _isChecked(e.item) && (!sharedOnly || _sharedItem(e.item))) {
        sum += parseMoney(_priceFor(e.item).text) ?? 0;
      }
    }
    for (final x in _extras) {
      if (x.circleId == circleId && (!sharedOnly || x.shared)) sum += parseMoney(x.price.text) ?? 0;
    }
    return sum;
  }

  /// What this circle will be charged: «Итого по чеку» if typed, otherwise the prices.
  double _payable(int circleId, List<MyEntry> mine) =>
      _amountEdited(circleId) ? (parseMoney(_amounts[circleId]!.text) ?? 0) : _subtotal(circleId, mine);

  /// Circles something was bought for, in the order of my circles.
  List<Circle> _boughtCircles(List<Circle> families, List<MyEntry> mine) {
    final ids = {
      for (final e in mine)
        if (_isChecked(e.item)) e.circle.id,
      for (final x in _extras)
        if (x.isFilled) x.circleId,
    };
    return [for (final c in families) if (ids.contains(c.id)) c];
  }

  Future<void> _addExtra(List<Circle> families, Circle defaultCircle) async {
    var circleId = _extras.lastOrNull?.circleId ?? defaultCircle.id;
    if (families.length > 1) {
      final picked = await pickCircle(context, families, title: 'Куда записать покупку?', selectedId: circleId);
      if (picked == null) return;
      circleId = picked.id;
    }
    setState(() => _extras.add(_Extra(circleId)));
  }

  Future<void> _changeExtraCircle(_Extra x, List<Circle> families) async {
    final picked = await pickCircle(context, families, title: 'Куда записать покупку?', selectedId: x.circleId);
    if (picked != null) setState(() => x.circleId = picked.id);
  }

  Future<void> _pickCategory(int circleId) async {
    final categories = ref.read(categoriesProvider(circleId)).valueOrNull ?? const <Category>[];
    final id = await showMenuSheet<int>(
      context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('Общая категория чека'),
            subtitle: const Text('Её получат товары без своей категории'),
          ),
          ListTile(title: const Text('Не выбрана'), onTap: () => Navigator.pop(ctx, 0)),
          for (final cat in categories) ListTile(title: Text(cat.name), onTap: () => Navigator.pop(ctx, cat.id)),
        ],
      ),
    );
    if (id != null) setState(() => id == 0 ? _categoryIds.remove(circleId) : _categoryIds[circleId] = id);
  }

  String _categoryName(int circleId) {
    final categories = ref.watch(categoriesProvider(circleId)).valueOrNull ?? const <Category>[];
    return categories.where((x) => x.id == _categoryIds[circleId]).map((x) => x.name).firstOrNull ?? 'Не выбрана';
  }

  Future<void> _submit(List<Circle> families, Circle defaultCircle, List<MyEntry> mine) async {
    final bought = _boughtCircles(families, mine);
    final multi = bought.length > 1;
    // With one circle the single «Итого» and category belong to it (or to the default circle).
    final main = bought.firstOrNull ?? defaultCircle;
    final involved = {
      for (final e in mine) e.circle.id,
      for (final x in _extras)
        if (x.title.text.trim().isNotEmpty) x.circleId,
      main.id,
    };
    final groups = <Json>[];
    for (final circle in families.where((c) => involved.contains(c.id))) {
      final purchased = [
        for (final e in mine)
          if (e.circle.id == circle.id && _isChecked(e.item))
            {
              'item_id': e.item.id,
              'price': moneyForApi(_priceFor(e.item).text),
              ...?_lineAmounts[e.item.id]?.toJson(),
              if (circle.trackBalances) 'shared': _sharedItem(e.item),
            },
      ];
      final extras = [
        for (final x in _extras)
          if (x.circleId == circle.id && x.title.text.trim().isNotEmpty)
            {
              'title': x.title.text.trim(),
              'price': moneyForApi(x.price.text),
              ...?x.amount?.toJson(),
              if (circle.trackBalances) 'shared': x.shared,
            },
      ];
      final ownsTotal = multi ? bought.contains(circle) : circle.id == main.id;
      final amount = ownsTotal && _amountEdited(circle.id) ? moneyForApi(_amounts[circle.id]!.text) : null;
      final category = ownsTotal ? _categoryIds[circle.id] : null;
      // A price of 0 typed in is an answer too: the things were given, or someone else paid.
      final anyPriceTyped = [...purchased, ...extras].any((l) => l['price'] != null || l['unit_price'] != null);
      if ((purchased.isNotEmpty || extras.isNotEmpty) && amount == null && _subtotal(circle.id, mine) <= 0 && !anyPriceTyped) {
        throw ApiError(
          'validation',
          multi
              ? 'Укажите цены позиций или итог по чеку для «${circle.name}». Если подарили или оплатил другой, итог 0'
              : 'Укажите цены позиций или общую сумму по чеку. Если подарили или оплатил другой, сумма 0',
        );
      }
      groups.add({
        'circle_id': circle.id,
        'purchased': purchased,
        'extra_items': extras,
        if (amount != null) 'amount': amount,
        if (category != null) 'category_id': category,
      });
    }
    if (!groups.any((g) => (g['purchased'] as List).isNotEmpty || (g['extra_items'] as List).isNotEmpty || g['amount'] != null)) {
      throw const ApiError('validation', 'Отметьте покупки или укажите сумму');
    }
    final place = _place.text.trim();
    final common = {
      'spent_at': _spentAt.toUtc().toIso8601String(),
      if (place.isNotEmpty) 'place': place,
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
    };
    final repo = ref.read(expensesRepositoryProvider);
    final List<(int, Expense)> expenses;
    final List<int> returned;
    if (groups.length == 1) {
      // One circle: the circle's own checkout, as before.
      final g = groups.single;
      final circleId = g.remove('circle_id') as int;
      final r = await repo.checkout(circleId, {...g, ...common});
      expenses = [(circleId, r.expense)];
      returned = r.returnedIds;
    } else {
      final r = await repo.checkoutMany({'groups': groups, ...common});
      expenses = [for (final e in r.expenses) (e.circleId ?? main.id, e)];
      returned = r.returnedIds;
    }
    await _rememberPlace(place);
    if (_receipt != null) {
      // The same photo goes to every expense of this trip.
      for (final (circleId, expense) in expenses) {
        try {
          await repo.uploadReceipt(circleId, expense.id, _receipt!.path);
        } catch (e) {
          showMessage('Расход сохранён, но чек не загрузился: ${ApiError.from(e).message}');
          break;
        }
      }
    }
    for (final c in families) {
      invalidateItems(ref, c.id);
    }
    ref.invalidate(expensesListProvider);
    ref.invalidate(reportSummaryProvider);
    // Rests kept from partial purchases go back too (my own wishes stay mine).
    final backCount = returned.length +
        mine.where((e) => !e.item.isPersonal && _isChecked(e.item) && _lineAmounts[e.item.id]?.rest == RestChoice.keep).length;
    final back = backCount > 0 ? '. В общий список вернулось: $backCount' : '';
    final sums = expenses.map((x) => '${formatMoney(x.$2.amount)} ${currencyLabel(x.$2.currency)}').join(', ');
    showMessage(expenses.length == 1 ? 'Расход $sums проведён$back' : 'Проведено расходов: ${expenses.length} ($sums)$back');
    if (mounted) context.pop();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _spentAt,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now(),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_spentAt));
    setState(() => _spentAt = DateTime(date.year, date.month, date.day, time?.hour ?? 12, time?.minute ?? 0));
  }

  Future<void> _pickReceipt() async {
    final file = await AppLockGuard.run(
      () => ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2000, imageQuality: 80),
    );
    if (file != null) setState(() => _receipt = file);
  }

  Widget _totalField(int circleId, String cur, double hint) => SizedBox(
        width: 140,
        child: TextField(
          controller: _amountFor(circleId),
          textAlign: TextAlign.right,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,  ]'))],
          onChanged: (_) => setState(() {}),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          decoration: InputDecoration(suffixText: cur, isDense: true, hintText: hint > 0 ? formatMoney(hint) : '0'),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final current = ref.watch(circleProvider);
    final familiesAsync = ref.watch(familyCirclesProvider);
    final families = familiesAsync.valueOrNull ?? [if (!current.isPersonal) current];
    final defaultCircle = families.firstWhere((x) => x.id == current.id, orElse: () => families.firstOrNull ?? current);
    final byId = {for (final x in families) x.id: x};
    final mineAsync = ref.watch(myAllItemsProvider);
    final mine = (mineAsync.valueOrNull ?? const <MyEntry>[]).where((e) => e.item.status == 'assigned').toList();
    final returning = [for (final e in mine) if (!_isChecked(e.item) && !e.item.isPersonal) e.item];
    final bought = _boughtCircles(families, mine);
    final multi = bought.length > 1;
    final main = bought.firstOrNull ?? defaultCircle;
    final showCircle = families.length > 1;
    final currencies = {for (final e in mine) e.circle.currency, for (final x in _extras) byId[x.circleId]?.currency ?? main.currency, main.currency};
    final cur = currencyLabel(main.currency);
    final oneCurrency = currencies.length == 1;
    final payable = [for (final b in bought) _payable(b.id, mine)].fold<double>(0, (s, v) => s + v);
    final splitting = [for (final b in bought.isEmpty ? [main] : bought) if (b.trackBalances) b];
    // Categories of the circles in play, loaded ahead of the category menus.
    for (final b in bought.isEmpty ? [main] : bought) {
      ref.watch(categoriesProvider(b.id));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Оформление покупки')),
      body: (mineAsync.isLoading && !mineAsync.hasValue) || (familiesAsync.isLoading && !familiesAsync.hasValue)
          ? const LoadingView()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
              children: [
                CardBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: _place,
                        decoration: const InputDecoration(labelText: 'Где купили', prefixIcon: Icon(Icons.storefront_outlined)),
                      ),
                      if (_recentPlaces.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final p in _recentPlaces)
                              ChoicePill(label: p, selected: _place.text == p, onTap: () => setState(() => _place.text = p)),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                CardBox(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionLabel(
                        'Что купили',
                        trailing: Text(oneCurrency ? 'сумма, $cur' : 'сумма', style: TextStyle(color: c.muted, fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                      if (mine.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text('В «Моём списке» ничего нет — добавьте купленное ниже.', style: TextStyle(color: c.muted)),
                        ),
                      for (final e in mine)
                        _LineRow(
                          checked: _isChecked(e.item),
                          title: e.item.title,
                          tag: [
                            e.item.isPersonal ? 'моя хотелка' : 'из общего списка',
                            if (showCircle) e.circle.name,
                          ].join(' · '),
                          tagColor: e.item.isPersonal ? c.carryInk : c.muted,
                          amount: _amountNote(e.circle, e.item),
                          price: _priceFor(e.item),
                          shared: e.circle.trackBalances ? _sharedItem(e.item) : null,
                          onShared: () => setState(() => _lineShared[e.item.id] = !_sharedItem(e.item)),
                          onToggle: () => setState(() => _checked[e.item.id] = !_isChecked(e.item)),
                          onOpen: () => _editAmount(e.circle, e.item),
                          onDetails: () => showItemDetails(context, e.circle, e.item, allowEdit: false),
                          onChanged: () => setState(() {
                            final a = _afterSumTyped(_lineAmounts[e.item.id], _priceFor(e.item).text);
                            if (a != null) _lineAmounts[e.item.id] = a;
                          }),
                        ),
                      for (final x in _extras)
                        Padding(
                          key: ObjectKey(x),
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: x.title,
                                      onChanged: (_) => setState(() {}),
                                      decoration: const InputDecoration(hintText: 'Что купили без заявки', isDense: true),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 84,
                                    child: _PriceField(
                                      controller: x.price,
                                      onChanged: () => setState(() => x.amount = _afterSumTyped(x.amount, x.price.text)),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Убрать',
                                    onPressed: () => setState(() {
                                      _extras.remove(x);
                                      x.dispose();
                                    }),
                                    icon: const Icon(Icons.close_rounded),
                                  ),
                                ],
                              ),
                              Wrap(
                                  spacing: 0,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    _AmountLink(
                                      text: [
                                        x.amount?.label,
                                        _categoryLabel(x.circleId, x.amount?.categoryId),
                                      ].nonNulls.join(' · ').orIfEmpty('кол-во, цена, категория'),
                                      onTap: () => _editExtraAmount(byId[x.circleId]?.currency ?? main.currency, x),
                                    ),
                                    if (showCircle)
                                      _CircleChip(
                                        name: byId[x.circleId]?.name ?? 'Круг',
                                        onTap: () => _changeExtraCircle(x, families),
                                      ),
                                    if (byId[x.circleId]?.trackBalances ?? false)
                                      _ShareToggle(shared: x.shared, onTap: () => setState(() => x.shared = !x.shared)),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 4),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: c.accInk,
                          side: BorderSide(color: c.line, width: 1.5),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          minimumSize: const Size.fromHeight(44),
                        ),
                        onPressed: () => _addExtra(families, defaultCircle),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Добавить купленное без заявки', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(height: 10),
                      if (!multi)
                        Row(
                          children: [
                            Text('Итого по чеку', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700)),
                            const Spacer(),
                            _totalField(main.id, cur, _subtotal(main.id, mine)),
                          ],
                        )
                      else ...[
                        Text('Итого по кругам', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700)),
                        for (final b in bought)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(b.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                                      InkWell(
                                        onTap: () => _pickCategory(b.id),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 2),
                                          child: Text(
                                            'Общая категория: ${_categoryName(b.id)}',
                                            style: TextStyle(color: c.accInk, fontSize: 12.5, fontWeight: FontWeight.w700),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                _totalField(b.id, currencyLabel(b.currency), _subtotal(b.id, mine)),
                              ],
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
                if (returning.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  CardBox(
                    color: c.carry,
                    radius: 16,
                    child: Row(
                      children: [
                        Icon(Icons.undo_rounded, color: c.carryInk),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${returning.map((i) => i.title).join(', ')} — не отмечено, вернётся в общий список с пометкой «перенос».',
                            style: TextStyle(color: c.carryInk, fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _MetaButton(label: 'Когда', value: formatDay(_spentAt), onTap: _pickDate)),
                    if (!multi) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MetaButton(label: 'Общая категория', value: _categoryName(main.id), onTap: () => _pickCategory(main.id)),
                      ),
                    ],
                    const SizedBox(width: 8),
                    Expanded(
                      child: _MetaButton(
                        label: 'Чек',
                        value: _receipt == null ? 'Сфотографировать' : 'Фото есть ✓',
                        onTap: _pickReceipt,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: _note, decoration: const InputDecoration(labelText: 'Комментарий (необязательно)')),
                if (splitting.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: context.colors.sunk, borderRadius: BorderRadius.circular(context.shape.cardLike(16))),
                    child: Row(
                      children: [
                        Icon(Icons.group_outlined, color: context.colors.accInk),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            [
                              for (final b in splitting)
                                '${multi ? 'Делим в «${b.name}»' : 'Делим в круге'}: '
                                    '${formatMoney(_sharedPart(b.id, mine), compact: true)} ${currencyLabel(b.currency)}.',
                              'Кнопкой у позиции переключайте «делим / себе».',
                            ].join(' '),
                            style: TextStyle(color: context.colors.text, fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: BusyButton(
          label: !multi
              ? (_payable(main.id, mine) > 0 ? 'Провести расход · ${formatMoney(_payable(main.id, mine))} $cur' : 'Провести расход')
              : oneCurrency && payable > 0
                  ? 'Провести расходы · ${formatMoney(payable)} $cur'
                  : 'Провести расходы: ${bought.length}',
          onPressed: () => _submit(families, defaultCircle, mine),
        ),
      ),
    );
  }

  /// How much of this circle's part is split («кто кому должен»).
  double _sharedPart(int circleId, List<MyEntry> mine) => _subtotal(circleId, mine, sharedOnly: true);
}

/// Which circle a purchase without a request goes to.
class _CircleChip extends StatelessWidget {
  const _CircleChip({required this.name, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: 'Круг, в отчёты которого попадёт покупка',
      child: ActionChip(
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        avatar: Icon(Icons.group_outlined, size: 16, color: c.text),
        label: Text('в «$name»', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: c.text)),
        backgroundColor: c.sunk,
        side: BorderSide.none,
        onPressed: onTap,
      ),
    );
  }
}

class _LineRow extends StatelessWidget {
  const _LineRow({
    required this.checked,
    required this.title,
    required this.tag,
    required this.tagColor,
    required this.price,
    required this.onToggle,
    required this.onChanged,
    this.onOpen,
    this.onDetails,
    this.amount,
    this.shared,
    this.onShared,
  });

  /// «2 кг × 15» — quantity and price per unit; a tap on the title edits them.
  final String? amount;

  /// Long press on the title: the item's details.
  final VoidCallback? onDetails;

  /// null — «кто кому должен» is off, no toggle.
  final bool? shared;
  final VoidCallback? onShared;
  final bool checked;
  final String title;
  final String tag;
  final Color tagColor;
  final TextEditingController price;
  final VoidCallback onToggle;
  final VoidCallback onChanged;

  /// Tap on the title: the item's window (quantity, price, category). Only the check ticks the line.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SelectCheck(checked: checked, onTap: onToggle, label: checked ? 'Не покупал: $title' : 'Купил: $title'),
          const SizedBox(width: 4),
          Expanded(
            child: InkWell(
              onTap: checked ? onOpen : onDetails,
              onLongPress: onDetails,
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: checked ? c.text : c.muted)),
                    Text(tag, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: tagColor)),
                    if (amount != null && checked)
                      Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 12, color: c.accInk),
                          const SizedBox(width: 3),
                          Flexible(
                            child: Text(
                              amount!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.accInk),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (shared != null && checked) _ShareToggle(shared: shared!, onTap: onShared!),
          SizedBox(width: 84, child: _PriceField(controller: price, onChanged: onChanged, enabled: checked)),
        ],
      ),
    );
  }
}

class _PriceField extends StatelessWidget {
  const _PriceField({required this.controller, required this.onChanged, this.enabled = true});

  final TextEditingController controller;
  final VoidCallback onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      enabled: enabled,
      textAlign: TextAlign.right,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
      onChanged: (_) => onChanged(),
      style: const TextStyle(fontWeight: FontWeight.w800),
      decoration: const InputDecoration(isDense: true, hintText: '—'),
    );
  }
}

class _MetaButton extends StatelessWidget {
  const _MetaButton({required this.label, required this.value, required this.onTap});

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.card,
      borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.shape.cardLike(16)),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Column(
            children: [
              Text(label, style: TextStyle(color: c.muted, fontSize: 11.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            ],
          ),
        ),
      ),
    );
  }
}


/// «делим» ↔ «себе» for one line.
class _ShareToggle extends StatelessWidget {
  const _ShareToggle({required this.shared, required this.onTap});

  final bool shared;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: shared ? 'Делится в круге' : 'Только для себя',
      child: Padding(
        padding: const EdgeInsets.only(left: 6),
        child: ActionChip(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          avatar: Icon(shared ? Icons.group_outlined : Icons.person_outline_rounded, size: 16, color: shared ? c.accInk : c.carryInk),
          label: Text(shared ? 'делим' : 'себе', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: shared ? c.accInk : c.carryInk)),
          backgroundColor: shared ? c.accSoft : c.carry,
          side: BorderSide.none,
          onPressed: onTap,
        ),
      ),
    );
  }
}

/// «кол-во, цена, категория» under a line bought without a request: opens its window.
class _AmountLink extends StatelessWidget {
  const _AmountLink({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.edit_outlined, size: 12, color: c.accInk),
            const SizedBox(width: 3),
            Text(text, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: c.accInk)),
          ],
        ),
      ),
    );
  }
}

extension on String {
  String orIfEmpty(String other) => isEmpty ? other : this;
}
