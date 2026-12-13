import 'package:dio/dio.dart';
import 'package:tonecraft_core/tonecraft_core.dart';

/// Thin wrapper over [Dio] for the Studio API.
///
/// An auth interceptor attaching the Firebase ID token is added in Phase 1; the
/// client never holds an AI key. All failures are mapped to [Failure] here so
/// callers in the data layer never see a raw [DioException].
class ApiClient {
  ApiClient(this._dio);

  final Dio _dio;

  Future<Result<Map<String, dynamic>>> getJson(String path) async {
    return _asJson(() => _dio.get<dynamic>(path));
  }

  Future<Result<Map<String, dynamic>>> postJson(
    String path, {
    Map<String, dynamic>? body,

    /// Override the default receive timeout for long generations (frames,
    /// video clips) that legitimately take minutes.
    Duration? receiveTimeout,
  }) async {
    return _asJson(
      () => _dio.post<dynamic>(
        path,
        data: body,
        options: receiveTimeout == null
            ? null
            : Options(receiveTimeout: receiveTimeout),
      ),
    );
  }

  Future<Result<Map<String, dynamic>>> deleteJson(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    return _asJson(() => _dio.delete<dynamic>(path, data: body));
  }

  Future<Result<Map<String, dynamic>>> _asJson(
    Future<Response<dynamic>> Function() send,
  ) async {
    try {
      final res = await send();
      final data = res.data;
      if (data is Map<String, dynamic>) return Result.ok(data);
      return const Result.err(
        ServerFailure(
          'Malformed response from studio server.',
          code: 'bad_response',
        ),
      );
    } on DioException catch (e) {
      return Result.err(_mapError(e));
    } catch (e) {
      return Result.err(UnexpectedFailure('$e'));
    }
  }

  Failure _mapError(DioException e) {
    final status = e.response?.statusCode;
    final body = e.response?.data;
    final serverMsg = body is Map && body['error'] is String
        ? body['error'] as String
        : null;
    final code = body is Map && body['code'] is String
        ? body['code'] as String
        : null;

    return switch (status) {
      401 || 403 => AuthFailure(serverMsg ?? 'Not authorized.', code: code),
      null => NetworkFailure(
        'Could not reach the studio server. Check your connection.',
        cause: e,
      ),
      _ => ServerFailure(
        serverMsg ?? 'Studio server error (HTTP $status).',
        code: code,
        status: status,
        cause: e,
      ),
    };
  }
}
