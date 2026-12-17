"""ASGI allowlist: only the routes this proxy is meant to serve are reachable.

LiteLLM also ships admin and info routes (/model/info, /settings, /routes, /ui, ...). With no master key
they would be open to every caller, so everything outside ALLOWED is answered with 404.
"""

import json

from auth_breaker import breaker

ALLOWED = (
    "/v1/",                         # OpenAI-style API: chat completions, models
    "/chat/completions",
    "/models",
    "/health/liveliness",           # container healthcheck (not /health: it calls every upstream model)
    "/health/readiness",
    "/api/v1/knowledge-base/",      # document upload (pass-through)
    "/uni/",                        # any other uni endpoint (pass-through)
)

# Pass-through routes call the uni API directly (with the credentials added), so the breaker guards them too.
UPSTREAM = ("/api/v1/knowledge-base/", "/uni/")


def _json(status: int, message: str):
    body = json.dumps({"error": {"message": message, "code": str(status)}}).encode()
    return body, [(b"content-type", b"application/json"), (b"content-length", str(len(body)).encode())]


class RouteAllowlist:
    def __init__(self, app, allowed=ALLOWED, guard=breaker):
        self.app = app
        self.allowed = tuple(allowed)
        self.guard = guard

    async def _reply(self, send, status, message):
        body, headers = _json(status, message)
        await send({"type": "http.response.start", "status": status, "headers": headers})
        await send({"type": "http.response.body", "body": body})

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http":
            return await self.app(scope, receive, send)
        path = scope["path"]
        if not path.startswith(self.allowed):
            return await self._reply(send, 404, "Not found")
        if path.startswith(UPSTREAM):
            paused = self.guard.check()
            if paused:
                return await self._reply(send, 503, paused)

            async def recording_send(message):
                if message["type"] == "http.response.start":
                    self.guard.record(message["status"])
                await send(message)

            return await self.app(scope, receive, recording_send)
        await self.app(scope, receive, send)
