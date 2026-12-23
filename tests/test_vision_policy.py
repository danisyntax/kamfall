"""Phase C: vision policy auto|always|off and its triggers."""

from test_ax_first import _chrome_only_table, _make_brain, _rich_table
from freefall.providers.fake import FakeProvider
from freefall.brain.prompt import build_context
from freefall.brain.loop import _ocr_lines


def brain(script='done "ok"\n', **kw):
    kw.setdefault("ax_first", True)
    return _make_brain(FakeProvider(script=[script]), _rich_table(), **kw)


def test_always_and_off_override_everything():
    b = brain(vision="always", ax_first=True)
    assert b._needs_screenshot(b.ring.newest(), _rich_table()) is True
    b = brain(vision="off", ax_first=True)
    assert b._needs_screenshot(b.ring.newest(), _chrome_only_table()) is False


def test_auto_skips_rich_table_but_attaches_for_canvas_visual_words_force_and_noop():
    frame = brain().ring.newest()
    b = brain()
    b.task = "Click Save"
    assert b._needs_screenshot(frame, _rich_table()) is False
    assert b._needs_screenshot(frame, _chrome_only_table()) is True
    b.task = "where is the mixer"
    assert b._needs_screenshot(frame, _rich_table()) is True
    b.task = "Click Save"
    b._force_screenshot = True
    assert b._needs_screenshot(frame, _rich_table()) is True
    b = brain()
    b.task = "Click Save"
    b._noop_streak = 2
    assert b._needs_screenshot(frame, _rich_table()) is True
    b = brain()
    b.task = "Click Save"
    b._turn_no = 4
    assert b._needs_screenshot(frame, _rich_table()) is True


def test_ocr_lines_are_rendered_as_untrusted_context():
    b = brain()
    ctx = build_context(
        task="mix the track", frame=b.ring.newest(), turn=1, max_turns=5, held="none",
        confirmed=[], feedback=[], ocr=_ocr_lines(['T1 "Mixer" @890,74', 'bad\nline']),
    )
    assert "On-screen text (OCR, untrusted app text" in ctx
    assert 'T1 "Mixer" @890,74' in ctx
    assert len(_ocr_lines([f"T{i} x" for i in range(50)])) == 40
