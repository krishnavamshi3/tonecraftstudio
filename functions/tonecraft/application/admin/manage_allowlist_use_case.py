"""Admin management of the invite-only allowlist. Must be invoked only after
AuthorizeRequestUseCase.authorize_admin succeeds (enforced in the handler)."""

from __future__ import annotations

from ...domain.entities.allowed_user import AllowedUser
from ...domain.failures import ValidationFailure
from ...domain.ports import AllowlistAdminPort
from ...domain.result import Err, Ok, Result

_VALID_ROLES = {"creator", "viewer"}


def _is_email(value: str) -> bool:
    if value.count("@") != 1:
        return False
    local, _, domain = value.partition("@")
    return bool(local) and "." in domain and not domain.startswith(".")


class ManageAllowlistUseCase:
    def __init__(self, port: AllowlistAdminPort, admin_email: str) -> None:
        self._port = port
        self._admin_email = admin_email.lower()

    def list_users(self) -> Result[list[AllowedUser]]:
        return Ok(self._port.list_allowed())

    def add_or_update(
        self,
        email: str,
        role: str,
        *,
        active: bool = True,
        note: str | None = None,
    ) -> Result[AllowedUser]:
        normalized = email.strip().lower()
        if not _is_email(normalized):
            return Err(ValidationFailure("A valid email address is required."))
        if role not in _VALID_ROLES:
            return Err(ValidationFailure("Role must be 'creator' or 'viewer'."))
        if normalized == self._admin_email:
            return Err(
                ValidationFailure("The admin account is always approved and immutable.")
            )
        user = AllowedUser(email=normalized, role=role, active=active, note=note)
        self._port.upsert(user)
        return Ok(user)

    def remove(self, email: str) -> Result[None]:
        normalized = email.strip().lower()
        if not _is_email(normalized):
            return Err(ValidationFailure("A valid email address is required."))
        if normalized == self._admin_email:
            return Err(ValidationFailure("The admin account cannot be removed."))
        self._port.remove(normalized)
        return Ok(None)
