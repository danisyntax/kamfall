"""Phase F: open <app> and search for <text> compound instant recipe."""

import asyncio

from freefall import instant
from brain_host import as_brain_host
from test_server import client, frame, send, until


def test_open_and_search_grammar():
    assert instant.match("open Apple Music and search for Dead Fresh", platform="macos") == instant.Intent(
        "open_search", text="Apple Music", query="Dead Fresh"
    )
    assert instant.match("open Safari and search Dead Fresh") == instant.Intent(
        "open_search", text="Safari", query="Dead Fresh"
    )
    assert instant.match("open Calculator and search for x") is None
    assert instant.match("open Safari and search for") is None


def test_open_and_search_runs_through_gate_with_live_element_table(monkeypatch):
    from freefall.brain import prompt

    as_brain_host(monkeypatch, "macos")

    async def run():
        async with client("drive", drive_consent=True, capabilities=["ax.elements"]) as (ws, s):
            await send(ws, "input.text.append", text="open Apple Music and search for Dead Fresh")
            # First command: open the app (through the gate).
            c = (await until(ws, "computer.commands"))["cmds"][0]
            assert c["line"] == 'open "Apple Music"'
            await send(ws, "computer.command.results", results=[dict(cmd_id=c["cmd_id"], at=1, ok=True,
                                                                       observed={"open": "app", "opened_app": "Music"})])
            # New frame after open + AX table with a search field.
            await ws.send(frame(18, "gray"))
            await send(ws, "media.frame.meta", seq=18, display=7)
            await send(ws, "ax.elements", table="t2", frame_seq=18, frame=[128, 96], elements=[
                {"n": 1, "role": "AXSearchField", "placeholder": "Search", "x": 4, "y": 10, "w": 80, "h": 16},
            ])
            # Then focus, type and Return, each gated.
            seen = []
            for expected in ("focus #1", 'type "Dead Fresh"', "press return"):
                c = (await until(ws, "computer.commands"))["cmds"][0]
                seen.append(c["line"])
                await send(ws, "computer.command.results", results=[dict(cmd_id=c["cmd_id"], at=1, ok=True)])
            assert seen == ["focus #1", 'type "Dead Fresh"', "press return"]
            await until(ws, "task.updated", state="done")
            await asyncio.wait_for(s.job, 2)

    asyncio.run(run())
