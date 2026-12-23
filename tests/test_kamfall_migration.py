"""Kamfall v0.1: non-destructive migration from Freefall config and model cache."""

from __future__ import annotations

from pathlib import Path

from freefall import config as config_mod
from freefall.audio import local_speech


def test_legacy_freefall_config_is_read_when_no_kamfall_config_exists(tmp_path, monkeypatch):
    old = tmp_path / ".config" / "freefall" / "config.toml"
    old.parent.mkdir(parents=True)
    old.write_text('provider = "ollama:qwen3-vl:4b"\n[base_urls]\nollama = "http://127.0.0.1:8787/v1"\n', encoding="utf-8")
    paths = [tmp_path / ".config" / "kamfall" / "config.toml", old, tmp_path / "freefall.toml"]
    monkeypatch.setattr(config_mod, "CONFIG_PATHS", paths)
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.chdir(tmp_path)
    cfg = config_mod.load_config()
    assert cfg.provider == "ollama:qwen3-vl:4b"
    assert cfg.base_urls["ollama"] == "http://127.0.0.1:8787/v1"


def test_kamfall_config_wins_without_deleting_freefall_config(tmp_path, monkeypatch):
    old = tmp_path / ".config" / "freefall" / "config.toml"
    new = tmp_path / ".config" / "kamfall" / "config.toml"
    old.parent.mkdir(parents=True)
    new.parent.mkdir(parents=True)
    old.write_text('provider = "openai:gpt-6-luna"\n', encoding="utf-8")
    new.write_text('provider = "opencode-go:deepseek-v4.1-flash"\n', encoding="utf-8")
    paths = [new, old, tmp_path / "freefall.toml"]
    monkeypatch.setattr(config_mod, "CONFIG_PATHS", paths)
    monkeypatch.setenv("HOME", str(tmp_path))
    monkeypatch.chdir(tmp_path)
    cfg = config_mod.load_config()
    assert cfg.provider == "opencode-go:deepseek-v4.1-flash"
    assert old.exists() and "openai:gpt-6-luna" in old.read_text()  # untouched


def test_legacy_freefall_speech_models_are_reused_without_deleting(tmp_path, monkeypatch):
    monkeypatch.delenv("FREEFALL_MODELS_DIR", raising=False)
    monkeypatch.delenv("KAMFALL_MODELS_DIR", raising=False)
    monkeypatch.setattr(Path, "home", lambda: tmp_path)
    legacy = tmp_path / "Library/Application Support/Freefall/models"
    legacy.mkdir(parents=True)
    (legacy / "x").write_text("model", encoding="utf-8")
    assert local_speech.models_root() == legacy
    new = tmp_path / "Library/Application Support/Kamfall/models"
    new.mkdir(parents=True)
    assert local_speech.models_root() == new


def test_kamfall_models_dir_env_is_supported(tmp_path, monkeypatch):
    monkeypatch.delenv("FREEFALL_MODELS_DIR", raising=False)
    monkeypatch.setenv("KAMFALL_MODELS_DIR", str(tmp_path / "m"))
    assert local_speech.models_root() == tmp_path / "m"
