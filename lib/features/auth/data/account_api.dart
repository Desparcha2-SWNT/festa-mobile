import 'package:dio/dio.dart';

import '../../../core/network/api_exception.dart';

/// Operaciones de la cuenta propia en auth-service que exigen sesión (`/api/auth/me`).
class AccountApi {
  AccountApi(this._dio);

  final Dio _dio;

  /// Elimina la cuenta de quien tiene la sesión (`DELETE /api/auth/me`, 204). auth-service publica
  /// `account.deleted` y cada servicio borra o anonimiza lo suyo (derecho de supresión, Ley 1581).
  Future<void> deleteMe() async {
    try {
      await _dio.delete<void>('/api/auth/me');
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}
