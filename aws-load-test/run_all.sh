#!/bin/bash
# Runs unattended on the load generator. Usage: run_all.sh TARGET_PRIVATE_IP LABEL [smoke]
IP=$1; LABEL=$2; MODE=$3; R=/root/results; mkdir -p $R; OUT=$R/$LABEL.csv
echo "server,setup,endpoint,run,users,rps,p95_ms,p99_ms,err_pct" > $OUT
step() { # port endpoint users seconds -> "rps,p95,p99,err"
  rm -f $R/tmp.json
  docker run --rm --user 0 --network host --ulimit nofile=65535:65535 -v $R:/r -v /root/load.js:/load.js \
    -e TARGET=http://$IP:$1 -e ENDPOINT=$2 -e VUS=$3 -e DURATION=$4s grafana/k6:latest run --quiet --summary-export /r/tmp.json /load.js >$R/last.log 2>&1
  jq -r '[.metrics.http_reqs.rate, .metrics.http_req_duration["p(95)"], .metrics.http_req_duration["p(99)"], (.metrics.http_req_failed.value*100)] | map(tostring) | join(",")' $R/tmp.json
}
ramp() { # setup port endpoint run
  local over=0
  for U in 50 100 150 200 250 300 400 500 600 800 1000 1200 1600; do
    L=$(step $2 $3 $U 30); IFS=, read -r _ P95 _ ERR <<< "$L"
    if [ -z "$P95" ] || [ "$P95" = null ]; then echo "NO RESULT at $U users, see last.log" >> $R/errors.log; return 1; fi
    echo "$LABEL,$1,$3,$4,$U,$L" >> $OUT
    [ "$(echo "$P95 > 500 || $ERR > 1" | bc)" = 1 ] && over=$((over+1))
    [ $over -ge 2 ] && return 0
    sleep 5
  done
}
if [ "$MODE" = smoke ]; then echo "$(step 8001 /totals 10 10)"; exit; fi
if [ "$MODE" = one ]; then rm -f $R/done; for r in 1 2 3; do ramp $4 8001 /totals $r; done; touch $R/done; exit; fi   # one setup, on port 8001
if [ "$MODE" = hold ]; then rm -f $R/done; for i in $(seq 1 $6); do echo "$LABEL,$4,$5,$i,$7,$(step 8001 $5 $7 30)" >> $OUT; done; touch $R/done; exit; fi   # setup endpoint steps users
for r in 1 2 3; do ramp w1 8001 /totals $r; ramp wn 8002 /totals $r; done
ramp w1 8001 /health 1; ramp wn 8002 /health 1
touch $R/done
