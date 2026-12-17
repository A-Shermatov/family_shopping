import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/providers.dart';

/// «Моё», categories created on the spot, one-tap expenses, money coming in and «всё моё».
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

  Future<List<IncomeSource>> incomeSources(int circleId) async => [
        for (final j in await _api.get<List<dynamic>>('/circles/$circleId/income-sources')) IncomeSource.fromJson(j as Json),
      ];

  Future<IncomeSource> createIncomeSource(int circleId, String name, {String? icon}) async => IncomeSource.fromJson(
        await _api.post<Json>('/circles/$circleId/income-sources', {'name': name, if (icon != null) 'icon': icon}),
      );

  Future<void> archiveIncomeSource(int circleId, int id) => _api.delete<Json>('/circles/$circleId/income-sources/$id');

  Future<Income> addIncome(int circleId, Json body) async =>
      Income.fromJson(await _api.post<Json>('/circles/$circleId/incomes', body));

  Future<void> deleteIncome(int circleId, int id) => _api.delete<Json>('/circles/$circleId/incomes/$id');

  Future<List<Income>> recentIncomes(int circleId) async {
    final r = await _api.get<Json>('/circles/$circleId/incomes', query: {'limit': 50});
    return [for (final j in r['items'] as List) Income.fromJson(j as Json)];
  }

  Future<IncomeBalance> balance(int circleId) async =>
      IncomeBalance.fromJson(await _api.get<Json>('/circles/$circleId/balance'));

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

/// «Моё» only: Зарплата, Подарок, Долг, Другое and the user's own sources.
final incomeSourcesProvider = FutureProvider.autoDispose.family<List<IncomeSource>, int>(
  (ref, circleId) => ref.watch(personalRepositoryProvider).incomeSources(circleId),
);

final recentIncomesProvider = FutureProvider.autoDispose.family<List<Income>, int>(
  (ref, circleId) => ref.watch(personalRepositoryProvider).recentIncomes(circleId),
);

/// «Моё» only: what is left and this month's in and out.
final incomeBalanceProvider = FutureProvider.autoDispose.family<IncomeBalance, int>(
  (ref, circleId) => ref.watch(personalRepositoryProvider).balance(circleId),
);
