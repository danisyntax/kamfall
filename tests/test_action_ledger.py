"""At-most-once action ids, cumulative stream snapshots and no-progress breaker."""

from __future__ import annotations

import asyncio

from freefall.action_ledger import EXECUTED, RESERVED, ActionLedger, action_id
from freefall.brain.loop import BrainConfig
from freefall.brain.stream_guard import StreamGuard
from freefall.decide.fake import FakeDecider

OK = FakeDecider({"risk": 0, "step_done": 0.9})
from freefall.providers.base import Delta
from test_brain import _clicks, _live, _screen_moves_after_each_action


def test_action_id_is_scoped_to_task_turn_and_index():
    assert action_id(7, 1, 1) != action_id(8, 1, 1)
    assert action_id(7, 1, 1) != action_id(7, 2, 1)
    assert action_id(7, 1, 1) != action_id(7, 1, 2)
    assert action_id("task-a", 3, 2) == "task-a:3:2"


def test_ledger_reserves_an_action_at_most_once_and_records_outcome():
    ledger = ActionLedger()
    key = action_id(1, 2, 3)
    assert ledger.reserve(key, turn=2, index=3, verb="click")
    assert not ledger.reserve(key, turn=2, index=3, verb="click")  # replay / duplicate dispatch
    assert ledger.outcome(key) == RESERVED
    assert ledger.finish(key, EXECUTED).outcome == EXECUTED
    assert ledger.outcome(key) == EXECUTED
    assert not ledger.reserve(key, turn=2, index=3, verb="click")
    assert len(ledger) == 1


def test_ledger_distinguishes_actions_in_other_turns_or_tasks():
    ledger = ActionLedger()
    assert ledger.reserve(action_id(1, 1, 1), turn=1, index=1, verb="click")
    assert ledger.reserve(action_id(1, 2, 1), turn=2, index=1, verb="click")
    assert ledger.reserve(action_id(2, 1, 1), turn=1, index=1, verb="click")
    assert len(ledger) == 3


def test_cumulative_plain_snapshots_emit_only_the_new_suffix():
    g = StreamGuard()
    out = "".join(g.feed(c) for c in ["click 1 1\n", "click 1 1\nclick 2 2\n", "click 1 1\nclick 2 2\nclick 3 3\n"])
    assert out == "click 1 1\nclick 2 2\nclick 3 3\n"
    assert g.snapshots == 2


def test_cumulative_snapshots_through_the_brain_run_each_line_once():
    brain, provider, backend, _ = _live(
        'click 100 200\nclick 300 400\ndone "ok"\n', decider=OK, early_done_threshold=None, max_turns=1
    )
    _screen_moves_after_each_action(brain)
    original = provider.stream

    async def cumulative(messages, **kw):
        collected = ""
        async for chunk in original(messages, **kw):
            collected += chunk
            yield collected  # every chunk is the full reply so far

    provider.stream = cumulative
    result = asyncio.run(brain.run("click twice"))
    assert _clicks(backend) == 2
    assert result.status == "done"


def test_replayed_delta_chunks_are_not_dispatched_twice():
    brain, provider, backend, _ = _live(
        'click 100 200\ndone "ok"\n', decider=OK, early_done_threshold=None, max_turns=1
    )
    _screen_moves_after_each_action(brain)
    original = provider.stream

    async def replay(messages, **kw):
        offset = 0
        async for chunk in original(messages, **kw):
            yield Delta(chunk, offset, 0)
            yield Delta(chunk, offset, 0)  # exact replay of every chunk
            offset += len(chunk)

    provider.stream = replay
    result = asyncio.run(brain.run("click once"))
    assert _clicks(backend) == 1
    assert result.status == "done"


def test_no_progress_circuit_breaker_uses_configured_attempts():
    # Default breaker: two executed no-progress repeats, the third batch is skipped.
    brain, provider, backend, _ = _live('click 900 700\n', max_turns=8)
    result = asyncio.run(brain.run("click the same spot"))
    assert result.status == "stuck"
    assert _clicks(backend) == 2
    assert brain.cfg.max_no_progress == 2

    # Raising the setting allows more no-progress attempts before stopping.
    brain, provider, backend, _ = _live('click 900 700\n', max_turns=10, max_no_progress=3)
    result = asyncio.run(brain.run("click the same spot"))
    assert result.status == "stuck"
    assert _clicks(backend) == 3


def test_action_ledger_ids_are_logged_and_never_contain_typed_text():
    brain, provider, backend, _ = _live(
        'type "secret-value"\ndone "ok"\n', decider=OK, early_done_threshold=None, max_turns=1
    )
    _screen_moves_after_each_action(brain)
    result = asyncio.run(brain.run("type the secret"))
    assert result.status == "done"
    keys = [t.extra.get("action_id") for t in result.timings]
    assert all(isinstance(k, str) and k for k in keys)
    assert len(set(keys)) == len(keys)
    assert all("secret-value" not in k for k in keys)
    # Ledger recorded each line exactly once as executed.
    assert len(brain.ledger) == len(result.timings)


def test_stop_during_stream_prevents_later_actions():
    brain, provider, backend, _ = _live('click 100 200\ntype "never"\ndone "no"\n', max_turns=1)
    original = provider.stream

    async def stop_after_first(messages, **kw):
        first = True
        async for chunk in original(messages, **kw):
            yield chunk
            if first:
                first = False
                brain.killswitch.trigger("user stop")

    provider.stream = stop_after_first
    result = asyncio.run(brain.run("stop midway"))
    assert result.status == "stopped"
    assert [e.text for e in backend.posted if e.kind == "unicode"] == []


def test_no_progress_halt_stops_after_configured_limit_with_explicit_decider():
    brain, provider, backend, _ = _live(
        'click 900 700\ndone "finished"\n',
        decider=FakeDecider({"risk": 0, "step_done": 0.0}),
        max_turns=8,
    )
    result = asyncio.run(brain.run("click the same spot"))
    assert result.status == "stuck"
    assert result.turns < 8


def test_stale_screenshot_is_not_fresh_feedback_for_an_action():
    from freefall.capture.ring import FrameRing, shows_after
    from freefall.clock import SessionClock
    from freefall.types import Frame

    clock = SessionClock()
    ring = FrameRing()
    stale = ring.push(Frame(b"\xff\xd8old", 100, 100, clock.now() - 1.0, changed=True, meta={"captured": 1.0}))
    assert not shows_after(stale, clock.now(), client_t=2.0)
    fresh = ring.push(Frame(b"\xff\xd8new", 100, 100, clock.now(), changed=True, meta={"captured": 3.0}))
    assert shows_after(fresh, clock.now(), client_t=2.0)
    # A fresh changed frame after the action is returned; the stale one is not.
    got = asyncio.run(ring.wait_change_after(clock.now() - 2.0, 0.1, client_t=2.0))
    assert got is not None and got.seq == fresh.seq


def test_failed_action_acknowledgement_is_recorded_and_not_replayed():
    brain, provider, backend, _ = _live('click 100 200\nclick 300 400\ndone "ok"\n', max_turns=1)
    _screen_moves_after_each_action(brain)
    run_once = brain.executor.execute
    calls = 0

    async def flaky(cmd, frame):
        nonlocal calls
        calls += 1
        if calls == 1:
            raise RuntimeError("ack dropped")
        return await run_once(cmd, frame)

    brain.executor.execute = flaky
    result = asyncio.run(brain.run("click"))
    assert result.status == "error"
    # The failed line is kept in the ledger as failed/skipped and never re-posted.
    assert calls == 1
    assert "ack dropped" in result.error


def test_duplicate_dispatch_of_the_same_action_id_runs_once():
    from freefall.clock import ActionTiming
    from freefall.commands import parse_line

    brain, provider, backend, _ = _live("", decider=OK, max_turns=1)
    brain.task = "click"
    frame = brain.ring.newest()
    cmd = parse_line("click 120 140")
    timing = ActionTiming(turn=1, index=1, command='click 120 140')
    timing.extra["action_id"] = "task:1:1"
    timing.extra["screenshot_seq"] = frame.seq

    async def go():
        await brain._dispatch(cmd, timing, frame)
        await brain._dispatch(cmd, timing, frame)

    asyncio.run(go())
    assert _clicks(backend) == 1
    assert timing.extra.get("duplicate_prevented") is True
    assert brain.ledger.outcome("task:1:1") == "executed"


def test_cancelled_action_mid_run_blocks_queued_actions():
    brain, provider, backend, _ = _live('click 100 200\nclick 300 400\ndone "no"\n', max_turns=1)
    _screen_moves_after_each_action(brain)
    inner = brain.executor.execute

    async def stop_on_first(cmd, frame):
        result = await inner(cmd, frame)
        brain.killswitch.trigger("user stop")
        return result

    brain.executor.execute = stop_on_first
    result = asyncio.run(brain.run("click twice"))
    assert result.status == "stopped"
    assert _clicks(backend) == 1


def test_legitimate_repeated_typing_into_a_new_field_works():
    brain, provider, backend, _ = _live(
        ['type "hello"\n', 'click 500 500\ntype "hello"\n', 'done "both fields"\n'],
        decider=OK,
        early_done_threshold=None,
        max_turns=3,
    )
    _screen_moves_after_each_action(brain)
    result = asyncio.run(brain.run("type hello in both fields"))
    assert result.status == "done"
    typed = [e.text for e in backend.posted if e.kind == "unicode"]
    assert "".join(typed).count("hello") == 2
