# mci-lite-llm

A small, local-only [LiteLLM](https://github.com/BerriAI/litellm) proxy in front of the MCI university LLM API.

- **One credential, all models.** The uni key lives in `.env` and never leaves the container.
- **Standard OpenAI API.** Works with n8n, the OpenAI SDKs, `curl`, or anything that can set a base URL.
- **No client key.** Callers send no `Authorization` header. The port is bound to `127.0.0.1` by default.
- **Minimal requests.** `{"prompt": "Hello"}` is a complete request: role and model are optional.
- **Documents.** Upload files to a uni knowledge base without credentials (see [Documents](#documents-knowledge-base)).
- **Minimal setup.** A handful of files: `Dockerfile`, `docker-compose.yml`, `config.yaml`, `uni_llm.py`, `minimal_request.py`.

```
 n8n / curl / SDK ──► mci-lite-llm :4000 (OpenAI format) ──► uni API /api/v1/llm/chat
   no key needed        LiteLLM + uni_llm.py adapter          X-Client-ID + X-Client-Secret
```

## Contents

- [Quick start](#quick-start)
- [Setup for colleagues](#setup-for-colleagues-one-container-per-machine)
- [Configuration](#configuration)
- [Models](#models)
- [Using it](#using-it) (minimal request, curl, Python, JavaScript, [n8n](#n8n))
- [Documents (knowledge base)](#documents-knowledge-base)
- [Supported features and limits](#supported-features-and-limits)
- [Security model](#security-model)
- [How it works](#how-it-works)
- [Adding or removing a model](#adding-or-removing-a-model)
- [Operations](#operations)
- [Troubleshooting](#troubleshooting)

## Quick start

Requires Docker with the Compose plugin.

```bash
git clone https://github.com/Cl3mi/mci-lite-llm.git && cd mci-lite-llm
cp .env.example .env        # then fill in the three UNI_* values
docker compose up -d --build
curl http://localhost:4000/v1/models      # should list 11 models
```

First start pulls the LiteLLM image and takes a minute or two. Check `docker compose logs -f` if it doesn't come up.

Try a chat call:

```bash
curl http://localhost:4000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"gpt-4o","messages":[{"role":"user","content":"Say hi in five words."}]}'
```

## Setup for colleagues (one container per machine)

Everyone runs their own container with their own copy of `.env`. Nothing is shared except the repo.
Why per machine: your requests come from your own IP, so one person's mistake can't get the whole team banned, and
there is no server to run or secure. The proxy listens on `127.0.0.1` only, so it never leaves your machine.

**Before you start**
1. Get the three `UNI_*` values from the owner through a password manager, **never** chat, email or git.
   Check with the uni API operators that sharing a key between colleagues is allowed (or ask for personal keys).
2. Install Docker (Docker Desktop on macOS / Windows, Docker Engine + Compose plugin on Linux). Apple Silicon works.

**Install (about 5 minutes)**

```bash
git clone https://github.com/Cl3mi/mci-lite-llm.git && cd mci-lite-llm
docker login ghcr.io          # username: your GitHub name; password: a token with the read:packages scope
cp .env.example .env          # fill in UNI_API_BASE, UNI_API_KEY, UNI_CLIENT_ID
scripts/check-env.sh          # must print "env ok"  (Windows: run it in WSL or Git Bash)
docker compose up -d          # pulls the prebuilt image; builds from source if it can't pull
curl http://localhost:4000/v1/models
```

`docker login` is optional: the published image is a private GitHub package, so without a token compose builds the
image locally instead (a few minutes more).
Update later with `git pull && docker compose pull && docker compose up -d`.

**Rules that keep everyone safe**
- Never commit or share `.env` (it is git-ignored; keep it that way). Don't paste the key into tickets or chats.
- If requests fail with `401`/`403` or "paused", **stop sending requests** and fix the key first. The uni API bans
  an IP for good after repeated authentication failures. The proxy pauses itself after 3 rejected calls in a row
  (`AUTH_FAILURE_LIMIT`) to protect you; `docker compose restart` resets it once `.env` is fixed.
- Keep `BIND=127.0.0.1`. The proxy has no login, anyone who reaches the port can use your key.
- Use your own n8n / scripts against `http://localhost:4000/v1` (see [n8n](#n8n)). Port clash? set `PORT` in `.env`.

## Configuration

Everything is configured in `.env` (copied from `.env.example`). `.env` is git-ignored; never commit it.

| Variable | Required | Meaning |
|---|---|---|
| `UNI_API_BASE` | yes | Bare host of the uni API, **no path**: `https://<host>.azurecontainerapps.io`. The adapter appends `/api/v1/llm/chat`. |
| `UNI_API_KEY` | yes | The MCI API key. Sent upstream as the `X-Client-Secret` header. |
| `UNI_CLIENT_ID` | yes | Client id belonging to the key. Sent upstream as `X-Client-ID`. |
| `DEFAULT_MODEL` | no | Model used when a request names none. Default `gpt-4o`. |
| `AUTH_FAILURE_LIMIT` | no | Consecutive 401/403 answers before all uni calls pause (default 3, `0` disables). |
| `AUTH_COOLDOWN_SECONDS` | no | Length of that pause (default 600). Restarting the container clears it. |
| `N8N_PORT` | no | Host port of the optional n8n from `compose.n8n.yml`. Default `5678`. |
| `BIND` | no | Host interface to publish on. Default `127.0.0.1` (local only). |
| `PORT` | no | Host port. Default `4000`. |

`docker compose` refuses to start if any of the three `UNI_*` values is empty.

After changing `.env`, run `docker compose up -d` (recreates the container). After changing `config.yaml` or
`uni_llm.py`, run `docker compose up -d --build`.

## Models

The model id you send is the same id the uni API receives.

| Model | Context window |
|---|---|
| `gpt-5` | 400,000 |
| `gpt-5-nano` | 400,000 |
| `gpt-4o` | 128,000 |
| `sonar-pro` | 200,000 |
| `sonar-reasoning-pro` | 128,000 |
| `gemini-3.5-flash` | 1,048,576 |
| `gemini-3.1-flash-lite` | 1,048,576 |
| `gemini-3.1-pro-preview` | 1,048,576 |
| `gemini-2.5-pro` | 1,048,576 |
| `claude-opus-4-8` | 1,000,000 |
| `claude-opus-4-6` | 1,000,000 |

Context windows are informational; the uni API enforces them, not this proxy. List what the proxy serves right now:

```bash
curl -s http://localhost:4000/v1/models | python3 -m json.tool
```

## Using it

Base URL: `http://localhost:4000/v1`. Endpoints used: `GET /v1/models`, `POST /v1/chat/completions`, and the document upload below.
No API key is checked. Clients that insist on one can send any non-empty string.

### Minimal request

> **Shortcut (non-standard, on purpose):** the `user` role and the model are optional. A request without
> `messages` uses `prompt` as a single **user** message, a missing `model` becomes `DEFAULT_MODEL`, and message
> items without a `role` are treated as `user`. Full OpenAI requests are untouched.

```bash
curl http://localhost:4000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"prompt": "Say hi in five words."}'
```

All accepted shapes (implemented in `minimal_request.py`):

| Request body | Becomes |
|---|---|
| `{"prompt": "Hi"}` | default model, one user message |
| `{"model": "gpt-5", "prompt": "Hi"}` | that model, one user message |
| `{"prompt": "Hi", "system": "Be brief."}` | system message first, then the user message |
| `{"messages": "Hi"}` | one user message |
| `{"messages": ["Hi", {"content": "Yo"}]}` | two user messages (no role means `user`) |
| `{"messages": [{"role": "assistant", ...}]}` | roles you set are kept |

The reply is still the standard OpenAI shape; the text is in `choices[0].message.content`. For just the text:

```bash
curl -s http://localhost:4000/v1/chat/completions -H "Content-Type: application/json" \
  -d '{"prompt":"Hi"}' | jq -r '.choices[0].message.content'
```

### curl (full OpenAI format)

```bash
curl http://localhost:4000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{
        "model": "gemini-2.5-pro",
        "messages": [
          {"role": "system", "content": "Answer in one sentence."},
          {"role": "user",   "content": "What is a vector database?"}
        ],
        "temperature": 0.2,
        "max_tokens": 200
      }'
```

Reply (standard OpenAI shape):

```json
{
  "model": "gemini-2.5-pro",
  "choices": [{"index": 0, "finish_reason": "stop",
               "message": {"role": "assistant", "content": "..."}}],
  "usage": {"prompt_tokens": 18, "completion_tokens": 25, "total_tokens": 43}
}
```

Print only the answer: append `| python3 -c "import sys,json;print(json.load(sys.stdin)['choices'][0]['message']['content'])"`.

### Python

```python
from openai import OpenAI

client = OpenAI(base_url="http://localhost:4000/v1", api_key="none")  # key is ignored
r = client.chat.completions.create(
    model="gpt-4o",
    messages=[{"role": "user", "content": "Hello"}],
)
print(r.choices[0].message.content)
```

### JavaScript

```js
const r = await fetch("http://localhost:4000/v1/chat/completions", {
  method: "POST",
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify({ model: "gpt-4o", messages: [{ role: "user", content: "Hello" }] }),
});
console.log((await r.json()).choices[0].message.content);
```

### n8n

Tested with n8n 2.48.8 against the real container (`./run-tests.sh n8n`).

**How it works.** n8n's *OpenAI* credential and *OpenAI Chat Model* node speak the OpenAI API, and so does this proxy.
You only change the credential's **Base URL** to the proxy. The credential's API key is ignored (n8n insists on a
non-empty value, `none` is fine). The node then sends `POST /v1/chat/completions` with the model id you chose, the proxy
translates that into the uni API call, and the answer comes back in OpenAI format. The model is always picked **by ID**
(`gpt-4o`, `gemini-2.5-pro`, ...; the ids from [Models](#models)).

```
n8n OpenAI credential (Base URL http://mci-lite-llm:4000/v1)
   -> OpenAI Chat Model node / Basic LLM Chain / HTTP Request node
   -> proxy -> uni API
```

#### Option 1: n8n included (fastest)

`compose.n8n.yml` adds an n8n that is already set up correctly (same Docker network, SSRF setting, localhost-only port):

```bash
docker compose -f docker-compose.yml -f compose.n8n.yml up -d
scripts/n8n-setup.sh        # creates the credential "MCI LLM" and the workflow "MCI LLM demo"
```

Open <http://localhost:5678>, create the owner account (once), open the workflow **MCI LLM demo** and run it. It
has two branches: an *HTTP Request* node with the minimal `{"prompt": "..."}` body, and a *Basic LLM Chain* with an
*OpenAI Chat Model* node using the `MCI LLM` credential. In your own workflows pick the `MCI LLM` credential on any
OpenAI Chat Model node and set the model by ID. Change the n8n port with `N8N_PORT` in `.env`.
`scripts/n8n-setup.sh` can be re-run safely.

#### Option 2: your existing n8n

Three things must be true, otherwise n8n can't reach the proxy:

1. **Same Docker network.** Put the proxy and n8n on one network (once: `docker network create n8n_net`). In this repo's
   `docker-compose.yml` add, and add the same network to your n8n service:

   ```yaml
   services:
     mci-lite-llm:
       networks: [default, n8n_net]
   networks:
     n8n_net: {external: true}
   ```

2. **Turn off n8n's SSRF protection:** `N8N_SSRF_PROTECTION_ENABLED=false` on the n8n service. n8n 2.x blocks requests
   to private hosts by default, and the proxy container counts as one. This is the usual reason for failures
   (see the symptoms below). It is safe here because n8n only talks to containers you run yourself.
3. **Create the credential** (Credentials, New, *OpenAI API*): API Key `none`, Base URL `http://mci-lite-llm:4000/v1`.
   (`localhost` inside the n8n container is n8n itself, and `host.docker.internal` doesn't reach a port bound to
   `127.0.0.1`. n8n running directly on the host can use `http://localhost:4000/v1`.)

Or import the ready-made credential and workflow: copy `n8n/credential.json` and `n8n/demo-workflow.json` into your n8n
container and run `n8n import:credentials --input=...` and `n8n import:workflow --input=...`.

#### What works in n8n

| n8n feature | Works? |
|---|---|
| OpenAI Chat Model node, Basic LLM Chain, Chat/Text classifier, Summarization chain | Yes |
| HTTP Request node to `/v1/chat/completions` (also with the minimal `{"prompt": ...}` body) | Yes |
| **AI Agent node with tools** | **No.** Agents need tool calling and the uni API has none. Use the chain nodes, or a model that supports tools (the old lab used a local Ollama model for its agent workflow) |
| Embeddings nodes / vector stores that embed through this proxy | No (no embeddings endpoint) |
| Streaming responses in the chat trigger | Accepted, but the answer arrives as one chunk |
| Document upload and other uni endpoints | Yes, via the HTTP Request node (see [Documents](#documents-knowledge-base)) |

#### n8n symptoms

| Symptom in n8n | Cause |
|---|---|
| HTTP Request node: `The request was blocked because it resolves to a restricted IP address` | SSRF protection is on: set `N8N_SSRF_PROTECTION_ENABLED=false` |
| OpenAI Chat Model node: `Connection error.` | Same cause, or n8n and the proxy aren't on one network, or the Base URL uses `localhost` |
| `ENOTFOUND mci-lite-llm` / `ECONNREFUSED` | Not on the same Docker network, or the proxy isn't running (`docker compose ps`) |
| `503 ... paused` | The circuit breaker is open after repeated 401/403 from the uni API (see [Security model](#security-model)) |
| Model dropdown empty | Switch the model field to *By ID* and type the id |

## Documents (knowledge base)

The uni API can store files in a **knowledge base**. The proxy forwards everything under
`/api/v1/knowledge-base/` to the uni API and adds `X-Client-ID` / `X-Client-Secret` itself, so you call the same
paths as in the uni API docs, **without any credentials**.

Upload (multipart form, field name `file`; PDF, DOC, DOCX, TXT and other text formats):

```bash
curl -X POST http://localhost:4000/api/v1/knowledge-base/<knowledge_base_id>/files \
  -F "file=@document.pdf"
```

> **Important:** an uploaded file is **not searchable until you start ingestion.** Call the uni API's ingest
> endpoint for that knowledge base afterwards. Its path is in the uni API documentation, not in this repo, and you
> don't need to configure it anywhere (see below).

### Any other uni endpoint: `/uni/...`

`/uni/<path>` is forwarded to `UNI_API_BASE/<path>` with **any HTTP method**, the query string intact, and the
credentials added. So the ingest call needs no config and no restart; the path is simply part of your request:

```bash
# uni API:   POST https://<uni-host>/api/v1/knowledge-base/<id>/ingest      (example path, use the real one)
# via proxy: POST http://localhost:4000/uni/api/v1/knowledge-base/<id>/ingest
curl -X POST http://localhost:4000/uni/<exact path from the uni API docs>
```

In n8n put that URL into an HTTP Request node. When the path changes, change the URL; nothing else.
Only `/uni/...` and `/api/v1/knowledge-base/...` are forwarded; both are the same door for the uni key, so the proxy
should stay local (see [Security model](#security-model)).

In n8n use the **HTTP Request** node: method `POST`, URL
`http://mci-lite-llm:4000/api/v1/knowledge-base/<id>/files`, *Send Body* on, *Body Content Type*
`Form-Data`, one parameter of type *n8n Binary File* named `file`. No authentication.

Notes:

- The knowledge-base prefix and `/uni/...` are open to any caller that can reach the proxy (see [Security model](#security-model)).
  That includes listing and deleting, if the uni API offers them.
- The container reads `UNI_API_BASE` to build the target `UNI_API_BASE/api/v1/knowledge-base`.
- Chat requests do not reference the knowledge base automatically; how a knowledge base is queried is up to the uni API.

## Supported features and limits

The uni API takes plain chat messages and returns plain text, so the proxy supports a subset of the OpenAI API.

| Feature | Status |
|---|---|
| Chat completions, multi-turn, `system` / `user` / `assistant` roles | Supported |
| `temperature`, `max_tokens` / `max_completion_tokens` | Passed to the uni API |
| `usage` token counts | Returned from the uni API |
| `stream: true` | Accepted, but the whole answer arrives as **one chunk** at the end (no token-by-token streaming) |
| Message content as a list of parts | Only the text parts are used; images are dropped |
| Tool / function calling, JSON mode, `response_format`, `top_p`, `stop`, `n`, ... | Not forwarded. Unsupported parameters are silently dropped (`drop_params: true`) rather than raising an error |
| Embeddings, images, audio, `/v1/completions` | Not available |
| Knowledge-base upload / ingestion, other uni endpoints | Forwarded under `/api/v1/knowledge-base/` and `/uni/` (see [Documents](#documents-knowledge-base)) |
| Per-request timeout | 300 s (reasoning models such as `gpt-5` can be slow); one retry on transient errors, never on 401/403 |

Because unsupported parameters are dropped silently, a request that relies on tools or a strict JSON mode will
"succeed" but behave like a plain chat call.

## Security model

This is designed for a single trusted machine or trusted local network, not for the internet.

- **No client authentication.** Anyone who can reach the port can spend your uni quota.
- **Local-only by default.** The compose file publishes `127.0.0.1:${PORT}:4000`. Other machines on your network cannot reach it.
- **Other containers can.** Any container on the same Docker network can call it. That is what makes the n8n setup work.
- **The uni key is held server-side.** It is read from `.env` into the container's environment, is never returned to
  clients, and is not baked into the image (`.dockerignore` keeps `.env` out of the build).
- **Exposing it** (`BIND=0.0.0.0`) is only appropriate on a network you trust, or behind a reverse proxy that adds
  authentication and TLS.
- **Why the unusual flag.** Recent LiteLLM versions refuse to start without a master key. The compose file sets
  `LITELLM_DANGEROUSLY_PERMIT_WEAK_OR_UNSET_MASTER_KEY=true` to allow the keyless local mode. To require a key
  instead, remove that line and add `general_settings: {master_key: os.environ/LITELLM_MASTER_KEY}` to `config.yaml`
  plus `LITELLM_MASTER_KEY` to the compose environment and `.env`; clients then send `Authorization: Bearer <key>`.
- **Two doors to the uni key.** `/api/v1/knowledge-base/...` and `/uni/...` forward calls with your credentials
  attached, so anyone who can reach the proxy can use the whole uni API as you (including anything destructive it offers).
- **Only intended routes are served.** `route_allowlist.py` wraps LiteLLM and answers 404 for everything except
  `/v1/*`, `/chat/completions`, `/models`, `/health/liveliness`, `/health/readiness`, the knowledge-base prefix and `/uni/*`.
  LiteLLM's own admin/info routes (`/model/info`, `/settings`, `/routes`, `/ui`, docs, ...) are not reachable.
- **Hardened container.** Runs as uid 1000 with a read-only filesystem, no Linux capabilities and
  `no-new-privileges`; logs are rotated (3 x 10 MB); the compose healthcheck probes `/health/liveliness`.
  The base image is pinned by digest, so rebuilds are reproducible.
- **Circuit breaker.** After `AUTH_FAILURE_LIMIT` (3) consecutive 401/403 answers the proxy answers `503 ... paused`
  for `AUTH_COOLDOWN_SECONDS` (600) without calling the uni API; chat and the pass-through routes are both covered.
  After the cooldown one trial call is allowed. A 403 for another reason (e.g. a model your key may not use) counts too,
  but any successful call resets the count.
- **Auth failures are never retried.** The uni API **permanently bans an IP after repeated authentication failures**
  (`IP permanently banned due to repeated authentication failures`). The proxy retries transient errors once and never
  retries 401/403, but a wrong key still fails every request: fix it before sending more (`scripts/check-env.sh`).
- **Repo hygiene.** The repo is public and contains no credentials. `.env` and `.env.*` are git-ignored (only `.env.example`
  is tracked): never force-add it, and never put real values into `.env.example`, tests or issues.

## How it works

The uni API is not OpenAI-compatible, so LiteLLM alone can't talk to it. `uni_llm.py` registers a LiteLLM custom
provider named `uni`:

0. `minimal_request.py` first expands shortcuts (`prompt`, missing role or model) into a normal OpenAI request.
1. A client calls `POST /v1/chat/completions` with `"model": "gpt-4o"`.
2. `config.yaml` maps that name to `uni/gpt-4o`, so LiteLLM hands the request to the adapter.
3. The adapter sends `POST {UNI_API_BASE}/api/v1/llm/chat` with headers `X-Client-ID` and `X-Client-Secret` and body
   `{"model", "messages", "temperature", "maxTokens"}`.
4. The reply `{"data": {"content", "usage": {promptTokens, completionTokens, totalTokens}}}` is converted back into an
   OpenAI chat completion.

Document calls skip the adapter: LiteLLM's pass-through route (`general_settings.pass_through_endpoints` in
`config.yaml`) forwards them as-is and injects the credential headers.

Upstream errors keep their HTTP status (`uni API: ...` in the message); network failures become `503`; a malformed
reply becomes `502`.

```
.
├── Dockerfile          # pinned LiteLLM image + config.yaml + uni_llm.py
├── docker-compose.yml  # one service, env from .env, port bound to 127.0.0.1
├── config.yaml         # model list + custom provider registration
├── uni_llm.py          # OpenAI <-> uni API adapter
├── minimal_request.py  # hook: prompt-only requests, default role and model
├── route_allowlist.py  # ASGI wrapper: only the intended routes are reachable
├── auth_breaker.py     # pauses uni calls after repeated 401/403 (ban protection)
├── start.py            # starts LiteLLM's app wrapped in the allowlist
├── run-tests.sh        # unit tests (+ `e2e`)
├── tests/              # unit tests, fake uni API, end-to-end script
├── scripts/smoke.sh    # check a running proxy against the real uni API
├── scripts/check-env.sh# validate .env before starting
├── compose.n8n.yml     # optional: n8n wired to the proxy (see n8n)
├── n8n/                # ready-made n8n credential + demo workflow
├── scripts/n8n-setup.sh# imports them into that n8n
└── .github/workflows/  # CI: ./run-tests.sh e2e
├── .env.example        # template; copy to .env
└── README.md
```

The LiteLLM image is pinned by tag **and digest** (`v1.108.16@sha256:...` in the `Dockerfile`) so the adapter keeps
matching the library API. To upgrade: pull the new tag, put its tag and `docker image inspect -f '{{index .RepoDigests 0}}'`
digest into the `Dockerfile`, run `./run-tests.sh e2e`.

`start.py` starts LiteLLM's app directly (instead of the `litellm` CLI) so the route allowlist can wrap it.

## Adding or removing a model

Edit `config.yaml`. Each model is one block:

```yaml
  - model_name: my-new-model          # what clients send as "model"
    litellm_params:
      model: uni/my-new-model         # uni/<id the uni API expects>
      api_base: os.environ/UNI_API_BASE
      api_key: os.environ/UNI_API_KEY
```

Then `docker compose up -d --build`. To drop a model, delete its block. You can also expose one upstream model under
several names (aliases), e.g. `model_name: default` pointing at `uni/gpt-4o`, so workflows don't hard-code a model id.

## Tests

```bash
./run-tests.sh          # unit tests (adapter + request shortcuts) inside the pinned LiteLLM image, no .env needed
./run-tests.sh e2e      # additionally builds the container and checks the HTTP behaviour against a fake uni API
./run-tests.sh n8n      # real n8n -> proxy -> fake uni API: runs the demo workflow (pulls the n8n image, ~1 GB)
./run-tests.sh all      # both
```

CI runs `./run-tests.sh e2e` and `./run-tests.sh n8n` on every push; on `main` it then builds a multi-arch image (amd64 + arm64) and pushes it to
`ghcr.io/cl3mi/mci-lite-llm` (`.github/workflows/test.yml`).

The end-to-end test covers: model list, retry behaviour (403 once, 500 at most once more), the circuit breaker (opens, fails fast, resets on restart), blocked admin routes,
healthcheck, non-root user, prompt-only and full OpenAI requests, document upload and the `/uni/...` route
(path mapping, injected credentials, methods, query string, multipart body) and streaming. It uses its own compose project and port (`E2E_PORT`, default 4099),
so it won't touch a running instance.

Against the **real** uni API (needs `.env` and a running container; needs `jq`):

```bash
scripts/smoke.sh                          # one tiny chat call per model, with timings
scripts/smoke.sh <kb_id> ./document.pdf   # also uploads the file to that knowledge base (a real write)
```

## Operations

| Task | Command |
|---|---|
| Start / rebuild | `docker compose up -d --build` |
| Stop | `docker compose down` |
| Logs | `docker compose logs -f` |
| Status | `docker compose ps` |
| Health | `docker compose ps` (healthcheck) or `curl http://localhost:4000/health/liveliness` |
| Validate `.env` | `scripts/check-env.sh` (also run by `scripts/smoke.sh`) |
| Change the port | set `PORT=...` in `.env`, then `docker compose up -d` |

The container uses `restart: unless-stopped`, so it comes back after a reboot while Docker is running.
There is no database and no persistent state; the container can be deleted and recreated freely.

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| `docker compose up` says `set in .env` | One of `UNI_API_BASE`, `UNI_API_KEY`, `UNI_CLIENT_ID` is empty or `.env` is missing. |
| Container exits with `UnsafeMasterKeyError` | `LITELLM_DANGEROUSLY_PERMIT_WEAK_OR_UNSET_MASTER_KEY` was removed from the compose file while no master key is set. Restore it or configure a master key (see [Security model](#security-model)). |
| `503 ... paused` | The circuit breaker is open after repeated 401/403 from the uni API. Fix the credentials, then `docker compose restart`. |
| `503 ... uni API not reachable` | The container can't reach `UNI_API_BASE`. Check the URL (host only, no path), VPN / university network access, and DNS. |
| `401` / `403` with `uni API: ...` | Wrong or expired `UNI_API_KEY` / `UNI_CLIENT_ID`. Stop and fix it: repeated failures get the IP banned. |
| `IP permanently banned due to repeated authentication failures` | The uni API banned your IP after repeated auth failures. The proxy cannot fix this; contact the uni API operators. |
| `/uni/...` returns `500` when the uni API is unreachable | LiteLLM's pass-through reports connection failures as a plain 500 (chat requests give `503`). |
| `404 Not found` on a LiteLLM path like `/model/info` | Blocked on purpose (see Security model). |
| Error that the model is not found | The model id isn't in `config.yaml`. Check `GET /v1/models` for the exact name. |
| `502 ... unexpected reply` | The uni API answered in an unexpected format. The first 500 characters are in the error message. |
| Timeouts on `gpt-5` / `sonar-reasoning-pro` | The proxy waits up to 300 s (`router_settings.timeout` and `litellm_settings.request_timeout` in `config.yaml`). Raise both if needed. |
| n8n: connection refused / ECONNREFUSED | n8n is not on the same Docker network, or the base URL uses `localhost`. See [n8n](#n8n). |
| Streaming looks "stuck" then dumps everything | Expected: streaming returns a single chunk once the answer is complete. |

## License

MIT, see [LICENSE](LICENSE). This is an unofficial helper and is not affiliated with the university or its API.
