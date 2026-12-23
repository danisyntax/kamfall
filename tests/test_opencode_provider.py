"""Native OpenCode provider: official endpoints, auth, reasoning separation,
capabilities, session isolation and remote safety classification."""

from __future__ import annotations

import asyncio

import pytest

from freefall.config import Config, _is_loopback
from freefall.providers import VENDORS, get_provider
from freefall.providers.base import Message, ProviderError
from freefall.providers.opencode import (
    DEFAULT_BASES,
    OpenCodeProvider,
    capabilities_from_entry,
    chat_endpoint,
    clear_catalog_cache,
    models_endpoint,
)
from freefall.safety.egress import is_local, keep_unnamed_local, keep_local
from freefall.types import Frame


def _events(events):
    async def fake(url, *, headers, payload, timing=None, base_url="", model_spec="", timeout=None):
        fake.seen.append({"url": url, "headers": headers, "payload": payload, "timeout": timeout})
        for ev in events:
            if isinstance(ev, BaseException):
                raise ev
            yield ev

    fake.seen = []
    return fake


def _drain(provider, **kw):
    async def go():
        out = []
        async for chunk in provider.stream([Message("user", "hi")], **kw):
            out.append(chunk)
        return "".join(out)

    return asyncio.run(go())


def test_official_endpoints_match_documented_urls():
    assert chat_endpoint("https://opencode.ai/inference") == "https://opencode.ai/inference/openai/v1/chat/completions"
    assert chat_endpoint("https://opencode.ai/inference/go") == "https://opencode.ai/inference/go/openai/v1/chat/completions"
    assert models_endpoint("https://opencode.ai/inference") == "https://opencode.ai/inference/v1/models"
    assert models_endpoint("https://opencode.ai/inference/go") == "https://opencode.ai/inference/go/v1/models"
    assert models_endpoint("http://127.0.0.1:4096/v1") == "http://127.0.0.1:4096/v1/models"
    assert DEFAULT_BASES["opencode-go"] == "https://opencode.ai/inference/go"


def test_registry_has_opencode_vendors():
    for vendor in ("opencode", "opencode-go", "opencode-zen", "opencode-compatible"):
        assert VENDORS[vendor] == "opencode"
    cfg = Config()
    cfg.base_urls["opencode-compatible"] = "http://127.0.0.1:4096/v1"
    p = get_provider("opencode-compatible:glm-5.3", cfg)
    assert isinstance(p, OpenCodeProvider) and p.vendor == "opencode-compatible"


def test_headers_include_bearer_session_id_and_never_override_with_custom_auth(monkeypatch):
    p = OpenCodeProvider(
        "deepseek-v4.1-flash",
        "sk-secret-value",
        "https://opencode.ai/inference/go",
        vendor="opencode-go",
        custom_headers={"X-Trace": "abc", "Authorization": "Bearer evil", "Bad": "a\nb"},
    )
    h = p.headers()
    assert h["authorization"] == "Bearer sk-secret-value"
    assert h["x-opencode-session"] == p.session_id
    assert h["x-opencode-session"].startswith("ses_")
    assert h["user-agent"].startswith("kamfall/")
    assert h["x-trace"] == "abc" and "Bad" not in h and "bad" not in h
    assert "sk-secret-value" not in str(h.get("x-opencode-session"))


def test_session_id_is_stable_within_task_and_isolated_between_tasks(monkeypatch):
    fake = _events([{"choices": [{"delta": {"content": "click 1 1\n"}}]}])
    monkeypatch.setattr("freefall.providers.opencode.sse_json", fake)
    p = OpenCodeProvider("m", "k", "https://opencode.ai/inference/go", vendor="opencode-go")
    _drain(p)
    _drain(p)
    assert len(fake.seen) == 2
    assert fake.seen[0]["headers"]["x-opencode-session"] == fake.seen[1]["headers"]["x-opencode-session"] == p.session_id
    q = OpenCodeProvider("m", "k", "https://opencode.ai/inference/go", vendor="opencode-go")
    assert q.session_id != p.session_id


def test_reasoning_content_is_never_yielded_as_commands(monkeypatch):
    clear_catalog_cache()
    fake = _events(
        [
            {"choices": [{"delta": {"reasoning_content": "I should click."}}]},
            {"choices": [{"delta": {"reasoning": "Thinking about type."}}]},
            {"choices": [{"delta": {"content": "click 10 20\n"}}]},
            {"choices": [{"delta": {"content": "done \"ok\"\n"}, "finish_reason": "stop"}]},
            {"usage": {"prompt_tokens": 5, "completion_tokens": 9}},
        ]
    )
    monkeypatch.setattr("freefall.providers.opencode.sse_json", fake)
    p = OpenCodeProvider("m", "k", "https://opencode.ai/inference/go", vendor="opencode-go")
    text = _drain(p)
    assert text == 'click 10 20\ndone "ok"\n'
    assert p.last_reasoning_chars > 0
    assert "I should click" not in text
    assert p.timing.input_tokens == 5 and p.timing.output_tokens == 9


def test_reasoning_only_reply_is_an_actionable_error(monkeypatch):
    fake = _events(
        [
            {"choices": [{"delta": {"reasoning_content": "only thinking"}}]},
            {"choices": [{"delta": {}, "finish_reason": "stop"}]},
        ]
    )
    monkeypatch.setattr("freefall.providers.opencode.sse_json", fake)
    p = OpenCodeProvider("m", "k", "https://opencode.ai/inference/go", vendor="opencode-go")
    with pytest.raises(ProviderError, match="reasoning only"):
        _drain(p)


def test_auth_errors_keep_distinct_status_and_never_leak_key(monkeypatch):
    async def denied(url, **kw):
        raise ProviderError("HTTP 401 from opencode.ai: invalid key sk-supersecret", status=401)
        yield  # pragma: no cover

    monkeypatch.setattr("freefall.providers.opencode.sse_json", denied)
    p = OpenCodeProvider("m", "sk-supersecret", "https://opencode.ai/inference/go", vendor="opencode-go")
    with pytest.raises(ProviderError) as exc:
        _drain(p)
    assert exc.value.status == 401
    assert "sk-supersecret" not in str(exc.value) or "[redacted]" in str(exc.value)
    # ProviderError scrubs known token shapes automatically.
    assert "supersecret" not in str(exc.value)


def test_capabilities_parse_and_vision_mismatch_is_clear(monkeypatch):
    entry = {
        "id": "text-only",
        "modalities": {"input": ["text"], "output": ["text"]},
        "capabilities": {"reasoning": {"supported": True, "effort": ["low", "high"]}},
    }
    caps = capabilities_from_entry(entry)
    assert caps.vision is False and caps.reasoning and caps.reasoning_efforts == ("low", "high")
    p = OpenCodeProvider("text-only", "k", "https://opencode.ai/inference/go", catalog=[entry])
    frame = Frame(b"\xff\xd8jpeg", 100, 100, 0.0)
    with pytest.raises(ProviderError, match="does not support image input"):
        _drain(p, images=[frame])
    p.reasoning_effort = "medium"
    with pytest.raises(ProviderError, match="not supported by text-only"):
        _drain(p)


def test_vision_and_reasoning_effort_are_forwarded_when_supported(monkeypatch):
    entry = {
        "id": "vision-model",
        "modalities": {"input": ["text", "image/png"], "output": ["text"]},
        "capabilities": {"reasoning": {"supported": True, "effort": ["low", "high"]}},
    }
    fake = _events([{"choices": [{"delta": {"content": "click 1 1\n"}}]}])
    monkeypatch.setattr("freefall.providers.opencode.sse_json", fake)
    p = OpenCodeProvider(
        "vision-model", "k", "https://opencode.ai/inference/go", catalog=[entry], reasoning_effort="low"
    )
    frame = Frame(b"\xff\xd8jpeg", 100, 100, 0.0)
    _drain(p, images=[frame])
    payload = fake.seen[0]["payload"]
    assert payload["reasoning_effort"] == "low"
    user = payload["messages"][-1]["content"]
    assert any(part["type"] == "image_url" for part in user)
    assert fake.seen[0]["url"] == "https://opencode.ai/inference/go/openai/v1/chat/completions"


def test_capability_check_fails_clearly_when_model_is_missing_or_catalog_unreachable(monkeypatch):
    p = OpenCodeProvider("custom-free-text", "k", "https://opencode.ai/inference/go", catalog=[{"id": "other"}])
    with pytest.raises(ProviderError, match="does not list model"):
        _drain(p, images=[Frame(b"\xff\xd8", 10, 10, 0.0)])

    clear_catalog_cache()
    p2 = OpenCodeProvider("custom-free-text", "k", "https://opencode.ai/inference/go")
    async def fail_models(*a, **kw):
        raise ProviderError("HTTP 503 from opencode.ai: down", status=503)

    monkeypatch.setattr("freefall.providers.opencode.fetch_models", fail_models)
    with pytest.raises(ProviderError, match="could not verify the capabilities"):
        _drain(p2, images=[Frame(b"\xff\xd8", 10, 10, 0.0)])


def test_opencode_is_remote_even_on_localhost_proxy():
    cfg = Config()
    cfg.base_urls["opencode"] = "http://127.0.0.1:8787/v1"
    assert _is_loopback("127.0.0.1")
    assert not is_local("provider", "opencode:deepseek-v4.1-flash", cfg)
    cfg.decider = "openai:gpt-6-luna"
    cfg.named = frozenset()
    keep_local(cfg)
    assert cfg.decider == "openai:gpt-6-luna"  # never weakened because of a localhost proxy


def test_missing_base_url_for_generic_compatible_is_clear():
    p = OpenCodeProvider("m", None, "", vendor="opencode-compatible")
    with pytest.raises(ProviderError, match="no base URL"):
        _drain(p)


def test_create_forwards_config_timeouts_effort_headers_and_streaming(monkeypatch):
    cfg = Config()
    cfg.base_urls["opencode-compatible"] = "http://127.0.0.1:4096/v1"
    cfg.reasoning_effort = "high"
    cfg.model_timeout_s = 90.0
    cfg.connect_timeout_s = 7.0
    cfg.max_output_tokens = 1234
    cfg.provider_streaming = False
    cfg.custom_headers = {"opencode-compatible": {"X-Trace": "t1"}}
    p = get_provider("opencode-compatible:glm-5.3", cfg)
    assert p.base_url == "http://127.0.0.1:4096/v1"
    assert p.reasoning_effort == "high"
    assert p.request_timeout_s == 90.0 and p.connect_timeout_s == 7.0
    assert p.max_output_tokens == 1234 and p.streaming is False
    assert p.headers()["x-trace"] == "t1"
    payload = p.payload([Message("user", "hi")], [], 500)
    assert payload["stream"] is False and payload["max_tokens"] == 1234
    assert payload["reasoning_effort"] == "high"
