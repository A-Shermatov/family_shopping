import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/models.dart';
import '../../core/paging/paged.dart';
import '../../core/providers.dart';
import '../../core/ui_remote/ui_bundle.dart';
import '../../core/ui_remote/ui_screen.dart';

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

  /// One page of expenses, the latest operation first; [cursor] is the previous page's `next_cursor`.
  Future<PageResult<Expense>> recent(int circleId, {int? cursor, int limit = 30}) async {
    final r = await _api.get<Json>('/circles/$circleId/expenses', query: {'limit': limit, if (cursor != null) 'cursor': cursor});
    return PageResult([for (final j in r['items'] as List) Expense.fromJson(j as Json)], r['next_cursor'] as int?);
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

  /// One page of money that came in, the latest first; [cursor] is the previous page's `next_cursor`.
  Future<PageResult<Income>> recentIncomes(int circleId, {int? cursor, int limit = 30}) async {
    final r = await _api.get<Json>('/circles/$circleId/incomes', query: {'limit': limit, if (cursor != null) 'cursor': cursor});
    return PageResult([for (final j in r['items'] as List) Income.fromJson(j as Json)], r['next_cursor'] as int?);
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

/// How many entries «Обзор» loads at a time: the feed block's «limit» from the admin panel (30 built in).
int _feedPageSize(Ref ref) {
  final screen = ref.read(uiBundleProvider).screens['personal_home'] ?? UiScreen.personalHome;
  for (final b in screen.blocks) {
    if (b.type == 'feed') return b.number('limit', fallback: 30, min: 1, max: 60);
  }
  return 30;
}

/// «Обзор» → «Расходы»: page by page as the feed is scrolled.
class RecentExpenses extends PagedNotifier<Expense, int> {
  @override
  Future<PageResult<Expense>> fetchPage(int circleId, Object? next) =>
      ref.read(personalRepositoryProvider).recent(circleId, cursor: next as int?, limit: _feedPageSize(ref));
}

final recentExpensesProvider = NotifierProvider.autoDispose.family<RecentExpenses, PagedState<Expense>, int>(RecentExpenses.new);

/// null — the current month; otherwise 'YYYY-MM'.
final spendingProvider = FutureProvider.autoDispose.family<Spending, String?>(
  (ref, month) => ref.watch(personalRepositoryProvider).spending(month),
);

/// «Моё» only: Зарплата, Подарок, Долг, Другое and the user's own sources.
final incomeSourcesProvider = FutureProvider.autoDispose.family<List<IncomeSource>, int>(
  (ref, circleId) => ref.watch(personalRepositoryProvider).incomeSources(circleId),
);

/// «Обзор» → «Приходы»: page by page as the feed is scrolled.
class RecentIncomes extends PagedNotifier<Income, int> {
  @override
  Future<PageResult<Income>> fetchPage(int circleId, Object? next) =>
      ref.read(personalRepositoryProvider).recentIncomes(circleId, cursor: next as int?, limit: _feedPageSize(ref));
}

final recentIncomesProvider = NotifierProvider.autoDispose.family<RecentIncomes, PagedState<Income>, int>(RecentIncomes.new);

/// Which list «Обзор» shows: false — «Расходы», true — «Приходы». Kept while the app runs.
final personalFeedIncomesProvider = StateProvider<bool>((ref) => false);

/// «Моё» only: what is left and this month's in and out.
final incomeBalanceProvider = FutureProvider.autoDispose.family<IncomeBalance, int>(
  (ref, circleId) => ref.watch(personalRepositoryProvider).balance(circleId),
);
