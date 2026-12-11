import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// Uploads audio bytes to Firebase Storage under the owner's namespace and
/// returns a download URL. Storage rules enforce ownership (see storage.rules).
class FirebaseAudioUploader implements AudioUploader {
  FirebaseAudioUploader(this._storage);

  final FirebaseStorage _storage;

  @override
  Future<Result<String>> upload({
    required Uint8List bytes,
    required String ownerId,
    required String projectId,
    required String filename,
    required String contentType,
  }) async {
    try {
      final ref = _storage.ref().child('audio/$ownerId/$projectId/$filename');
      await ref.putData(bytes, SettableMetadata(contentType: contentType));
      final url = await ref.getDownloadURL();
      return Result.ok(url);
    } on FirebaseException catch (e) {
      return Result.err(
        ServerFailure(
          e.message ?? 'Could not upload the audio file.',
          code: e.code,
          cause: e,
        ),
      );
    } catch (e) {
      return Result.err(UnexpectedFailure('$e'));
    }
  }
}
