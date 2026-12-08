import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import 'items_data.dart';

/// «Новая заявка» / «Себе в список» / editing an existing item.
Future<void> showItemSheet(BuildContext context, Circle circle, {bool personal = false, Item? item}) {
  return showAppSheet<void>(
    context,
    title: item != null ? 'Изменить' : (personal ? 'Себе в список' : 'Новая заявка'),
    builder: (_) => _ItemForm(circle: circle, personal: personal, item: item),
  );
}

class _ItemForm extends ConsumerStatefulWidget {
  const _ItemForm({required this.circle, required this.personal, this.item});

  final Circle circle;
  final bool personal;
  final Item? item;

  @override
  ConsumerState<_ItemForm> createState() => _ItemFormState();
}

class _ItemFormState extends ConsumerState<_ItemForm> {
  late final _title = TextEditingController(text: widget.item?.title);
  late final _qty = TextEditingController(text: formatQuantity(widget.item?.quantity));
  late final _unit = TextEditingController(text: widget.item?.unit);
  late final _price = TextEditingController(text: widget.item?.price == null ? '' : formatMoney(widget.item!.price, compact: true));
  late final _place = TextEditingController(text: widget.item?.preferredPlace);
  late final _note = TextEditingController(text: widget.item?.note);
  late bool _personal = widget.personal;
  late String _type = widget.item?.itemType ?? 'product';
  late int? _categoryId = widget.item?.category?.id;
  late bool _urgent = widget.item?.isUrgent ?? false;

  bool get _editing => widget.item != null;

  @override
  void dispose() {
    for (final c in [_title, _qty, _unit, _price, _place, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) throw const ApiError('validation', 'Введите название');
    final qty = parseMoney(_qty.text);
    final body = <String, dynamic>{
      'title': title,
      'item_type': _type,
      'quantity': qty?.toString(),
      'unit': _unit.text.trim().isEmpty ? null : _unit.text.trim(),
      'price': moneyForApi(_price.text),
      'preferred_place': _place.text.trim().isEmpty ? null : _place.text.trim(),
      'note': _note.text.trim().isEmpty ? null : _note.text.trim(),
      'category_id': _categoryId,
      'is_urgent': _urgent,
    };
    final repo = ref.read(itemsRepositoryProvider);
    if (_editing) {
      await repo.update(widget.circle.id, widget.item!.id, body);
    } else {
      await repo.create(widget.circle.id, {...body, 'personal': _personal});
    }
    invalidateItems(ref, widget.circle.id);
    if (mounted) Navigator.of(context).pop();
    showMessage(_editing ? 'Сохранено' : (_personal ? 'Добавлено в ваш список' : 'Добавлено в общий список'));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final categories = ref.watch(categoriesProvider(widget.circle.id)).valueOrNull ?? const <Category>[];
    final shown = categories.where((cat) => cat.itemType == 'both' || cat.itemType == _type).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_editing) ...[
          Row(
            children: [
              Expanded(child: _DestCard(title: 'В общий список', sub: 'Купит любой', selected: !_personal, onTap: () => setState(() => _personal = false))),
              const SizedBox(width: 8),
              Expanded(child: _DestCard(title: 'Себе в список', sub: 'Куплю сам', selected: _personal, onTap: () => setState(() => _personal = true))),
            ],
          ),
          const SizedBox(height: 14),
        ],
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'product', label: Text('Товар')),
            ButtonSegment(value: 'service', label: Text('Услуга')),
          ],
          selected: {_type},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _type = s.first),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _title,
          autofocus: !_editing,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: _type == 'service' ? 'Что нужно (оплата, ремонт…)' : 'Название'),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _qty,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: const InputDecoration(labelText: 'Кол-во'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: _unit, decoration: const InputDecoration(labelText: 'Ед.', hintText: 'кг, л, шт'))),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: TextField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                decoration: InputDecoration(labelText: 'Цена, ${currencyLabel(widget.circle.currency)}', hintText: 'необязательно'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text('Категория', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
        const SizedBox(height: 8),
        SizedBox(
          height: 40,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: shown.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final cat = shown[i];
              final colors = categoryColors(cat.icon, Theme.of(context).brightness);
              return ChoicePill(
                label: cat.name,
                dot: colors.fg,
                selected: cat.id == _categoryId,
                onTap: () => setState(() => _categoryId = cat.id == _categoryId ? null : cat.id),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        TextField(controller: _place, decoration: const InputDecoration(labelText: 'Где лучше купить', hintText: 'Необязательно')),
        const SizedBox(height: 10),
        TextField(controller: _note, decoration: const InputDecoration(labelText: 'Комментарий', hintText: 'Марка, размер…')),
        const SizedBox(height: 10),
        Material(
          color: _urgent ? c.warn : c.sunk,
          borderRadius: BorderRadius.circular(16),
          child: SwitchListTile(
            value: _urgent,
            onChanged: (v) => setState(() => _urgent = v),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Срочно', style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('Все участники получат уведомление', style: TextStyle(color: c.muted, fontSize: 12)),
          ),
        ),
        const SizedBox(height: 16),
        BusyButton(
          label: _editing ? 'Сохранить' : (_personal ? 'Добавить в мой список' : 'Добавить в общий список'),
          onPressed: _save,
        ),
      ],
    );
  }
}

class _DestCard extends StatelessWidget {
  const _DestCard({required this.title, required this.sub, required this.selected, required this.onTap});

  final String title;
  final String sub;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: selected ? c.accSoft : c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? c.acc : c.line, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: selected ? c.accInk : c.text)),
              Text(sub, style: TextStyle(fontSize: 11.5, color: selected ? c.accInk : c.muted, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
