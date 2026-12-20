# Python Docker benchmark: medians

| variant | runs | cold_build_s | rebuild_s | size_mb | unpacked_mb | startup_s | idle_mem_mib | loaded_mem_mib |
|---|---|---|---|---|---|---|---|---|
| 1-naive | 3 | 205.09 | 180.08 | 610.6 | 1537.5 | 7.23 | 85.9 | 123.4 |
| 2-slim-pip | 3 | 159.95 | 5.61 | 152.1 | 459.1 | 5.5 | 86.5 | 122.0 |
| 3-slim-poetry | 3 | 181.68 | 9.14 | 157.5 | 474.3 | 8.91 | 96.0 | 133.6 |
| 4-slim-uv-multistage | 3 | 146.24 | 8.79 | 148.7 | 450.9 | 8.73 | 94.2 | 132.1 |
