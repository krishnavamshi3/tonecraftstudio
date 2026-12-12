import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../core/network/api_client.dart';
import 'allowed_user_dto.dart';

/// Admin allowlist management via the server-side `admin_allowlist` Function.
/// The Function is admin-gated (it verifies the caller is the studio admin and
/// validates every field), so the client never writes `/allowedUsers` directly.
/// GET → list, POST → invite/pause/resume/edit, DELETE → revoke.
class ApiAdminAllowlistRepository implements AdminAllowlistRepository {
  ApiAdminAllowlistRepository(this._api);

  final ApiClient _api;

  static const _endpoint = 'admin_allowlist';

  @override
  Future<Result<List<AllowedUser>>> listAllowedUsers() async {
    final res = await _api.getJson(_endpoint);
    return res.flatMap((json) {
      final raw = json['users'];
      if (raw is! List) {
        return const Result.err(
          ServerFailure('Malformed allowlist response.', code: 'bad_response'),
        );
      }
      final users = raw
          .whereType<Map>()
          .map((m) => AllowedUserDto.fromContract(m.cast<String, dynamic>()))
          .toList(growable: false);
      return Result.ok(users);
    });
  }

  @override
  Future<Result<AllowedUser>> upsertAllowedUser(AllowedUser user) async {
    final res = await _api.postJson(
      _endpoint,
      body: AllowedUserDto.toUpsertBody(user),
    );
    return res.flatMap((json) {
      final raw = json['user'];
      if (raw is! Map) {
        return const Result.err(
          ServerFailure(
            'Allowlist update returned no user.',
            code: 'bad_response',
          ),
        );
      }
      return Result.ok(
        AllowedUserDto.fromContract(raw.cast<String, dynamic>()),
      );
    });
  }

  @override
  Future<Result<void>> removeAllowedUser(String email) async {
    final res = await _api.deleteJson(
      _endpoint,
      body: {'email': email.trim().toLowerCase()},
    );
    return res.map<void>((_) {});
  }
}
