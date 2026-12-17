import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/providers.dart';

/// «Моё», categories created on the spot, one-tap expenses and «всё моё».
class PersonalRepository {
  PersonalRepository(this._api);

  final ApiClient _api;

  /// Returns «Моё», creating it the first time; [fromCircleId] turns a solo circle into it.
  Future<Circle> personal({String currency = 'TJS', int? fromCircleId}) async => Circle.fromJson(
        await _api.post<Json>('/circles/personal', {
          'currency': currency,
          if (fromCircleId != null) 'from_circle_id': fromCircleId,
        }),
      );

  Future<Expense> addExpense(int circleId, Json body) async =>
      Expense.fromJson(await _api.post<Json>('/circles/$circleId/expenses', body));

  Future<Category> createCategory(int circleId, Json body) async =>
      Category.fromJson(await _api.post<Json>('/circles/$circleId/categories', body));

  Future<Category> updateCategory(int circleId, int id, Json body) async =>
      Category.fromJson(await _api.patch<Json>('/circles/$circleId/categories/$id', body));

  Future<void> archiveCategory(int circleId, int id) => _api.delete<Json>('/circles/$circleId/categories/$id');

  Future<List<QuickButton>> quickButtons(int circleId) async => [
        for (final j in await _api.get<List<dynamic>>('/circles/$circleId/quick-buttons')) QuickButton.fromJson(j as Json),
      ];

  Future<void> createQuickButton(int circleId, {required String title, required String amount, int? categoryId}) =>
      _api.post<Json>('/circles/$circleId/quick-buttons', {'title': title, 'amount': amount, 'category_id': categoryId});

  Future<void> deleteQuickButton(int circleId, int id) => _api.delete<Json>('/circles/$circleId/quick-buttons/$id');

  Future<Expense> useQuickButton(int circleId, int id) async =>
      Expense.fromJson(await _api.post<Json>('/circles/$circleId/quick-buttons/$id/use', {}));

  Future<List<Expense>> recent(int circleId) async {
    final r = await _api.get<Json>('/circles/$circleId/expenses', query: {'limit': 50});
    return [for (final j in r['items'] as List) Expense.fromJson(j as Json)];
  }

  Future<Spending> spending(String? month) async =>
      Spending.fromJson(await _api.get<Json>('/me/spending', query: {if (month != null) 'month': month}));
}

final personalRepositoryProvider = Provider((ref) => PersonalRepository(ref.watch(apiClientProvider)));

final quickButtonsProvider = FutureProvider.autoDispose.family<List<QuickButton>, int>(
  (ref, circleId) => ref.watch(personalRepositoryProvider).quickButtons(circleId),
);

final recentExpensesProvider = FutureProvider.autoDispose.family<List<Expense>, int>(
  (ref, circleId) => ref.watch(personalRepositoryProvider).recent(circleId),
);

/// null — the current month; otherwise 'YYYY-MM'.
final spendingProvider = FutureProvider.autoDispose.family<Spending, String?>(
  (ref, month) => ref.watch(personalRepositoryProvider).spending(month),
);
