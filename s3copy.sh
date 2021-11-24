#!/bin/env bash

#CONFIGURE
#KEYS
#HERE
printf "[default]\n" > ~/.aws/credentials
printf "aws_access_key_id=" >> ~/.aws/credentials
printf "aws_secret_access_key=" >> ~/.aws/credentials

#s3cmd install
if [ -f /etc/redhat-release ]; grep -q -i "release 7" /etc/redhat-release
then
  printf "RHEL 7 Setup\n"
  sudo yum localinstall dependencies/s3cmd-2.0.2-1.el7.noarch.rpm --nogpgcheck -y
 else
  printf "Not RHEL 7, exiting"
  exit 1
fi

#temp
printf "test done"
exit 0

#list bucket contents + md5 of OLD
#source -> dest
s3cmd --host=s3.amazonaws.com ls -r --list-md5 s3://kalantal-tools > kalantal-tools.ls.txt

#s3cmd cp src -> dest + retention
s3cmd --host=s3.amazonaws.com cp --recursive s3://kalantal-tools s3://kalantal-tools-2

#list bucket contents + md5 of NEW
s3cmd --host=s3.amazonaws.com ls -r --list-md5 s3://kalantal-tools-2 > kalantal-tools-2.ls.txt
