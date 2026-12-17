import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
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
}
