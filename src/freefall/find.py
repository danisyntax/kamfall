"""Local file lookup for "open my <name>" and similar requests.

Read-only Spotlight search (`mdfind -onlyin ~`): only file and folder names
under the home folder, never file contents. Results are limited to a safe
document/media allowlist; hidden folders, caches, bundles and anything whose
real path escapes the home folder are refused.
"""

from __future__ import annotations

import os
import subprocess
from pathlib import Path
from typing import Callable

MAX_RESULTS = 5
TIMEOUT_S = 1.5

# Same document/media allowlist as app/Sources/FreefallCore/OpenTarget.swift.
DOCUMENT_EXTENSIONS = frozenset(
    {
        "flp", "als", "logicx", "pdf", "txt", "md", "rtf", "docx", "xlsx", "pptx",
        "pages", "numbers", "key", "csv", "png", "jpg", "jpeg", "heic", "gif",
        "mp3", "wav", "aiff", "m4a", "flac", "mp4", "mov", "mkv",
    }
)
EXCLUDED_DIRS = frozenset(
    {"Library", "Caches", "caches", "node_modules", ".git", ".Trash", "__pycache__"}
)


def _allowed(path: str, home_real: str) -> str | None:
    """The real path when it is an allowed file under home, else None."""
    if not path or "\x00" in path or "\n" in path:
        return None
    real = os.path.realpath(os.path.abspath(path))
    if real != home_real and not real.startswith(home_real + os.sep):
        return None
    rel = os.path.relpath(real, home_real)
    parts = rel.split(os.sep)
    if any(p.startswith(".") for p in parts):
        return None
    if any(p in EXCLUDED_DIRS for p in parts[:-1]):
        return None
    if any(parts[i] in EXCLUDED_DIRS for i in range(max(0, len(parts) - 2)) if parts[i] == "Library"):
        return None
    ext = os.path.splitext(real)[1].lower().lstrip(".")
    if ext not in DOCUMENT_EXTENSIONS:
        return None
    try:
        if not os.path.isfile(real):
            return None
    except OSError:
        return None
    return real


def find_files(
    query: str,
    *,
    home: str | os.PathLike[str] | None = None,
    timeout: float = TIMEOUT_S,
    max_results: int = MAX_RESULTS,
    run: Callable[..., object] | None = None,
) -> list[str]:
    """Up to `max_results` allowed file paths for `query` under the home folder."""
    q = (query or "").strip()
    if not q or len(q) > 120 or any(ord(c) < 32 for c in q):
        return []
    home_path = os.path.realpath(str(home if home is not None else Path.home()))
    runner = run or subprocess.run
    try:
        proc = runner(
            ["mdfind", "-onlyin", home_path, "-name", q],
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
    except Exception:
        return []
    if getattr(proc, "returncode", 1) != 0:
        return []
    stdout = getattr(proc, "stdout", "") or ""
    candidates: list[str] = []
    seen: set[str] = set()
    for line in stdout.splitlines():
        real = _allowed(line.strip(), home_path)
        if real and real not in seen:
            seen.add(real)
            candidates.append(real)

    def rank(path: str) -> tuple[int, int, str]:
        low = path.lower()
        backup = any(w in low for w in ("backup", "overwritten", "autosaved", "~"))
        return (1 if backup else 0, len(path), low)

    candidates.sort(key=rank)
    return candidates[:max_results]
