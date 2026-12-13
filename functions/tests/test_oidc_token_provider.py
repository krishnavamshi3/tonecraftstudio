from tonecraft.infrastructure.media.oidc import make_oidc_token_provider
from tonecraft.infrastructure.media.remote_assembler import RemoteMediaAssembler


def test_token_is_cached_per_audience_and_refreshed_before_expiry() -> None:
    now = [1000.0]
    minted: list[str] = []

    def fetch(aud: str) -> str:
        minted.append(aud)
        return f"tok-{aud}-{len(minted)}"

    token_for = make_oidc_token_provider(fetch, clock=lambda: now[0])
    a1 = token_for("https://render")
    assert token_for("https://render") == a1  # cached
    assert token_for("https://other") != a1  # separate audience
    assert len(minted) == 2

    now[0] += 3600 - 299  # inside the 5-minute refresh window
    assert token_for("https://render") != a1
    assert len(minted) == 3


def test_assembler_sends_the_identity_token_for_its_service_root() -> None:
    seen: dict[str, str] = {}

    def transport(url, body, headers, timeout):  # type: ignore[no-untyped-def]
        seen.update(headers)
        seen["url"] = url
        return 200, b"mp4", "video/mp4"

    audiences: list[str] = []

    def provider(aud: str) -> str:
        audiences.append(aud)
        return "T0KEN"

    from tests.test_assembly_wire import _spec

    RemoteMediaAssembler(
        "https://render-abc.a.run.app/", transport=transport, token_provider=provider
    ).assemble(_spec())
    assert seen["Authorization"] == "Bearer T0KEN"
    assert audiences == ["https://render-abc.a.run.app"]  # root, no trailing slash
    assert seen["url"] == "https://render-abc.a.run.app/assemble"
