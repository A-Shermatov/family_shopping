import 'package:family_shopping/core/providers.dart';
import 'package:family_shopping/core/ui_remote/ui_blocks.dart';
import 'package:family_shopping/core/ui_remote/ui_bundle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fixed extends UiBundleNotifier {
  _Fixed(this.bundle);
  final UiBundle bundle;

  @override
  UiBundle build() => bundle;

  @override
  Future<void> refresh({bool force = false}) async {}
}

void main() {
  Future<(ProviderContainer, List<List<Map<String, String>>>)> setUpStats({bool preview = false}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final sent = <List<Map<String, String>>>[];
    final container = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      uiBundleProvider.overrideWith(() => _Fixed(UiBundle.fromJson(const {'revision': 1}, preview: preview))),
      uiEventsSenderProvider.overrideWithValue((events) async => sent.add(events)),
    ]);
    addTearDown(container.dispose);
    return (container, sent);
  }

  test('a banner view counts once a day, every tap counts', () async {
    final (container, sent) = await setUpStats();
    final stats = container.read(uiStatsProvider.notifier);
    stats.view('shared_list_top', 'promo');
    stats.view('shared_list_top', 'promo'); // the screen rebuilt
    stats.tap('shared_list_top', 'promo');
    stats.tap('shared_list_top', 'promo');
    await stats.flush();
    expect(sent.single.map((e) => e['kind']), ['view', 'tap', 'tap']);

    // Later the same day, after the app restarted: the view isn't counted again.
    final again = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(container.read(sharedPrefsProvider)),
      uiBundleProvider.overrideWith(() => _Fixed(UiBundle.fromJson(const {'revision': 1}))),
      uiEventsSenderProvider.overrideWithValue((events) async => sent.add(events)),
    ]);
    addTearDown(again.dispose);
    again.read(uiStatsProvider.notifier).view('shared_list_top', 'promo');
    await again.read(uiStatsProvider.notifier).flush();
    expect(sent, hasLength(1));
  });

  test("an admin's draft preview is not counted", () async {
    final (container, sent) = await setUpStats(preview: true);
    final stats = container.read(uiStatsProvider.notifier);
    stats.view('shared_list_top', 'promo');
    stats.tap('shared_list_top', 'promo');
    await stats.flush();
    expect(sent, isEmpty);
  });
}
