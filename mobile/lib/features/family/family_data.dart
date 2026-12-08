import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/providers.dart';

/// Suggestions, repeating items, budget and «кто кому должен».
class FamilyRepository {
  FamilyRepository(this._api);

  final ApiClient _api;

  Future<List<Suggestion>> suggestions(int circleId) async => [
        for (final j in await _api.get<List<dynamic>>('/circles/$circleId/items/suggestions', query: {'limit': 50}))
          Suggestion.fromJson(j as Json),
      ];

  Future<String> syncVersion(int circleId) async => (await _api.get<Json>('/circles/$circleId/sync'))['version'] as String;

  Future<List<RecurringRule>> recurring(int circleId) async => [
        for (final j in await _api.get<List<dynamic>>('/circles/$circleId/recurring')) RecurringRule.fromJson(j as Json),
      ];

  Future<void> createRecurring(int circleId, Json body) => _api.post<Json>('/circles/$circleId/recurring', body);

  Future<void> updateRecurring(int circleId, int id, Json body) => _api.patch<Json>('/circles/$circleId/recurring/$id', body);

  Future<void> deleteRecurring(int circleId, int id) => _api.delete<Json>('/circles/$circleId/recurring/$id');

  Future<Budget> budget(int circleId) async => Budget.fromJson(await _api.get<Json>('/circles/$circleId/budget'));

  Future<Balances> balances(int circleId) async => Balances.fromJson(await _api.get<Json>('/circles/$circleId/balances'));

  Future<void> settle(int circleId, {required int toUserId, int? fromUserId, required String amount, String? note}) =>
      _api.post<Json>('/circles/$circleId/settlements', {
        'to_user_id': toUserId,
        if (fromUserId != null) 'from_user_id': fromUserId,
        'amount': amount,
        if (note != null && note.isNotEmpty) 'note': note,
      });

  Future<void> deleteSettlement(int circleId, int id) => _api.delete<Json>('/circles/$circleId/settlements/$id');

  /// Owner only: monthly budget (null clears it) and the «кто кому должен» switch.
  Future<void> updateCircle(int circleId, Json body) => _api.patch<Json>('/circles/$circleId', body);
}

final familyRepositoryProvider = Provider((ref) => FamilyRepository(ref.watch(apiClientProvider)));

final suggestionsProvider = FutureProvider.autoDispose.family<List<Suggestion>, int>(
  (ref, circleId) => ref.watch(familyRepositoryProvider).suggestions(circleId),
);

final recurringProvider = FutureProvider.autoDispose.family<List<RecurringRule>, int>(
  (ref, circleId) => ref.watch(familyRepositoryProvider).recurring(circleId),
);

final budgetProvider = FutureProvider.autoDispose.family<Budget, int>(
  (ref, circleId) => ref.watch(familyRepositoryProvider).budget(circleId),
);

final balancesProvider = FutureProvider.autoDispose.family<Balances, int>(
  (ref, circleId) => ref.watch(familyRepositoryProvider).balances(circleId),
);
