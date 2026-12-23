"""At-most-once action execution bookkeeping.

Every command line the planner emits gets an ``action_id`` scoped to its
task, turn and position in the reply: ``<task_id>:<turn>:<index>``. The
ledger reserves an id before the action is dispatched and remembers its
outcome. A replayed chunk, a duplicated dispatch or a retry that tries to
execute the same id a second time is refused; callers must only reuse a turn
for a retry when nothing of it ran (which the brain already checks).

The ledger is in-memory and scoped to one Brain run: it is a safety guard
against accidental duplicate dispatch, not a durable audit log. Durable
action outcomes belong in telemetry, scrubbed of typed text.
"""

from __future__ import annotations

from dataclasses import dataclass

# Outcomes recorded for an action id.
RESERVED = "reserved"
EXECUTED = "executed"
FAILED = "failed"
SKIPPED = "skipped"


def action_id(task_id: object, turn: int, index: int) -> str:
    """Stable id for the ``index``-th command emitted in ``turn`` of a task.

    ``task_id`` may be a database integer or a caller-supplied string; the
    id is only compared within this process's ledger; it must never embed
    typed text or secrets.
    """
    return f"{task_id}:{int(turn)}:{int(index)}"


@dataclass(frozen=True)
class LedgerEntry:
    action_id: str
    turn: int
    index: int
    command: str  # verb only, never the arguments (typed text stays out of logs)
    outcome: str = RESERVED


class ActionLedger:
    """Reserves action ids once. ``reserve`` returns False for a repeat."""

    def __init__(self) -> None:
        self._entries: dict[str, LedgerEntry] = {}

    def __len__(self) -> int:
        return len(self._entries)

    def __contains__(self, key: str) -> bool:
        return key in self._entries

    def get(self, key: str) -> LedgerEntry | None:
        return self._entries.get(key)

    def reserve(self, key: str, *, turn: int, index: int, verb: str) -> bool:
        """Claim ``key``. False when it was already reserved or executed."""
        if key in self._entries:
            return False
        self._entries[key] = LedgerEntry(key, turn, index, verb)
        return True

    def finish(self, key: str, outcome: str) -> LedgerEntry | None:
        """Record the final outcome of a reserved action (no-op if unknown)."""
        entry = self._entries.get(key)
        if entry is None:
            return None
        updated = LedgerEntry(entry.action_id, entry.turn, entry.index, entry.command, outcome)
        self._entries[key] = updated
        return updated

    def outcome(self, key: str) -> str | None:
        entry = self._entries.get(key)
        return entry.outcome if entry else None

    def snapshot(self) -> dict[str, LedgerEntry]:
        return dict(self._entries)
