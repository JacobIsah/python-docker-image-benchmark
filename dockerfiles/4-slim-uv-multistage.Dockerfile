# Multi-stage: uv builds a virtualenv from uv.lock, only the venv + code ship.
FROM python:3.12-slim AS builder
COPY --from=ghcr.io/astral-sh/uv:0.13.4 /uv /usr/local/bin/uv
# UV_HTTP_TIMEOUT + UV_CONCURRENT_DOWNLOADS: uv downloads in parallel; on a slow link
# the default 30 s timeout and many parallel downloads fail the build. pip downloads one at a time.
ENV UV_COMPILE_BYTECODE=1 UV_LINK_MODE=copy UV_PYTHON_DOWNLOADS=never UV_HTTP_TIMEOUT=300 UV_CONCURRENT_DOWNLOADS=2
WORKDIR /app
COPY pyproject.toml uv.lock ./
RUN uv sync --frozen --no-dev --no-install-project

FROM python:3.12-slim
WORKDIR /app
COPY --from=builder /app/.venv /app/.venv
COPY app ./app
ENV PATH="/app/.venv/bin:$PATH"
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
