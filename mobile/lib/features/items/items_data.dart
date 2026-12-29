import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../circles/circles_data.dart';

class ClaimResult {
  const ClaimResult(this.claimed, this.unavailable);

  final List<Item> claimed;

  /// (item id, who has it — null when it was deleted or bought)
  final List<(int, Person?)> unavailable;
}

class ItemsRepository {
  ItemsRepository(this._api);

  final ApiClient _api;

  Future<List<Item>> list(int circleId, {bool mine = false}) async {
    final r = await _api.get<Json>('/circles/$circleId/items', query: {'mine': mine, 'limit': 200});
    return [for (final j in r['items'] as List) Item.fromJson(j as Json)];
  }

  /// One page of the shared list, newest first; [cursor] is the previous page's `next_cursor`.
  Future<(List<Item>, int?)> page(int circleId, {required String status, bool? urgent, int? cursor, int limit = 200}) async {
    final r = await _api.get<Json>('/circles/$circleId/items', query: {
      'status': status,
      if (urgent != null) 'urgent': urgent,
      if (cursor != null) 'cursor': cursor,
      'limit': limit,
    });
    return ([for (final j in r['items'] as List) Item.fromJson(j as Json)], r['next_cursor'] as int?);
  }

  /// Every page of one part of the shared list (urgent, taken: they stay short).
  Future<List<Item>> all(int circleId, {required String status, bool? urgent}) async {
    final out = <Item>[];
    int? cursor;
    do {
      final (items, next) = await page(circleId, status: status, urgent: urgent, cursor: cursor);
      out.addAll(items);
      cursor = next;
    } while (cursor != null);
    return out;
  }

  Future<ItemsSummary> summary(int circleId) async => ItemsSummary.fromJson(await _api.get<Json>('/circles/$circleId/items/summary'));

  Future<Item> create(int circleId, Json body) async => Item.fromJson(await _api.post<Json>('/circles/$circleId/items', body));

  /// Several items in one request (one transaction, one push).
  Future<List<Item>> createBatch(int circleId, List<Json> items) async => [
        for (final j in await _api.post<List<dynamic>>('/circles/$circleId/items/batch', {'items': items})) Item.fromJson(j as Json),
      ];

  Future<Item> update(int circleId, int itemId, Json body) async =>
      Item.fromJson(await _api.patch<Json>('/circles/$circleId/items/$itemId', body));

  Future<void> cancel(int circleId, int itemId) => _api.delete<Json>('/circles/$circleId/items/$itemId');

  Future<ClaimResult> claim(int circleId, List<int> ids) async {
    final r = await _api.post<Json>('/circles/$circleId/items/claim', {'item_ids': ids});
    return ClaimResult(
      [for (final j in r['claimed'] as List) Item.fromJson(j as Json)],
      [for (final u in (r['unavailable'] as List).cast<Json>()) (u['id'] as int, Person.maybe(u['assignee']))],
    );
  }

  /// The shared list was on screen: its items stop being «новые» and the circle's
  /// «добавил(а)» notifications disappear from all of my phones.
  Future<void> markSeen(int circleId) => _api.post<Json>('/circles/$circleId/seen');

  Future<void> release(int circleId, List<int> ids) =>
      _api.post<List<dynamic>>('/circles/$circleId/items/release', {'item_ids': ids});

  Future<List<Category>> categories(int circleId) async =>
      [for (final j in await _api.get<List<dynamic>>('/circles/$circleId/categories')) Category.fromJson(j as Json)];

  Future<Category> createCategory(int circleId, String name) async =>
      Category.fromJson(await _api.post<Json>('/circles/$circleId/categories', {'name': name}));
}

final itemsRepositoryProvider = Provider((ref) => ItemsRepository(ref.watch(apiClientProvider)));

/// What the shared list has loaded: every urgent and taken item, and the newest
/// [sharedPageSize] × pages of the rest. [hasMore] — older ones are still on the server.
class SharedList {
  const SharedList(this.items, {this.hasMore = false});

  final List<Item> items;
  final bool hasMore;
}

const sharedPageSize = 50;

/// How many not-urgent open items each circle's shared list shows; it grows as the list is
/// scrolled, and a reload (a change by anyone) keeps it, so the list doesn't jump back.
final _sharedWanted = <int, int>{};

/// The shared list (open + already taken) of a circle, loaded page by page: see [loadMoreShared].
final sharedItemsProvider = FutureProvider.autoDispose.family<SharedList, int>((ref, circleId) async {
  final repo = ref.watch(itemsRepositoryProvider);
  final want = _sharedWanted[circleId] ?? sharedPageSize;
  final fixed = Future.wait([repo.all(circleId, status: 'open', urgent: true), repo.all(circleId, status: 'assigned')]);
  final rest = <Item>[];
  int? cursor;
  do {
    final (items, next) = await repo.page(circleId, status: 'open', urgent: false, cursor: cursor, limit: (want - rest.length).clamp(1, 200));
    rest.addAll(items);
    cursor = next;
  } while (cursor != null && rest.length < want);
  final [urgent, taken] = await fixed;
  return SharedList([...urgent, ...rest, ...taken], hasMore: cursor != null);
});

/// The end of the shared list came into view: the next [sharedPageSize] items.
void loadMoreShared(WidgetRef ref, int circleId) {
  _sharedWanted[circleId] = (_sharedWanted[circleId] ?? sharedPageSize) + sharedPageSize;
  ref.invalidate(sharedItemsProvider(circleId));
}

/// The header of the shared list: totals of all of it, not only what is loaded.
final sharedSummaryProvider = FutureProvider.autoDispose.family<ItemsSummary, int>(
  (ref, circleId) => ref.watch(itemsRepositoryProvider).summary(circleId),
);

/// «Мой список»: what I took into work plus my own wishes.
final myItemsProvider = FutureProvider.autoDispose.family<List<Item>, int>(
  (ref, circleId) => ref.watch(itemsRepositoryProvider).list(circleId, mine: true),
);

/// One line of «Мой список» together with the circle it belongs to.
class MyEntry {
  const MyEntry(this.circle, this.item);

  final Circle circle;
  final Item item;
}

/// My family circles («Моё» has no lists), in the order the server gives them.
final familyCirclesProvider = FutureProvider.autoDispose<List<Circle>>((ref) async {
  final circles = await ref.watch(circlesProvider.future);
  return [for (final c in circles) if (!c.isPersonal) c];
});

/// «Мой список» of all my family circles as one list: what I took into work plus my own wishes.
///
/// A circle that can't be read right now (e.g. the owner blocked me for a while) is left out;
/// only when none can be read the error is shown.
final myAllItemsProvider = FutureProvider.autoDispose<List<MyEntry>>((ref) async {
  final circles = await ref.watch(familyCirclesProvider.future);
  final errors = <Object>[];
  final lists = await Future.wait([
    for (final c in circles)
      ref.watch(myItemsProvider(c.id).future).then<List<Item>?>((v) => v, onError: (Object e) {
        errors.add(e);
        return null;
      }),
  ]);
  if (circles.isNotEmpty && lists.every((l) => l == null)) throw errors.first;
  return [
    for (var i = 0; i < circles.length; i++)
      for (final item in lists[i] ?? const <Item>[]) MyEntry(circles[i], item),
  ];
});

final categoriesProvider = FutureProvider.autoDispose.family<List<Category>, int>(
  (ref, circleId) => ref.watch(itemsRepositoryProvider).categories(circleId),
);

/// Refresh both lists after any change.
void invalidateItems(WidgetRef ref, int circleId) {
  ref.invalidate(sharedItemsProvider(circleId));
  ref.invalidate(sharedSummaryProvider(circleId));
  ref.invalidate(myItemsProvider(circleId));
}
