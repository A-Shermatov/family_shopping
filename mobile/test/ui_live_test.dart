import 'dart:async';

import 'package:family_shopping/core/providers.dart';
import 'package:family_shopping/core/ui_remote/ui_bundle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Serves a given bundle and counts how often the app asked.
class _Repo extends UiRepository {
  _Repo(SharedPreferences prefs) : super(prefs, 'https://example.test/api/v1');

  UiBundle? next;
  int calls = 0;

  @override
  UiBundle? cached() => null;

  @override
  Future<UiBundle?> fetch() async {
    calls++;
    final b = next;
    next = null;
    return b;
  }
}

/// Answers only when the test says so, newest publication on the server each time.
class _SlowRepo extends UiRepository {
  _SlowRepo(SharedPreferences prefs) : super(prefs, 'https://example.test/api/v1');

  final answers = <Completer<UiBundle?>>[];
  int serverRevision = 0;

  @override
  UiBundle? cached() => null;

  @override
  Future<UiBundle?> fetch() {
    final seen = serverRevision; // what the server had when this request reached it
    final c = Completer<UiBundle?>();
    answers.add(c);
    return c.future.then((_) => UiBundle.fromJson({'revision': seen, 'theme': const {}}));
  }
}

class _NoPreview extends UiPreviewNotifier {
  @override
  bool build() => false;
}

void main() {
  test('a published design is applied at once; ordinary checks are spaced out', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _Repo(prefs);
    final container = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      uiRepositoryProvider.overrideWithValue(repo),
      uiPreviewProvider.overrideWith(_NoPreview.new),
    ]);
    addTearDown(container.dispose);

    expect(container.read(uiBundleProvider).revision, 0);
    await Future<void>.delayed(Duration.zero); // the first check right after start
    expect(repo.calls, 1);

    // Coming back to the app a second later doesn't ask again.
    await container.read(uiBundleProvider.notifier).refresh();
    expect(repo.calls, 1);

    // The server announces a new design: asked at once, however recently we checked.
    repo.next = UiBundle.fromJson({
      'revision': 4,
      'theme': {'font': 'inter'},
    });
    await container.read(uiBundleProvider.notifier).refresh(force: true);
    expect(repo.calls, 2);
    expect(container.read(uiBundleProvider).revision, 4);
    expect(container.read(uiBundleProvider).theme.font, 'inter');

    // Nothing new (304): the design stays.
    await container.read(uiBundleProvider.notifier).refresh(force: true);
    expect(container.read(uiBundleProvider).revision, 4);
  });

  test('only a preview can show a draft, and says so', () {
    final draftJson = {
      'revision': 3,
      'draft': true,
      'theme': {'font': 'rubik'}
    };
    expect(UiBundle.fromJson(draftJson, preview: true).draft, isTrue);
    // The public bundle never marks itself a draft.
    expect(UiBundle.fromJson(draftJson).draft, isFalse);
    expect(UiBundle.fromJson({'revision': 3, 'draft': false}, preview: true).draft, isFalse);
  });

  test('two publications in a row end with the newer one, never the older', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final repo = _SlowRepo(prefs);
    final container = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      uiRepositoryProvider.overrideWithValue(repo),
      uiPreviewProvider.overrideWith(_NoPreview.new),
    ]);
    addTearDown(container.dispose);
    final notifier = container.read(uiBundleProvider.notifier);
    await Future<void>.delayed(Duration.zero);
    repo.answers.single.complete(null); // the check at start
    await Future<void>.delayed(Duration.zero);

    repo.serverRevision = 5;
    final first = notifier.refresh(force: true); // «ui» revision 5
    await Future<void>.delayed(Duration.zero);
    repo.serverRevision = 6;
    final second = notifier.refresh(force: true); // «ui» revision 6, while 5 is still loading
    expect(repo.answers, hasLength(2), reason: 'the second ask waits for the first');

    repo.answers[1].complete(null);
    await Future<void>.delayed(Duration.zero);
    expect(repo.answers, hasLength(3), reason: 'then asks once more');
    repo.answers[2].complete(null);
    await Future.wait([first, second]);
    expect(container.read(uiBundleProvider).revision, 6);
  });
}
