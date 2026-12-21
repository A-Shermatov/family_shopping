import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:family_shopping/core/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The app's layout in short: a floating bottom menu over the tabs, each tab with its own navigator.
Widget _shell(WidgetBuilder tab) => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        extendBody: true,
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Container(key: const Key('menu'), height: 70, color: Colors.red),
        ),
        body: Navigator(onGenerateRoute: (_) => MaterialPageRoute<void>(builder: tab)),
      ),
    );

/// Three-button navigation: a tall system bar under the app.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(bottom: 48);
  tester.view.viewPadding = const FakeViewPadding(bottom: 48);
  addTearDown(tester.view.reset);
}

void main() {
  testWidgets('a sheet from a tab opens above the bottom menu, its last button visible', (tester) async {
    _phone(tester);
    late BuildContext tabContext;
    await tester.pumpWidget(_shell((ctx) {
      tabContext = ctx;
      return const SizedBox.expand();
    }));
    showAppSheet<void>(
      tabContext,
      title: 'Товар',
      builder: (_) => FilledButton(key: const Key('last'), onPressed: () {}, child: const Text('Купил')),
    );
    await tester.pumpAndSettle();

    final button = tester.getRect(find.byKey(const Key('last')));
    final systemBarTop = 800 - 48.0;
    expect(button.bottom, lessThanOrEqualTo(systemBarTop));
    // Drawn over the menu, not under it: a tap reaches the button.
    await tester.tap(find.byKey(const Key('last')), warnIfMissed: true);
  });

  testWidgets('a tab keeps its content and floating button clear of the menu and the system bar', (tester) async {
    _phone(tester);
    late double clearance, lift;
    await tester.pumpWidget(_shell((ctx) {
      clearance = bottomClearance(ctx);
      lift = fabLift(ctx);
      return Scaffold(
        floatingActionButton: Padding(
          padding: EdgeInsets.only(bottom: lift),
          child: FloatingActionButton(key: const Key('fab'), onPressed: () {}),
        ),
        body: const SizedBox.expand(),
      );
    }));
    final menuTop = tester.getRect(find.byKey(const Key('menu'))).top;
    expect(clearance, 800 - menuTop + 0.0); // menu + its margin + the system bar
    expect(tester.getRect(find.byKey(const Key('fab'))).bottom, lessThanOrEqualTo(menuTop));
  });
}
