import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import 'add_item_sheet.dart';

/// What a tap on an item opens: everything entered for the product or service.
/// «Изменить» shows up where the item could already be edited before.
/// [allowEdit] is off where a change would not show up, e.g. while checking out.
Future<void> showItemDetails(BuildContext context, Circle circle, Item item, {bool allowEdit = true}) async {
  final edit = await showAppSheet<bool>(
    context,
    title: item.isService ? 'Услуга' : 'Товар',
    builder: (ctx) => ItemDetails(item: item, currency: circle.currency, allowEdit: allowEdit),
  );
  if (edit == true && context.mounted) await showItemSheet(context, circle, item: item);
}

/// Whether the details sheet offers «Изменить» for [item].
bool canEditFromDetails(Item item) => item.canEdit && (item.status == 'open' || (item.isPersonal && item.status == 'assigned'));

class ItemDetails extends StatelessWidget {
  const ItemDetails({super.key, required this.item, this.currency = 'TJS', this.allowEdit = true});

  final Item item;
  final String currency;
  final bool allowEdit;

  String get _status => switch (item.status) {
        'open' => 'Нужно купить',
        'assigned' => item.isPersonal
            ? 'В моём списке'
            : (item.assignee == null
                ? 'Взято в работу'
                : item.assignee!.isMe
                    ? 'У вас в работе'
                    : '${item.assignee!.past('Взял')} ${item.assignee!.displayName}'),
        'purchased' => 'Куплено',
        'cancelled' => 'Удалено',
        _ => item.status,
      };

  String get _source => switch (item.source) {
        'personal' => 'Моя хотелка',
        'unplanned' => 'Куплено без заявки',
        _ => 'Общий список',
      };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cat = categoryColors(item.category?.icon, Theme.of(context).brightness);
    final cur = currencyLabel(currency);
    final quantity = item.amountText;
    final place = item.preferredPlace?.trim() ?? '';
    final note = item.note?.trim() ?? '';
    final price = item.price == null
        ? 'Не указана'
        : item.priceBreakdown == null
            ? '${formatMoney(item.price)} $cur'
            : '${formatMoney(item.price)} $cur (${item.priceBreakdown})';

    final rows = <(IconData, String, String)>[
      (Icons.flag_outlined, 'Статус', _status),
      if (quantity.isNotEmpty) (Icons.straighten_rounded, 'Количество', quantity),
      (Icons.payments_outlined, 'Цена', price),
      if (item.category != null) (Icons.sell_outlined, 'Категория', item.category!.name),
      if (place.isNotEmpty) (Icons.storefront_outlined, 'Где купить', place),
      (Icons.list_alt_rounded, 'Откуда', _source),
      if (item.createdBy != null) (Icons.person_outline_rounded, item.createdBy!.past('Добавил'), item.createdBy!.displayName),
      (Icons.event_outlined, 'Добавлено', formatDay(item.createdAt)),
      if (item.carryOverCount > 0) (Icons.undo_rounded, 'Переносов', '${item.carryOverCount}'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: cat.bg, borderRadius: BorderRadius.circular(14)),
              child: Icon(categoryIcon(item.category?.icon, service: item.isService), color: cat.fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  if (item.isUrgent) ...[
                    const SizedBox(height: 4),
                    Pill('Срочно', bg: c.warn, fg: c.warnInk),
                  ],
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        CardBox(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              for (final (icon, label, value) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 18, color: c.muted),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 104,
                        child: Text(label, style: TextStyle(color: c.muted, fontWeight: FontWeight.w600)),
                      ),
                      Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.w700))),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 10),
          CardBox(
            color: c.sunk,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Комментарий', style: TextStyle(color: c.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
                const SizedBox(height: 4),
                Text(note, style: const TextStyle(height: 1.35)),
              ],
            ),
          ),
        ],
        if (allowEdit && canEditFromDetails(item)) ...[
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Изменить'),
          ),
        ],
      ],
    );
  }
}
