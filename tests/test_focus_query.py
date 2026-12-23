"""Phase A: stale focus asks the client for focus right now before asking the user."""

import asyncio
import json

import pytest

from freefall.commands import parse_line
from freefall.config import Config
from freefall.decide.fake import FakeDecider
from freefall.server.dispatch import WireGate
from freefall.server.session import Session
from brain_host import as_brain_host


class FakeWS:
    def __init__(self):
        self.events = []

    async def send(self, msg):
        self.events.append(json.loads(msg))


def make_session(caps=("focus.query",), countdown=10.0):
    s = Session(Config(provider="fake", decider="fake", stt="fake:search"), FakeWS())
    s.capabilities = set(caps)
    s.confirm_countdown = countdown
    return s


def test_stale_focus_queries_client_and_avoids_unknown_focus_confirmation(monkeypatch):
    as_brain_host(monkeypatch, "macos")
    s = make_session()
    gate = WireGate(s, FakeDecider({"risk": 0.0}))

    async def run():
        task = asyncio.create_task(
            gate.assess(parse_line('type "Dead Fresh"'), None, "Task: search", blind="the focused element is unknown")
        )
        # The gate asks the client for focus right now.
        async with asyncio.timeout(1):
            while not s.ws.events:
                await asyncio.sleep(0.01)
        q = s.ws.events[-1]
        assert q["type"] == "focus.query"
        await s.receive(json.dumps({"type": "focus.result", "data": {
            "query_id": q["data"]["query_id"], "role": "AXSearchField", "title": "Search", "secure": False}}))
        v = await task
        assert v.action == "allow", v
        assert s.state["ax_focus"]["role"] == "AXSearchField"

    asyncio.run(run())


def test_secure_focus_still_asks_the_user(monkeypatch):
    as_brain_host(monkeypatch, "macos")
    s = make_session()
    gate = WireGate(s, FakeDecider({"risk": 0.0}))

    async def run():
        task = asyncio.create_task(
            gate.assess(parse_line("press return"), None, "Task: sign in", blind="the focused element is unknown")
        )
        async with asyncio.timeout(1):
            while not s.ws.events:
                await asyncio.sleep(0.01)
        q = s.ws.events[-1]
        await s.receive(json.dumps({"type": "focus.result", "data": {
            "query_id": q["data"]["query_id"], "secure": True}}))
        v = await task
        assert v.action == "confirm" and "focused element is unknown" in v.reason

    asyncio.run(run())


def test_timeout_or_missing_capability_keeps_the_floor(monkeypatch):
    as_brain_host(monkeypatch, "macos")
    for caps in ((), ("focus.query",)):
        s = make_session(caps=caps)
        gate = WireGate(s, FakeDecider({"risk": 0.0}))

        async def run():
            task = asyncio.create_task(
                gate.assess(parse_line("press return"), None, "Task: go", blind="the focused element is unknown")
            )
            if caps:
                # Never answer: the 300 ms query times out and the floor holds.
                v = await asyncio.wait_for(task, 2)
            else:
                v = await task
            assert v.action == "confirm" and "focused element is unknown" in v.reason
            if caps:
                assert s.ws.events and s.ws.events[0]["type"] == "focus.query"
            else:
                assert s.ws.events == []

        asyncio.run(run())
