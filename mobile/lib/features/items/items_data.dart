import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/providers.dart';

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

/// The shared list (open + already taken) of a circle.
final sharedItemsProvider = FutureProvider.autoDispose.family<List<Item>, int>(
  (ref, circleId) => ref.watch(itemsRepositoryProvider).list(circleId),
);

/// «Мой список»: what I took into work plus my own wishes.
final myItemsProvider = FutureProvider.autoDispose.family<List<Item>, int>(
  (ref, circleId) => ref.watch(itemsRepositoryProvider).list(circleId, mine: true),
);

final categoriesProvider = FutureProvider.autoDispose.family<List<Category>, int>(
  (ref, circleId) => ref.watch(itemsRepositoryProvider).categories(circleId),
);

/// Refresh both lists after any change.
void invalidateItems(WidgetRef ref, int circleId) {
  ref.invalidate(sharedItemsProvider(circleId));
  ref.invalidate(myItemsProvider(circleId));
}
