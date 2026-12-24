import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/core/utils/format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('«всё моё» parses', () {
    final s = Spending.fromJson({
      'currency': 'TJS',
      'month': '2026-12',
      'total': '108.00',
      'own': '28.00',
      'family_share': '80.00',
      'prev_total': '0.00',
      'categories': [
        {'category_id': 1, 'name': 'Еда вне дома', 'icon': 'food', 'color': '#9A4A00', 'spent': '25.00', 'limit': '800.00'},
      ],
      'family': [
        {'circle_id': 7, 'name': 'Семья', 'share': '80.00', 'mode': 'paid'},
      ],
      'days': [
        {'day': '2026-12-17', 'amount': '108.00'},
      ],
    });
    expect(s.family.single.$2, 'Семья');
    expect(s.family.single.$4, 'paid');
    expect(s.days[DateTime(2026, 12, 17)], 108);
    expect(s.categories.single.limit, '800.00');
  });

  test('personal circle and category colours', () {
    final c = Circle.fromJson({
      'id': 1,
      'name': 'Моё',
      'kind': 'personal',
      'currency': 'TJS',
      'role': 'owner',
      'can_view_reports': true,
      'can_manage_requests': true,
      'members_count': 1,
    });
    expect(c.isPersonal, isTrue);
    final light = categoryStyle('food', '#9a4a00', Brightness.light);
    expect(light.fg, const Color(0xFF9A4A00));
    expect(categoryIcon('bus'), Icons.directions_bus_outlined);
  });

  test('income and «Моё» balance parse', () {
    final i = Income.fromJson({
      'id': 5,
      'amount': '3000.00',
      'currency': 'TJS',
      'title': null,
      'source': {'id': 1, 'name': 'Зарплата', 'icon': 'salary', 'sort_order': 0},
      'received_at': '2026-12-17T07:00:00Z',
      'note': null,
      'created_at': '2026-12-17T07:00:00Z',
    });
    expect(i.label, 'Зарплата');
    expect(categoryIcon(i.source?.icon), Icons.work_outline_rounded);

    final empty = IncomeBalance.fromJson({
      'currency': 'TJS',
      'balance': '0.00',
      'since': null,
      'month': '2026-12',
      'month_income': '0.00',
      'month_spent': '40.00',
      'month_sources': <Object>[],
    });
    expect(empty.hasIncome, isFalse);

    final b = IncomeBalance.fromJson({
      'currency': 'TJS',
      'balance': '-12.50',
      'since': '2026-12-01T07:00:00Z',
      'month': '2026-12',
      'month_income': '200.00',
      'month_spent': '212.50',
      'month_sources': [
        {'source_id': null, 'name': 'Без источника', 'icon': null, 'amount': '200.00'},
      ],
    });
    expect(b.hasIncome, isTrue);
    expect(parseMoney(b.balance), -12.5);
    expect(b.monthSources.single.$1, isNull);
  });

  test('amount keypad', () {
    var a = '0';
    for (final k in ['1', '2', ',', '5', '0', '9']) {
      a = applyAmountKey(a, k);
    }
    expect(a, '12,50');
    expect(applyAmountKey(a, ','), '12,50');
    expect(applyAmountKey('7', 'del'), '0');
    expect(moneyForApi('12,50'), '12.50');
  });

  test('date of a new expense or income', () {
    final now = DateTime(2026, 12, 24, 9, 15);
    // Today (or a later pick) — null, the server puts «now».
    expect(recordDateFromPick(DateTime(2026, 12, 24), now), isNull);
    // A past day keeps the current time and stays on that local day.
    final past = recordDateFromPick(DateTime(2026, 12, 20), now)!;
    expect(past, DateTime(2026, 12, 20, 9, 15));
    expect(past.toUtc().toLocal().day, 20);
    expect(recordDateLabel(null, now), 'Сегодня');
    expect(recordDateLabel(DateTime(2026, 12, 23, 9, 15), now), 'Вчера');
  });
}
