import 'package:flutter_test/flutter_test.dart';
import 'package:tonecraft_domain/tonecraft_domain.dart';
import 'package:tonecraft_app/features/admin/data/allowed_user_dto.dart';

void main() {
  test('fromContract decodes the backend shape, defaulting unknown role', () {
    final u = AllowedUserDto.fromContract({
      'email': 'A@Example.com',
      'role': 'creator',
      'active': true,
      'note': '  VIP  ',
    });
    expect(u.email, 'a@example.com');
    expect(u.role, UserRole.creator);
    expect(u.active, isTrue);
    expect(u.note, 'VIP');

    final viewer = AllowedUserDto.fromContract({
      'email': 'b@example.com',
      'role': 'something-else',
      'active': false,
      'note': '',
    });
    expect(viewer.role, UserRole.viewer); // unknown → viewer
    expect(viewer.active, isFalse);
    expect(viewer.note, isNull); // empty note dropped
  });

  test('toUpsertBody emits the wire contract and omits an empty note', () {
    const withNote = AllowedUser(
      email: 'C@Example.com',
      role: UserRole.viewer,
      active: false,
      note: ' hello ',
    );
    expect(AllowedUserDto.toUpsertBody(withNote), {
      'email': 'c@example.com',
      'role': 'viewer',
      'active': false,
      'note': 'hello',
    });

    const noNote = AllowedUser(email: 'd@example.com', role: UserRole.creator);
    final body = AllowedUserDto.toUpsertBody(noNote);
    expect(body.containsKey('note'), isFalse);
    expect(body['active'], isTrue);
    expect(body['role'], 'creator');
  });
}
