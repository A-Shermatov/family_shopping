import 'package:dio/dio.dart';
import 'package:family_shopping/core/api/api_error.dart';
import 'package:flutter_test/flutter_test.dart';

DioException _response(int status, Object? data) {
  final options = RequestOptions(path: '/x');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(requestOptions: options, statusCode: status, data: data),
  );
}

void main() {
  test('the server\'s own message comes first', () {
    final e = ApiError.from(_response(422, {
      'error': {'code': 'validation_error', 'message': 'Сумма: должно быть больше 0'},
      'detail': [
        {'msg': 'Input should be greater than 0'},
      ],
    }));
    expect(e.message, 'Сумма: должно быть больше 0');
  });

  test('nothing in English reaches the screen', () {
    expect(ApiError.from(_response(502, '<html>Bad Gateway</html>')).message, 'Ошибка на сервере. Попробуйте ещё раз');
    expect(ApiError.from(_response(404, null)).message, 'Не найдено');
    expect(ApiError.from(DioException(requestOptions: RequestOptions(path: '/x'), error: Exception('Failed host lookup'))).message,
        'Нет связи с сервером. Проверьте интернет.');
    expect(ApiError.from(const FormatException('Unexpected character')).message, 'Что-то пошло не так. Попробуйте ещё раз');
  });
}
