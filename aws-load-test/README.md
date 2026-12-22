# FastAPI load test on a $7, $14 and $71 AWS server

How many users can the `2-slim-pip` image from this repo serve on three small EC2 servers? Measured 22 Dec 2026.
Full numbers and caveats: [results/summary.md](results/summary.md).

| Server | Server only, per month (Frankfurt) | Users, app as shipped | req/s |
|---|---|---|---|
| t4g.micro (1 GB) | $7.01 | 300 | 252 |
| t4g.small (2 GB) | $14.02 | 300 | 260 |
| c7i-flex.large (4 GB) | $70.63 | 500 | 354 |

**A user** sends a request to `/totals` (a pandas group-by on 100k rows) about once a second.
**A step passes** if 95% of requests finish within 500 ms and at most 1% fail. Steps are 30 s, three runs each, medians.

## Run it
You need the AWS CLI signed in, a `~/.ssh/id_ed25519` key pair and Bash. **This creates billable servers.** They terminate themselves after 4 hours, but delete them when you're done.

```bash
cd aws-load-test
bash aws.sh create eu-central-1 t4g.micro     # prints names, types, public and private IPs
bash smoke.sh t4g.micro TARGET_PUBLIC_IP TARGET_PRIVATE_IP LOADGEN_PUBLIC_IP   # waits for setup, copies files, 10 s trial
ssh ubuntu@LOADGEN_PUBLIC_IP "sudo sh -c 'nohup bash /root/run_all.sh TARGET_PRIVATE_IP t4g.micro >/dev/null 2>&1 &'"
ssh ubuntu@LOADGEN_PUBLIC_IP "sudo cat /root/results/t4g.micro.csv"            # results; /root/results/done appears at the end
bash aws.sh delete eu-central-1
```

`stats.sh` is optional: run it on the target to log memory and CPU.

**On 1 GB servers, load one copy of the app at a time.** The setup file starts two (1 worker on port 8001, 2 workers on 8002), and that ran the t4g.micro out of memory. On the target:

```bash
sudo docker rm -f w1 wn
sudo docker run -d --name app -p 8001:8000 pydock      # as shipped; for 2 workers add: uvicorn app.main:app --host 0.0.0.0 --port 8000 --workers 2
```
Then on the load generator: `sudo bash /root/run_all.sh TARGET_PRIVATE_IP solo one w1`

## Where it breaks
- **Open files:** `/health` at 1,200 users hit the container's 1,024 open-file limit (48% errors). `--ulimit nofile=65535:65535` fixed it.
- **CPU credits:** to see a t4g server without burst credits, switch it to standard mode, then hold 200 users for 10 minutes:
  ```bash
  aws ec2 modify-instance-credit-specification --region REGION --instance-credit-specification "InstanceId=ID,CpuCredits=standard"
  # on the load generator: run_all.sh IP LABEL hold SETUP ENDPOINT STEPS USERS
  sudo bash /root/run_all.sh TARGET_PRIVATE_IP sustained hold w1 /totals 20 200
  ```
