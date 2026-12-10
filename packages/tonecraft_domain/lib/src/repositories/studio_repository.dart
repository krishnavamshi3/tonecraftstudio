import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/studio_status.dart';

/// Port for studio-level queries. Implemented in the client's data layer
/// (against the Functions API) — the domain never knows how.
abstract interface class StudioRepository {
  /// Fetch backend health + active model configuration.
  Future<Result<StudioStatus>> getStatus();
}
