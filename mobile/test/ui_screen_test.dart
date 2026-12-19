import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/providers.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/core/ui_remote/ui_bundle.dart';
import 'package:family_shopping/core/ui_remote/ui_screen.dart';
import 'package:family_shopping/features/circles/circles_data.dart';
import 'package:family_shopping/features/items/items_data.dart';
import 'package:family_shopping/features/personal/personal_data.dart';
import 'package:family_shopping/features/personal/personal_home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FixedBundle extends UiBundleNotifier {
  _FixedBundle(this.bundle);

  final UiBundle bundle;

  @override
  UiBundle build() => bundle;

  @override
  Future<void> refresh({bool force = false}) async {}
}

final _circle = Circle.fromJson({
  'id': 1,
  'name': 'Моё',
  'kind': 'personal',
  'currency': 'TJS',
  'role': 'owner',
  'can_view_reports': true,
  'can_manage_requests': true,
  'members_count': 1,
});

Future<void> _pump(WidgetTester tester, UiBundle bundle) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      uiBundleProvider.overrideWith(() => _FixedBundle(bundle)),
      circleProvider.overrideWithValue(_circle),
      spendingProvider.overrideWith((ref, month) async => Spending.fromJson({
            'currency': 'TJS',
            'month': '2026-12',
            'total': '120.00',
            'own': '120.00',
            'family_share': '0.00',
            'prev_total': '0.00',
            'categories': <Object>[],
            'family': <Object>[],
            'days': <Object>[],
          })),
      recentExpensesProvider.overrideWith((ref, id) async => const <Expense>[]),
      recentIncomesProvider.overrideWith((ref, id) async => const <Income>[]),
      incomeBalanceProvider.overrideWith((ref, id) async => IncomeBalance.fromJson({
            'currency': 'TJS',
            'balance': '0.00',
            'since': null,
            'month': '2026-12',
            'month_income': '0.00',
            'month_spent': '0.00',
            'month_sources': <Object>[],
          })),
      quickButtonsProvider.overrideWith((ref, id) async => const <QuickButton>[]),
      categoriesProvider.overrideWith((ref, id) async => const <Category>[]),
    ],
    child: MaterialApp(theme: buildTheme(Brightness.light), home: const PersonalHomeScreen()),
  ));
  await tester.pumpAndSettle();
}

UiBundle _withScreen(Map<String, Object?> screen) => UiBundle.fromJson({
      'revision': 5,
      'theme': <String, Object?>{},
      'screens': {'personal_home': screen},
    });

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  group('parsing', () {
    test('unknown blocks, actions and fab buttons are skipped', () {
      final s = UiScreen.fromJson({
        'blocks': [
          {'id': 'a', 'type': 'feed', 'props': {'limit': 5}},
          {'id': 'b', 'type': 'carousel'},
          {'type': 'text'},
          {'id': 'c', 'type': 'banner', 'props': {'title': 'Привет'}, 'action': {'type': 'open_url', 'url': 'https://x'}},
          {'id': 'd', 'type': 'banner', 'props': {'title': 'Отчёты'}, 'action': {'type': 'navigate', 'route': '/reports'}},
        ],
        'fab': [
          {'label': 'Расход', 'action': {'type': 'sheet', 'name': 'quick_expense'}},
          {'label': 'Удалить всё', 'action': {'type': 'sheet', 'name': 'delete_everything'}},
          {'label': 'Настройки', 'style': 'secondary', 'action': {'type': 'navigate', 'route': '/settings'}},
        ],
      })!;
      expect(s.blocks.map((b) => b.id), ['a', 'c', 'd']);
      expect(s.blocks[0].number('limit', fallback: 30), 5);
      expect(s.blocks[1].action, isNull);
      expect((s.blocks[2].action! as UiNavigate).route, '/reports');
      expect(s.fab.map((f) => f.label), ['Расход', 'Настройки']);
      expect(s.fab[1].primary, isFalse);
    });

    test('date window, both days included', () {
      final b = UiBlock.fromJson({
        'id': 'ny',
        'type': 'banner',
        'props': {'title': 'x'},
        'show': {'from': '2026-12-25', 'to': '2027-01-10'},
      })!;
      expect(b.visibleOn(DateTime(2026, 12, 24, 23)), isFalse);
      expect(b.visibleOn(DateTime(2026, 12, 25, 0, 1)), isTrue);
      expect(b.visibleOn(DateTime(2027, 1, 10, 22)), isTrue);
      expect(b.visibleOn(DateTime(2027, 1, 11)), isFalse);
    });

    test('a bundle without screens keeps the built-in layout', () {
      final bundle = UiBundle.fromJson({'revision': 1, 'theme': <String, Object?>{}});
      expect(bundle.screens, isEmpty);
      expect(UiScreen.personalHome.blocks.map((b) => b.type), ['circle_header', 'month_spending', 'balance_card', 'quick_buttons', 'feed']);
    });
  });

  testWidgets('built-in «Обзор» looks as before', (tester) async {
    await _pump(tester, UiBundle.builtIn);
    expect(find.text('Потрачено в этом месяце'), findsOneWidget);
    expect(find.text('Сколько у меня осталось?'), findsOneWidget);
    expect(find.text('Записей пока нет'), findsOneWidget);
    expect(find.text('Приход'), findsOneWidget);
    expect(find.text('Расход'), findsOneWidget);
  });

  testWidgets('a server layout: order, banner, hidden blocks, own buttons', (tester) async {
    await _pump(
      tester,
      _withScreen({
        'blocks': [
          {'id': 'hello', 'type': 'banner', 'props': {'title': 'Новая тема!', 'text': 'Загляните в отчёты', 'tone': 'carry'}},
          {'id': 'month', 'type': 'month_spending', 'props': {'show_chips': false}},
          {'id': 't', 'type': 'text', 'props': {'text': 'Мои деньги', 'style': 'title'}},
          {'id': 'future', 'type': 'banner', 'props': {'title': 'Ещё рано'}, 'show': {'from': '2999-01-01'}},
        ],
        'fab': [
          {'label': 'Потратил', 'icon': 'add', 'action': {'type': 'sheet', 'name': 'quick_expense'}},
        ],
      }),
    );
    expect(find.text('Новая тема!'), findsOneWidget);
    expect(find.text('Мои деньги'), findsOneWidget);
    expect(find.text('Потрачено в этом месяце'), findsOneWidget);
    expect(find.textContaining('Личное ·'), findsNothing); // chips hidden
    expect(find.text('Ещё рано'), findsNothing); // not its dates yet
    expect(find.text('Записей пока нет'), findsNothing); // no feed block
    expect(find.text('Сколько у меня осталось?'), findsNothing); // no balance block
    expect(find.text('Потратил'), findsOneWidget);
    expect(find.text('Приход'), findsNothing);

    // The banner goes above the month block.
    expect(tester.getTopLeft(find.text('Новая тема!')).dy, lessThan(tester.getTopLeft(find.text('Потрачено в этом месяце')).dy));

    // Closing the banner hides it for good on this phone.
    await tester.tap(find.byTooltip('Скрыть'));
    await tester.pumpAndSettle();
    expect(find.text('Новая тема!'), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('ui.dismissed'), ['hello']);
  });
}
