import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/features/expenses/line_amount.dart';
import 'package:family_shopping/features/expenses/purchases_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

PurchaseRow _row(String title, {String? amount, String? quantity, String? unit, String kind = 'item'}) => PurchaseRow.fromJson({
      'kind': kind,
      'expense_id': 1,
      'item_id': kind == 'item' ? 5 : null,
      'title': title,
      'item_type': 'product',
      'quantity': quantity,
      'unit': unit,
      'unit_price': null,
      'amount': amount,
      'category': null,
      'paid_by': {'id': 1, 'display_name': 'Вы', 'name': 'Азамат'},
      'spent_at': '2026-12-28T05:00:00Z',
      'place': null,
      'shared': true,
    });

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  test('the rest of a request is told only in the same unit', () {
    expect(restOf(askedQty: 3, askedUnit: 'кг', qty: 1, unit: 'кг'), 2);
    expect(restOf(askedQty: 3, askedUnit: 'кг', qty: 1, unit: null), 2); // the asked unit
    expect(restOf(askedQty: 3, askedUnit: 'кг', qty: 1, unit: 'КГ.'), 2);
    expect(restOf(askedQty: 3, askedUnit: 'кг', qty: 1, unit: 'шт'), isNull);
    expect(restOf(askedQty: 3, askedUnit: 'кг', qty: 3, unit: 'кг'), isNull);
    expect(restOf(askedQty: 3, askedUnit: 'кг', qty: 4, unit: 'кг'), isNull);
    expect(restOf(askedQty: null, askedUnit: null, qty: 1, unit: null), isNull);
    expect(restOf(askedQty: 1, askedUnit: 'кг', qty: 0.4, unit: 'кг'), 0.6);
  });

  test('a line sends quantity, unit, price per unit and what to do with the rest', () {
    const a = LineAmount(quantity: 1.5, unit: 'кг', unitPrice: 90, sum: 135, rest: RestChoice.keep);
    expect(a.toJson(), {'quantity': '1.500', 'unit': 'кг', 'unit_price': '90.00', 'rest': 'keep'});
    expect(a.label, '1,5 кг × 90');
    expect(const LineAmount(quantity: 2, rest: RestChoice.close).toJson(), {'quantity': '2'});
    expect(lineSum(85.5, 2), 171);
    expect(lineSum(1.2, null), 1.2);
  });

  test('purchases with one name are grouped with their quantities', () {
    final groups = groupPurchases([
      _row('Молоко', amount: '24.00', quantity: '2', unit: 'л'),
      _row('молоко ', amount: '12.00', quantity: '1', unit: 'л'),
      _row('Хлеб'),
    ]);
    expect(groups.first.title, 'Молоко');
    expect(groups.first.times, 2);
    expect(groups.first.total, 36);
    expect(groups.first.quantityText, '3 л');
    expect(groups.last.unpriced, 1);
  });

  testWidgets('buying less asks what to do with the rest', (tester) async {
    LineAmount? result;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => result = await showLineAmountSheet(
              context,
              title: 'Яблоки',
              initial: const LineAmount(quantity: 3, unit: 'кг', unitPrice: 12),
              currency: 'TJS',
              askedQty: 3,
              askedUnit: 'кг',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Просили: 3 кг'), findsOneWidget);
    expect(find.byKey(const Key('rest-keep')), findsNothing);

    await tester.enterText(find.byKey(const Key('line-qty')), '1');
    await tester.pump();
    // The sum follows the quantity: 1 × 12.
    expect(tester.widget<TextField>(find.byKey(const Key('line-sum'))).controller!.text, '12');
    expect(find.text('Вернуть 2 кг в общий список'), findsOneWidget);

    await tester.tap(find.byKey(const Key('line-save')));
    await tester.pump();
    expect(find.text('Выберите, что сделать с остатком'), findsOneWidget);
    expect(result, isNull);

    await tester.tap(find.byKey(const Key('rest-keep')));
    await tester.tap(find.byKey(const Key('line-save')));
    await tester.pumpAndSettle();
    expect(result?.quantity, 1);
    expect(result?.sum, 12);
    expect(result?.rest, RestChoice.keep);
  });

  testWidgets('the item window sets its own category; without one it goes to the receipt\'s', (tester) async {
    LineAmount? result;
    final categories = [
      for (final (id, name) in [(1, 'Фрукты'), (2, 'Для дома')])
        Category.fromJson({'id': id, 'name': name, 'item_type': 'product', 'is_global': false}),
    ];
    Future<void> open(LineAmount initial) async {
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => result = await showLineAmountSheet(
                context,
                title: 'Мыло',
                initial: initial,
                currency: 'TJS',
                categories: categories,
                receiptCategory: 'Продукты',
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    // The item was put under «Фрукты»; it is soap.
    await open(const LineAmount(categoryId: 1));
    await tester.tap(find.text('Для дома'));
    await tester.enterText(find.byKey(const Key('line-qty')), '2');
    await tester.enterText(find.byKey(const Key('line-unit-price')), '7,5');
    await tester.pump();
    expect(tester.widget<TextField>(find.byKey(const Key('line-sum'))).controller!.text, '15');
    await tester.ensureVisible(find.byKey(const Key('line-save')));
    await tester.tap(find.byKey(const Key('line-save')));
    await tester.pumpAndSettle();
    expect(result?.sum, 15);
    expect(result?.toJson(), {'quantity': '2', 'unit_price': '7.50', 'category_id': 2});

    // Without its own category it goes to the receipt's, and the request says so with null.
    await open(const LineAmount(categoryId: 1));
    await tester.tap(find.byKey(const Key('line-category-none')));
    await tester.pump();
    expect(find.text('Попадёт в общую категорию чека: «Продукты»'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('line-save')));
    await tester.tap(find.byKey(const Key('line-save')));
    await tester.pumpAndSettle();
    expect(result?.toJson()['category_id'], isNull);
    expect(result?.toJson().containsKey('category_id'), isTrue);

    // Left as it was: nothing about the category is sent.
    await open(const LineAmount(categoryId: 1));
    await tester.ensureVisible(find.byKey(const Key('line-save')));
    await tester.tap(find.byKey(const Key('line-save')));
    await tester.pumpAndSettle();
    expect(result?.toJson().containsKey('category_id'), isFalse);
  });

  testWidgets('a bought item shows its amount, unit price and who bought it', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: Column(children: [
          PurchaseTile(
            row: PurchaseRow.fromJson({
              'kind': 'item',
              'expense_id': 1,
              'item_id': 5,
              'title': 'Говядина',
              'item_type': 'product',
              'quantity': '1.500',
              'unit': 'кг',
              'unit_price': '90.00',
              'amount': '135.00',
              'category': {'id': 3, 'name': 'Мясо', 'item_type': 'both', 'is_global': false},
              'paid_by': {'id': 1, 'display_name': 'Сын', 'name': 'Сын'},
              'spent_at': '2026-12-26T05:00:00Z',
              'place': 'Бозор',
              'shared': true,
            }),
            cur: 'смн',
          ),
          PurchaseTile(row: _row('Киви, Лимон', amount: '65.00', kind: 'rest'), cur: 'смн'),
        ]),
      ),
    ));
    expect(find.text('Говядина'), findsOneWidget);
    expect(find.text('135 смн'), findsOneWidget);
    expect(find.textContaining('1,5 кг × 90 · Мясо'), findsOneWidget);
    expect(find.textContaining('Сын · Бозор'), findsOneWidget);
    expect(find.text('Остаток чека: Киви, Лимон'), findsOneWidget);
  });
}
