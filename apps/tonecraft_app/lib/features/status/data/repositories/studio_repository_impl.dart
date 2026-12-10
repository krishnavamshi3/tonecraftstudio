import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

import '../../../../core/network/api_client.dart';
import '../dtos/studio_status_dto.dart';

/// Data-layer implementation of the [StudioRepository] port.
/// Talks to the Functions API via [ApiClient]; the domain never knows how.
class StudioRepositoryImpl implements StudioRepository {
  StudioRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<Result<StudioStatus>> getStatus() async {
    final res = await _api.getJson('/status');
    return res.flatMap((json) {
      try {
        return Result.ok(StudioStatusDto.fromJson(json).toDomain());
      } catch (e) {
        return Result.err(
          ServerFailure('Could not parse studio status.', cause: e),
        );
      }
    });
  }
}
