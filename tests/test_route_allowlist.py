"""Runs inside the pinned LiteLLM image (see run-tests.sh). Pure ASGI test, no network."""

import asyncio
import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from auth_breaker import AuthBreaker  # noqa: E402
from route_allowlist import ALLOWED, RouteAllowlist  # noqa: E402


async def call(path, scope_type="http", guard=None, inner_status=200):
    seen = {"inner": False, "sent": []}

    async def inner(scope, receive, send):
        seen["inner"] = True
        await send({"type": "http.response.start", "status": inner_status, "headers": []})

    async def send(message):
        seen["sent"].append(message)

    await RouteAllowlist(inner, guard=guard or AuthBreaker(limit=0))({"type": scope_type, "path": path}, None, send)
    return seen


class AllowlistTest(unittest.TestCase):
    def test_allowed_paths_reach_the_app(self):
        for path in ["/v1/models", "/v1/chat/completions", "/chat/completions", "/models",
                     "/health/liveliness", "/health/readiness",
                     "/api/v1/knowledge-base/kb-1/files", "/uni/api/v1/anything"]:
            self.assertTrue(asyncio.run(call(path))["inner"], path)

    def test_everything_else_is_404(self):
        for path in ["/model/info", "/settings", "/routes", "/ui", "/docs", "/openapi.json", "/key/generate",
                     "/health", "/", "/v1", "/unix", "/api/v1/knowledge-baseX", "/api/v1/llm/chat"]:
            seen = asyncio.run(call(path))
            self.assertFalse(seen["inner"], path)
            self.assertEqual(seen["sent"][0]["status"], 404, path)

    def test_non_http_scopes_pass_through(self):
        self.assertTrue(asyncio.run(call("/anything", scope_type="lifespan"))["inner"])

    def test_pass_through_calls_are_blocked_while_breaker_is_open(self):
        guard = AuthBreaker(limit=2, cooldown=600)
        for _ in range(2):
            self.assertTrue(asyncio.run(call("/uni/x", guard=guard, inner_status=403))["inner"])
        for path in ["/uni/x", "/api/v1/knowledge-base/k/files"]:
            seen = asyncio.run(call(path, guard=guard))
            self.assertFalse(seen["inner"], path)
            self.assertEqual(seen["sent"][0]["status"], 503, path)

    def test_breaker_does_not_affect_local_routes(self):
        guard = AuthBreaker(limit=1, cooldown=600)
        guard.record(403)
        self.assertTrue(asyncio.run(call("/v1/models", guard=guard))["inner"])

    def test_allowlist_is_not_empty(self):
        self.assertGreater(len(ALLOWED), 0)


if __name__ == "__main__":
    unittest.main()
