import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/features/items/day_groups.dart';
import 'package:family_shopping/features/items/item_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

Item _item(int id, DateTime at, {bool urgent = false}) => Item(
      id: id,
      title: 'Позиция $id',
      itemType: 'product',
      isUrgent: urgent,
      source: 'request',
      status: 'open',
      carryOverCount: 0,
      canEdit: true,
      createdAt: at,
    );

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  final now = DateTime(2026, 12, 22, 12);

  test('only days with additions, newest first; inside a day by the time added', () {
    final groups = groupByDay([
      _item(1, DateTime(2026, 12, 15, 9)),
      _item(2, DateTime(2026, 12, 22, 8)),
      _item(3, DateTime(2026, 12, 22, 10)),
      _item(4, DateTime(2026, 12, 22, 7), urgent: true),
      _item(5, DateTime(2026, 12, 21, 20)),
    ]);
    expect([for (final g in groups) g.day], [DateTime(2026, 12, 22), DateTime(2026, 12, 21), DateTime(2026, 12, 15)]);
    expect([for (final i in groups.first.items) i.id], [3, 2, 4]);
  });

  test('day titles', () {
    expect(dayTitle(DateTime(2026, 12, 22, 23, 59), now: now), 'Сегодня');
    expect(dayTitle(DateTime(2026, 12, 21, 1), now: now), 'Вчера');
    expect(dayTitle(DateTime(2026, 12, 14), now: now), 'Пн, 14 декабря');
    expect(dayTitle(DateTime(2025, 12, 31), now: now), 'Ср, 31 декабря 2025');
  });

  test('added today', () {
    expect(addedToday([_item(1, DateTime(2026, 12, 22, 1)), _item(2, DateTime(2026, 12, 21, 23))], now: now), 1);
  });

  testWidgets('a new item has a blue dot and the time it was added', (tester) async {
    Widget tile(bool isNew) => MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(body: ItemTile(item: _item(7, DateTime(2026, 12, 22, 10, 15)), isNew: isNew, showTime: true)),
        );
    await tester.pumpWidget(tile(true));
    expect(find.byKey(const ValueKey('item-new-7')), findsOneWidget);
    expect(find.textContaining('10:15'), findsOneWidget);
    await tester.pumpWidget(tile(false));
    expect(find.byKey(const ValueKey('item-new-7')), findsNothing);
  });

  test('newestFirst: one order for shops, filters and «Взято» — urgent items do not jump ahead', () {
    final sorted = newestFirst([
      _item(1, DateTime(2026, 12, 20, 2, 43)),
      _item(2, DateTime(2026, 12, 21, 20, 3), urgent: true),
      _item(3, DateTime(2026, 12, 20, 2, 48)),
      _item(4, DateTime(2026, 12, 20, 2, 48)),
    ]);
    expect(sorted.map((i) => i.id), [2, 4, 3, 1]);
  });
}
