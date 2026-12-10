"""AuthorizeRequestUseCase: ID-token verification + allowlist gate."""

from __future__ import annotations

from tonecraft.application.auth.authorize_request_use_case import (
    AuthorizeRequestUseCase,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.failures import AuthFailure, PermissionFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.auth.fakes import (
    FakeAllowlist,
    FakeTokenVerifier,
    admin_grant,
    approved_grant,
    denied_grant,
)

CREATOR = AuthenticatedUser("uid-1", "creator@example.com", True)
UNVERIFIED = AuthenticatedUser("uid-2", "nope@example.com", False)


def _use_case(grant, tokens=None):
    tokens = {"good": CREATOR} if tokens is None else tokens
    return AuthorizeRequestUseCase(FakeTokenVerifier(tokens), FakeAllowlist(grant))


def test_missing_token_is_auth_failure():
    result = _use_case(approved_grant()).authorize(None)
    assert isinstance(result, Err)
    assert isinstance(result.failure, AuthFailure)


def test_invalid_token_is_auth_failure():
    result = _use_case(approved_grant()).authorize("bad")
    assert isinstance(result, Err)
    assert isinstance(result.failure, AuthFailure)


def test_unverified_email_is_permission_denied():
    result = _use_case(
        approved_grant(), tokens={"good": UNVERIFIED}
    ).authorize("good")
    assert isinstance(result, Err)
    assert isinstance(result.failure, PermissionFailure)


def test_not_on_allowlist_is_permission_denied():
    result = _use_case(denied_grant()).authorize("good")
    assert isinstance(result, Err)
    assert isinstance(result.failure, PermissionFailure)


def test_approved_user_is_authorized():
    result = _use_case(approved_grant()).authorize("good")
    assert isinstance(result, Ok)
    assert result.value.uid == "uid-1"


def test_admin_passes_admin_gate():
    result = _use_case(admin_grant()).authorize_admin("good")
    assert isinstance(result, Ok)


def test_approved_non_admin_fails_admin_gate():
    result = _use_case(approved_grant()).authorize_admin("good")
    assert isinstance(result, Err)
    assert isinstance(result.failure, PermissionFailure)
