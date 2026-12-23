"""Phase D: input.heard captions only to capable clients; local speech preload."""

import asyncio
import json
from unittest.mock import AsyncMock

from freefall.audio import local_speech
from freefall.config import Config
from freefall.server.session import Session


class FakeWS:
    def __init__(self):
        self.events = []

    async def send(self, msg):
        if isinstance(msg, str):
            self.events.append(json.loads(msg))


def test_input_heard_only_for_capable_clients():
    async def run(caps):
        ws = FakeWS()
        s = Session(Config(provider="fake", decider="fake", stt="fake:search"), ws)
        s.capabilities = set(caps)
        s.start = AsyncMock()
        s.transcribe = AsyncMock(return_value="open safari")
        await s.listen(b"\x00\x10" * 100)
        heard = [e for e in ws.events if e["type"] == "input.heard"]
        if "heard.text" in caps:
            assert len(heard) == 1
            assert heard[0]["data"]["text"] == "open safari" and heard[0]["data"]["final"] is True
        else:
            assert heard == []

    asyncio.run(run({"heard.text"}))
    asyncio.run(run(set()))


def test_local_speech_preloads_on_session_create_unless_disabled(monkeypatch):
    monkeypatch.delenv("FREEFALL_NO_SPEECH_PRELOAD", raising=False)
    calls = []
    monkeypatch.setattr(local_speech, "preload", lambda spec: calls.append(spec))

    async def create(cfg):
        s = Session(cfg)
        await s.create({"mode": "dry-run", "modes": ["dry-run"]})

    asyncio.run(create(Config(provider="fake", decider="fake", stt="parakeet:v3")))
    assert calls == ["parakeet:v3"]
    asyncio.run(create(Config(provider="fake", decider="fake", stt="fake:search")))
    assert calls == ["parakeet:v3"]
    monkeypatch.setenv("FREEFALL_NO_SPEECH_PRELOAD", "1")
    asyncio.run(create(Config(provider="fake", decider="fake", stt="parakeet:v3")))
    assert calls == ["parakeet:v3"]
