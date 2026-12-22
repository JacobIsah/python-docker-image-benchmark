#!/bin/bash
# Waits for one pair to be ready, copies the test files, runs a 10 s trial. Usage: smoke.sh LABEL TARGET_PUB TARGET_PRIV LOAD_PUB
O="-o StrictHostKeyChecking=accept-new -o ConnectTimeout=10 -o ServerAliveInterval=15 -o BatchMode=yes"
for i in $(seq 1 45); do
  ssh -n $O ubuntu@$4 "sudo test -f /root/ready && curl -sf -m 5 http://$3:8001/health && curl -sf -m 5 http://$3:8002/health" >/dev/null 2>&1 && OK=1 && break; sleep 10
done
[ -n "$OK" ] || { echo "$1 NOT READY"; ssh -n $O ubuntu@$2 "sudo tail -5 /var/log/cloud-init-output.log; free -m" 2>&1; exit 1; }
scp -q $O load.js run_all.sh ubuntu@$4:/tmp/ && ssh -n $O ubuntu@$4 "sudo cp /tmp/load.js /tmp/run_all.sh /root/"
echo "$1 ready. rps,p95,p99,err = $(ssh -n $O ubuntu@$4 "sudo bash /root/run_all.sh $3 $1 smoke; sudo tail -3 /root/results/last.log")"
ssh -n $O ubuntu@$2 "echo cpus=\$(nproc) mem=\$(free -m | awk '/Mem/{print \$2}') arch=\$(uname -m); sudo docker ps --format '{{.Names}} {{.Status}}'; sudo docker images pydock --format '{{.Size}}'; sudo docker logs wn 2>&1 | grep -c 'Started server'"
