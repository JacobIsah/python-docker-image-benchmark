# Python Docker Image Benchmark

Four common ways to containerise the same Python data API, measured on the same laptop:

| # | Dockerfile | What it does |
|---|---|---|
| 1 | [`1-naive`](dockerfiles/1-naive.Dockerfile) | `python:3.12`, `COPY . .`, then `pip install` (the tutorial default) |
| 2 | [`2-slim-pip`](dockerfiles/2-slim-pip.Dockerfile) | `python:3.12-slim`, requirements copied before the code, `--no-cache-dir` |
| 3 | [`3-slim-poetry`](dockerfiles/3-slim-poetry.Dockerfile) | slim base, Poetry 2.5.3 installing from `poetry.lock` |
| 4 | [`4-slim-uv-multistage`](dockerfiles/4-slim-uv-multistage.Dockerfile) | multi-stage: uv 0.13.4 builds a virtualenv from `uv.lock`; only the venv and the code ship |

The app ([`project/app/main.py`](project/app/main.py)) is a small FastAPI service that uses pandas and pyarrow. All four Dockerfiles install **the same 20 locked package versions** (`uv.lock`, `poetry.lock` and `requirements.txt` were generated from one resolution).

## Results (median of 3 runs, range in brackets)

| Dockerfile | Unpacked size | Compressed size | Cold build | Rebuild after a 1-line code change | Startup | Idle memory |
|---|---|---|---|---|---|---|
| 1. naive | 1,537 MB | 611 MB | 205 s (132–286) | **180 s** (156–260) | 7.2 s | 86 MiB |
| 2. slim + pip | 459 MB | 152 MB | 160 s (140–169) | **5.6 s** (4.8–16) | 5.5 s | 87 MiB |
| 3. slim + Poetry | 474 MB | 158 MB | 182 s (167–329) | 9.1 s (4.2–21) | 8.9 s | 96 MiB |
| 4. slim + uv, multi-stage | 451 MB | 149 MB | 146 s (111–358) | 8.8 s (6.0–14) | 8.7 s | 94 MiB |

Every individual run is in [`results/runs.jsonl`](results/runs.jsonl); base image digests are in [`results/environment.json`](results/environment.json).

### What the numbers say
- **Layer order matters most.** Copying the code before installing dependencies (Dockerfile 1) throws away the dependency layer on every code change: 156–260 s per rebuild, against 5–21 s for the others.
- **The base image is the biggest size win.** `python:3.12` is 1,104 MB unpacked; `python:3.12-slim` is 116 MB (measured with `du -sxb /`).
- **After that, the image is the dependencies.** The virtualenv is 338 MB: pyarrow 170 MB, pandas 81 MB, numpy 66 MB. uv + multi-stage was only 8 MB smaller than plain pip.
- **Cold build times are network-bound and noisy.** Each cold build downloads ~100 MB of wheels from PyPI, so the ranges overlap. Don't read a precise speed ranking into that column.

## Test machine
- Intel Core i5-6300U (2 cores), 8 GB RAM, Windows 11, Docker Desktop with Docker Engine 29.6.1 (containerd image store, WSL 2)
- Home internet connection (it's the bottleneck for cold builds)
- Runs on 20–21 December 2026

## How the measurements work
[`run.py`](run.py) does, for each Dockerfile and each run (variants interleaved, so drift affects all of them equally):
1. **Cold build:** removes the image, prunes the build cache, builds with `--no-cache`. Base images are pulled once beforehand and not timed.
2. **Rebuild:** appends a comment line to `app/main.py`, rebuilds with the cache, then restores the file.
3. **Size:** compressed content size from `docker image inspect` (what a registry stores and a server pulls) and unpacked size from `du -sxb /` inside the image.
4. **Startup:** `docker run` until `/health` returns 200.
5. **Memory:** `docker stats` 2 s after startup, and again after 200 requests.

It stops if the disk falls below 1 GB free.

## Run it yourself
Requirements: Docker, Python 3.10+.

```bash
python run.py --runs 3          # all four Dockerfiles, 3 runs each
python run.py --runs 1 --only 2,4   # quick check of two variants
```

Results go to `results/runs.jsonl` (appended) and `results/summary.md` (medians).

### Notes from running it on a slow connection
- **uv timed out** downloading wheels in parallel. Dockerfile 4 sets `UV_HTTP_TIMEOUT=300` and `UV_CONCURRENT_DOWNLOADS=2`; on a fast network you can drop both.
- **`read-only file system` during a build** meant the host disk was full, not a Docker bug.
- **Docker Desktop crashing at startup** (`initializing Inference manager ... dockerInference`) was fixed by deleting a stale socket file. See [`scripts/reset-docker-desktop.ps1`](scripts/reset-docker-desktop.ps1) (Windows).

## Got different numbers?
Please open an issue with your machine, OS and `results/summary.md`. Results from Apple Silicon, native Linux and fast CI networks are especially welcome, as are pull requests that make the test fairer.

## License
MIT. See [LICENSE](LICENSE).

## Also in this repo

[AWS load test](aws-load-test/README.md): how many users the slim image serves on a $7, $14 and $71 EC2 server, and where each one breaks.
