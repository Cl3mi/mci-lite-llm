FROM ghcr.io/berriai/litellm:v1.108.16
COPY config.yaml uni_llm.py /app/
CMD ["--config", "/app/config.yaml", "--port", "4000"]
