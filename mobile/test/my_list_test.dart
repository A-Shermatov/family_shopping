import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/providers.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/core/ui_remote/ui_bundle.dart';
import 'package:family_shopping/features/auth/auth_controller.dart';
import 'package:family_shopping/features/circles/circles_data.dart';
import 'package:family_shopping/features/expenses/checkout_screen.dart';
import 'package:family_shopping/features/items/items_data.dart';
import 'package:family_shopping/features/items/my_list_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FixedBundle extends UiBundleNotifier {
  @override
  UiBundle build() => UiBundle.fromJson({'revision': 1, 'theme': <String, Object?>{}, 'screens': <String, Object?>{}});

  @override
  Future<void> refresh({bool force = false}) async {}
}

class _SignedIn extends AuthController {
  @override
  Future<Me?> build() async => null;
}

Circle _circle(int id, String name, {String kind = 'family'}) => Circle.fromJson({
      'id': id,
      'name': name,
      'kind': kind,
      'currency': 'TJS',
      'role': 'member',
      'can_view_reports': false,
      'can_manage_requests': false,
      'members_count': 3,
    });

Item _item(int id, String title, {String source = 'request', String? price}) => Item.fromJson({
      'id': id,
      'title': title,
      'item_type': 'product',
      'is_urgent': false,
      'price': price,
      'source': source,
      'status': 'assigned',
      'carry_over_count': 0,
      'can_edit': true,
      'created_at': '2026-12-25T10:0$id:00Z',
    });

final _mine = _circle(1, 'Моё', kind: 'personal');
final _family = _circle(2, 'Семья');
final _work = _circle(3, 'Работа');
final _blocked = _circle(4, 'Дача');

final _items = {
  2: [_item(1, 'Молоко', price: '24.00'), _item(2, 'Кофе', source: 'personal')],
  3: [_item(3, 'Чай', price: '30.00')],
};

List<Override> _overrides(SharedPreferences prefs) => [
      sharedPrefsProvider.overrideWithValue(prefs),
      uiBundleProvider.overrideWith(_FixedBundle.new),
      authControllerProvider.overrideWith(_SignedIn.new),
      circlesProvider.overrideWith((ref) async => [_mine, _family, _work, _blocked]),
      circleProvider.overrideWithValue(_family),
      currentCircleProvider.overrideWithValue(AsyncValue.data(_family)),
      myItemsProvider.overrideWith((ref, id) async {
        if (id == _blocked.id) throw StateError('blocked');
        return _items[id] ?? const <Item>[];
      }),
      categoriesProvider.overrideWith((ref, id) async => const <Category>[]),
    ];

Future<void> _pump(WidgetTester tester, Widget screen) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: _overrides(prefs),
    child: MaterialApp(theme: buildTheme(Brightness.light), home: screen),
  ));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  test('«Мой список» joins all family circles and skips the one it cannot read', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(overrides: _overrides(await SharedPreferences.getInstance()));
    addTearDown(container.dispose);

    final entries = await container.read(myAllItemsProvider.future);
    expect([for (final e in entries) (e.circle.name, e.item.title)], [
      ('Семья', 'Молоко'),
      ('Семья', 'Кофе'),
      ('Работа', 'Чай'),
    ]);
  });

  testWidgets('one list with the circle on each line', (tester) async {
    await _pump(tester, const MyListScreen());

    expect(find.text('3 позиции'), findsOneWidget);
    for (final title in ['Молоко', 'Кофе', 'Чай']) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    expect(find.textContaining('Работа'), findsOneWidget);
    expect(find.textContaining('Семья'), findsNWidgets(2));
  });

  testWidgets('checkout: a total per circle and a circle for each purchase without a request', (tester) async {
    await _pump(tester, const CheckoutScreen());

    expect(find.text('Итого по кругам'), findsOneWidget);
    expect(find.text('из общего списка · Работа'), findsOneWidget);

    await tester.ensureVisible(find.text('Добавить купленное без заявки'));
    await tester.tap(find.text('Добавить купленное без заявки'));
    await tester.pumpAndSettle();
    expect(find.text('Куда записать покупку?'), findsOneWidget);
    // «Моё» has no lists: only the family circles are offered.
    expect(find.text('Моё'), findsNothing);

    await tester.tap(find.text('Работа').last);
    await tester.pumpAndSettle();
    expect(find.text('в «Работа»'), findsOneWidget);
  });
}
