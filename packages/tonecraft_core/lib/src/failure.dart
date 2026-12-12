import 'package:equatable/equatable.dart';

/// Base type for every expected error in the system.
///
/// Infrastructure maps exceptions (network, Firebase, provider SDKs) into these
/// typed failures at the data/adapter boundary. Domain and presentation reason
/// about [Failure] values, never raw exceptions.
sealed class Failure extends Equatable {
  const Failure(this.message, {this.code, this.cause});

  /// Human-readable, surfaceable message.
  final String message;

  /// Stable machine code (e.g. `permission_denied`, `budget_exceeded`).
  final String? code;

  /// Optional underlying cause (not surfaced to users).
  final Object? cause;

  @override
  List<Object?> get props => [runtimeType, message, code];

  @override
  String toString() => '$runtimeType(code: $code, message: $message)';
}

/// Network / transport problem talking to the Studio API.
final class NetworkFailure extends Failure {
  const NetworkFailure(super.message, {super.code, super.cause});
}

/// Server returned an error response (mapped from `{error, code}`).
final class ServerFailure extends Failure {
  const ServerFailure(super.message, {super.code, super.cause, this.status});

  /// HTTP status code, when known.
  final int? status;

  @override
  List<Object?> get props => [...super.props, status];
}

/// The user is not signed in, token invalid, or not on the allowlist.
final class AuthFailure extends Failure {
  const AuthFailure(super.message, {super.code, super.cause});
}

/// Caller lacks permission for the resource (ownership / rules).
final class PermissionFailure extends Failure {
  const PermissionFailure(super.message, {super.code, super.cause});
}

/// A per-project credit budget would be exceeded by the requested action.
final class BudgetFailure extends Failure {
  const BudgetFailure(super.message, {super.code, super.cause});
}

/// Input failed validation before any side effect.
final class ValidationFailure extends Failure {
  const ValidationFailure(super.message, {super.code, super.cause});
}

/// The requested resource does not exist.
final class NotFoundFailure extends Failure {
  const NotFoundFailure(super.message, {super.code, super.cause});
}

/// Anything not otherwise classified.
final class UnexpectedFailure extends Failure {
  const UnexpectedFailure(super.message, {super.code, super.cause});
}
