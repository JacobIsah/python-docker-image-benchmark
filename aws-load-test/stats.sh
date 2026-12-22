#!/bin/bash
# On the target: container CPU/memory plus system free memory every ~3 s.
while true; do T=$(date +%s); F=$(free -m | awk '/Mem/{print $7}'); docker stats --no-stream --format "{{.Name}},{{.CPUPerc}},{{.MemUsage}}" | sed "s/^/$T,$F,/"; sleep 1; done > /root/stats.csv
