"""Benchmark four ways to containerise the same Python data API.

For each Dockerfile variant, 3 runs of:
  1. cold build   - build cache pruned, --no-cache (base images already pulled)
  2. code rebuild - change one line in app/main.py, rebuild with cache
  3. image size   - docker image inspect
  4. startup      - docker run -> first 200 from /health
  5. memory       - docker stats after startup and after 200 requests

Writes results/runs.jsonl (one line per run) and results/summary.md (medians).
Usage:  python run.py [--runs 3] [--only 2,4]
"""
import argparse
import shutil
import json
import statistics
import subprocess
import time
import urllib.request
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).parent
PROJECT = HERE / "project"
DOCKERFILES = sorted((HERE / "dockerfiles").glob("*.Dockerfile"))
RESULTS = HERE / "results"
MAIN = PROJECT / "app" / "main.py"
BASE_IMAGES = ["python:3.12", "python:3.12-slim", "ghcr.io/astral-sh/uv:0.13.4"]
PORT = 18000


def sh(cmd, check=True):
    return subprocess.run(cmd, capture_output=True, text=True, check=check)


def timed(cmd):
    t = time.perf_counter()
    r = subprocess.run(cmd, capture_output=True, text=True)
    elapsed = time.perf_counter() - t
    if r.returncode != 0:
        raise RuntimeError(f"{' '.join(cmd)} failed:\n{r.stderr[-3000:]}")
    return elapsed


def build(df, tag, no_cache):
    cmd = ["docker", "build", "-q", "-f", str(df), "-t", tag]
    if no_cache:
        cmd.append("--no-cache")
    return timed(cmd + [str(PROJECT)])


def mem_mib(name):
    out = sh(["docker", "stats", "--no-stream", "--format", "{{.MemUsage}}", name]).stdout.strip()
    used = out.split("/")[0].strip()
    num = float("".join(c for c in used if c.isdigit() or c == "."))
    if used.endswith("GiB"):
        return num * 1024
    if used.endswith("KiB") or used.endswith("kB"):
        return num / 1024
    return num


def unpacked_bytes(tag):
    """Size of the image's root filesystem, unpacked (du -sxb / in a throwaway container)."""
    out = sh(["docker", "run", "--rm", "--entrypoint", "du", tag, "-sxb", "/"]).stdout
    return int(out.split()[0])


def get(path):
    with urllib.request.urlopen(f"http://127.0.0.1:{PORT}{path}", timeout=2) as r:
        return r.status


def run_container(tag):
    name = "pydock-bench"
    sh(["docker", "rm", "-f", name], check=False)
    t = time.perf_counter()
    sh(["docker", "run", "-d", "--name", name, "-p", f"{PORT}:8000", tag])
    startup = None
    while time.perf_counter() - t < 60:
        try:
            if get("/health") == 200:
                startup = time.perf_counter() - t
                break
        except Exception:
            time.sleep(0.05)
    if startup is None:
        logs = sh(["docker", "logs", name], check=False).stderr
        sh(["docker", "rm", "-f", name], check=False)
        raise RuntimeError(f"{tag} never became healthy:\n{logs[-2000:]}")
    time.sleep(2)
    idle = mem_mib(name)
    for i in range(200):
        get("/totals" if i % 2 else "/parquet-size")
    loaded = mem_mib(name)
    sh(["docker", "rm", "-f", name])
    return startup, idle, loaded


def check_disk(min_gb=1.0):
    free = shutil.disk_usage(HERE).free / 1e9
    if free < min_gb:
        raise SystemExit(f"Stopping: only {free:.1f} GB free on this disk. Free space and rerun with --start-run.")


def one_run(df, run_no):
    check_disk()
    variant = df.stem.replace(".Dockerfile", "")
    tag = f"pydock:{variant}"
    sh(["docker", "rmi", "-f", tag], check=False)
    sh(["docker", "builder", "prune", "-af"])
    cold = build(df, tag, no_cache=True)

    original = MAIN.read_text()
    try:
        MAIN.write_text(original + f"\n# rebuild marker {run_no} {time.time()}\n")
        rebuild = build(df, tag, no_cache=False)
    finally:
        MAIN.write_text(original)

    size = int(sh(["docker", "image", "inspect", "-f", "{{.Size}}", tag]).stdout.strip())
    unpacked = unpacked_bytes(tag)
    startup, idle, loaded = run_container(tag)
    return {
        "variant": variant,
        "run": run_no,
        "at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "cold_build_s": round(cold, 2),
        "rebuild_s": round(rebuild, 2),
        "size_mb": round(size / 1_000_000, 1),  # compressed content: what is pushed/pulled
        "unpacked_mb": round(unpacked / 1_000_000, 1),  # files on disk inside the image
        "startup_s": round(startup, 2),
        "idle_mem_mib": round(idle, 1),
        "loaded_mem_mib": round(loaded, 1),
    }


def summarise(rows):
    keys = ["cold_build_s", "rebuild_s", "size_mb", "unpacked_mb", "startup_s", "idle_mem_mib", "loaded_mem_mib"]
    lines = [
        "# Python Docker benchmark: medians",
        "",
        "| variant | runs | " + " | ".join(keys) + " |",
        "|---|---|" + "---|" * len(keys),
    ]
    for variant in sorted({r["variant"] for r in rows}):
        vr = [r for r in rows if r["variant"] == variant]
        meds = [str(round(statistics.median(r[k] for r in vr), 2)) for k in keys]
        lines.append(f"| {variant} | {len(vr)} | " + " | ".join(meds) + " |")
    return "\n".join(lines) + "\n"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--runs", type=int, default=3)
    ap.add_argument("--start-run", type=int, default=1)
    ap.add_argument("--only", default="", help="comma list of variant numbers, e.g. 2,4")
    args = ap.parse_args()

    dfs = DOCKERFILES
    if args.only:
        wanted = set(args.only.split(","))
        dfs = [d for d in dfs if d.name.split("-")[0] in wanted]

    RESULTS.mkdir(exist_ok=True)
    env = {
        "docker": sh(["docker", "version", "-f", "{{.Server.Version}}"]).stdout.strip(),
        "base_images": {},
    }
    for img in BASE_IMAGES:
        sh(["docker", "pull", "-q", img])
        env["base_images"][img] = sh(
            ["docker", "image", "inspect", "-f", "{{index .RepoDigests 0}}", img]
        ).stdout.strip()
    (RESULTS / "environment.json").write_text(json.dumps(env, indent=2))

    out = RESULTS / "runs.jsonl"
    rows = []
    for run_no in range(args.start_run, args.runs + 1):
        for df in dfs:  # interleave variants so drift hits all of them equally
            row = one_run(df, run_no)
            rows.append(row)
            with out.open("a") as f:
                f.write(json.dumps(row) + "\n")
            print(json.dumps(row), flush=True)

    all_rows = [json.loads(l) for l in out.read_text().splitlines() if l.strip()]
    (RESULTS / "summary.md").write_text(summarise(all_rows))
    print(summarise(all_rows))


if __name__ == "__main__":
    main()
