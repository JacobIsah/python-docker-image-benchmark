# Slim base with Poetry installing from poetry.lock.
FROM python:3.12-slim
RUN pip install --no-cache-dir poetry==2.5.3
ENV POETRY_VIRTUALENVS_CREATE=false POETRY_NO_INTERACTION=1 POETRY_CACHE_DIR=/tmp/poetry
WORKDIR /app
COPY pyproject.toml poetry.lock ./
RUN poetry install --only main --no-root && rm -rf /tmp/poetry
COPY app ./app
CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
