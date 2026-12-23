"""Phase F: local Spotlight find (read-only, allowlisted, under home)."""

import os
from types import SimpleNamespace

from freefall import find
from freefall.instant import Intent, match


def test_find_grammar_and_instant_open_my_file():
    assert match("open my Dead Fresh FLP", platform="macos") == Intent("find", text="Dead Fresh FLP")
    assert match("find my tax return file", platform="macos") == Intent("find", text="tax return")
    # Existing "open my <app>" stays an app open, not a file search.
    assert match("open my Rain  Notes APP, Please.!", platform="macos") == Intent("open", text="Rain  Notes")


def test_find_files_filters_hidden_caches_outside_home_bundles_and_non_allowlisted(tmp_path, monkeypatch):
    home = tmp_path / "home"
    (home / "Documents").mkdir(parents=True)
    (home / "Library" / "Caches").mkdir(parents=True)
    good = home / "Documents" / "Dead Fresh.flp"
    good.write_text("x")
    (home / "Documents" / "notes.txt").write_text("x")
    (home / "Documents" / ".hidden.flp").write_text("x")
    (home / "Library" / "Caches" / "cache.flp").write_text("x")
    (home / "Documents" / "evil.sh").write_text("x")
    (home / "Documents" / "Song.logicx").mkdir()
    outside = tmp_path / "outside.flp"
    outside.write_text("x")
    link = home / "Documents" / "link.flp"
    os.symlink(outside, link)
    stdout = "\n".join(str(p) for p in [
        good, home / "Documents" / "notes.txt", home / "Documents" / ".hidden.flp",
        home / "Library" / "Caches" / "cache.flp", home / "Documents" / "evil.sh",
        home / "Documents" / "Song.logicx", link, outside,
    ])

    def runner(cmd, **kw):
        assert cmd[:5] == ["mdfind", "-onlyin", os.path.realpath(home), "-name", "Dead Fresh"]
        assert kw["timeout"] == 1.5 and kw["capture_output"] is True
        return SimpleNamespace(returncode=0, stdout=stdout)

    found = find.find_files("Dead Fresh", home=home, run=runner)
    assert set(found) == {os.path.realpath(good), os.path.realpath(home / "Documents" / "notes.txt")}
    assert len(found) == 2


def test_find_files_timeout_and_errors_are_quiet():
    def boom(*a, **kw):
        raise TimeoutError("slow")

    assert find.find_files("x", home="/tmp/home", run=boom) == []
    assert find.find_files("", home="/tmp/home", run=boom) == []
    assert find.find_files("a" * 200, home="/tmp/home", run=boom) == []


def test_find_files_limits_results(tmp_path):
    home = tmp_path / "home"
    home.mkdir()
    paths = []
    for i in range(8):
        p = home / f"mix {i}.flp"
        p.write_text("x")
        paths.append(str(p))

    def runner(cmd, **kw):
        return SimpleNamespace(returncode=0, stdout="\n".join(paths))

    assert len(find.find_files("mix", home=home, max_results=5, run=runner)) == 5
