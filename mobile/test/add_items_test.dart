import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/utils/format.dart';
import 'package:family_shopping/features/items/add_item_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pasted list: one item per line, trailing quantity and unit', () {
    final lines = ParsedLine.parse('Молоко 2 л\n- Хлеб\n3) Яйца 10\nСыр 0,5 кг.\n\nPepsi x2; Соль');
    expect([for (final l in lines) l.title], ['Молоко', 'Хлеб', 'Яйца', 'Сыр', 'Pepsi', 'Соль']);
    expect(lines[0].quantity, '2');
    expect(lines[0].unit, 'л');
    expect(lines[1].quantity, isNull);
    expect(lines[2].quantity, '10');
    expect(lines[2].unit, isNull);
    expect(lines[3].quantity, '0.5');
    expect(lines[3].unit, 'кг');
    expect(lines[4].quantity, '2');
  });

  test('russian plural', () {
    expect(plural(1, 'позиция', 'позиции', 'позиций'), 'позиция');
    expect(plural(3, 'позиция', 'позиции', 'позиций'), 'позиции');
    expect(plural(11, 'позиция', 'позиции', 'позиций'), 'позиций');
    expect(plural(22, 'позиция', 'позиции', 'позиций'), 'позиции');
  });

  test('repeat period labels', () {
    expect(periodLabel('week', 1), 'каждую неделю');
    expect(periodLabel('day', 2), 'каждые 2 дня');
    expect(periodLabel('month', 5), 'каждые 5 месяцев');
  });

  test('budget and balances parse', () {
    final b = Balances.fromJson({
      'enabled': true,
      'currency': 'TJS',
      'balances': [
        {'user': {'id': 1, 'display_name': 'Мама', 'name': 'Мама'}, 'amount': '-50.00'},
      ],
      'transfers': [
        {'from_user': {'id': 1, 'display_name': 'Мама', 'name': 'Мама'}, 'to_user': null, 'amount': '50.00'},
      ],
      'settlements': [],
    });
    expect(b.balances.single.$2, '-50.00');
    expect(b.transfers.single.to, isNull);
    expect(Budget.fromJson({'budget': '1000.00', 'spent': '850.00', 'currency': 'TJS'}).spentValue, 850);
  });
}
