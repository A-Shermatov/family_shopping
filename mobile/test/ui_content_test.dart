import 'package:family_shopping/core/providers.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/core/ui_remote/ui_blocks.dart';
import 'package:family_shopping/core/ui_remote/ui_bundle.dart';
import 'package:family_shopping/core/ui_remote/ui_content.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _json = {
  'revision': 7,
  'theme': <String, Object>{},
  'link_domains': ['jupiter.tj'],
  'texts': {'shared_list.empty_title': 'Пусто, можно отдыхать', 'blank': ' '},
  'notice': {'text': 'Сервер на обслуживании до 18:00', 'tone': 'warn', 'to': '2030-01-01T13:00:00Z'},
  'app_update': {'min_build': 3, 'recommended_build': 5, 'url': 'https://apps.jupiter.tj/harid.apk'},
  'announcement': {
    'id': 'new-design',
    'title': 'Новый дизайн',
    'text': 'Мы обновили приложение',
    'button': 'Посмотреть',
    'action': {'type': 'navigate', 'route': '/reports'},
  },
};

class _Fixed extends UiBundleNotifier {
  _Fixed(this.bundle);
  final UiBundle bundle;

  @override
  UiBundle build() => bundle;

  @override
  Future<void> refresh({bool force = false}) async {}
}

void main() {
  test('texts, notice, update request and announcement are read; broken parts are skipped', () {
    final b = UiBundle.fromJson(_json);
    expect(b.texts, {'shared_list.empty_title': 'Пусто, можно отдыхать'});
    expect(b.notice!.text, startsWith('Сервер'));
    expect(b.notice!.activeAt(DateTime.utc(2029)), isTrue);
    expect(b.notice!.activeAt(DateTime.utc(2030, 1, 1, 13)), isFalse);
    expect(b.appUpdate!.requiredFor(2), isTrue);
    expect(b.appUpdate!.suggestedFor(2), isFalse);
    expect(b.appUpdate!.suggestedFor(4), isTrue);
    expect(b.appUpdate!.suggestedFor(5), isFalse);
    expect(b.announcement!.text('title'), 'Новый дизайн');

    final broken = UiBundle.fromJson({
      ..._json,
      'notice': {'tone': 'warn'},
      'app_update': {'min_build': 3, 'url': 'http://jupiter.tj/x.apk'},
      'announcement': {'title': 'без id'},
    });
    expect(broken.notice, isNull);
    expect(broken.appUpdate, isNull);
    expect(broken.announcement, isNull);
  });

  test('another notice text shows again even if the old one was closed', () {
    final a = UiNotice.fromJson({'text': 'Работы до 18:00'})!;
    final b = UiNotice.fromJson({'text': 'Работы до 20:00'})!;
    expect(a.id, isNot(b.id));
  });

  Future<ProviderContainer> pump(WidgetTester tester, Widget child, {int build = 4}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      uiBundleProvider.overrideWith(() => _Fixed(UiBundle.fromJson(_json))),
      appBuildProvider.overrideWith((ref) async => build),
      minuteClockProvider.overrideWith((ref) => Stream.value(DateTime.utc(2029))),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: buildTheme(Brightness.light), home: Scaffold(body: child)),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('the notice shows above the menu until closed', (tester) async {
    await pump(tester, const UiNoticeBar());
    expect(find.text('Сервер на обслуживании до 18:00'), findsOneWidget);
    await tester.tap(find.byTooltip('Скрыть'));
    await tester.pumpAndSettle();
    expect(find.text('Сервер на обслуживании до 18:00'), findsNothing);
  });

  testWidgets('a build below the minimum sees only «Обновите приложение»', (tester) async {
    await pump(tester, const UiUpdateGate(child: Text('приложение')), build: 2);
    expect(find.text('Обновите приложение'), findsOneWidget);
    expect(find.text('приложение'), findsNothing);
  });

  testWidgets('a newer build goes in as usual', (tester) async {
    await pump(tester, const UiUpdateGate(child: Text('приложение')), build: 4);
    expect(find.text('приложение'), findsOneWidget);
  });

  testWidgets('the announcement shows once, then the update suggestion', (tester) async {
    final container = await pump(tester, const UiPrompts(child: Text('приложение')), build: 4);
    expect(find.text('Новый дизайн'), findsOneWidget);
    await tester.tap(find.text('Закрыть'));
    await tester.pumpAndSettle();
    expect(find.text('Есть новая версия'), findsOneWidget);
    await tester.tap(find.text('Позже'));
    await tester.pumpAndSettle();
    expect(container.read(dismissedBlocksProvider), containsAll(['announce:new-design', 'update:5']));
  });
}
