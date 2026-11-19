#!/bin/bash

set -euo pipefail

# Verify the OS is RHEL
if [ ! -f /etc/redhat-release ]; then
  echo "Incompatible OS, exiting"
  exit 1
fi

# Make sure AWS is linked to PATH
export PATH="$HOME/.local/bin:$PATH"

# Define variables
JQ_PACKAGE="./dependencies/jq-1.6-7.el8.x86_64.rpm"
AWSCLI_ZIP="./dependencies/awscliv2.zip"
AWSCLI_INSTALL_DIR="/usr/local/aws-cli"
AWSCLI_BIN_DIR="/usr/local/bin"

# Check if jq is installed
if ! command -v jq >/dev/null 2>&1; then
  # Install jq
  echo "Installing jq..."
  sudo yum localinstall -y "$JQ_PACKAGE"
  echo "jq installation completed."
else
  echo "jq is already installed."
fi

# Check if awscli v2 is installed
if ! command -v aws >/dev/null 2>&1 || ! aws --version | grep -q "aws-cli/2"; then
  # Download and install awscli
  echo "Installing AWS CLI version 2..."
  unzip "$AWSCLI_ZIP"
  sudo "./dependencies/aws/install" -i "$AWSCLI_INSTALL_DIR" -b "$AWSCLI_BIN_DIR"
  rm -rf ./dependencies/aws awscliv2.zip
  echo "AWS CLI version 2 installation completed."
else
  echo "AWS CLI version 2 is already installed."
fi
