import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';

/// The dot on items that are «новые для вас» (same in light and dark themes).
const newItemDot = Color(0xFF2F7BEA);

/// One item card as in the mockup: optional check, category tile, title, badges, price.
///
/// A tap on the card itself runs [onTap] (usually opens the details); only the
/// round check runs [onSelect], so selecting never happens by accident.
class ItemTile extends StatelessWidget {
  const ItemTile({
    super.key,
    required this.item,
    this.selected,
    this.onSelect,
    this.onTap,
    this.onLongPress,
    this.trailing,
    this.subtitle,
    this.dimmed = false,
    this.currency = 'TJS',
    this.isNew = false,
    this.showTime = false,
  });

  /// Blue dot: someone else added it since I last looked at the list.
  final bool isNew;

  /// Add the time it was added to the line under the title («Мама · 10:15»).
  final bool showTime;

  final Item item;
  final bool? selected;
  final VoidCallback? onSelect;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? trailing;
  final String? subtitle;
  final bool dimmed;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cat = categoryColors(item.category?.icon, Theme.of(context).brightness);
    final meta = subtitle ??
        [
          if (item.amountText.isNotEmpty) item.amountText,
          if (item.isService) 'услуга',
          if (item.createdBy != null && !item.isPersonal) item.createdBy!.displayName,
          if (showTime) DateFormat.Hm('ru').format(item.createdAt),
        ].join(' · ');
    final isSelected = selected ?? false;

    return Material(
      color: dimmed ? Colors.transparent : c.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(context.shape.cardLike(18)),
        side: dimmed
            ? BorderSide(color: c.line, width: 1.5)
            : BorderSide(color: isSelected ? c.acc : Colors.transparent, width: 2),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(context.shape.cardLike(18)),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              if (selected != null) ...[
                SelectCheck(
                  key: ValueKey('item-check-${item.id}'),
                  checked: isSelected,
                  onTap: onSelect,
                  label: isSelected ? 'Снять выбор: ${item.title}' : 'Выбрать: ${item.title}',
                ),
                const SizedBox(width: 5),
              ],
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: dimmed ? c.sunk : cat.bg,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  categoryIcon(item.category?.icon, service: item.isService),
                  size: 21,
                  color: dimmed ? c.muted : cat.fg,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (isNew && !dimmed) ...[
                          Semantics(
                            label: 'Новая',
                            child: Container(
                              key: ValueKey('item-new-${item.id}'),
                              width: 8,
                              height: 8,
                              decoration: const BoxDecoration(color: newItemDot, shape: BoxShape.circle),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: dimmed ? c.muted : c.text),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        if (item.isUrgent && !dimmed) ...[Pill('Срочно', bg: c.warn, fg: c.warnInk), const SizedBox(width: 6)],
                        if (item.carryOverCount > 0 && !dimmed) ...[
                          Pill('×${item.carryOverCount}', bg: c.carry, fg: c.carryInk, icon: Icons.undo_rounded),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, color: c.muted),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing ??
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.price == null ? 'цена?' : '${formatMoney(item.price, compact: true)} ${currencyLabel(currency)}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                          color: item.price == null || dimmed ? c.muted : c.text,
                        ),
                      ),
                      if (item.priceBreakdown != null)
                        Text(item.priceBreakdown!, style: TextStyle(fontSize: 11, color: c.muted, fontWeight: FontWeight.w600)),
                    ],
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
