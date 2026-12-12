"""ManageAllowlistUseCase: validation + admin protection + persistence."""

from __future__ import annotations

from tonecraft.application.admin.manage_allowlist_use_case import (
    ManageAllowlistUseCase,
)
from tonecraft.domain.failures import ValidationFailure
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.auth.fakes import FakeAllowlistAdmin

ADMIN = "vamshidude77@gmail.com"


def _use_case():
    port = FakeAllowlistAdmin()
    return ManageAllowlistUseCase(port, ADMIN), port


def test_list_starts_empty():
    uc, _ = _use_case()
    result = uc.list_users()
    assert isinstance(result, Ok)
    assert result.value == []


def test_add_valid_creator_persists_normalized_email():
    uc, port = _use_case()
    result = uc.add_or_update("New.User@Example.com", "creator")
    assert isinstance(result, Ok)
    assert result.value.email == "new.user@example.com"
    assert port.store["new.user@example.com"].role == "creator"
    assert port.store["new.user@example.com"].active is True


def test_add_or_update_overwrites_existing():
    uc, port = _use_case()
    uc.add_or_update("u@example.com", "creator")
    uc.add_or_update("u@example.com", "viewer", active=False)
    stored = port.store["u@example.com"]
    assert stored.role == "viewer"
    assert stored.active is False


def test_invalid_email_rejected_without_write():
    uc, port = _use_case()
    result = uc.add_or_update("not-an-email", "creator")
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert port.store == {}


def test_invalid_role_rejected():
    uc, port = _use_case()
    result = uc.add_or_update("u@example.com", "superuser")
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
    assert port.store == {}


def test_cannot_add_admin_to_allowlist():
    uc, port = _use_case()
    result = uc.add_or_update(ADMIN.upper(), "creator")
    assert isinstance(result, Err)
    assert port.store == {}


def test_remove_deletes_entry():
    uc, port = _use_case()
    uc.add_or_update("u@example.com", "creator")
    result = uc.remove("U@example.com")
    assert isinstance(result, Ok)
    assert port.store == {}


def test_cannot_remove_admin():
    uc, _ = _use_case()
    result = uc.remove(ADMIN)
    assert isinstance(result, Err)
    assert isinstance(result.failure, ValidationFailure)
