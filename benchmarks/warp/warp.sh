#!/bin/env bash

ACCESS_KEY='#'
SECRET_KEY='#'
BUCKET='warptestbucket'
HOST='s3.amazonaws.com'
RUN_TIME=$(date +"%Y-%m-%d-%H-%M")
RESULTS="$RUN_TIME".txt

if [ -f /etc/redhat-release ]; grep -q -i "release 7" /etc/redhat-release > /dev/null 2>&1
    then
    sudo yum localinstall dependencies/rhel7_rpms/* --nogpgcheck -y > /dev/null 2>&1
    printf "Installing RHEL7 Dependencies\n"
    pip3 install -r dependencies/requirements.txt --no-index --user --find-links="dependencies/awscli-pip" > /dev/null 2>&1
    printf "[default]\n" > ~/.aws/config
    printf "ca_bundle = /home/jr09824/s3cli/Citi_DEVELOPMENT_chain.pem" >> ~/.aws/config
fi

if [ -f /etc/os-release ]; grep -q -i "Kali" /etc/os-release
then
    printf "[default]\n" > ~/.aws/config
    printf "Installing Debian Dependencies\n"
    sudo dpkg -i dependencies/warp_0.5.5_Linux_x86_64.deb > /dev/null 2>&1
    pip3 install -r dependencies/requirements.txt --no-index --user --find-links="dependencies/awscli-pip" > /dev/null 2>&1
fi

BUCKET_EXISTS=$(aws s3api head-bucket --bucket "$BUCKET" 2>&1 || true)
if [ -z "$BUCKET_EXISTS" ]; then
  aws s3 --endpoint-url=https://"$HOST" rb --force s3://"$BUCKET"
  aws s3 --endpoint-url=https://"$HOST" mb s3://"$BUCKET"
else
  aws s3 --endpoint-url=https://"$HOST" mb s3://"$BUCKET"
fi

warp mixed --host $HOST --access-key=$ACCESS_KEY --secret-key=$SECRET_KEY --bucket=$BUCKET > "$RESULTS" 2>&1

cat "$RESULTS" | python3 -c 'import csv, json, sys; print(json.dumps([dict(r) for r in csv.DictReader(sys.stdin)]))' > "$RESULTS".json 2>&1

aws s3 --endpoint-url=https://"$HOST" rb --force s3://"$BUCKET"

exit 0
