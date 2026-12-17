"""Pre-call hook: lets clients send the smallest possible chat request.

  {"prompt": "Hello"}                          -> one user message, default model
  {"model": "gpt-5", "messages": "Hello"}      -> a plain string is one user message
  {"messages": ["Hi", {"content": "Hi"}]}      -> items without a role are user messages
  {"prompt": "Hello", "system": "Be brief."}   -> optional system message in front

Full OpenAI requests pass through unchanged. DEFAULT_MODEL (env) is used when "model" is missing.
"""

import os

from litellm.integrations.custom_logger import CustomLogger

DEFAULT_MODEL = os.environ.get("DEFAULT_MODEL") or "gpt-4o"


def _message(item) -> dict:
    if isinstance(item, str):
        return {"role": "user", "content": item}
    if isinstance(item, dict):
        return {"role": "user", **item}
    return item


def minimize(data: dict) -> dict:
    messages = data.get("messages")
    if messages is None:
        messages = data.pop("prompt", None)
    if messages is None:
        return data
    if not isinstance(messages, list):
        messages = [messages]
    messages = [_message(m) for m in messages]
    system = data.pop("system", None)
    if system:
        messages.insert(0, {"role": "system", "content": system})
    data["messages"] = messages
    if not data.get("model"):
        data["model"] = DEFAULT_MODEL
    return data


class MinimalRequest(CustomLogger):
    async def async_pre_call_hook(self, user_api_key_dict, cache, data, call_type):
        if call_type in ("completion", "acompletion"):
            return minimize(data)
        return data


minimal_request = MinimalRequest()
