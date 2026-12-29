import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// An error from the API in the backend's `{"error": {"code", "message", "details"}}` shape.
class ApiError implements Exception {
  const ApiError(this.code, this.message, {this.status, this.details = const {}});

  final String code;
  final String message;
  final int? status;
  final Map<String, dynamic> details;

  factory ApiError.from(Object error) {
    if (error is ApiError) return error;
    if (error is DioException) {
      final data = error.response?.data;
      final status = error.response?.statusCode;
      if (data is Map && data['error'] is Map) {
        final e = (data['error'] as Map).cast<String, dynamic>();
        return ApiError(
          e['code'] as String? ?? 'error',
          e['message'] as String? ?? 'Ошибка',
          status: status,
          details: (e['details'] as Map?)?.cast<String, dynamic>() ?? const {},
        );
      }
      if (data is Map && data['detail'] is List) {
        // FastAPI validation error (422).
        final first = (data['detail'] as List).firstOrNull;
        final msg = first is Map ? first['msg']?.toString() : null;
        return ApiError('validation_error', msg ?? 'Проверьте введённые данные', status: status);
      }
      switch (error.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.connectionError:
          return const ApiError('network', 'Нет связи с сервером. Проверьте интернет.');
        case DioExceptionType.badCertificate:
          return const ApiError('network', 'Небезопасное соединение с сервером');
        case DioExceptionType.cancel:
          return const ApiError('cancelled', 'Запрос отменён');
        case DioExceptionType.badResponse:
          return ApiError('http_$status', _httpMessage(status), status: status);
        default:
          if (status == null) return const ApiError('network', 'Нет связи с сервером. Проверьте интернет.');
          return ApiError('http_$status', _httpMessage(status), status: status);
      }
    }
    // Anything else is a slip of the app, not something to show in English.
    debugPrint('Unexpected error: $error');
    return const ApiError('unknown', 'Что-то пошло не так. Попробуйте ещё раз');
  }

  static String _httpMessage(int? status) => switch (status) {
        401 => 'Войдите снова',
        403 => 'Нет доступа',
        404 => 'Не найдено',
        413 => 'Слишком большой файл',
        429 => 'Слишком много запросов. Подождите немного',
        final s? when s >= 500 => 'Ошибка на сервере. Попробуйте ещё раз',
        _ => 'Ошибка сервера (${status ?? '—'})',
      };

  @override
  String toString() => message;
}
