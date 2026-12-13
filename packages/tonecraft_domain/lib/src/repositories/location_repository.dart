import 'package:tonecraft_core/tonecraft_core.dart';

import '../entities/location.dart';

/// Port for reusable locations. CRUD runs client-side against Firestore
/// (ownership enforced by rules), mirroring [CharacterRepository].
abstract interface class LocationRepository {
  /// Live stream of the owner's locations (Global + project-scoped).
  Stream<List<Location>> watchLocations(String ownerId);

  Future<Result<Location>> createLocation(Location location);

  Future<Result<Location>> updateLocation(Location location);

  Future<Result<void>> deleteLocation(String id);
}
