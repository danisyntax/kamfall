"""Regression tests for macOS app-opening workflow, installed catalog, and Drive AX tables."""

import asyncio

from freefall import apps
from freefall.brain.prompt import system_prompt
from freefall.config import Config
from freefall.server import Hub
from freefall.server.dispatch import RECOVERY_HINTS, recoverable
from test_elements import FIELD, frame, payload, send, socket_dir, until, ws_connection
from test_server import APP_OWNER_TOKEN, as_brain_host, owner_fields


def test_suggest_apps_and_hint():
    installed = ["Finder", "FL Studio 20", "Google Chrome", "Music", "Safari", "Visual Studio Code"]
    assert apps.suggest_apps("FL Studio", installed)[0] == "FL Studio 20"
    assert apps.suggest_apps("full studio", installed)[0] == "FL Studio 20"
    assert apps.suggest_apps("flstudio", installed)[0] == "FL Studio 20"
    assert apps.suggest_apps("Apple Music", installed)[0] == "Music"
    assert apps.suggest_apps("vscode", installed)[0] == "Visual Studio Code"
    hint = apps.apps_hint(installed)
    assert "FL Studio 20" in hint
    assert "Music" in hint
    assert "/Applications" in hint


def test_open_not_found_is_recoverable_in_drive_only_for_open():
    assert recoverable("open_not_found", "drive") == RECOVERY_HINTS["open_not_found"]
    assert recoverable("open_not_found", "background") == RECOVERY_HINTS["open_not_found"]
    assert recoverable("no_target_app", "drive") is None
    assert recoverable("background_focus: x", "drive") is None


def test_mac_open_prompt_guides_launchservices_over_applications_and_launchpad():
    prompt = system_prompt(platform="macos", app_client=True)
    assert 'open "Exact App Name"' in prompt
    assert "Never open /Applications or Finder" in prompt
    assert "Launchpad" in prompt
    assert "Spotlight (cmd+space)" in prompt


def test_drive_screen_session_accepts_ax_elements_when_ax_first_enabled(monkeypatch):
    as_brain_host(monkeypatch, "macos")

    async def run():
        hub = Hub(
            Config(provider="fake", decider="local", stt="fake:search", ax_first=True),
            owner_token=APP_OWNER_TOKEN,
        )
        with socket_dir() as tmp:
            async with ws_connection(hub.websocket, tmp + "/ws") as ws:
                await send(
                    ws,
                    "session.create",
                    mode="drive",
                    modes=["dry-run", "background", "drive"],
                    capture="screen",
                    drive_consent=True,
                    **owner_fields(APP_OWNER_TOKEN),
                )
                await until(ws, "session.created")
                await ws.send(frame())
                await send(ws, "media.frame.meta", seq=17, display=7)
                s = next(iter(hub.sessions))
                await s.ring.wait_first()
                await send(ws, "ax.elements", **payload(FIELD))
                await asyncio.sleep(0.05)
                assert s.elements.latest is not None
                assert len(s.elements.latest) == 1
                brain = s.brain(planning=True)
                assert brain.elements is s.elements

    asyncio.run(run())


def test_background_session_without_target_still_rejects_ax_elements():
    async def run():
        hub = Hub(Config(provider="fake", decider="local", stt="fake:search", ax_first=True))
        with socket_dir() as tmp:
            async with ws_connection(hub.websocket, tmp + "/ws") as ws:
                await send(
                    ws,
                    "session.create",
                    mode="background",
                    modes=["dry-run", "background", "drive"],
                    capture="screen",
                )
                await until(ws, "session.created")
                await ws.send(frame())
                await send(ws, "media.frame.meta", seq=17, display=7)
                s = next(iter(hub.sessions))
                await s.ring.wait_first()
                await send(ws, "ax.elements", **payload(FIELD))
                err = await until(ws, "error")
                assert s.elements.latest is None and err

    asyncio.run(run())


def test_open_not_found_in_drive_suggests_installed_apps(monkeypatch):
    as_brain_host(monkeypatch, "macos")
    monkeypatch.setattr("freefall.apps.list_installed_apps", lambda **_: ["Finder", "FL Studio 20", "Music", "Safari"])
    monkeypatch.setattr("freefall.server.dispatch.scripted", lambda _: False)
    monkeypatch.setattr("freefall.server.session.scripted", lambda _: False)

    async def run():
        hub = Hub(
            Config(provider="fake", decider="local", stt="fake:search", ax_first=True),
            owner_token=APP_OWNER_TOKEN,
        )
        with socket_dir() as tmp:
            async with ws_connection(hub.websocket, tmp + "/ws") as ws:
                await send(
                    ws,
                    "session.create",
                    mode="drive",
                    modes=["dry-run", "background", "drive"],
                    capture="screen",
                    drive_consent=True,
                    **owner_fields(APP_OWNER_TOKEN),
                )
                await until(ws, "session.created")
                await ws.send(frame())
                await send(ws, "media.frame.meta", seq=17, display=7)
                s = next(iter(hub.sessions))
                await s.ring.wait_first()
                from freefall.commands import parse_line
                from freefall.clock import ActionTiming

                b = s.brain(planning=True)
                b.task = "open FL Studio"
                assert any("FL Studio 20" in h for h in b.hints)
                cmd = parse_line('open "full stduo"')
                latest = s.ring.newest()
                t = ActionTiming(1, 1, cmd.raw, latest.t, latest.t, latest.t, latest.t, latest.t)
                task = asyncio.create_task(b._dispatch(cmd, t, latest))
                sent = (await until(ws, "computer.commands"))["cmds"][0]
                await send(
                    ws,
                    "computer.command.results",
                    results=[dict(cmd_id=sent["cmd_id"], at=1, ok=False, error="open_not_found")],
                )
                await task
                assert any("FL Studio 20" in fb for fb in b.feedback)
                assert not b.killswitch.stopped

    asyncio.run(run())
