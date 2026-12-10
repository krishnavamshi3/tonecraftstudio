"""Authorize a privileged request: verify the Firebase ID token and enforce the
invite-only allowlist. Depends only on ports (CLAUDE.md golden rules 2 & 7)."""

from __future__ import annotations

from ...domain.entities.authenticated_user import AuthenticatedUser
from ...domain.failures import AuthFailure, PermissionFailure
from ...domain.ports import AllowlistPort, TokenVerifierPort
from ...domain.result import Err, Ok, Result


class AuthorizeRequestUseCase:
    def __init__(self, verifier: TokenVerifierPort, allowlist: AllowlistPort) -> None:
        self._verifier = verifier
        self._allowlist = allowlist

    def authorize(self, bearer_token: str | None) -> Result[AuthenticatedUser]:
        if not bearer_token:
            return Err(AuthFailure("Missing authentication token."))
        try:
            user = self._verifier.verify(bearer_token)
        except Exception:  # noqa: BLE001 - any SDK/verification error is an auth failure
            return Err(AuthFailure("Invalid or expired session. Please sign in again."))

        if not user.email_verified or not user.email:
            return Err(PermissionFailure("A verified Google account is required."))

        grant = self._allowlist.grant_for(user)
        if not grant.is_allowed:
            return Err(
                PermissionFailure("This account is not approved for the studio.")
            )
        return Ok(user)

    def authorize_admin(self, bearer_token: str | None) -> Result[AuthenticatedUser]:
        result = self.authorize(bearer_token)
        if isinstance(result, Err):
            return result
        grant = self._allowlist.grant_for(result.value)
        if not grant.is_admin:
            return Err(PermissionFailure("Admin access required."))
        return result
