"""Runs inside the pinned LiteLLM image (see run-tests.sh). Pure function tests, no network."""

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

import minimal_request  # noqa: E402
from minimal_request import DEFAULT_MODEL, minimize  # noqa: E402


class MinimizeTest(unittest.TestCase):
    def test_prompt_becomes_user_message_with_default_model(self):
        self.assertEqual(
            minimize({"prompt": "Hi"}),
            {"model": DEFAULT_MODEL, "messages": [{"role": "user", "content": "Hi"}]},
        )

    def test_model_none_gets_default(self):  # the proxy sets model=None when the body has none
        self.assertEqual(minimize({"model": None, "prompt": "Hi"})["model"], DEFAULT_MODEL)

    def test_explicit_model_is_kept(self):
        self.assertEqual(minimize({"model": "gpt-5", "prompt": "Hi"})["model"], "gpt-5")

    def test_system_goes_first(self):
        out = minimize({"prompt": "Hi", "system": "Be brief."})
        self.assertEqual(out["messages"], [{"role": "system", "content": "Be brief."},
                                           {"role": "user", "content": "Hi"}])
        self.assertNotIn("system", out)

    def test_string_messages(self):
        self.assertEqual(minimize({"messages": "Hi"})["messages"], [{"role": "user", "content": "Hi"}])

    def test_items_without_role_are_user(self):
        out = minimize({"messages": ["a", {"content": "b"}]})
        self.assertEqual(out["messages"], [{"role": "user", "content": "a"}, {"role": "user", "content": "b"}])

    def test_existing_roles_are_kept(self):
        msgs = [{"role": "system", "content": "s"}, {"role": "assistant", "content": "a"}]
        self.assertEqual(minimize({"model": "gpt-4o", "messages": msgs})["messages"], msgs)

    def test_full_openai_request_is_unchanged(self):
        req = {"model": "gpt-4o", "temperature": 0.1,
               "messages": [{"role": "user", "content": "Hi"}]}
        self.assertEqual(minimize(dict(req)), req)

    def test_request_without_messages_or_prompt_is_untouched(self):
        self.assertEqual(minimize({"foo": 1}), {"foo": 1})


class HookTest(unittest.IsolatedAsyncioTestCase):
    async def test_only_chat_calls_are_rewritten(self):
        hook = minimal_request.minimal_request.async_pre_call_hook
        chat = await hook(None, None, {"prompt": "Hi"}, "acompletion")
        self.assertEqual(chat["messages"], [{"role": "user", "content": "Hi"}])
        other = await hook(None, None, {"prompt": "Hi"}, "aembedding")
        self.assertEqual(other, {"prompt": "Hi"})


if __name__ == "__main__":
    unittest.main()
