import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/providers.dart';
import 'package:family_shopping/core/utils/format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  group('money', () {
    test('parses user input with comma and spaces', () {
      expect(parseMoney('24,5'), 24.5);
      expect(parseMoney('1 234.50'), 1234.5);
      expect(parseMoney(''), isNull);
      expect(parseMoney('abc'), isNull);
    });

    test('formats for the API with two decimals', () {
      expect(moneyForApi('24,5'), '24.50');
      expect(moneyForApi(''), isNull);
      expect(moneyForApi('-3'), isNull);
    });

    test('formats for display in Russian', () {
      expect(formatMoney('1234.5').replaceAll(' ', ' '), '1 234,50');
      expect(formatMoney('120.00', compact: true), '120');
    });

    test('currency labels', () {
      expect(currencyLabel('TJS'), 'смн');
      expect(currencyLabel('XYZ'), 'XYZ');
    });
  });

  test('phone formatting', () {
    expect(formatPhone('+992901234567'), '+992 90 123 45 67');
    expect(formatPhone('+79161234567'), '+79161234567');
  });

  test('quantity without trailing zeros', () {
    expect(formatQuantity('2.000'), '2');
    expect(formatQuantity('0.5'), '0,5');
    expect(formatQuantity(null), '');
  });

  test('item from API json', () {
    final item = Item.fromJson({
      'id': 7,
      'title': 'Молоко 3,2%',
      'item_type': 'product',
      'quantity': '2.000',
      'unit': 'л',
      'category': {'id': 2, 'name': 'Молочное', 'item_type': 'product', 'color': '#4C7BE0', 'icon': 'milk', 'is_global': true},
      'note': null,
      'is_urgent': true,
      'price': '24.00',
      'preferred_place': null,
      'source': 'request',
      'status': 'open',
      'created_by': {'id': 1, 'display_name': 'Мама', 'name': 'Нигина', 'alias': 'Мама', 'avatar_url': null},
      'assignee': null,
      'assigned_at': null,
      'carry_over_count': 1,
      'purchased_at': null,
      'created_at': '2026-12-08T10:00:00Z',
      'can_edit': true,
    });
    expect(item.amountText, '2 л');
    expect(item.createdBy!.displayName, 'Мама');
    expect(item.createdBy!.initial, 'М');
    expect(item.category!.icon, 'milk');
    expect(item.createdAt.isUtc, isFalse);
  });

  test('report summary from API json', () {
    final r = ReportSummary.fromJson({
      'date_from': '2026-12-01T00:00:00Z',
      'date_to': '2026-12-09T00:00:00Z',
      'currency': 'TJS',
      'total': '140.00',
      'count': 2,
      'by_type': {'product': '20.00', 'service': '120.00', 'unspecified': '0.00'},
      'by_category': [
        {'category_id': 10, 'name': 'Связь и интернет', 'color': '#8E5BE0', 'total': '120.00', 'count': 1},
      ],
      'by_member': [
        {
          'user': {'id': 1, 'display_name': 'Вы', 'name': 'Алишер', 'alias': null, 'avatar_url': null},
          'total': '140.00',
          'count': 2,
        },
      ],
      'by_place': [
        {'place': 'Не указано', 'total': '140.00', 'count': 2},
      ],
    });
    expect(r.byMember.single.label, 'Вы');
    expect(r.byCategory.single.total, '120.00');
  });

  group('server address', () {
    test('adds https and /api/v1', () {
      expect(ServerUrlNotifier.normalize('family.example.com'), 'https://family.example.com/api/v1');
      expect(ServerUrlNotifier.normalize(' http://192.168.1.10/ '), 'http://192.168.1.10/api/v1');
      expect(ServerUrlNotifier.normalize('https://a.tj/api'), 'https://a.tj/api/v1');
      expect(ServerUrlNotifier.normalize('https://a.tj/api/v1/'), 'https://a.tj/api/v1');
      expect(ServerUrlNotifier.normalize('http://10.0.2.2:8080'), 'http://10.0.2.2:8080/api/v1');
    });

    test('display strips the API path', () {
      expect(ServerUrlNotifier.display('https://a.tj/api/v1'), 'https://a.tj');
    });
  });
}
