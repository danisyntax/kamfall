"""Lightweight macOS installed-app catalog for planner hints and fuzzy recovery.

Scans only standard macOS application directories (no subprocesses, no user
documents, no full paths exposed to the model). Cached briefly so repeated
tasks add essentially zero latency.
"""

from __future__ import annotations

import difflib
import os
import re
import time
from pathlib import Path

APP_DIRS = (
    "/Applications",
    "/Applications/Utilities",
    "/System/Applications",
    "/System/Applications/Utilities",
)
MAX_APPS_HINT = 160
CACHE_TTL_S = 30.0

_cache: tuple[float, tuple[str, ...]] = (0.0, ())
_ALNUM = re.compile(r"[^a-z0-9]+")

# Spoken/short aliases used only when suggesting close matches for open_not_found.
_SPOKEN_ALIASES = {
    "apple music": "Music",
    "music app": "Music",
    "itunes": "Music",
    "apple tv": "TV",
    "fl": "FL Studio",
    "flstudio": "FL Studio",
    "full studio": "FL Studio",
    "vscode": "Visual Studio Code",
    "vs code": "Visual Studio Code",
    "chrome": "Google Chrome",
    "settings": "System Settings",
    "system preferences": "System Settings",
    "preferences": "System Settings",
    "browser": "Safari",
    "files": "Finder",
    "notepad": "TextEdit",
}


def _scan_dir(path: str, *, recurse_one: bool) -> list[str]:
    names: list[str] = []
    try:
        with os.scandir(path) as it:
            for entry in it:
                name = entry.name
                if name.startswith("."):
                    continue
                if name.lower().endswith(".app"):
                    names.append(name[:-4])
                elif recurse_one and entry.is_dir(follow_symlinks=False):
                    # One level deep catches vendor folders like "~/Applications/REA tools"
                    # or "/Applications/Microsoft Office" without scanning the whole disk.
                    try:
                        with os.scandir(entry.path) as sub:
                            for child in sub:
                                if not child.name.startswith(".") and child.name.lower().endswith(".app"):
                                    names.append(child.name[:-4])
                    except OSError:
                        pass
    except OSError:
        pass
    return names


def list_installed_apps(*, home: str | None = None, now: float | None = None, use_cache: bool = True) -> list[str]:
    """Return sorted unique display names of installed `.app` bundles on macOS."""
    global _cache
    ts = time.monotonic() if now is None else now
    if use_cache and _cache[1] and ts - _cache[0] < CACHE_TTL_S:
        return list(_cache[1])
    user_home = home or str(Path.home())
    seen: dict[str, str] = {}
    for d in APP_DIRS:
        recurse = d in ("/Applications",)
        for name in _scan_dir(d, recurse_one=recurse):
            seen.setdefault(name.lower(), name)
    for name in _scan_dir(os.path.join(user_home, "Applications"), recurse_one=True):
        seen.setdefault(name.lower(), name)
    apps = sorted(seen.values(), key=str.lower)
    if use_cache:
        _cache = (ts, tuple(apps))
    return apps


def suggest_apps(query: str, installed: list[str] | None = None, limit: int = 5) -> list[str]:
    """Return up to `limit` closest installed app names for a missed `open "Name"`."""
    q = query.strip().strip('"').strip("'").lower().removesuffix(".app").strip()
    if not q:
        return []
    apps = installed if installed is not None else list_installed_apps()
    if not apps:
        return []
    target = _SPOKEN_ALIASES.get(q, q).lower()
    norm_q = _ALNUM.sub("", target)
    scored: list[tuple[float, str]] = []
    for app in apps:
        low = app.lower()
        norm_a = _ALNUM.sub("", low)
        if low == target or (norm_q and norm_a == norm_q):
            score = 1.0
        elif low.startswith(target + " ") or (norm_q and norm_a.startswith(norm_q)):
            score = 0.94
        elif target in low or (norm_q and len(norm_q) >= 3 and norm_q in norm_a):
            score = 0.85
        else:
            ratio = difflib.SequenceMatcher(None, target, low).ratio()
            ratio_norm = difflib.SequenceMatcher(None, norm_q, norm_a).ratio() if norm_q and norm_a else 0.0
            score = max(ratio, ratio_norm)
        if score >= 0.52:
            scored.append((score, app))
    scored.sort(key=lambda item: (-item[0], item[1].lower()))
    return [name for _, name in scored[:limit]]


def apps_hint(installed: list[str] | None = None, *, limit: int = MAX_APPS_HINT) -> str:
    """Compact one-line planner hint naming installed apps (no paths)."""
    apps = installed if installed is not None else list_installed_apps()
    if not apps:
        return ""
    shown = apps[:limit]
    more = f" (+{len(apps) - limit} more)" if len(apps) > limit else ""
    return (
        "Installed macOS apps (use exact name with open \"Name\" instead of opening /Applications or Launchpad): "
        + ", ".join(shown)
        + more
    )
