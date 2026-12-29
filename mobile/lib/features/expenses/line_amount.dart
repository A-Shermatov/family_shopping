import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';

/// What to do with the part of a request that wasn't bought.
enum RestChoice { keep, close }

/// How much of one checkout line was bought, at what price and in which category.
/// [sum] is what the line costs; with [unitPrice] it is quantity × unit price.
class LineAmount {
  const LineAmount({this.quantity, this.unit, this.unitPrice, this.sum, this.rest, this.categoryId, this.categorySet = false});

  final double? quantity;
  final String? unit;
  final double? unitPrice;
  final double? sum;

  /// Set only when less was bought than asked (see [restOf]).
  final RestChoice? rest;

  /// The item's own category; null — none, it goes to the receipt's category.
  final int? categoryId;

  /// The category was chosen in the item's window, so it is sent (null included).
  final bool categorySet;

  /// The same line with another sum typed by hand: the price per unit no longer holds.
  LineAmount withSum(double? sum) =>
      LineAmount(quantity: quantity, unit: unit, sum: sum, rest: rest, categoryId: categoryId, categorySet: categorySet);

  /// «2 кг × 15» / «2 кг» / null when nothing is set.
  String? get label {
    final q = quantity == null ? null : '${formatQuantity(quantity)} ${unitLabel(unit)}';
    if (q != null && unitPrice != null) return '$q × ${formatMoney(unitPrice, compact: true)}';
    return q;
  }

  /// Fields for the checkout request (the sum itself travels as `price`).
  Map<String, Object?> toJson() => {
        if (quantity != null) 'quantity': _qty(quantity!),
        if (unit != null && unit!.trim().isNotEmpty) 'unit': unit!.trim(),
        if (unitPrice != null) 'unit_price': unitPrice!.toStringAsFixed(2),
        if (rest == RestChoice.keep) 'rest': 'keep',
        if (categorySet) 'category_id': categoryId,
      };

  static String _qty(double q) => q == q.roundToDouble() ? q.toInt().toString() : q.toStringAsFixed(3);
}

String unitLabel(String? unit) => unit == null || unit.trim().isEmpty ? 'шт' : unit.trim();

String _unitKey(String? unit) {
  final u = (unit ?? '').trim().toLowerCase();
  return u.endsWith('.') ? u.substring(0, u.length - 1) : u;
}

/// What is left of a request ([askedQty] [askedUnit]) after buying [qty] [unit].
/// Null when nothing is left, nothing was asked or the units differ (as on the server).
double? restOf({double? askedQty, String? askedUnit, double? qty, String? unit}) {
  if (askedQty == null || qty == null) return null;
  if (unit != null && unit.trim().isNotEmpty && _unitKey(unit) != _unitKey(askedUnit)) return null;
  final left = askedQty - qty;
  return left > 0.0005 ? double.parse(left.toStringAsFixed(3)) : null;
}

/// quantity × unit price, rounded to kopecks.
double lineSum(double unitPrice, double? quantity) => ((unitPrice * (quantity ?? 1)) * 100).round() / 100;

const _units = ['шт', 'кг', 'г', 'л', 'уп'];

/// The item's window at checkout: quantity, unit, price per unit or for all of it (the sum),
/// its category; when less was bought than asked, whether to keep the rest on the list or close the request.
/// [categories] empty — no category choice; [receiptCategory] is what an item without its own falls into.
Future<LineAmount?> showLineAmountSheet(
  BuildContext context, {
  required String title,
  required LineAmount initial,
  required String currency,
  double? askedQty,
  String? askedUnit,
  bool personal = false,
  List<Category> categories = const [],
  String? receiptCategory,
}) {
  return showAppSheet<LineAmount>(
    context,
    title: 'Покупка',
    builder: (_) => _LineAmountForm(
      title: title,
      initial: initial,
      currency: currency,
      askedQty: askedQty,
      askedUnit: askedUnit,
      personal: personal,
      categories: categories,
      receiptCategory: receiptCategory,
    ),
  );
}

class _LineAmountForm extends StatefulWidget {
  const _LineAmountForm({
    required this.title,
    required this.initial,
    required this.currency,
    this.askedQty,
    this.askedUnit,
    this.personal = false,
    this.categories = const [],
    this.receiptCategory,
  });

  final String title;
  final LineAmount initial;
  final String currency;
  final double? askedQty;
  final String? askedUnit;
  final bool personal;
  final List<Category> categories;
  final String? receiptCategory;

  @override
  State<_LineAmountForm> createState() => _LineAmountFormState();
}

class _LineAmountFormState extends State<_LineAmountForm> {
  late final _qty = TextEditingController(text: formatQuantity(widget.initial.quantity ?? widget.askedQty));
  late final _unit = TextEditingController(text: widget.initial.unit ?? widget.askedUnit ?? '');
  late final _unitPrice = TextEditingController(text: formatMoney(widget.initial.unitPrice, compact: true));
  late final _sum = TextEditingController(text: formatMoney(widget.initial.sum, compact: true));
  late RestChoice? _rest = widget.initial.rest;
  late int? _categoryId = widget.initial.categoryId;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initial.unitPrice != null) _syncSum();
  }

  @override
  void dispose() {
    for (final c in [_qty, _unit, _unitPrice, _sum]) {
      c.dispose();
    }
    super.dispose();
  }

  double? get _quantity {
    final q = parseMoney(_qty.text);
    return q != null && q > 0 ? q : null;
  }

  String? get _unitText => _unit.text.trim().isEmpty ? null : _unit.text.trim();

  double? get _left => restOf(askedQty: widget.askedQty, askedUnit: widget.askedUnit, qty: _quantity, unit: _unitText);

  /// The unit price drives the sum.
  void _syncSum() {
    final up = parseMoney(_unitPrice.text);
    if (up != null) _sum.text = formatMoney(lineSum(up, _quantity), compact: true);
  }

  void _save() {
    final left = _left;
    if (left != null && _rest == null) {
      setState(() => _error = 'Выберите, что сделать с остатком');
      return;
    }
    final up = parseMoney(_unitPrice.text);
    Navigator.pop(
      context,
      LineAmount(
        quantity: _quantity,
        unit: _quantity == null ? null : _unitText,
        unitPrice: up,
        sum: up != null ? lineSum(up, _quantity) : parseMoney(_sum.text),
        rest: left == null ? null : _rest,
        categoryId: _categoryId,
        categorySet: widget.initial.categorySet || _categoryId != widget.initial.categoryId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cur = currencyLabel(widget.currency);
    final unit = unitLabel(_unitText);
    final left = _left;
    final sum = parseMoney(_sum.text);
    final q = _quantity;
    final perUnit = parseMoney(_unitPrice.text) == null && sum != null && q != null && q != 1 ? sum / q : null;
    final asked = widget.askedQty == null ? null : '${formatQuantity(widget.askedQty)} ${unitLabel(widget.askedUnit)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        if (asked != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('Просили: $asked', style: TextStyle(color: c.muted, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('line-qty'),
                controller: _qty,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                onChanged: (_) => setState(_syncSum),
                decoration: const InputDecoration(labelText: 'Количество'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const Key('line-unit'),
                controller: _unit,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Ед.', hintText: 'шт'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final u in _units) ChoicePill(label: u, selected: _unitKey(_unit.text) == u, onTap: () => setState(() => _unit.text = u)),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const Key('line-unit-price'),
                controller: _unitPrice,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                onChanged: (_) => setState(_syncSum),
                decoration: InputDecoration(labelText: 'Цена за 1 $unit, $cur'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const Key('line-sum'),
                controller: _sum,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                // Typing the sum means the price per unit is no longer what was typed.
                onChanged: (_) => setState(() => _unitPrice.clear()),
                decoration: InputDecoration(labelText: 'Сумма за всё, $cur'),
              ),
            ),
          ],
        ),
        if (perUnit != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
              '≈ ${formatMoney(perUnit)} $cur за 1 $unit',
              style: TextStyle(color: c.muted, fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
          ),
        if (widget.categories.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Категория', style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoicePill(
                key: const Key('line-category-none'),
                label: 'Без своей',
                selected: _categoryId == null,
                onTap: () => setState(() => _categoryId = null),
              ),
              for (final cat in widget.categories)
                ChoicePill(label: cat.name, selected: _categoryId == cat.id, onTap: () => setState(() => _categoryId = cat.id)),
            ],
          ),
          if (_categoryId == null)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                widget.receiptCategory == null
                    ? 'Попадёт в общую категорию чека, если её выбрать'
                    : 'Попадёт в общую категорию чека: «${widget.receiptCategory}»',
                style: TextStyle(color: c.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
        ],
        if (left != null) ...[
          const SizedBox(height: 14),
          Text(
            'Купили меньше: осталось ${formatQuantity(left)} ${unitLabel(widget.askedUnit)}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          _RestOption(
            key: const Key('rest-keep'),
            selected: _rest == RestChoice.keep,
            icon: Icons.undo_rounded,
            title: widget.personal
                ? 'Оставить ${formatQuantity(left)} ${unitLabel(widget.askedUnit)} в моём списке'
                : 'Вернуть ${formatQuantity(left)} ${unitLabel(widget.askedUnit)} в общий список',
            onTap: () => setState(() {
              _rest = RestChoice.keep;
              _error = null;
            }),
          ),
          const SizedBox(height: 6),
          _RestOption(
            key: const Key('rest-close'),
            selected: _rest == RestChoice.close,
            icon: Icons.check_circle_outline_rounded,
            title: 'Закрыть позицию, больше не нужно',
            onTap: () => setState(() {
              _rest = RestChoice.close;
              _error = null;
            }),
          ),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: TextStyle(color: c.danger, fontWeight: FontWeight.w700)),
          ),
        const SizedBox(height: 16),
        FilledButton(key: const Key('line-save'), onPressed: _save, child: const Text('Готово')),
      ],
    );
  }
}

class _RestOption extends StatelessWidget {
  const _RestOption({super.key, required this.selected, required this.icon, required this.title, required this.onTap});

  final bool selected;
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: selected ? c.accSoft : c.sunk,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded, color: selected ? c.accInk : c.muted),
              const SizedBox(width: 10),
              Icon(icon, size: 18, color: selected ? c.accInk : c.muted),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w700, color: selected ? c.accInk : c.text))),
            ],
          ),
        ),
      ),
    );
  }
}
