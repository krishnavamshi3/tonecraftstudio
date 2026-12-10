import 'package:equatable/equatable.dart';

/// An authenticated identity (from Firebase Auth / Google sign-in). Pure domain
/// value — no Firebase types leak in here.
class AuthUser extends Equatable {
  const AuthUser({
    required this.uid,
    required this.email,
    required this.emailVerified,
    this.displayName,
    this.photoUrl,
  });

  final String uid;
  final String email;
  final bool emailVerified;
  final String? displayName;
  final String? photoUrl;

  String get emailLower => email.toLowerCase();

  @override
  List<Object?> get props => [uid, email, emailVerified, displayName, photoUrl];
}
