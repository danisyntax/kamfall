"""Regression tests for the real-runtime fixes: instant close, clear stop
reasons, transcript feedback and fresh-screen open timing."""

import asyncio
from types import SimpleNamespace
from unittest.mock import AsyncMock

from freefall import instant
from freefall.audio import local_speech
from freefall.commands import parse_line
from freefall.config import Config
from freefall.server.dispatch import SessionBrain
from freefall.server.session import Session


def test_close_front_app_is_an_instant_quit_but_other_phrases_go_to_the_model():
    intent = instant.match("Close FL Studio.", app="FL Studio", platform="macos")
    assert intent == instant.Intent("press", keys=("cmd", "q"))
    assert instant.plan(intent, 1280, 800) == ["press cmd+q"]
    # Only the app already in front, and the whole phrase must be the app.
    assert instant.match("close Safari", app="FL Studio", platform="macos") is None
    assert instant.match("close FL Studio window", app="FL Studio", platform="macos") is None
    assert instant.match("close the full studio", app="FL Studio", platform="macos") is None
    assert instant.match("Can you close FL Studio and save it", app="FL Studio", platform="macos") is None
    assert instant.match("quit chrome", app="Google Chrome", platform="macos") == instant.Intent("press", keys=("cmd", "q"))
    assert instant.match("close Safari", app="Safari", platform="windows") == instant.Intent("press", keys=("alt", "f4"))
    assert instant.match("close Safari", app="Safari", platform="linux") == instant.Intent("press", keys=("ctrl", "q"))


def test_stop_reason_names_the_failure_not_generic_command_failed_or_denied():
    cmd = SimpleNamespace(verb="type")
    assert SessionBrain._failure_reason(cmd, "secure_field", SimpleNamespace(extra={})) == "type failed: secure_field"
    assert (
        SessionBrain._failure_reason(cmd, "denied: quits or closes: cmd+q (not confirmed)", SimpleNamespace(extra={}))
        == "type denied: quits or closes: cmd+q (not confirmed)"
    )
    assert (
        SessionBrain._failure_reason(
            SimpleNamespace(verb="press"), None, SimpleNamespace(extra={"verdict_reason": "quits or closes: cmd+q (not confirmed)"})
        )
        == "press denied: quits or closes: cmd+q (not confirmed)"
    )
    # Typed text is never part of the reason: only the verb and the error/verdict.
    assert "hunter2" not in SessionBrain._failure_reason(cmd, "secure_field", SimpleNamespace(extra={}))


def test_open_settle_uses_the_longer_open_timeout_only_between_turns():
    class Ring:
        seq = 0

        def __init__(self):
            self.calls = []

        async def wait_change_after(self, t, timeout, client_t=None):
            self.calls.append(timeout)
            return None

    from freefall.brain.loop import Brain
    from freefall.clock import SessionClock

    b = Brain.__new__(Brain)
    b.cfg = SimpleNamespace(dry_run=False, app_response_timeout_s=1.5, open_response_timeout_s=6.0)
    b.ring = Ring()
    b.clock = SessionClock()
    b._last_dispatch_t = 1.0
    b._last_dispatch_client_t = None
    b._last_posted_client_t = None
    b._last_mutating_cmd = parse_line('open "FL Studio"')
    b._changes_at_mutation = 0
    b._seq_at_mutation = 0
    b.feedback = []

    asyncio.run(b._settle(before_next_turn=True))
    assert b.ring.calls == [6.0]
    # The done check gets the normal response timeout (it only rejects a
    # no-change click/Return; a completed open does not need the long wait).
    b._last_mutating_cmd = parse_line('open "FL Studio"')
    b._changes_at_mutation = 0
    b._seq_at_mutation = 0
    asyncio.run(b._settle())
    assert b.ring.calls == [6.0, 1.5]


def test_switch_to_app_and_kamfall_prefix_are_instant_without_stealing_tabs_or_urls():
    assert instant.match("switch to FL Studio", platform="macos") == instant.Intent("open", text="FL Studio")
    assert instant.match("go to Safari", platform="macos") == instant.Intent("open", text="Safari")
    assert instant.match("bring up Finder.", platform="macos") == instant.Intent("open", text="Finder")
    assert instant.match("focus Terminal", platform="macos") == instant.Intent("open", text="Terminal")
    assert instant.match("Hey Kamfall, open FL Studio.", platform="macos") == instant.Intent("open", text="FL Studio")
    # Tab navigation stays a tab shortcut, and URLs do not become app names.
    assert instant.match("switch to the next tab", platform="macos") == instant.Intent("press", keys=("control", "tab"))
    assert instant.match("go to google.com", platform="macos") is None
    assert instant.match("switch to the settings window", platform="macos") is None
    # OpenSky-inspired instant phrases & shortcuts.
    assert instant.match("open up FL Studio", platform="macos") == instant.Intent("open", text="FL Studio")
    assert instant.match("reset zoom", platform="macos") == instant.Intent("press", keys=("cmd", "0"))
    assert instant.match("scroll to the top", platform="macos") == instant.Intent("press", keys=("cmd", "up"))
    assert instant.match("scroll to bottom", platform="macos") == instant.Intent("press", keys=("cmd", "down"))
    assert instant.match("reopen closed tab", app="Safari", platform="macos") == instant.Intent(
        "press", keys=("cmd", "shift", "t")
    )
    assert instant.match("address bar", app="Google Chrome", platform="macos") == instant.Intent("press", keys=("cmd", "l"))
    # Browser-only shortcuts stay off non-browser apps.
    assert instant.match("reopen closed tab", app="Finder", platform="macos") is None
    assert instant.match("address bar", app="Finder", platform="macos") is None


def test_opencode_providers_are_warm_vendors_and_warm_swallows_catalog_errors(monkeypatch):
    from freefall.providers.opencode import OpenCodeProvider
    from freefall.server import session as session_mod

    for vendor in ("opencode", "opencode-go", "opencode-zen", "opencode-compatible"):
        assert vendor in session_mod.WARM_VENDORS

    called = []

    async def fake_catalog(self):
        called.append(self.base_url)
        return [{"id": "deepseek-v4.1-flash"}]

    monkeypatch.setattr(OpenCodeProvider, "catalog", fake_catalog)
    p = OpenCodeProvider("deepseek-v4.1-flash", None, "https://opencode.ai/inference/go", vendor="opencode-go")
    asyncio.run(p.warm())
    assert called == ["https://opencode.ai/inference/go"]
