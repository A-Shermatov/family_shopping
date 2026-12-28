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
import 'expenses_data.dart';
import 'line_amount.dart';
import '../lock/app_lock.dart';

class _Extra {
  final title = TextEditingController();
  final price = TextEditingController();
  bool shared = true;

  /// Quantity and price per unit, when entered («Сколько купили»).
  LineAmount? amount;

  void dispose() {
    title.dispose();
    price.dispose();
  }
}

/// «Оформление покупки»: tick what was bought, add unplanned purchases,
/// where and when — the rest of my items go back to the shared list.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  static const _placesKey = 'recent_places';

  final Map<int, bool> _checked = {};
  final Map<int, TextEditingController> _prices = {};

  /// Quantity, unit and price per unit of the lines where they were entered («Сколько купили»).
  final Map<int, LineAmount> _amounts = {};
  final List<_Extra> _extras = [];
  final _place = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  DateTime _spentAt = DateTime.now();
  int? _categoryId;
  XFile? _receipt;

  /// «Кто кому должен»: which lines are split in the circle (default: all but my own wishes).
  final Map<int, bool> _lineShared = {};

  bool _sharedItem(Item item) => _lineShared[item.id] ?? !item.isPersonal;

  /// Sum of the ticked lines that will be split.
  double _sharedSum(List<Item> mine) {
    var sum = 0.0;
    for (final item in mine) {
      if ((_checked[item.id] ?? true) && _sharedItem(item)) sum += parseMoney(_priceFor(item).text) ?? 0;
    }
    for (final e in _extras) {
      if (e.shared) sum += parseMoney(e.price.text) ?? 0;
    }
    return sum;
  }

  bool get _amountEdited => _amount.text.trim().isNotEmpty;

  @override
  void dispose() {
    for (final c in _prices.values) {
      c.dispose();
    }
    for (final e in _extras) {
      e.dispose();
    }
    _place.dispose();
    _amount.dispose();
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

  LineAmount _amountFor(Item item) =>
      _amounts[item.id] ??
      LineAmount(
        quantity: parseMoney(item.quantity),
        unit: item.unit,
        unitPrice: parseMoney(item.unitPrice),
        sum: parseMoney(_priceFor(item).text),
      );

  Future<void> _editAmount(Circle circle, Item item) async {
    final result = await showLineAmountSheet(
      context,
      title: item.title,
      initial: _amountFor(item),
      currency: circle.currency,
      askedQty: parseMoney(item.quantity),
      askedUnit: item.unit,
      personal: item.isPersonal,
    );
    if (result == null || !mounted) return;
    setState(() {
      _amounts[item.id] = result;
      _priceFor(item).text = result.sum == null ? '' : formatMoney(result.sum, compact: true);
    });
  }

  Future<void> _editExtraAmount(Circle circle, _Extra e) async {
    final result = await showLineAmountSheet(
      context,
      title: e.title.text.trim().isEmpty ? 'Без заявки' : e.title.text.trim(),
      initial: e.amount ?? LineAmount(sum: parseMoney(e.price.text)),
      currency: circle.currency,
    );
    if (result == null || !mounted) return;
    setState(() {
      e.amount = result;
      e.price.text = result.sum == null ? '' : formatMoney(result.sum, compact: true);
    });
  }

  /// A sum typed by hand no longer matches the price per unit: keep the quantity, drop the unit price.
  LineAmount? _afterSumTyped(LineAmount? a, String text) {
    if (a?.unitPrice == null) return a;
    if (parseMoney(text) == lineSum(a!.unitPrice!, a.quantity)) return a;
    return LineAmount(quantity: a.quantity, unit: a.unit, sum: parseMoney(text), rest: a.rest);
  }

  /// «2 кг × 15 · остаток 1 кг в список» under a line.
  String? _amountNote(Item item) {
    final a = _amounts[item.id];
    final label = (a ?? _amountFor(item)).label;
    final left = a == null ? null : restOf(askedQty: parseMoney(item.quantity), askedUnit: item.unit, qty: a.quantity, unit: a.unit);
    return [
      label ?? 'кол-во и цена за 1',
      if (left != null && a?.rest == RestChoice.keep) 'остаток ${formatQuantity(left)} ${unitLabel(item.unit)} вернётся',
      if (left != null && a?.rest == RestChoice.close) 'остаток закрыт',
    ].join(' · ');
  }

  double _total(List<Item> mine) {
    var sum = 0.0;
    for (final item in mine) {
      if (_checked[item.id] ?? true) sum += parseMoney(_priceFor(item).text) ?? 0;
    }
    for (final e in _extras) {
      sum += parseMoney(e.price.text) ?? 0;
    }
    return sum;
  }

  Future<void> _submit(Circle circle, List<Item> mine) async {
    final purchased = [
      for (final item in mine)
        if (_checked[item.id] ?? true)
          {
            'item_id': item.id,
            'price': moneyForApi(_priceFor(item).text),
            ...?_amounts[item.id]?.toJson(),
            if (circle.trackBalances) 'shared': _sharedItem(item),
          },
    ];
    final extras = [
      for (final e in _extras)
        if (e.title.text.trim().isNotEmpty)
          {
            'title': e.title.text.trim(),
            'price': moneyForApi(e.price.text),
            ...?e.amount?.toJson(),
            if (circle.trackBalances) 'shared': e.shared,
          },
    ];
    final amount = _amountEdited ? moneyForApi(_amount.text) : null;
    if (purchased.isEmpty && extras.isEmpty && amount == null) {
      throw const ApiError('validation', 'Отметьте покупки или укажите сумму');
    }
    if (amount == null && _total(mine) <= 0) {
      throw const ApiError('validation', 'Укажите цены позиций или общую сумму по чеку');
    }
    final place = _place.text.trim();
    final result = await ref.read(expensesRepositoryProvider).checkout(circle.id, {
      'purchased': purchased,
      'extra_items': extras,
      if (amount != null) 'amount': amount,
      'spent_at': _spentAt.toUtc().toIso8601String(),
      if (place.isNotEmpty) 'place': place,
      if (_categoryId != null) 'category_id': _categoryId,
      if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
    });
    await _rememberPlace(place);
    if (_receipt != null) {
      try {
        await ref.read(expensesRepositoryProvider).uploadReceipt(circle.id, result.expense.id, _receipt!.path);
      } catch (e) {
        showMessage('Расход сохранён, но чек не загрузился: ${ApiError.from(e).message}');
      }
    }
    invalidateItems(ref, circle.id);
    ref.invalidate(expensesListProvider);
    ref.invalidate(reportSummaryProvider);
    // Rests kept from partial purchases go back too (my own wishes stay mine).
    final returned = result.returnedIds.length +
        mine.where((i) => !i.isPersonal && (_checked[i.id] ?? true) && _amounts[i.id]?.rest == RestChoice.keep).length;
    showMessage(
      'Расход ${formatMoney(result.expense.amount)} ${currencyLabel(result.expense.currency)} проведён'
      '${returned > 0 ? '. В общий список вернулось: $returned' : ''}',
    );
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

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final circle = ref.watch(circleProvider);
    final mineAsync = ref.watch(myItemsProvider(circle.id));
    final mine = (mineAsync.valueOrNull ?? const <Item>[]).where((i) => i.status == 'assigned').toList();
    final categories = ref.watch(categoriesProvider(circle.id)).valueOrNull ?? const <Category>[];
    final returning = mine.where((i) => !(_checked[i.id] ?? true) && !i.isPersonal).toList();
    final total = _total(mine);
    final cur = currencyLabel(circle.currency);
    final payable = _amountEdited ? (parseMoney(_amount.text) ?? 0) : total;

    return Scaffold(
      appBar: AppBar(title: const Text('Оформление покупки')),
      body: mineAsync.isLoading && !mineAsync.hasValue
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
                      SectionLabel('Что купили', trailing: Text('сумма, $cur', style: TextStyle(color: c.muted, fontSize: 12, fontWeight: FontWeight.w700))),
                      if (mine.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text('В «Моём списке» ничего нет — добавьте купленное ниже.', style: TextStyle(color: c.muted)),
                        ),
                      for (final item in mine)
                        _LineRow(
                          checked: _checked[item.id] ?? true,
                          title: item.title,
                          tag: item.isPersonal ? 'моя хотелка' : 'из общего списка',
                          tagColor: item.isPersonal ? c.carryInk : c.muted,
                          amount: _amountNote(item),
                          price: _priceFor(item),
                          shared: circle.trackBalances ? _sharedItem(item) : null,
                          onShared: () => setState(() => _lineShared[item.id] = !_sharedItem(item)),
                          onToggle: () => setState(() => _checked[item.id] = !(_checked[item.id] ?? true)),
                          onOpen: () => _editAmount(circle, item),
                          onDetails: () => showItemDetails(context, circle, item, allowEdit: false),
                          onChanged: () => setState(() {
                            final a = _afterSumTyped(_amounts[item.id], _priceFor(item).text);
                            if (a != null) _amounts[item.id] = a;
                          }),
                        ),
                      for (final e in _extras)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    TextField(controller: e.title, decoration: const InputDecoration(hintText: 'Что купили без заявки', isDense: true)),
                                    _AmountLink(text: e.amount?.label ?? 'кол-во и цена за 1', onTap: () => _editExtraAmount(circle, e)),
                                  ],
                                ),
                              ),
                              if (circle.trackBalances) _ShareToggle(shared: e.shared, onTap: () => setState(() => e.shared = !e.shared)),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 84,
                                child: _PriceField(
                                  controller: e.price,
                                  onChanged: () => setState(() => e.amount = _afterSumTyped(e.amount, e.price.text)),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Убрать',
                                onPressed: () => setState(() {
                                  _extras.remove(e);
                                  e.dispose();
                                }),
                                icon: const Icon(Icons.close_rounded),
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
                        onPressed: () => setState(() => _extras.add(_Extra())),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Добавить купленное без заявки', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text('Итого по чеку', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700)),
                          const Spacer(),
                          SizedBox(
                            width: 140,
                            child: TextField(
                              controller: _amount,
                              textAlign: TextAlign.right,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,  ]'))],
                              onChanged: (_) => setState(() {}),
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                              decoration: InputDecoration(suffixText: cur, isDense: true, hintText: total > 0 ? formatMoney(total) : '0'),
                            ),
                          ),
                        ],
                      ),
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
                    const SizedBox(width: 8),
                    Expanded(
                      child: _MetaButton(
                        label: 'Категория',
                        value: categories.where((x) => x.id == _categoryId).map((x) => x.name).firstOrNull ?? 'Не выбрана',
                        onTap: () async {
                          final id = await showMenuSheet<int>(
      context,
                            builder: (ctx) => Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final cat in categories)
                                  ListTile(title: Text(cat.name), onTap: () => Navigator.pop(ctx, cat.id)),
                              ],
                            ),
                          );
                          if (id != null) setState(() => _categoryId = id);
                        },
                      ),
                    ),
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
                if (circle.trackBalances) ...[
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
                            'Делим в круге: ${formatMoney(_sharedSum(mine), compact: true)} $cur. '
                            'Кнопкой у позиции переключайте «делим / себе».',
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
          label: payable > 0 ? 'Провести расход · ${formatMoney(payable)} $cur' : 'Провести расход',
          onPressed: () => _submit(circle, mine),
        ),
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

  /// Tap on the title: «Сколько купили». Only the check ticks the line.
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

/// «кол-во и цена за 1» under a line bought without a request.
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
