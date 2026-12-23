"""Phase B: the brain's confirmation wait matches the client pill + 2 s grace."""

import asyncio

import pytest

from freefall.commands import parse_line
from freefall.config import Config
from freefall.decide.fake import FakeDecider
from freefall.safety.gate import Verdict
from freefall.server.dispatch import WireGate
from freefall.server.session import Session
from brain_host import as_brain_host


@pytest.mark.parametrize("client_s, expected_countdown, expected_timeout", [
    (3.0, 5.0, 6.0),
    (10.0, 12.0, 13.0),
    (15.0, 15.0, 16.0),  # hard cap 15 s
])
def test_brain_confirm_wait_matches_client_with_grace(monkeypatch, client_s, expected_countdown, expected_timeout):
    as_brain_host(monkeypatch, "macos")
    s = Session(Config(provider="fake", decider="fake", stt="fake:search"))
    s.confirm_countdown = client_s
    seen = {}

    async def fake_request(key, kind, timeout, **data):
        seen.update(kind=kind, timeout=timeout, **data)
        return False

    s.request = fake_request
    gate = WireGate(s, FakeDecider({"risk": 0.0}))
    approved = asyncio.run(gate.ask(parse_line("press return"), Verdict("confirm", "test")))
    assert approved is False
    assert seen["countdown_s"] == expected_countdown
    assert seen["timeout"] == expected_timeout
    assert seen["kind"] == "confirm.request"


def test_session_create_validates_client_countdown():
    s = Session(Config(provider="fake", decider="fake", stt="fake:search"))

    async def create(**extra):
        return await s.create({"mode": "dry-run", "modes": ["dry-run"], **extra})

    asyncio.run(create(confirm_countdown=3))
    assert s.confirm_countdown == 3.0
    with pytest.raises(ValueError):
        asyncio.run(create(confirm_countdown=99))
    with pytest.raises(ValueError):
        asyncio.run(create(confirm_countdown="x"))
