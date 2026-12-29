import 'package:family_shopping/core/paging/paged.dart';
import 'package:family_shopping/core/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// 25 numbers, 10 a page; counts the requests.
class _Numbers extends PagedNotifier<int, int> {
  static int requests = 0;

  @override
  Future<PageResult<int>> fetchPage(int arg, Object? next) async {
    requests++;
    final start = next as int? ?? 0;
    final end = (start + 10).clamp(0, arg);
    return PageResult([for (var i = start; i < end; i++) i], end < arg ? end : null);
  }
}

final _numbers = NotifierProvider.autoDispose.family<_Numbers, PagedState<int>, int>(_Numbers.new);

class _List extends ConsumerWidget {
  const _List();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(_numbers(25));
    return ListView(
      children: [
        for (final n in page.items) SizedBox(height: 100, child: Text('row $n')),
        LoadMoreFooter(
          hasMore: page.hasMore,
          loading: page.loading,
          error: page.error,
          onLoadMore: () => ref.read(_numbers(25).notifier).loadMore(),
        ),
      ],
    );
  }
}

void main() {
  testWidgets('the next page loads as the end of the list comes near, and stops at the last', (tester) async {
    _Numbers.requests = 0;
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: _List())),
    ));
    await tester.pumpAndSettle();
    expect(_Numbers.requests, 1); // the first page only: its end is far below the screen
    expect(find.text('row 0'), findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(_Numbers.requests, greaterThan(1));

    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await tester.pumpAndSettle();
    }
    expect(_Numbers.requests, 3); // 25 rows: three pages, then nothing more to ask
    expect(find.text('row 24'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a short list asks for the next page without any scrolling', (tester) async {
    _Numbers.requests = 0;
    var asked = 0;
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: ListView(children: [LoadMoreFooter(hasMore: true, loading: false, onLoadMore: () => asked++)]),
      ),
    ));
    await tester.pump();
    expect(asked, 1);
  });
}
