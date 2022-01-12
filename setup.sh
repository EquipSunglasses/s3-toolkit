#!/bin/env bash

if [ -f /etc/redhat-release ]; grep -q -i "release 7" /etc/redhat-release
then
  sudo yum localinstall dependencies/rhel7_rpms/* --nogpgcheck -y
  pip3 install -r dependencies/requirements.txt --no-index --user --find-links="dependencies/awscli-pip"
fi

mkdir -p ~/.aws/
touch config

if [ ! -f s3.conf ]; then
  printf "\ns3.conf not found, exiting\n"
  exit 1
fi

FILENAME=s3.conf
SIZE=$(du -sb $FILENAME | awk '{ print $1 }')
if ((SIZE<120))
then
  printf "\nSet up s3.conf before continuing\n"
  exit 1
fi

#Import credentials from s3.conf
#Empties file and adds [default] first
printf "[default]\n" > credentials
grep -w "aws_access_key_id" s3.conf >> credentials
grep -w "aws_secret_access_key" s3.conf >> credentials

cp credentials ~/.aws/credentials
printf "\nCredentials moved to ~/.aws"

#This can be removed, it only exists to stop setup from failing from my personal VM.
if [ -f /etc/os-release ]; grep -q -i "Kali" /etc/os-release
then
  printf "[default]\n" > config
  printf "\nExternal, no certificate needed"
  cp config ~/.aws/config
  printf "\nConfig moved to ~/.aws"
fi

if [ ! -f Citi_DEVELOPMENT_chain.pem ] && [ -f /etc/redhat-release ]; then
  printf "\nMove certificate into ./s3cli and run ./setup again\n"
  exit 1
fi

if [ -f /etc/redhat-release ]; then
  printf "[default]\n" > config
  echo -e "ca_bundle = /etc/ssl/Citi_DEVELOPMENT_chain.pem" >> config
  cp config ~/.aws/config
  printf "\nConfig moved to ~/.aws"
  sudo cp Citi_DEVELOPMENT_chain.pem /etc/ssl/
  printf "\nCertificate moved to /etc/ssl"
fi

printf "\nTest: aws s3 $(grep -w endpoint s3.conf) ls"
#aws s3 --endpoint-url=http://e8a3-dl380g7-01-vm4.nam.nsroot.net ls

printf "\nDone with Setup\n" && exit 0
