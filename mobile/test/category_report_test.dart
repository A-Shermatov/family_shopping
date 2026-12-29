import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/paging/paged.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/features/expenses/expenses_data.dart';
import 'package:family_shopping/features/personal/category_report_screen.dart';
import 'package:family_shopping/features/personal/personal_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final _mine = Circle.fromJson({
  'id': 1,
  'name': 'Моё',
  'kind': 'personal',
  'currency': 'TJS',
  'role': 'owner',
  'can_view_reports': true,
  'can_manage_requests': true,
  'members_count': 1,
});

Spending _spending() => Spending.fromJson({
      'currency': 'TJS',
      'month': '2026-12',
      'total': '110.00',
      'own': '110.00',
      'family_share': '0.00',
      'prev_total': '0.00',
      'categories': [
        {'category_id': 7, 'name': 'Еда вне дома', 'icon': null, 'color': null, 'spent': '110.00', 'limit': '300.00'},
      ],
      'family': <Object>[],
      'days': <Object>[],
    });

Purchases _purchases() => Purchases.fromJson({
      'currency': 'TJS',
      'total': '110.00',
      'count': 2,
      'unpriced': 0,
      'truncated': false,
      'items': [
        for (final (title, amount, day) in [('Обед', '60.00', '27'), ('Кофе', '50.00', '28')])
          {
            'kind': 'expense',
            'expense_id': int.parse(day),
            'item_id': null,
            'title': title,
            'item_type': null,
            'source': null,
            'quantity': null,
            'unit': null,
            'unit_price': null,
            'amount': amount,
            'category': {'id': 7, 'name': 'Еда вне дома', 'item_type': 'both', 'is_global': false},
            'paid_by': {'id': 5, 'display_name': 'Вы', 'name': 'Азамат'},
            'spent_at': '2026-12-${day}T06:00:00Z',
            'place': null,
            'shared': false,
          },
      ],
    });

class _FakePaged extends PurchasesPaged {
  _FakePaged(this.onAsk);

  final void Function(PurchaseFilter) onAsk;

  @override
  Future<PageResult<PurchaseRow>> fetchPage((int, ReportRange, PurchaseFilter) arg, Object? next) async {
    onAsk(arg.$3);
    final p = _purchases();
    return PageResult(p.items, null, meta: p);
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  testWidgets('a category of «Моё»: its spending line by line and its limit', (tester) async {
    PurchaseFilter? asked;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        spendingProvider.overrideWith((ref, month) async => _spending()),
        purchasesPagedProvider.overrideWith(() => _FakePaged((f) => asked = f)),
      ],
      child: MaterialApp(
        theme: buildTheme(Brightness.light),
        home: CategoryReportScreen(
          title: 'Еда вне дома',
          monthLabel: 'Декабрь 2026',
          circle: _mine,
          month: null,
          monthDate: DateTime(2026, 12),
          base: const PurchaseFilter(categoryId: 7),
          categoryId: 7,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(asked?.categoryId, 7);
    expect(find.text('Потрачено 110 из 300 смн'), findsOneWidget);
    expect(find.text('Осталось 190 смн'), findsOneWidget);
    expect(find.byKey(const Key('category-limit')), findsOneWidget);
    expect(find.text('Обед'), findsOneWidget);
    expect(find.text('Кофе'), findsOneWidget);
    expect(find.text('60 смн'), findsOneWidget);
    expect(find.text('Кто купил'), findsNothing); // only me in «Моё»
  });

  test('a month as a report period', () {
    final r = monthRange(DateTime(2026, 12));
    expect(r.from, DateTime(2026, 12));
    expect(r.to, DateTime(2027, 1));
  });
}
