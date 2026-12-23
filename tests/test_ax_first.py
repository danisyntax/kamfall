"""Tests for Jev-style AX-first mode (skip screenshot uploads when the app
exposes an actionable accessibility table, automatic screenshot fallback for
custom/canvas apps like FL Studio, `look`, and blind-coordinate blocking)."""

import asyncio
from io import BytesIO
from types import SimpleNamespace

from PIL import Image

from freefall.brain.loop import Brain, BrainConfig, ExecResult
from freefall.brain.prompt import build_context
from freefall.clock import SessionClock
from freefall.commands import parse_line
from freefall.config import Config
from freefall.safety.gate import SafetyGate
from freefall.safety.killswitch import KillSwitch
from freefall.elements import ElementTable, actionable_count, has_actionable_elements
from freefall.providers.fake import FakeProvider
from freefall.types import Frame


def _jpeg(w: int = 1280, h: int = 800) -> bytes:
    buf = BytesIO()
    Image.new("RGB", (w, h), (30, 40, 50)).save(buf, "JPEG")
    return buf.getvalue()


def _frame(seq: int = 1) -> Frame:
    return Frame(jpeg=_jpeg(), width=1280, height=800, t=1.0, seq=seq)


def _rich_table(seq: int = 1) -> ElementTable:
    return ElementTable(
        table="t1",
        frame_seq=seq,
        width=1280,
        height=800,
        elements={
            1: {"role": "AXTextField", "title": "Search", "x": 100, "y": 40, "w": 300, "h": 28},
            2: {"role": "AXButton", "title": "Back", "x": 20, "y": 40, "w": 32, "h": 28},
            3: {"role": "AXLink", "title": "Sign in", "x": 900, "y": 40, "w": 80, "h": 28},
        },
    )


def _chrome_only_table(seq: int = 1) -> ElementTable:
    return ElementTable(
        table="t2",
        frame_seq=seq,
        width=1280,
        height=800,
        elements={
            1: {"role": "AXButton", "title": "Close", "x": 10, "y": 10, "w": 12, "h": 12},
            2: {"role": "AXButton", "title": "Minimize", "x": 30, "y": 10, "w": 12, "h": 12},
            3: {"role": "AXStaticText", "title": "FL Studio", "x": 100, "y": 10, "w": 100, "h": 20},
        },
    )


class _FakeRing:
    def __init__(self, frame: Frame):
        self._frame = frame
        self.seq = frame.seq
        self.changes = 0

    def latest(self, n: int = 1):
        return [self._frame]

    def newest(self):
        return self._frame

    async def wait_first(self, timeout=None):
        return self._frame

    async def wait_change_after(self, t, timeout, client_t=None):
        return None


class _FakeElements:
    def __init__(self, table: ElementTable | None):
        self.table = table

    async def wait_for(self, seq: int, width: int, height: int, timeout=None):
        return self.table


class _NoopExecutor:
    def __init__(self):
        self.held = SimpleNamespace(describe=lambda: "none")
        self.calls: list[str] = []

    async def execute(self, cmd, *args, **kwargs):
        self.calls.append(cmd.raw)
        return ExecResult(cmd)

    def release_all(self):
        return []


def _make_brain(provider, table, **cfg_kwargs):
    frame = _frame()
    cfg = BrainConfig(dry_run=True, verify_done=False, **cfg_kwargs)
    return Brain(
        provider=provider,
        decider=None,
        ring=_FakeRing(frame),
        gate=SafetyGate(None),
        executor=_NoopExecutor(),
        clock=SessionClock(),
        killswitch=KillSwitch(),
        config=cfg,
        elements=_FakeElements(table),
        printer=lambda _line: None,
    )


def test_actionable_element_detection_distinguishes_apps_from_canvas():
    assert has_actionable_elements(_rich_table()) is True
    assert actionable_count(_rich_table()) == 3
    assert has_actionable_elements(_chrome_only_table()) is False
    assert has_actionable_elements(None) is False
    disabled = ElementTable(
        table="t3",
        frame_seq=1,
        width=1280,
        height=800,
        elements={
            i: {"role": "AXButton", "title": f"B{i}", "enabled": False, "x": 10, "y": 10, "w": 20, "h": 20}
            for i in range(1, 5)
        },
    )
    assert has_actionable_elements(disabled) is False


def test_look_command_parses_and_default_config_enables_ax_first():
    cmd = parse_line("look")
    assert cmd is not None and cmd.verb == "look" and cmd.args == {}
    assert Config().ax_first is True
    assert BrainConfig().ax_first is False


def test_ax_first_context_explains_no_image_mode():
    ctx = build_context(
        task="Search for Jev",
        frame=_frame(),
        turn=1,
        max_turns=10,
        held="none",
        confirmed=[],
        feedback=[],
        elements=['#1 textfield "Search" @250,54'],
        ax_only=True,
    )
    assert "no image attached" in ctx
    assert "Do NOT guess X Y coordinates" in ctx
    assert "reply look" in ctx


def test_ax_first_skips_screenshot_on_rich_table_and_blocks_blind_coords():
    provider = FakeProvider(script=['click 500 300\n', 'done "checked"\n'])
    brain = _make_brain(provider, _rich_table(), ax_first=True)
    res = asyncio.run(brain.run("Click a button"))
    assert res.status == "done"
    # Turn 1 skipped the image upload; turn 2 attached it because turn 1 tried raw coordinates.
    assert provider.calls[0]["images"] == 0
    assert provider.calls[1]["images"] == 1
    assert "click 500 300" not in brain.executor.calls


def test_ax_first_look_requests_screenshot_on_next_turn():
    provider = FakeProvider(script=["look\n", 'done "saw it"\n'])
    brain = _make_brain(provider, _rich_table(), ax_first=True)
    res = asyncio.run(brain.run("Inspect the screen"))
    assert res.status == "done"
    assert provider.calls[0]["images"] == 0
    assert provider.calls[1]["images"] == 1


def test_ax_first_falls_back_to_screenshot_for_canvas_or_guide_mode():
    p_canvas = FakeProvider(script=['done "fl studio"\n'])
    b_canvas = _make_brain(p_canvas, _chrome_only_table(), ax_first=True)
    r_canvas = asyncio.run(b_canvas.run("Adjust knob"))
    assert r_canvas.status == "done"
    assert p_canvas.calls[0]["images"] == 1

    p_guide = FakeProvider(script=['say "Right there."\n'])
    b_guide = _make_brain(p_guide, _rich_table(), ax_first=True, guide=True)
    r_guide = asyncio.run(b_guide.run("Where is sign in?"))
    assert r_guide.status == "done"
    assert p_guide.calls[0]["images"] == 1
