#!/bin/env bash

#s3cmd install
if [ -f /etc/redhat-release ]; grep -q -i "release 7" /etc/redhat-release
then
  printf "RHEL 7 Setup\n"
  #sudo yum localinstall s3cmd-2.0.2-1.el7.noarch.rpm --nogpgcheck -y
  pip3 install dependencies/*
fi

#CONFIGURE
#KEYS
#HERE
printf "[default]\n" > ~/.aws/credentials
printf "aws_access_key_id=" >> ~/.aws/credentials
printf "aws_secret_access_key=" >> ~/.aws/credentials

printf "test done"
exit 0

#list bucket contents + md5 of OLD
s3cmd --host=s3.amazonaws.com ls -r --list-md5 s3://source > inbuck.ls.raw.txt
s3cmd --host=s3.amazonaws.com ls -r --list-md5 s3://kalantal-tools > test.ls.raw.txt

#s3cmd cp src -> dest + retention
s3cmd --host=s3.amazonaws.com cp --recursive s3://source s3://dest

#list bucket contents + md5 of NEW
s3cmd --host=s3.amazonaws.com ls -r --list-md5 s3://dest > outbuck.ls.raw.txt
s3cmd --host=s3.amazonaws.com ls -r --list-md5 s3://kalantal-tools-2 > test.ls.raw.txt
