import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Uploads a character gallery image to Firebase Storage under the owner's
/// namespace (`characters/{uid}/{characterId}/...`; see storage.rules).
class FirebaseCharacterImageUploader implements CharacterImageUploader {
  FirebaseCharacterImageUploader(this._storage, {this.folder = 'characters'});

  final FirebaseStorage _storage;

  /// Storage root: 'characters' (default) or 'locations' (same owner rules).
  final String folder;

  @override
  Future<Result<String>> upload({
    required Uint8List bytes,
    required String ownerId,
    required String characterId,
    required CharacterImageView view,
    required String contentType,
  }) async {
    try {
      // A timestamp in the name busts CDN/image caches when a view is replaced.
      final name = '${view.wire}_${DateTime.now().millisecondsSinceEpoch}';
      final ref = _storage.ref().child('$folder/$ownerId/$characterId/$name');
      await ref.putData(bytes, SettableMetadata(contentType: contentType));
      return Result.ok(await ref.getDownloadURL());
    } on FirebaseException catch (e) {
      return Result.err(
        ServerFailure(
          e.message ?? 'Could not upload the image.',
          code: e.code,
          cause: e,
        ),
      );
    } catch (e) {
      return Result.err(UnexpectedFailure('$e'));
    }
  }
}
