#!/bin/bash
# Create, list or delete one target + load generator pair. Only touches resources tagged Project=yt-bench.
# Usage: aws.sh create REGION TARGET_TYPE | ips REGION | delete REGION
export AWS_PAGER="" MSYS_NO_PATHCONV=1
ACT=$1; REG=$2; TYPE=$3; R="--region $REG"; cd "$(dirname "$0")"
LIVE="Name=instance-state-name,Values=pending,running,stopping,stopped"
ids() { aws ec2 describe-instances $R --filters Name=tag:Project,Values=yt-bench $LIVE --query "Reservations[].Instances[].InstanceId" --output text; }
ips() { aws ec2 describe-instances $R --filters Name=tag:Project,Values=yt-bench $LIVE --query "Reservations[].Instances[].[Tags[?Key=='Name']|[0].Value,InstanceType,PublicIpAddress,PrivateIpAddress,InstanceId]" --output text; }
case $ACT in
create)
  set -e
  [ -z "$(ids)" ] || { echo "$REG already has yt-bench servers"; ips; exit 1; }
  cp ~/.ssh/id_ed25519.pub ./.key.pub.$REG; trap 'rm -f ./.key.pub.$REG' EXIT
  aws ec2 describe-key-pairs $R --key-names yt-bench >/dev/null 2>&1 || aws ec2 import-key-pair $R --key-name yt-bench --public-key-material fileb://.key.pub.$REG >/dev/null
  VPC=$(aws ec2 describe-vpcs $R --filters Name=isDefault,Values=true --query "Vpcs[0].VpcId" --output text)
  SG=$(aws ec2 describe-security-groups $R --filters Name=group-name,Values=yt-bench --query "SecurityGroups[0].GroupId" --output text)
  [ "$SG" != None ] || NEW=1
  [ -z "$NEW" ] || SG=$(aws ec2 create-security-group $R --group-name yt-bench --description "yt-bench load test" --vpc-id $VPC --tag-specifications 'ResourceType=security-group,Tags=[{Key=Project,Value=yt-bench}]' --query GroupId --output text)
  ME=$(curl -s https://checkip.amazonaws.com | tr -d '\r\n')
  [ -z "$NEW" ] || aws ec2 authorize-security-group-ingress $R --group-id $SG --protocol tcp --port 22 --cidr $ME/32 >/dev/null
  [ -z "$NEW" ] || aws ec2 authorize-security-group-ingress $R --group-id $SG --protocol tcp --port 8001-8002 --source-group $SG >/dev/null
  ami() { aws ssm get-parameter $R --name /aws/service/canonical/ubuntu/server/24.04/stable/current/$1/hvm/ebs-gp3/ami-id --query Parameter.Value --output text; }
  case $TYPE in t4g.*) TAMI=$(ami arm64);; *) TAMI=$(ami amd64);; esac
  LAMI=$(ami amd64)
  # an availability zone that offers both server types, so the pair sits next to each other
  AZ=$(comm -12 <(aws ec2 describe-instance-type-offerings $R --location-type availability-zone --filters Name=instance-type,Values=$TYPE --query "InstanceTypeOfferings[].Location" --output text | tr -d '\r' | tr '\t' '\n' | sort) \
                <(aws ec2 describe-instance-type-offerings $R --location-type availability-zone --filters Name=instance-type,Values=c7i-flex.large --query "InstanceTypeOfferings[].Location" --output text | tr -d '\r' | tr '\t' '\n' | sort) | head -1)
  SUB=$(aws ec2 describe-subnets $R --filters Name=default-for-az,Values=true Name=availability-zone,Values=$AZ --query "Subnets[0].SubnetId" --output text)
  mk() { aws ec2 run-instances $R --image-id $4 --instance-type $2 --key-name yt-bench --security-group-ids $SG --subnet-id $SUB --user-data file://$3 \
    --instance-initiated-shutdown-behavior terminate --tag-specifications "ResourceType=instance,Tags=[{Key=Name,Value=$1},{Key=Project,Value=yt-bench}]" --query "Instances[0].InstanceId" --output text; }
  mk yt-loadgen c7i-flex.large loadgen-aws.yaml $LAMI; mk yt-target $TYPE target-aws.yaml $TAMI
  aws ec2 wait instance-running $R --instance-ids $(ids); ips ;;
ips) ips ;;
delete)
  I=$(ids); if [ -n "$I" ]; then aws ec2 terminate-instances $R --instance-ids $I >/dev/null; aws ec2 wait instance-terminated $R --instance-ids $I; fi
  aws ec2 delete-security-group $R --group-name yt-bench >/dev/null 2>&1; aws ec2 delete-key-pair $R --key-name yt-bench >/dev/null 2>&1
  echo "$REG servers left: [$(ids)]" ;;
esac
