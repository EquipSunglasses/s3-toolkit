#!/bin/env bash

#s3cmd install

if [ -f /etc/redhat-release ]; grep -q -i "release 7" /etc/redhat-release
then
  printf "RHEL 7 Setup\n"
  sudo yum localinstall s3cmd --nogpgcheck -y
fi

if [ -f /etc/os-release ]; grep -q -i "Kali" /etc/os-release
then
  printf "Kali Setup\n"
  sudo apt install s3cmd
fi

#creds setup

#list bucket contents + md5 of OLD
s3cmd --host=HOSTNAME ls -r --list-md5 s3://source > inbuck.ls.raw.txt
s3cmd --host=s3.amazonaws.com ls -r --list-md5 s3://kalantal-tools > test.ls.raw.txt

#s3cmd cp src -> dest + retention
s3cmd --host=HOSTNAME cp --recursive s3://source s3://dest

#list bucket contents + md5 of NEW
s3cmd --host=HOSTNAME ls -r --list-md5 s3://dest > outbuck.ls.raw.txt
s3cmd --host=s3.amazonaws.com ls -r --list-md5 s3://kalantal-tools-2 > test.ls.raw.txt
