import 'package:family_shopping/core/models.dart';
import 'package:family_shopping/core/paging/paged.dart';
import 'package:family_shopping/core/providers.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/core/ui_remote/ui_bundle.dart';
import 'package:family_shopping/core/ui_remote/ui_blocks.dart';
import 'package:family_shopping/core/ui_remote/ui_screen.dart';
import 'package:family_shopping/features/auth/auth_controller.dart';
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

class _SignedIn extends AuthController {
  _SignedIn(this.me);

  final Me? me;

  @override
  Future<Me?> build() async => me;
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

List<Override> _base(SharedPreferences prefs, UiBundle bundle, {Circle? circle, Me? me}) => [
      sharedPrefsProvider.overrideWithValue(prefs),
      uiBundleProvider.overrideWith(() => _FixedBundle(bundle)),
      circleProvider.overrideWithValue(circle ?? _circle),
      currentCircleProvider.overrideWithValue(AsyncValue.data(circle ?? _circle)),
      authControllerProvider.overrideWith(() => _SignedIn(me)),
    ];

Future<void> _pump(WidgetTester tester, UiBundle bundle, {List<Expense> expenses = const [], List<Income> incomes = const []}) async {
  // Tall enough for the whole feed, so nothing waits below the fold.
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      ..._base(prefs, bundle),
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
      recentExpensesProvider.overrideWith(() => _Expenses(expenses)),
      recentIncomesProvider.overrideWith(() => _Incomes(incomes)),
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
  _stage4Tests();
  _feedTests();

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
      expect(s.blocks[1].action, isA<UiOpenUrl>()); // the domain is checked when tapped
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

final _family = Circle.fromJson({
  'id': 2,
  'name': 'Семья',
  'kind': 'family',
  'currency': 'TJS',
  'role': 'member',
  'can_view_reports': true,
  'can_manage_requests': false,
  'members_count': 3,
});

Me _me({required DateTime createdAt}) => Me.fromJson({

      'id': 1,
      'phone': '+992930000001',
      'name': 'Азамат',
      'is_platform_admin': false,
      'created_at': createdAt.toUtc().toIso8601String(),
    });

void _stage4Tests() {
  group('stage 4', () {
    test('show conditions: role, kind of circle, new users', () {
      final b = UiBlock.fromJson({
        'id': 'x',
        'type': 'banner',
        'props': {'title': 'x'},
        'show': {'roles': ['owner', 'admin'], 'circle_kinds': ['family'], 'new_users_days': 7},
      })!;
      final now = DateTime(2026, 12, 19, 12);
      final fresh = now.subtract(const Duration(days: 2));
      expect(b.visibleFor(UiViewer(role: 'owner', circleKind: 'family', signedUpAt: fresh), now), isTrue);
      expect(b.visibleFor(UiViewer(role: 'member', circleKind: 'family', signedUpAt: fresh), now), isFalse);
      expect(b.visibleFor(UiViewer(role: 'owner', circleKind: 'personal', signedUpAt: fresh), now), isFalse);
      expect(b.visibleFor(UiViewer(role: 'owner', circleKind: 'family', signedUpAt: now.subtract(const Duration(days: 30))), now), isFalse);
      // Can't tell when they signed up: a banner for new users stays hidden.
      expect(b.visibleFor(const UiViewer(role: 'owner', circleKind: 'family'), now), isFalse);
    });

    test('menu: the home tab is required, no «Мой список» in «Моё», no repeats', () {
      final bundle = UiBundle.fromJson({
        'revision': 1,
        'theme': <String, Object?>{},
        'nav': {
          'personal': [
            {'tab': 'list', 'label': 'Главная'},
            {'tab': 'my', 'label': 'Нельзя'},
            {'tab': 'reports', 'label': 'Итоги', 'icon': 'chart'},
          ],
          'family': [
            {'tab': 'reports', 'label': 'Отчёты'},
            {'tab': 'circle', 'label': 'Семья'},
          ],
        },
      });
      expect(bundle.nav['personal']!.map((t) => t.tab), ['list', 'reports']);
      expect(bundle.nav.containsKey('family'), isFalse); // no home tab: built-in menu
    });

    test('links open only on allowed domains and over https', () {
      final bundle = UiBundle.fromJson({
        'revision': 1,
        'theme': <String, Object?>{},
        'link_domains': ['jupiter.tj'],
      });
      expect(bundle.allowsLink(Uri.parse('https://jupiter.tj/a')), isTrue);
      expect(bundle.allowsLink(Uri.parse('https://shop.jupiter.tj/')), isTrue);
      expect(bundle.allowsLink(Uri.parse('https://notjupiter.tj/')), isFalse);
      expect(bundle.allowsLink(Uri.parse('http://jupiter.tj/')), isFalse);
      expect(UiAction.fromJson({'type': 'open_url', 'url': 'http://jupiter.tj'}), isNull);
    });

    testWidgets('a banner place on another screen shows only the banners meant for this person', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final bundle = UiBundle.fromJson({
        'revision': 2,
        'theme': <String, Object?>{},
        'screens': {
          'shared_list_top': {
            'blocks': [
              {'id': 'all', 'type': 'banner', 'props': {'title': 'Всем'}},
              {'id': 'owners', 'type': 'banner', 'props': {'title': 'Только владельцам'}, 'show': {'roles': ['owner']}},
              {'id': 'new', 'type': 'text', 'props': {'text': 'Вы у нас недавно'}, 'show': {'new_users_days': 7}},
            ],
          },
        },
      });
      await tester.pumpWidget(ProviderScope(
        overrides: _base(prefs, bundle, circle: _family, me: _me(createdAt: DateTime.now().subtract(const Duration(days: 1)))),
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: const Scaffold(body: Column(children: [UiSlot('shared_list_top'), UiSlot('reports_top')])),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Всем'), findsOneWidget);
      expect(find.text('Только владельцам'), findsNothing); // a member here
      expect(find.text('Вы у нас недавно'), findsOneWidget);
    });
  });
}

class _Expenses extends RecentExpenses {
  _Expenses(this.rows);

  final List<Expense> rows;

  @override
  Future<PageResult<Expense>> fetchPage(int circleId, Object? next) async => PageResult(rows, null);
}

class _Incomes extends RecentIncomes {
  _Incomes(this.rows);

  final List<Income> rows;

  @override
  Future<PageResult<Income>> fetchPage(int circleId, Object? next) async => PageResult(rows, null);
}

Expense _expense(int id, String title, DateTime at) => Expense.fromJson({
      'id': id,
      'amount': '10.00',
      'currency': 'TJS',
      'title': title,
      'spent_at': at.toUtc().toIso8601String(),
      'has_receipt': false,
      'lines': <Object>[],
    });

Income _income(int id, String title, DateTime at) => Income.fromJson({
      'id': id,
      'amount': '500.00',
      'currency': 'TJS',
      'title': title,
      'received_at': at.toUtc().toIso8601String(),
    });

void _feedTests() {
  group('«Обзор»', () {
    testWidgets('expenses and incomes are two tabs, each latest operation first', (tester) async {
      final today = DateTime.now();
      DateTime at(int h, int m) => DateTime(today.year, today.month, today.day, h, m);
      await _pump(
        tester,
        UiBundle.builtIn,
        // As they could arrive: in the order they were added, not by time.
        expenses: [_expense(3, 'Проезд', at(7, 22)), _expense(2, 'Годовой тариф', at(16, 37)), _expense(1, 'Обед', at(12, 5))],
        incomes: [_income(5, 'Аванс', at(9, 56)), _income(4, 'Верну деньги', at(9, 55))],
      );
      double y(String text) => tester.getTopLeft(find.text(text)).dy;

      expect(find.text('Аванс'), findsNothing);
      expect(y('Годовой тариф') < y('Обед') && y('Обед') < y('Проезд'), isTrue);
      expect(find.textContaining('СЕГОДНЯ · 30 '), findsOneWidget);

      await tester.tap(find.text('Приходы'));
      await tester.pumpAndSettle();
      expect(find.text('Проезд'), findsNothing);
      expect(y('Аванс') < y('Верну деньги'), isTrue);
      expect(find.textContaining('СЕГОДНЯ · +1'), findsOneWidget);
    });
  });
}
