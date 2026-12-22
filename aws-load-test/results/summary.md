# AWS load test, 22 Dec 2026

`/totals` (pandas groupby on 100k rows). Limit: p95 <= 500 ms and errors <= 1%. Medians of 3 runs, 30 s per step, about 1 request per user per second. Load generator: c7i-flex.large in the same zone.

| Server | $/month (Frankfurt) | App | Highest step passed (each run) | req/s at median step | First failed step |
|---|---|---|---|---|---|
| t4g.micro | $7.01 | 1 worker (as shipped) | 300, 300, 300 | 252 | 400 |
| t4g.micro | $7.01 | 2 workers | 300, 300, 300 | 267 | 400 |
| t4g.small | $14.02 | 1 worker (as shipped) | 300, 300, 300 | 260 | 400 |
| t4g.small | $14.02 | 2 workers | 400, 300, 400 | 295 | 500 |
| c7i-flex.large | $70.63 | 1 worker (as shipped) | 500, 500, 500 | 354 | 600 |
| c7i-flex.large | $70.63 | 2 workers | 500, 500, 500 | 381 | 600 |

## Where each breaks
- **t4g.small, burst allowance off and used up:** 200 users: 188 req/s at p95 44 ms, then 58 req/s at p95 about 2.7 s for the rest of 10 minutes. The balance started at zero because of the earlier tests; a rested server would last longer first. Default mode is `unlimited`: no slowdown, but extra CPU is billed.
- **t4g.small `/health`, 1,200 users, 1 worker:** Docker's 1,024 open-file limit: 48% errors. With `--ulimit nofile=65535:65535`: 0% errors, 1,053 req/s, p95 241 ms (one 30 s run each).
- **t4g.micro (1 GB):** two copies of the app (3 processes) ran out of memory and one was killed. One copy with 2 workers was fine (peak 466 MiB).

## Caveats
- The three pairs ran in different EU regions; prices are Frankfurt's. Server price only, no public IP or disk.
- c7i-flex.large is x86, the t4g servers are ARM. AWS says flex servers don't promise full CPU all day, and that wasn't tested.
- `t4g.micro.csv` is the discarded first run (two app copies loaded). Use the `micro-solo-*` files.

## Extra CPU cost on t4g (estimate, not a measured bill)
AWS charges $0.04 per vCPU-hour above the baseline in Frankfurt. The slowed-down t4g.small did 58 req/s on 0.4 vCPU, so 188 req/s needs about 1.3 vCPU. Running 200 users non-stop would add about (1.3 - 0.4) x $0.04 x 730 = $26 a month, making the $14 server about $40.
