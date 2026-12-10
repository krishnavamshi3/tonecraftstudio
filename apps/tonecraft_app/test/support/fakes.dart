import 'package:tonecraft_core/tonecraft_core.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';

/// In-memory [AuthRepository] for tests.
class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({this.user, this.signInResult});

  AuthUser? user;
  Result<AuthUser>? signInResult;

  @override
  Stream<AuthUser?> authStateChanges() => Stream.value(user);

  @override
  AuthUser? get currentUser => user;

  @override
  Future<Result<AuthUser>> signInWithGoogle() async {
    final result = signInResult ??
        const Result.err(AuthFailure('no result configured'));
    if (result case Ok<AuthUser>(:final value)) user = value;
    return result;
  }

  @override
  Future<Result<void>> signOut() async {
    user = null;
    return const Result.ok(null);
  }

  @override
  Future<Result<String>> idToken({bool forceRefresh = false}) async =>
      const Result.ok('fake-token');
}

/// In-memory [CharacterRepository] that records writes.
class FakeCharacterRepository implements CharacterRepository {
  final List<Character> created = [];
  final List<String> deleted = [];

  @override
  Future<Result<Character>> createCharacter(Character character) async {
    created.add(character);
    return Result.ok(character);
  }

  @override
  Future<Result<void>> deleteCharacter(String id) async {
    deleted.add(id);
    return const Result.ok(null);
  }

  @override
  Future<Result<List<Character>>> listCharacters(String ownerId) async =>
      Result.ok(created.where((c) => c.ownerId == ownerId).toList());

  @override
  Stream<List<Character>> watchCharacters(String ownerId) =>
      Stream.value(created.where((c) => c.ownerId == ownerId).toList());

  @override
  Future<Result<Character>> updateCharacter(Character character) async {
    return Result.ok(character);
  }
}

const tUser = AuthUser(
  uid: 'uid-1',
  email: 'creator@example.com',
  emailVerified: true,
  displayName: 'Creator',
);
