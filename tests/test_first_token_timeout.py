"""Phase B: first-token timeout retries silently connected streams; watchdog hints."""

import asyncio
from types import SimpleNamespace

from freefall.brain.loop import Brain, BrainConfig
from freefall.config import Config
from freefall.providers.fake import FakeProvider
from freefall.server import session as session_mod
from freefall.server.session import Session
from test_ax_first import _FakeElements, _FakeRing, _NoopExecutor, _frame
from freefall.clock import SessionClock
from freefall.safety.gate import SafetyGate
from freefall.safety.killswitch import KillSwitch


def _brain(provider, first_token_timeout_s=0.05, retries=1):
    b = Brain(
        provider=provider, decider=None, ring=_FakeRing(_frame()), gate=SafetyGate(None),
        executor=_NoopExecutor(), clock=SessionClock(), killswitch=KillSwitch(),
        config=BrainConfig(dry_run=True, verify_done=False, ax_first=True,
                           first_token_timeout_s=first_token_timeout_s, max_transient_retries=retries),
        elements=_FakeElements(None), printer=lambda _: None,
    )
    b._blip_sleep = lambda _s: asyncio.sleep(0)
    return b


def test_silent_stream_is_retried_and_then_fails_with_a_clear_reason():
    provider = FakeProvider(script=['done "ok"\n'], first_token_s=0.25)
    b = _brain(provider, first_token_timeout_s=0.04, retries=1)
    result = asyncio.run(b.run("do something"))
    assert len(provider.calls) == 2, provider.calls  # initial + one retry
    assert result.status == "error"
    assert "did not start answering" in result.error


def test_a_slow_but_bounded_first_token_still_succeeds():
    provider = FakeProvider(script=['done "ok"\n'], first_token_s=0.03)
    b = _brain(provider, first_token_timeout_s=0.5, retries=1)
    result = asyncio.run(b.run("do something"))
    assert result.status == "done" and len(provider.calls) == 1


def test_watchdog_shows_still_working_hint_then_fails_clearly(monkeypatch):
    monkeypatch.setattr(session_mod, "PROGRESS_HINT_S", 0.001)
    monkeypatch.setattr(session_mod, "PROGRESS_FAIL_S", 0.002)
    s = Session(Config(provider="fake", decider="local", stt="fake:search"))
    emitted = []

    async def emit(kind, **data):
        emitted.append((kind, data))

    s.emit = emit
    s.current = 1
    b = SimpleNamespace(last_activity_t=0.0, killswitch=KillSwitch())
    b.last_activity_t = 0.0
    async def main():
        await asyncio.wait_for(s._watch_progress(b), 2)

    asyncio.run(main())
    kinds = [(k, d.get("detail") or d.get("message")) for k, d in emitted]
    assert any(k == "computer.label.updated" and "Still working" in (d or "") for k, d in kinds), kinds
    assert any(k == "error" and "stopped answering" in (d or "") for k, d in kinds), kinds
    assert b.killswitch.stopped
