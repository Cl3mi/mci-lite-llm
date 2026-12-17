# mci-lite-llm

One OpenAI-compatible endpoint in front of the MCI university API. One key, every model.
Built on [LiteLLM](https://github.com/BerriAI/litellm); `uni_llm.py` translates to the (non-OpenAI) uni API.

## Run

```bash
cp .env.example .env     # fill in UNI_API_BASE, UNI_API_KEY, UNI_CLIENT_ID, LITELLM_MASTER_KEY
docker compose up -d --build
```

Endpoint: `http://localhost:4000/v1`. Your key: `LITELLM_MASTER_KEY`.

## Models

`gpt-5`, `gpt-5-nano`, `gpt-4o`, `sonar-pro`, `sonar-reasoning-pro`, `gemini-3.5-flash`,
`gemini-3.1-flash-lite`, `gemini-3.1-pro-preview`, `gemini-2.5-pro`, `claude-opus-4-8`, `claude-opus-4-6`.
List live: `curl -H "Authorization: Bearer $KEY" localhost:4000/v1/models`.
To add one, copy a block in `config.yaml` and rebuild.

## Plain HTTP

```bash
curl http://localhost:4000/v1/chat/completions \
  -H "Authorization: Bearer $LITELLM_MASTER_KEY" -H "Content-Type: application/json" \
  -d '{"model":"gpt-4o","messages":[{"role":"user","content":"Hello"}]}'
```

Any OpenAI SDK works: base URL `http://localhost:4000/v1`, api key = master key.

## n8n

Credential **OpenAI API**: API Key = `LITELLM_MASTER_KEY`, Base URL = `http://mci-lite-llm:4000/v1`
(same Docker network) or `http://host.docker.internal:4000/v1` / `http://<host>:4000/v1`.
Then use the OpenAI Chat Model node and type the model id (e.g. `gpt-4o`) as an expression/custom value,
or use the HTTP Request node with the curl call above.

To share a network with n8n, add to your n8n compose file: `networks: default: {name: <n8n_network>, external: true}`
in this repo's `docker-compose.yml`.

## Limits

Chat only (text in, text out). Streaming is accepted but the answer arrives as one chunk. Tool calls,
images and embeddings are not supported by the uni API. Don't expose port 4000 to the internet without TLS.
