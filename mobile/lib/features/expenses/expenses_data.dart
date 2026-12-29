import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/api/api_error.dart';
import '../../core/models.dart';
import '../../core/paging/paged.dart';
import '../../core/providers.dart';

class CheckoutResult {
  const CheckoutResult(this.expense, this.returnedIds);

  final Expense expense;
  final List<int> returnedIds;
}

class MultiCheckoutResult {
  const MultiCheckoutResult(this.expenses, this.returnedIds);

  /// One per circle that bought something.
  final List<Expense> expenses;
  final List<int> returnedIds;
}

class ExpensesRepository {
  ExpensesRepository(this._api);

  final ApiClient _api;

  Future<CheckoutResult> checkout(int circleId, Json body) async {
    final r = await _api.post<Json>('/circles/$circleId/expenses/checkout', body);
    return CheckoutResult(Expense.fromJson(r['expense'] as Json), (r['returned_item_ids'] as List).cast<int>());
  }

  /// «Мой список» from several circles: one trip, one expense per circle.
  Future<MultiCheckoutResult> checkoutMany(Json body) async {
    final r = await _api.post<Json>('/me/checkout', body);
    return MultiCheckoutResult(
      [for (final j in r['expenses'] as List) Expense.fromJson(j as Json)],
      (r['returned_item_ids'] as List).cast<int>(),
    );
  }

  /// One page of receipts, newest first; [cursor] is the previous page's `next_cursor`.
  Future<PageResult<Expense>> list(int circleId, {DateTime? from, DateTime? to, int? cursor, int limit = 30}) async {
    final r = await _api.get<Json>('/circles/$circleId/expenses', query: {
      if (from != null) 'date_from': from.toUtc().toIso8601String(),
      if (to != null) 'date_to': to.toUtc().toIso8601String(),
      if (cursor != null) 'cursor': cursor,
      'limit': limit,
    });
    return PageResult([for (final j in r['items'] as List) Expense.fromJson(j as Json)], r['next_cursor'] as int?);
  }

  Future<Expense> get(int circleId, int expenseId) async => Expense.fromJson(await _api.get<Json>('/circles/$circleId/expenses/$expenseId'));

  /// «Что купили»: every bought item of the period, with the filter's conditions.
  /// [limit] null — every row at once (for the view grouped by name).
  Future<Purchases> purchases(int circleId, DateTime from, DateTime to, PurchaseFilter f, {int offset = 0, int? limit}) async => Purchases.fromJson(
        await _api.get<Json>('/circles/$circleId/reports/purchases', query: {
          if (offset > 0) 'offset': offset,
          if (limit != null) 'limit': limit,
          'date_from': from.toUtc().toIso8601String(),
          'date_to': to.toUtc().toIso8601String(),
          if (f.categoryId != null) 'category_id': f.categoryId,
          if (f.uncategorized) 'uncategorized': true,
          if (f.paidBy != null) 'paid_by': f.paidBy,
          if (f.itemType != null) 'item_type': f.itemType,
          if (f.query.trim().isNotEmpty) 'q': f.query.trim(),
        }),
      );

  Future<void> delete(int circleId, int expenseId) => _api.delete<Json>('/circles/$circleId/expenses/$expenseId');

  Future<void> uploadReceipt(int circleId, int expenseId, String path) async {
    try {
      await _api.dio.put<Json>(
        '/circles/$circleId/expenses/$expenseId/receipt',
        data: FormData.fromMap({'file': await MultipartFile.fromFile(path)}),
      );
    } catch (e) {
      throw ApiError.from(e);
    }
  }

  Future<ReportSummary> summary(int circleId, DateTime from, DateTime to) async => ReportSummary.fromJson(
        await _api.get<Json>('/circles/$circleId/reports/summary', query: {
          'date_from': from.toUtc().toIso8601String(),
          'date_to': to.toUtc().toIso8601String(),
        }),
      );

  /// Full URL of the CSV export (opened through the API client with auth).
  Future<String> exportCsv(int circleId, DateTime from, DateTime to) async {
    try {
      final r = await _api.dio.get<String>(
        '/circles/$circleId/reports/export.csv',
        queryParameters: {'date_from': from.toUtc().toIso8601String(), 'date_to': to.toUtc().toIso8601String()},
        options: Options(responseType: ResponseType.plain),
      );
      return r.data ?? '';
    } catch (e) {
      throw ApiError.from(e);
    }
  }
}

final expensesRepositoryProvider = Provider((ref) => ExpensesRepository(ref.watch(apiClientProvider)));

enum ReportPeriod { day, week, month, custom }

class ReportRange {
  const ReportRange(this.period, this.from, this.to);

  final ReportPeriod period;
  final DateTime from;
  final DateTime to;

  static ReportRange of(ReportPeriod period) {
    final now = DateTime.now();
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    return switch (period) {
      ReportPeriod.day => ReportRange(period, DateTime(now.year, now.month, now.day), tomorrow),
      ReportPeriod.week => ReportRange(period, DateTime(now.year, now.month, now.day - 6), tomorrow),
      ReportPeriod.month => ReportRange(period, DateTime(now.year, now.month), tomorrow),
      ReportPeriod.custom => ReportRange(period, DateTime(now.year, now.month), tomorrow),
    };
  }

  @override
  bool operator ==(Object other) => other is ReportRange && other.from == from && other.to == to && other.period == period;

  @override
  int get hashCode => Object.hash(period, from, to);
}

final reportSummaryProvider = FutureProvider.autoDispose.family<ReportSummary, (int, ReportRange)>(
  (ref, args) => ref.watch(expensesRepositoryProvider).summary(args.$1, args.$2.from, args.$2.to),
);

/// Receipts of a circle for a period, loaded page by page as the list is scrolled.
class ExpensesPaged extends PagedNotifier<Expense, (int, ReportRange)> {
  @override
  Future<PageResult<Expense>> fetchPage((int, ReportRange) arg, Object? next) =>
      ref.read(expensesRepositoryProvider).list(arg.$1, from: arg.$2.from, to: arg.$2.to, cursor: next as int?);
}

final expensesListProvider =
    NotifierProvider.autoDispose.family<ExpensesPaged, PagedState<Expense>, (int, ReportRange)>(ExpensesPaged.new);

/// Conditions of «Что купили». Equal filters share one request.
class PurchaseFilter {
  const PurchaseFilter({this.categoryId, this.uncategorized = false, this.paidBy, this.itemType, this.query = ''});

  final int? categoryId;
  final bool uncategorized;
  final int? paidBy;

  /// product / service / null — all.
  final String? itemType;
  final String query;

  PurchaseFilter copyWith({int? paidBy, bool clearPaidBy = false, String? itemType, bool clearType = false, String? query}) => PurchaseFilter(
        categoryId: categoryId,
        uncategorized: uncategorized,
        paidBy: clearPaidBy ? null : (paidBy ?? this.paidBy),
        itemType: clearType ? null : (itemType ?? this.itemType),
        query: query ?? this.query,
      );

  @override
  bool operator ==(Object other) =>
      other is PurchaseFilter &&
      other.categoryId == categoryId &&
      other.uncategorized == uncategorized &&
      other.paidBy == paidBy &&
      other.itemType == itemType &&
      other.query == query;

  @override
  int get hashCode => Object.hash(categoryId, uncategorized, paidBy, itemType, query);
}

/// «Что купили» all at once: for the view grouped by name.
final purchasesProvider = FutureProvider.autoDispose.family<Purchases, (int, ReportRange, PurchaseFilter)>(
  (ref, args) => ref.watch(expensesRepositoryProvider).purchases(args.$1, args.$2.from, args.$2.to, args.$3),
);

/// «Что купили» page by page; [PagedState.meta] is the first page with the totals of all rows.
class PurchasesPaged extends PagedNotifier<PurchaseRow, (int, ReportRange, PurchaseFilter)> {
  static const pageSize = 40;

  @override
  Future<PageResult<PurchaseRow>> fetchPage((int, ReportRange, PurchaseFilter) arg, Object? next) async {
    final p = await ref
        .read(expensesRepositoryProvider)
        .purchases(arg.$1, arg.$2.from, arg.$2.to, arg.$3, offset: next as int? ?? 0, limit: pageSize);
    return PageResult(p.items, p.nextOffset, meta: p);
  }
}

final purchasesPagedProvider = NotifierProvider.autoDispose
    .family<PurchasesPaged, PagedState<PurchaseRow>, (int, ReportRange, PurchaseFilter)>(PurchasesPaged.new);

final expenseProvider = FutureProvider.autoDispose.family<Expense, (int, int)>(
  (ref, args) => ref.watch(expensesRepositoryProvider).get(args.$1, args.$2),
);
