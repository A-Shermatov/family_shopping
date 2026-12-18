import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/features/auth/auth_screens.dart';
import 'package:family_shopping/features/items/item_details_sheet.dart';
import 'package:family_shopping/features/items/item_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

Item _item({String status = 'open', String source = 'shared', bool canEdit = true, String? note}) => Item.fromJson({
      'id': 7,
      'title': 'Молоко',
      'item_type': 'goods',
      'quantity': '2',
      'unit': 'л',
      'note': note,
      'is_urgent': true,
      'price': '25.00',
      'unit_price': '12.50',
      'preferred_place': 'Ашан',
      'source': source,
      'status': status,
      'created_by': {'id': 1, 'display_name': 'Мама', 'name': 'Мама'},
      'carry_over_count': 0,
      'can_edit': canEdit,
      'created_at': '2026-12-18T10:00:00Z',
    });

Widget _app(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  testWidgets('a tap on the card opens, only the check selects', (tester) async {
    var opened = 0;
    var selected = 0;
    await tester.pumpWidget(_app(ItemTile(
      item: _item(),
      selected: false,
      onTap: () => opened++,
      onSelect: () => selected++,
    )));

    await tester.tap(find.text('Молоко'));
    expect((opened, selected), (1, 0));

    await tester.tap(find.byKey(const ValueKey('item-check-7')));
    expect((opened, selected), (1, 1));
  });

  testWidgets('details show what was entered', (tester) async {
    await tester.pumpWidget(_app(ItemDetails(item: _item(note: 'Только 3,2%'))));

    for (final text in ['Молоко', 'Срочно', 'Нужно купить', '2 л', 'Ашан', 'Мама', 'Только 3,2%', 'Изменить']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.textContaining('2 × 12,5'), findsOneWidget);
  });

  testWidgets('no «Изменить» for an item someone already took', (tester) async {
    await tester.pumpWidget(_app(ItemDetails(item: _item(status: 'assigned'))));
    expect(find.text('Изменить'), findsNothing);

    await tester.pumpWidget(_app(ItemDetails(item: _item(), allowEdit: false)));
    expect(find.text('Изменить'), findsNothing);
  });

  test('repeated password must match', () {
    expect(passwordRepeatError('secret123', ''), 'Повторите пароль');
    expect(passwordRepeatError('secret123', 'secret124'), 'Пароли не совпадают');
    expect(passwordRepeatError('secret123', 'secret123'), isNull);
  });
}
