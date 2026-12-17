FROM ghcr.io/berriai/litellm:v1.108.16@sha256:9456c7e38d0aea278060133f0f60b9efc005077b84360190401206b653d69506
COPY config.yaml uni_llm.py minimal_request.py route_allowlist.py auth_breaker.py start.py /app/
ENV PYTHONPATH=/app NO_DOCS=True NO_REDOC=True DISABLE_ADMIN_UI=True
ENTRYPOINT ["python", "/app/start.py"]
CMD []
