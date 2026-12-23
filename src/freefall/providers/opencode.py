"""Native OpenCode inference: OpenCode Go, OpenCode Zen/Console and generic
OpenCode-compatible gateways, through the official OpenAI Chat Completions
interface documented at https://opencode.ai/docs/console/api/inference/.

Interfaces verified against the official docs (Dec 2026):
- Pay-as-you-go / Console (Zen): base ``https://opencode.ai/inference``,
  Chat Completions at ``/openai/v1/chat/completions``, models at
  ``/v1/models``.
- Go: base ``https://opencode.ai/inference/go``, Chat Completions at
  ``/openai/v1/chat/completions``, models at ``/v1/models``. Go requires a
  stable ``x-opencode-session`` header and an identifying User-Agent.
- Auth: ``Authorization: Bearer <OPENCODE_API_KEY>``.
- Model entries carry ``modalities.input`` and ``capabilities.reasoning``
  (``supported`` and ``effort`` list).

Reasoning fields (``reasoning_content``, ``reasoning``, ``thinking``) are
never yielded as planner commands: only ``delta.content`` is executable.
Each provider instance owns a fresh session id, and a fresh provider is
built for each task, so conversations never leak across tasks. Remote
OpenCode endpoints stay remote even when reached through a localhost proxy:
the safety gate classifies the provider by name, not by hostname.
"""

from __future__ import annotations

import hashlib
import secrets
import time
from dataclasses import dataclass, field
from typing import Any, AsyncIterator, Sequence
from urllib.parse import urlsplit

import httpx

from ..config import _is_loopback
from ..redact import redact
from ._http import USER_AGENT, _origin, client as http_client, sse_json
from .base import Delta, Frame, Message, ProviderError, StreamTiming, ToolSpec

DEFAULT_BASES = {
    "opencode": "https://opencode.ai/inference",
    "opencode-zen": "https://opencode.ai/inference",
    "opencode-go": "https://opencode.ai/inference/go",
    # A generic local/remote OpenCode-compatible gateway. Must be configured
    # (base_urls.opencode-compatible / FREEFALL_OPENCODE_COMPATIBLE_BASE_URL).
    "opencode-compatible": "",
}
DEFAULT_TIMEOUT_S = 120.0
DEFAULT_CONNECT_TIMEOUT_S = 15.0
REASONING_FIELDS = ("reasoning_content", "reasoning", "thinking")
# Catalog entries from the public model list are cached briefly in memory
# (keyed by base URL, never by API key) so one task does not refetch per turn.
CATALOG_TTL_S = 300.0
_catalog_cache: dict[str, tuple[float, list[dict[str, Any]]]] = {}


def chat_endpoint(base_url: str) -> str:
    """The official OpenAI Chat Completions URL under an OpenCode base."""
    b = base_url.rstrip("/")
    if b.endswith("/chat/completions"):
        return b
    if b.endswith("/openai/v1") or b.endswith("/v1"):
        return f"{b}/chat/completions"
    return f"{b}/openai/v1/chat/completions"


def models_endpoint(base_url: str) -> str:
    """The documented model list URL for an OpenCode or compatible base."""
    b = base_url.rstrip("/")
    if b.endswith("/chat/completions"):
        b = b[: -len("/chat/completions")]
    if b.endswith("/openai/v1"):
        b = b[: -len("/openai/v1")] + "/v1"
    if b.endswith("/v1"):
        return f"{b}/models"
    return f"{b}/v1/models"


@dataclass(frozen=True)
class ModelCapabilities:
    vision: bool = False
    streaming: bool = True
    reasoning: bool = False
    reasoning_efforts: tuple[str, ...] = ()
    context: int = 0
    output: int = 0


def capabilities_from_entry(entry: dict[str, Any]) -> ModelCapabilities:
    """Parse one models-list entry (OpenAI list shape + models.dev fields)."""
    mods = entry.get("modalities") if isinstance(entry, dict) else None
    inputs = mods.get("input") if isinstance(mods, dict) else None
    vision = False
    if isinstance(inputs, list):
        vision = any(str(x).lower().startswith("image") or str(x).lower() == "vision" for x in inputs)
    elif entry.get("vision") is True:
        vision = True
    caps = entry.get("capabilities") if isinstance(entry, dict) else None
    reasoning = False
    efforts: list[str] = []
    if isinstance(caps, dict):
        r = caps.get("reasoning")
        if isinstance(r, dict):
            reasoning = bool(r.get("supported", r.get("effort") is not None))
            if isinstance(r.get("effort"), list):
                efforts = [str(e) for e in r["effort"] if isinstance(e, str)]
        elif isinstance(r, bool):
            reasoning = r
        if caps.get("tools") is False:
            pass  # tools are not used by the line planner
    if isinstance(entry.get("reasoning"), bool):
        reasoning = bool(entry["reasoning"])
    if not reasoning and efforts:
        reasoning = True
    limit = entry.get("limit") if isinstance(entry, dict) else None
    context = int(limit.get("context") or 0) if isinstance(limit, dict) else 0
    output = int(limit.get("output") or 0) if isinstance(limit, dict) else 0
    return ModelCapabilities(vision, True, reasoning, tuple(efforts), context, output)


def _headers(key: str | None, session_id: str, custom: dict[str, str] | None = None) -> dict[str, str]:
    h = {
        "content-type": "application/json",
        "accept": "text/event-stream",
        "user-agent": "kamfall/0.1 (+https://opencode.ai)",
        "x-opencode-session": session_id,
    }
    if key:
        h["authorization"] = f"Bearer {key}"
    for name, value in (custom or {}).items():
        low = name.strip().lower()
        if not low or any(c in name + value for c in "\r\n"):
            continue
        if low == "authorization" and key:
            continue  # the Keychain key always wins; never send two
        h[low] = value
    return h


async def fetch_models(
    base_url: str,
    api_key: str | None,
    *,
    timeout: httpx.Timeout | None = None,
    headers: dict[str, str] | None = None,
) -> list[dict[str, Any]]:
    """GET the documented model list using the pooled keep-alive client so TLS
    sessions are reused across warm-up and turns. Raises ProviderError with status."""
    url = models_endpoint(base_url)
    try:
        c = http_client(_origin(url))
        req_timeout = timeout or httpx.Timeout(15.0)
        resp = await c.get(url, headers=headers or {}, timeout=req_timeout)
    except httpx.HTTPError as exc:
        raise ProviderError(f"could not reach {urlsplit(url).host}: {type(exc).__name__}") from exc
    if resp.status_code >= 400:
        detail = ""
        try:
            body = resp.json()
            err = body.get("error", body) if isinstance(body, dict) else body
            detail = err.get("message", "") if isinstance(err, dict) else str(err)
        except Exception:
            detail = resp.text[:200]
        detail = redact(str(detail))[:200]
        raise ProviderError(
            f"HTTP {resp.status_code} from {urlsplit(url).host}: {detail}", status=resp.status_code
        )
    try:
        data = resp.json()
    except ValueError as exc:
        raise ProviderError(f"{urlsplit(url).host} returned a non-JSON model list") from exc
    items = data.get("data") if isinstance(data, dict) else None
    if not isinstance(items, list):
        raise ProviderError(f"{urlsplit(url).host} returned no model list")
    return [e for e in items if isinstance(e, dict)]


def _catalog_key(base_url: str) -> str:
    return hashlib.sha256(base_url.encode()).hexdigest()[:16]


def clear_catalog_cache() -> None:
    _catalog_cache.clear()


class OpenCodeProvider:
    supports_images = True  # refined from the documented model list before use
    supports_audio_in = False
    vendor = "opencode"

    def __init__(
        self,
        model: str,
        api_key: str | None,
        base_url: str,
        *,
        vendor: str = "opencode",
        reasoning_effort: str = "",
        request_timeout_s: float = DEFAULT_TIMEOUT_S,
        connect_timeout_s: float = DEFAULT_CONNECT_TIMEOUT_S,
        max_output_tokens: int = 0,
        streaming: bool = True,
        custom_headers: dict[str, str] | None = None,
        session_id: str | None = None,
        catalog: list[dict[str, Any]] | None = None,
    ):
        self.vendor = vendor
        self.model = model.strip()
        self.name = f"{vendor}:{self.model}"
        self._key = api_key
        self.base_url = base_url.rstrip("/")
        self.reasoning_effort = reasoning_effort.strip()
        self.request_timeout_s = max(1.0, float(request_timeout_s))
        self.connect_timeout_s = max(1.0, float(connect_timeout_s))
        self.max_output_tokens = int(max_output_tokens or 0)
        self.streaming = bool(streaming)
        self.custom_headers = dict(custom_headers or {})
        # Stable within one provider instance (= one task), fresh across tasks.
        self.session_id = session_id or "ses_" + secrets.token_hex(12)
        self.timing = StreamTiming()
        self.last_reasoning_chars = 0
        self._catalog: list[dict[str, Any]] | None = list(catalog) if catalog is not None else None
        self._capabilities: ModelCapabilities | None = None

    # ----------------------------------------------------------- capabilities
    def headers(self) -> dict[str, str]:
        return _headers(self._key, self.session_id, self.custom_headers)

    async def warm(self) -> None:
        """Warm the pooled TLS connection and model catalog cache on session
        start (no screen data, no prompt, no completion request). Failures are
        ignored here; the first task turn reports real errors."""
        if not self.base_url:
            return
        try:
            await self.catalog()
        except ProviderError:
            pass

    async def catalog(self) -> list[dict[str, Any]]:
        if self._catalog is not None:
            return self._catalog
        key = _catalog_key(self.base_url)
        hit = _catalog_cache.get(key)
        if hit and time.monotonic() - hit[0] < CATALOG_TTL_S:
            self._catalog = hit[1]
            return self._catalog
        items = await fetch_models(
            self.base_url,
            self._key,
            timeout=httpx.Timeout(
                connect=self.connect_timeout_s, read=min(self.request_timeout_s, 30.0), write=30.0, pool=10.0
            ),
            headers={"authorization": f"Bearer {self._key}"} if self._key else {},
        )
        _catalog_cache[key] = (time.monotonic(), items)
        self._catalog = items
        return items

    async def capabilities(self) -> ModelCapabilities:
        if self._capabilities is not None:
            return self._capabilities
        try:
            items = await self.catalog()
        except ProviderError as exc:
            raise ProviderError(
                f"could not verify the capabilities of {self.vendor}:{self.model} "
                f"(model list failed: {exc}). Use Refresh Models in Settings > Models or pick another model."
            ) from exc
        for entry in items:
            if str(entry.get("id", "")) == self.model:
                self._capabilities = capabilities_from_entry(entry)
                self.supports_images = self._capabilities.vision
                return self._capabilities
        raise ProviderError(
            f"{self.vendor} does not list model {self.model!r}; pick a model from Refresh Models in Settings > Models"
        )

    async def check_request(self, images: Sequence[Frame], reasoning_effort: str | None = None) -> None:
        """Validate model capabilities before sending any frames or effort."""
        effort = (self.reasoning_effort if reasoning_effort is None else reasoning_effort).strip()
        if not images and not effort:
            return
        caps = await self.capabilities()
        if images and not caps.vision:
            raise ProviderError(
                f"{self.vendor}:{self.model} does not support image input, so it cannot see screenshots; "
                "pick a vision model in Settings > Models"
            )
        if effort:
            if not caps.reasoning:
                raise ProviderError(
                    f"{self.vendor}:{self.model} does not support reasoning effort; clear it in Settings > Models"
                )
            if caps.reasoning_efforts and effort not in caps.reasoning_efforts:
                allowed = ", ".join(caps.reasoning_efforts)
                raise ProviderError(
                    f"reasoning effort {effort!r} is not supported by {self.model}; choose one of: {allowed}"
                )

    # -------------------------------------------------------------- streaming
    def payload(self, messages: list[Message], images: Sequence[Frame], max_tokens: int) -> dict[str, Any]:
        out: list[dict[str, Any]] = [{"role": m.role, "content": m.content} for m in messages]
        if images:
            if not out or out[-1]["role"] != "user":
                out.append({"role": "user", "content": ""})
            text = out[-1]["content"]
            parts: list[dict[str, Any]] = [
                {"type": "image_url", "image_url": {"url": f.data_url()}} for f in images
            ]
            if text:
                parts.append({"type": "text", "text": text})
            out[-1]["content"] = parts
        payload: dict[str, Any] = {
            "model": self.model,
            "messages": out,
            "stream": self.streaming,
            "max_tokens": self.max_output_tokens or max_tokens,
            "stream_options": {"include_usage": True},
        }
        if self.reasoning_effort:
            payload["reasoning_effort"] = self.reasoning_effort
        return payload

    @staticmethod
    def _reasoning_text(delta: dict[str, Any]) -> str:
        out = ""
        for field in REASONING_FIELDS:
            value = delta.get(field)
            if isinstance(value, str):
                out += value
            elif isinstance(value, list):
                for part in value:
                    if isinstance(part, dict) and isinstance(part.get("text"), str):
                        out += part["text"]
        return out

    @staticmethod
    def _content_text(delta: dict[str, Any]) -> str:
        value = delta.get("content")
        if isinstance(value, str):
            return value
        if isinstance(value, list):
            return "".join(
                p.get("text", "") for p in value if isinstance(p, dict) and p.get("type") in ("text", "output_text")
            )
        return ""

    async def stream(
        self,
        messages: list[Message],
        *,
        images: Sequence[Frame] = (),
        tools: Sequence[ToolSpec] = (),
        max_tokens: int = 800,
    ) -> AsyncIterator[str]:
        if not self.base_url:
            raise ProviderError(
                f"no base URL for {self.vendor}; set it in Settings > Models (Custom base URL) or the brain config"
            )
        if not self.model:
            raise ProviderError(f"no model chosen for {self.vendor}")
        await self.check_request(images)
        self.timing = StreamTiming()
        self.last_reasoning_chars = 0
        timeout = httpx.Timeout(
            connect=self.connect_timeout_s, read=self.request_timeout_s, write=30.0, pool=10.0
        )
        saw_reasoning = False
        got_content = False
        offset = 0
        async for ev in sse_json(
            chat_endpoint(self.base_url),
            headers=self.headers(),
            payload=self.payload(messages, images, max_tokens),
            timing=self.timing,
            base_url=self.base_url,
            model_spec=self.name,
            timeout=timeout,
        ):
            if "error" in ev:
                err = ev["error"]
                if isinstance(err, dict):
                    msg = str(err.get("message") or err.get("type") or err)
                    status = err.get("status") or err.get("code")
                else:
                    msg, status = str(err), None
                raise ProviderError(
                    f"{self.vendor} error: {redact(msg)[:300]}",
                    status=status if isinstance(status, int) else None,
                )
            usage = ev.get("usage")
            if isinstance(usage, dict):
                self.timing.input_tokens = usage.get("prompt_tokens", self.timing.input_tokens)
                self.timing.output_tokens = usage.get("completion_tokens", self.timing.output_tokens)
            for choice in ev.get("choices") or []:
                if not isinstance(choice, dict):
                    continue
                delta = choice.get("delta") or choice.get("message") or {}
                if not isinstance(delta, dict):
                    delta = {}
                reasoning = self._reasoning_text(delta)
                if reasoning:
                    saw_reasoning = True
                    self.last_reasoning_chars += len(reasoning)
                    # Never executable: reasoning stays out of the planner stream.
                text = self._content_text(delta)
                if text:
                    got_content = True
                    self.timing.mark_token()
                    yield Delta(text, offset)
                    offset += len(text)
                if choice.get("finish_reason") == "length" or choice.get("finish_reason") == "max_tokens":
                    self.timing.truncated = True
        self.timing.mark_done()
        if not got_content and saw_reasoning:
            raise ProviderError(
                f"{self.vendor}:{self.model} returned reasoning only, with no command text; try again or use a "
                "lower reasoning effort"
            )


def create(model: str, config, vendor: str = "opencode") -> OpenCodeProvider:
    key_vendor = vendor if vendor in config.key_envs else "opencode"
    base = config.base_url(vendor) if vendor in config.base_urls else config.base_url("opencode")
    default = DEFAULT_BASES.get(vendor, "")
    if not base and default:
        base = default
    headers = getattr(config, "custom_headers", None) or {}
    headers = headers.get(vendor, headers) if isinstance(headers, dict) else {}
    if not isinstance(headers, dict):
        headers = {}
    return OpenCodeProvider(
        model,
        config.api_key(key_vendor),
        base,
        vendor=vendor,
        reasoning_effort=getattr(config, "reasoning_effort", "") or "",
        request_timeout_s=getattr(config, "model_timeout_s", DEFAULT_TIMEOUT_S),
        connect_timeout_s=getattr(config, "connect_timeout_s", DEFAULT_CONNECT_TIMEOUT_S),
        max_output_tokens=getattr(config, "max_output_tokens", 0),
        streaming=bool(getattr(config, "provider_streaming", True)),
        custom_headers={str(k): str(v) for k, v in headers.items()},
    )
