"""YouTube publishing: validation, signed OAuth state, use cases, Google adapters."""

from __future__ import annotations

import json
from datetime import UTC, datetime, timedelta

from tonecraft.application.publishing.youtube_use_cases import (
    CompleteYoutubeOAuthUseCase,
    ConnectYoutubeUseCase,
    DisconnectYoutubeUseCase,
    GetYoutubeStatusUseCase,
    PublishRequest,
    PublishToYoutubeUseCase,
    own_output_problem,
)
from tonecraft.domain.entities.authenticated_user import AuthenticatedUser
from tonecraft.domain.entities.youtube import (
    YoutubeAccount,
    YoutubeAuthError,
    YoutubeConfig,
    YoutubePrivacy,
    YoutubeQuotaError,
    YoutubeUpload,
    parse_publish_at,
    upload_problem,
)
from tonecraft.domain.oauth_state import STATE_TTL_SEC, make_state, read_state
from tonecraft.domain.result import Err, Ok
from tonecraft.infrastructure.media.fakes import InMemoryMediaFetch
from tonecraft.infrastructure.youtube.fakes import (
    FakeYoutubeOAuth,
    FakeYoutubeUploader,
    InMemoryYoutubeStore,
)
from tonecraft.infrastructure.youtube.google_oauth import SCOPE, GoogleYoutubeOAuth
from tonecraft.infrastructure.youtube.google_uploader import (
    GoogleYoutubeUploader,
    build_metadata,
)
from tonecraft.infrastructure.youtube.http import HttpResponse

NOW = datetime(2026, 12, 14, 12, 0, tzinfo=UTC)
USER = AuthenticatedUser("uid-1", "creator@example.com", True)
PREFIX = "https://storage.googleapis.com/bkt/outputs/"
CONFIG = YoutubeConfig(state_secret="s3cret", outputs_prefix=PREFIX)
VIDEO = f"{PREFIX}proj1_youtube_shorts_9x16_master_1_ab.mp4"


def _upload(**kw) -> YoutubeUpload:
    base = dict(
        title="The Sleepy Moon", description="A bedtime song.", tags=("kids", "lullaby"),
        privacy=YoutubePrivacy.PRIVATE, made_for_kids=True,
    )
    base.update(kw)
    return YoutubeUpload(**base)  # type: ignore[arg-type]


# --- validation -----------------------------------------------------------------
def test_a_good_private_upload_has_no_problem():
    assert upload_problem(_upload(), NOW) is None


def test_title_description_and_tag_limits():
    assert "title" in upload_problem(_upload(title="  "), NOW).lower()
    assert "too long" in upload_problem(_upload(title="x" * 101), NOW)
    assert "< or >" in upload_problem(_upload(title="a<b"), NOW)
    assert "< or >" in upload_problem(_upload(description="a>b"), NOW)
    assert "description" in upload_problem(_upload(description="é" * 2600), NOW)  # >5000 bytes
    assert "tags" in upload_problem(_upload(tags=("x" * 300, "y" * 300)), NOW)


def test_a_schedule_must_be_private_in_the_future_but_within_a_year():
    soon = NOW + timedelta(hours=2)
    assert upload_problem(_upload(publish_at=soon), NOW) is None
    assert "private" in upload_problem(
        _upload(publish_at=soon, privacy=YoutubePrivacy.PUBLIC), NOW
    )
    assert "15 minutes" in upload_problem(_upload(publish_at=NOW + timedelta(minutes=5)), NOW)
    assert "within a year" in upload_problem(_upload(publish_at=NOW + timedelta(days=400)), NOW)


def test_publish_time_needs_a_zone():
    assert parse_publish_at("2026-12-20T09:00:00Z") == datetime(2026, 12, 20, 9, tzinfo=UTC)
    assert parse_publish_at("2026-12-20T14:30:00+05:30") == datetime(2026, 12, 20, 9, tzinfo=UTC)
    assert parse_publish_at("2026-12-20T09:00:00") is None  # no zone: ambiguous
    assert parse_publish_at("tomorrow") is None
    assert parse_publish_at("") is None


# --- signed state ---------------------------------------------------------------
def test_state_round_trips_and_rejects_tampering_expiry_and_wrong_secret():
    state = make_state("k", "uid-9", now=1000.0)
    assert read_state("k", state, now=1001.0) == "uid-9"
    assert read_state("other", state, now=1001.0) is None
    assert read_state("k", state, now=1000.0 + STATE_TTL_SEC + 1) is None
    body, _, sig = state.partition(".")
    assert read_state("k", f"{body}x.{sig}", now=1001.0) is None
    assert read_state("k", "garbage", now=1001.0) is None
    assert read_state("", state, now=1001.0) is None


# --- connect / callback / status / disconnect -----------------------------------
def test_connect_returns_the_consent_url_bound_to_the_user():
    oauth = FakeYoutubeOAuth()
    res = ConnectYoutubeUseCase(oauth, CONFIG).execute(USER)
    assert isinstance(res, Ok) and "consent" in res.value
    assert read_state("s3cret", oauth.last_state or "") == "uid-1"


def test_connect_says_so_when_publishing_is_not_configured():
    res = ConnectYoutubeUseCase(FakeYoutubeOAuth(), YoutubeConfig("", PREFIX)).execute(USER)
    assert isinstance(res, Err) and res.failure.code == "youtube_not_configured"


def test_callback_stores_the_token_for_the_user_in_the_state():
    store = InMemoryYoutubeStore()
    uc = CompleteYoutubeOAuthUseCase(FakeYoutubeOAuth(token="rt-9"), store, CONFIG)
    res = uc.execute("code-1", make_state("s3cret", "uid-1", now=2000.0), now=2001.0)
    assert isinstance(res, Ok) and res.value == "uid-1"
    assert store.accounts["uid-1"].refresh_token == "rt-9"
    assert "rt-9" not in repr(store.accounts["uid-1"])  # never printed


def test_callback_refuses_a_forged_state_a_failed_exchange_and_a_missing_token():
    store = InMemoryYoutubeStore()
    complete = CompleteYoutubeOAuthUseCase(FakeYoutubeOAuth(), store, CONFIG)
    forged = complete.execute("c", "bad.state")
    assert isinstance(forged, Err) and forged.failure.http_status == 401
    state = make_state("s3cret", "uid-1")
    failed = CompleteYoutubeOAuthUseCase(FakeYoutubeOAuth(fail=True), store, CONFIG)
    assert isinstance(failed.execute("c", state), Err)
    no_token = CompleteYoutubeOAuthUseCase(FakeYoutubeOAuth(token=""), store, CONFIG)
    assert isinstance(no_token.execute("c", state), Err)
    assert store.accounts == {}


def test_status_and_disconnect():
    store = InMemoryYoutubeStore()
    status = GetYoutubeStatusUseCase(store, CONFIG)
    assert status.execute(USER).value == {  # type: ignore[union-attr]
        "configured": True, "connected": False, "connectedAt": None}
    store.save_account(YoutubeAccount("uid-1", "rt", 5.0))
    assert status.execute(USER).value["connected"] is True  # type: ignore[union-attr,index]
    oauth = FakeYoutubeOAuth()
    DisconnectYoutubeUseCase(oauth, store).execute(USER)
    assert store.accounts == {} and oauth.revoked == ["rt"]


# --- publish --------------------------------------------------------------------
def _publish_uc(*, uploader=None, store=None, media=None):
    store = store or InMemoryYoutubeStore({"proj1": "uid-1"})
    store.save_account(YoutubeAccount("uid-1", "rt", 1.0))
    uploader = uploader or FakeYoutubeUploader()
    media = media or InMemoryMediaFetch(data=b"mp4-bytes", mime_type="video/mp4")
    return PublishToYoutubeUseCase(uploader, store, media, CONFIG), uploader, store


def _req(**kw) -> PublishRequest:
    base = dict(project_id="proj1", video_url=VIDEO, title="The Sleepy Moon", made_for_kids=True)
    base.update(kw)
    return PublishRequest(**base)  # type: ignore[arg-type]


def test_a_private_upload_succeeds_and_is_recorded():
    uc, uploader, store = _publish_uc()
    res = uc.execute(_req(description="d", tags=("a", " b ")), USER, now=NOW)
    assert isinstance(res, Ok) and res.value.url == "https://youtu.be/vid123"
    token, size, meta = uploader.calls[0]
    assert (token, size, meta.made_for_kids, meta.tags) == ("rt", 9, True, ("a", "b"))
    assert meta.privacy is YoutubePrivacy.PRIVATE and meta.publish_at is None
    (uid, project, record), = store.publications
    assert (uid, project, record["videoId"]) == ("uid-1", "proj1", "vid123")


def test_a_scheduled_upload_carries_the_time_and_stays_private():
    uc, uploader, _ = _publish_uc()
    res = uc.execute(_req(publish_at="2026-12-20T09:00:00Z"), USER, now=NOW)
    assert isinstance(res, Ok)
    assert uploader.calls[0][2].publish_at == datetime(2026, 12, 20, 9, tzinfo=UTC)


def test_the_kids_declaration_must_be_stated_not_assumed():
    uc, uploader, _ = _publish_uc()
    res = uc.execute(_req(made_for_kids=None), USER, now=NOW)
    assert isinstance(res, Err) and "kids" in res.failure.message
    assert uploader.calls == []


def test_bad_privacy_time_and_schedule_are_refused_before_any_upload():
    uc, uploader, _ = _publish_uc()
    for kw in (
        {"privacy": "secret"},
        {"publish_at": "next week"},
        {"publish_at": "2026-12-14T12:05:00Z"},  # too soon
        {"publish_at": "2026-12-20T09:00:00Z", "privacy": "public"},
        {"title": ""},
    ):
        assert isinstance(uc.execute(_req(**kw), USER, now=NOW), Err), kw
    assert uploader.calls == []


def test_another_users_project_or_a_foreign_video_url_is_refused():
    uc, uploader, _ = _publish_uc()
    other = AuthenticatedUser("uid-2", "x@example.com", True)
    denied = uc.execute(_req(), other, now=NOW)
    assert isinstance(denied, Err) and denied.failure.http_status == 403
    for url in (
        "https://evil.example/x.mp4",
        f"{PREFIX}other_youtube_master.mp4",  # another project's file
        f"{PREFIX}proj1_/../secret.mp4",
        "http://169.254.169.254/latest",
    ):
        assert isinstance(uc.execute(_req(video_url=url), USER, now=NOW), Err), url
    assert uploader.calls == []


def test_own_output_check():
    assert own_output_problem(CONFIG, "proj1", VIDEO) is None
    assert own_output_problem(YoutubeConfig("s", ""), "proj1", VIDEO) is not None


def test_not_connected_asks_to_connect():
    store = InMemoryYoutubeStore({"proj1": "uid-1"})
    uc = PublishToYoutubeUseCase(
        FakeYoutubeUploader(), store, InMemoryMediaFetch(data=b"x", mime_type="video/mp4"), CONFIG
    )
    res = uc.execute(_req(), USER, now=NOW)
    assert isinstance(res, Err) and res.failure.code == "youtube_not_connected"


def test_provider_errors_are_mapped_without_leaking_detail():
    for error, code in (
        (YoutubeAuthError("refresh token rejected: abc"), "youtube_reauth"),
        (YoutubeQuotaError("x"), "youtube_quota"),
        (RuntimeError("secret detail"), "provider_error"),
    ):
        uc, _, store = _publish_uc(uploader=FakeYoutubeUploader(error=error))
        res = uc.execute(_req(), USER, now=NOW)
        assert isinstance(res, Err) and res.failure.code == code
        assert "secret" not in res.failure.message and "abc" not in res.failure.message
        assert store.publications == []


def test_what_youtube_actually_set_is_returned():
    # An API project that has not passed YouTube's audit is forced private.
    uc, _, _ = _publish_uc(uploader=FakeYoutubeUploader(privacy="private"))
    res = uc.execute(_req(privacy="public"), USER, now=NOW)
    assert isinstance(res, Ok) and res.value.privacy_status == "private"


# --- Google adapters over a fake transport --------------------------------------
class ScriptedHttp:
    def __init__(self, *responses: HttpResponse) -> None:
        self._responses = list(responses)
        self.calls: list[tuple[str, str, dict[str, str], bytes | None]] = []

    def request(self, method, url, headers, body=None):
        self.calls.append((method, url, headers, body))
        return self._responses.pop(0)


def test_consent_url_asks_for_the_upload_scope_only_and_offline_access():
    url = GoogleYoutubeOAuth("cid", "sec", "https://fn/cb", ScriptedHttp()).authorization_url("st")
    assert "scope=https%3A%2F%2Fwww.googleapis.com%2Fauth%2Fyoutube.upload" in url
    assert SCOPE.endswith("youtube.upload") and "youtube.upload" in url
    assert "access_type=offline" in url and "prompt=consent" in url and "state=st" in url
    assert "sec" not in url  # the client secret never goes in a URL


def test_code_exchange_returns_the_refresh_token_and_failure_raises():
    ok = ScriptedHttp(HttpResponse(200, json.dumps({"refresh_token": "rt-1"}).encode()))
    assert GoogleYoutubeOAuth("c", "s", "r", ok).exchange_code("code") == "rt-1"
    body = (ok.calls[0][3] or b"").decode()
    assert "grant_type=authorization_code" in body and "code=code" in body
    bad = ScriptedHttp(HttpResponse(400, b"{}"))
    try:
        GoogleYoutubeOAuth("c", "s", "r", bad).exchange_code("code")
    except YoutubeAuthError:
        pass
    else:
        raise AssertionError("expected YoutubeAuthError")


def test_metadata_sets_privacy_schedule_and_the_kids_flag():
    meta = build_metadata(_upload(publish_at=datetime(2026, 12, 20, 9, 5, tzinfo=UTC)))
    assert meta["status"] == {
        "privacyStatus": "private", "selfDeclaredMadeForKids": True,
        "embeddable": True, "publishAt": "2026-12-20T09:05:00Z",
    }
    assert meta["snippet"]["tags"] == ["kids", "lullaby"]  # type: ignore[index]
    assert "publishAt" not in build_metadata(_upload())["status"]  # type: ignore[operator]


def test_upload_refreshes_the_token_starts_a_session_then_sends_the_bytes():
    http = ScriptedHttp(
        HttpResponse(200, json.dumps({"access_token": "at-1"}).encode()),
        HttpResponse(200, b"", {"location": "https://upload.example/session"}),
        HttpResponse(200, json.dumps(
            {"id": "abc", "status": {"privacyStatus": "private", "uploadStatus": "uploaded"}}
        ).encode()),
    )
    out = GoogleYoutubeUploader("c", "s", http).upload("rt", b"VIDEO", "video/mp4", _upload())
    assert (out.video_id, out.privacy_status, out.upload_status) == ("abc", "private", "uploaded")
    refresh, init, send = http.calls
    assert "refresh_token=rt" in (refresh[3] or b"").decode()
    assert init[2]["Authorization"] == "Bearer at-1" and init[2]["X-Upload-Content-Length"] == "5"
    assert "uploadType=resumable" in init[1]
    assert send[0] == "PUT" and send[1] == "https://upload.example/session" and send[3] == b"VIDEO"


def test_upload_error_mapping():
    def run(*responses):
        return GoogleYoutubeUploader("c", "s", ScriptedHttp(*responses)).upload(
            "rt", b"v", "video/mp4", _upload()
        )

    token = HttpResponse(200, b'{"access_token":"a"}')
    cases = (
        ([HttpResponse(400, b'{"error":"invalid_grant"}')], YoutubeAuthError),
        ([token, HttpResponse(403, b'{"errors":[{"reason":"quotaExceeded"}]}')], YoutubeQuotaError),
        ([token, HttpResponse(401, b"{}")], YoutubeAuthError),
        ([token, HttpResponse(500, b"boom")], RuntimeError),
        ([token, HttpResponse(200, b"")], RuntimeError),  # no upload session
    )
    for responses, expected in cases:
        try:
            run(*responses)
        except expected:
            continue
        raise AssertionError(f"expected {expected.__name__}")



# --- callback redirect (never an open redirect) -----------------------------------
class _Container:
    def __init__(self, uc) -> None:
        self._uc = uc

    def complete_youtube_oauth_use_case(self):
        return self._uc


def test_callback_redirects_only_to_the_fixed_return_url(monkeypatch):
    from tonecraft.interface.youtube_handler import handle_youtube_callback

    monkeypatch.setenv("YOUTUBE_RETURN_URL", "https://app.example/export")
    store = InMemoryYoutubeStore()
    uc = CompleteYoutubeOAuthUseCase(FakeYoutubeOAuth(), store, CONFIG)
    good = {"code": "c", "state": make_state("s3cret", "uid-1")}
    connected = handle_youtube_callback(_Container(uc), good)
    assert connected == "https://app.example/export?youtube=connected"
    assert "uid-1" in store.accounts
    bad = {"code": "c", "state": "forged.state", "redirect": "https://evil.example"}
    errored = handle_youtube_callback(_Container(uc), bad)
    assert errored == "https://app.example/export?youtube=error"
    cancelled = handle_youtube_callback(_Container(uc), {"error": "access_denied"})
    assert cancelled == "https://app.example/export?youtube=cancelled"
    monkeypatch.setenv("YOUTUBE_RETURN_URL", "https://app.example/x?tab=1")
    joined = handle_youtube_callback(_Container(uc), {"error": "x"})
    assert joined.endswith("?tab=1&youtube=cancelled")
    monkeypatch.delenv("YOUTUBE_RETURN_URL")
    assert handle_youtube_callback(_Container(uc), good) == ""


# --- the master switch -----------------------------------------------------------
def test_publishing_is_off_unless_explicitly_enabled(monkeypatch):
    from tonecraft.infrastructure.config.env_config import (
        youtube_config_from_env,
        youtube_publishing_enabled,
    )

    full = {
        "YOUTUBE_STATE_SECRET": "s",
        "YOUTUBE_CLIENT_ID": "c",
        "YOUTUBE_CLIENT_SECRET": "x",
        "YOUTUBE_REDIRECT_URI": "https://fn/cb",
        "STORAGE_BUCKET": "bkt",
    }
    for k, v in full.items():
        monkeypatch.setenv(k, v)
    monkeypatch.delenv("YOUTUBE_PUBLISH_ENABLED", raising=False)
    assert youtube_publishing_enabled() is False
    assert youtube_config_from_env().state_secret == ""  # credentials alone don't enable it
    monkeypatch.setenv("YOUTUBE_PUBLISH_ENABLED", "true")
    assert youtube_config_from_env().state_secret == "s"


def test_publish_refuses_when_disabled():
    store = InMemoryYoutubeStore({"proj1": "uid-1"})
    store.save_account(YoutubeAccount("uid-1", "rt", 1.0))
    uploader = FakeYoutubeUploader()
    uc = PublishToYoutubeUseCase(
        uploader,
        store,
        InMemoryMediaFetch(data=b"x", mime_type="video/mp4"),
        YoutubeConfig("", PREFIX),
    )
    res = uc.execute(_req(), USER, now=NOW)
    assert isinstance(res, Err) and res.failure.code == "youtube_not_configured"
    assert uploader.calls == []
