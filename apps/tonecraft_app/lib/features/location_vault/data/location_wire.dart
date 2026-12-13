import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Returns the owner's current locations (Global + project-scoped). Injected
/// into the API repositories so the domain ports stay unchanged.
typedef LocationSupplier = List<Location> Function();

List<Location> noLocations() => const [];

/// Wire shape the Functions accept as `locations` (see API_CONTRACT).
List<Map<String, Object?>> locationsToWire(Iterable<Location> locations) => [
  for (final l in locations)
    {
      'name': l.name,
      'tag': l.tag,
      'description': l.description,
      'referenceImages': l.referenceImages,
    },
];
