"""Phase 3: configurable planner limits, timeout, backoff, cancellation, log retention."""

from __future__ import annotations

import asyncio
import time

import httpx
import pytest

from freefall.brain.loop import BrainConfig
from freefall.config import Config, ConfigError, load_config
from freefall.providers.base import ProviderError, next_step
from freefall.telemetry import MAX_LOG_FILES, Telemetry, prune_logs
from freefall.decide.fake import FakeDecider
from test_brain import _clicks, _live


def test_advanced_defaults():
    cfg = Config()
    assert cfg.max_turns == 0  # mode default = 20
    assert cfg.turns_for("background") == 20 and cfg.turns_for("drive") == 20
    assert cfg.model_timeout_s == 120.0
    assert cfg.connect_timeout_s == 15.0
    assert cfg.max_transient_retries == 2
    assert cfg.max_no_progress == 2
    b = BrainConfig()
    assert (b.max_turns, b.model_timeout_s, b.max_transient_retries, b.max_no_progress) == (20, 120.0, 2, 2)


@pytest.mark.parametrize(
    "text,match",
    [
        ("model_timeout_s = 0\n", "model_timeout"),
        ("connect_timeout_s = 999\n", "connect_timeout"),
        ("max_transient_retries = -1\n", "max_transient_retries"),
        ("max_no_progress = 0\n", "max_no_progress"),
        ("max_output_tokens = -5\n", "max_output_tokens"),
    ],
)
def test_advanced_values_are_validated(tmp_path, text, match):
    p = tmp_path / "c.toml"
    p.write_text(text, encoding="utf-8")
    with pytest.raises(ConfigError, match=match):
        load_config(p)


def test_custom_headers_are_validated(tmp_path):
    p = tmp_path / "c.toml"
    p.write_text('[custom_headers]\nX-Trace = "abc"\n', encoding="utf-8")
    cfg = load_config(p)
    assert cfg.custom_headers == {"X-Trace": "abc"}
    p.write_text('[custom_headers]\n"Bad\\nName" = "v"\n', encoding="utf-8")
    with pytest.raises(ConfigError):
        load_config(p)
    p.write_text('[custom_headers]\nX-Trace = "line1\\nline2"\n', encoding="utf-8")
    with pytest.raises(ConfigError):
        load_config(p)


def test_planner_timeout_turns_into_actionable_error():
    brain, _, backend, _ = _live("", max_turns=2)
    brain.cfg.model_timeout_s = 0.05
    brain.cfg.max_transient_retries = 0

    class Slow:
        name = "slow:test"

        async def stream(self, messages, **kw):
            await asyncio.sleep(5)
            yield "click 1 1\n"  # pragma: no cover

    brain.provider = Slow()
    started = time.monotonic()
    result = asyncio.run(brain.run("wait forever"))
    assert time.monotonic() - started < 2.0
    assert result.status == "error"
    assert "did not answer within" in result.error
    assert _clicks(backend) == 0


def test_cancellation_discards_late_model_output():
    brain, provider, backend, _ = _live("click 100 200\n", max_turns=2)

    async def slow(messages, **kw):
        await asyncio.sleep(5)
        yield "click 100 200\n"  # pragma: no cover

    provider.stream = slow

    async def go():
        task = asyncio.create_task(brain.run("late click"))
        await asyncio.sleep(0.05)
        brain.killswitch.trigger("user stop")
        task.cancel()
        try:
            return await task
        except asyncio.CancelledError:
            return None

    result = asyncio.run(go())
    assert result is None or result.status == "stopped"
    assert _clicks(backend) == 0


def test_log_retention_is_bounded(tmp_path):
    clock = type("C", (), {"now": lambda self: 0.0})()
    paths = []
    for i in range(MAX_LOG_FILES + 5):
        t = Telemetry(tmp_path, clock, session_id=f"20260101-000000-{i:06x}")
        t.event("x", n=i)
        paths.append(t.path)
        t.close()
    remaining = sorted(p.name for p in tmp_path.glob("*.jsonl"))
    assert len(remaining) == MAX_LOG_FILES
    assert prune_logs(tmp_path, keep=3) == MAX_LOG_FILES - 3
    assert len(list(tmp_path.glob("*.jsonl"))) == 3


@pytest.mark.parametrize(
    "status,fragment",
    [(401, "Re-enter the key"), (403, "refused for this model or endpoint"), (429, "Wait a minute"), (503, "Try again")],
)
def test_provider_status_errors_are_distinct(status, fragment):
    assert fragment in (next_step(ProviderError("x", status=status)) or "")
