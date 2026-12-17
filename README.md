# mci-lite-llm

One OpenAI-compatible endpoint in front of the MCI university API. One key, every model.
Built on [LiteLLM](https://github.com/BerriAI/litellm); `uni_llm.py` translates to the (non-OpenAI) uni API.

## Run

```bash
cp .env.example .env     # fill in UNI_API_BASE, UNI_API_KEY, UNI_CLIENT_ID
docker compose up -d --build
```

Endpoint: `http://localhost:4000/v1`. **No client key needed**: the uni key lives only in `.env`.
The port is bound to `127.0.0.1`, and the proxy has no auth, so keep it local or on a trusted network.

## Models

`gpt-5`, `gpt-5-nano`, `gpt-4o`, `sonar-pro`, `sonar-reasoning-pro`, `gemini-3.5-flash`,
`gemini-3.1-flash-lite`, `gemini-3.1-pro-preview`, `gemini-2.5-pro`, `claude-opus-4-8`, `claude-opus-4-6`.
List live: `curl localhost:4000/v1/models`.
To add one, copy a block in `config.yaml` and rebuild.

## Plain HTTP

```bash
curl http://localhost:4000/v1/chat/completions \
  -H "Content-Type: application/json" \
  -d '{"model":"gpt-4o","messages":[{"role":"user","content":"Hello"}]}'
```

Any OpenAI SDK works: base URL `http://localhost:4000/v1`, api key = any non-empty string (e.g. `none`).

## n8n

Credential **OpenAI API**: API Key = any non-empty value (e.g. `none`; n8n requires the field),
Base URL = `http://mci-lite-llm:4000/v1`. Use the OpenAI Chat Model node and enter the model id (e.g. `gpt-4o`),
or the HTTP Request node with the curl call above.

n8n in Docker must reach the proxy by service name, so put both on one network. Add this to `docker-compose.yml`
here (and `docker network create n8n_net` once, plus the same network on your n8n service):

```yaml
    networks: [default, n8n_net]
networks:
  n8n_net: {external: true}
```

`localhost` / `127.0.0.1` inside the n8n container is n8n itself, and `host.docker.internal` does not reach a
`127.0.0.1`-only port. n8n running directly on the host can use `http://localhost:4000/v1`.

## Limits

Chat only (text in, text out). Streaming is accepted but the answer arrives as one chunk. Tool calls,
images and embeddings are not supported by the uni API. Don't expose port 4000 to the internet without TLS.
