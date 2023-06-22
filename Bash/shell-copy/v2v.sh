#!/bin/bash
# This is designed for bucket to bucket migration -- cross platform
# Staging is required
# VM Specifications to be determined

# Function to create the necessary log files
create_log_files() {
  # Create the log directory if it doesn't exist
  log_dir="simple-logs/"
  mkdir -p "$log_dir"

  # Create the operations log file if it doesn't exist
  operations_log="operations.log"
  touch "$log_dir/$operations_log"

  log_action "[INFO]" "Creating log files..."
}

# Function to log actions to the operations log file
log_action() {
  local timestamp=$(date "+%Y-%m-%dT%H:%M:%S%z")
  local log_level="$1"
  local action="$2"
  echo "[$timestamp] $log_level $action" >> "$log_dir/$operations_log"
  echo "[$timestamp] $log_level $action"
}

# We shouldn't continue without logging
create_log_files

# Function to install AWS CLI and jq if not already installed
install_dependencies() {
  log_action "[INFO]" "Checking and installing dependencies..."

  local missing_dependencies=()

  # Check if AWS CLI is installed
  if ! command -v aws &>/dev/null; then
    missing_dependencies+=("AWS CLI")
  fi

  # Check if jq is installed
  if ! command -v jq &>/dev/null; then
    missing_dependencies+=("jq")
  fi

  if [[ ${#missing_dependencies[@]} -gt 0 ]]; then
    log_action "[INFO]" "Installing missing dependencies: ${missing_dependencies[*]}"
    
    if [[ "$(uname)" == "Darwin" ]]; then
      if command -v brew &>/dev/null; then
        brew install "${missing_dependencies[@]}"
      else
        log_action "[ERROR]" "Homebrew is not installed. Please install Homebrew and try again."
        exit 1
      fi
    elif [[ "$(uname)" == "Linux" ]]; then
      if command -v apt-get &>/dev/null; then
        sudo apt-get update
        sudo apt-get install -y "${missing_dependencies[@]}"
      elif command -v yum &>/dev/null; then
        sudo yum install -y "${missing_dependencies[@]}"
      else
        log_action "[ERROR]" "Unsupported Linux distribution. Please install the missing dependencies manually and try again."
        exit 1
      fi
    else
      log_action "[ERROR]" "Unsupported operating system. Please install the missing dependencies manually and try again."
      exit 1
    fi
    
    log_action "[INFO]" "Missing dependencies have been installed."
  else
    log_action "[INFO]" "All dependencies are already installed."
  fi
}

# Install dependencies
install_dependencies

# Read configuration from config.json
read_config() {
  local config_file="config.json"
  if [[ -f "$config_file" ]]; then
    export AWS_CA_BUNDLE=$(jq -r '.CA_BUNDLE' "$config_file")

    export SOURCE_ACCESS_KEY=$(jq -r '.SOURCE_ACCESS_KEY' "$config_file")
    export SOURCE_SECRET_KEY=$(jq -r '.SOURCE_SECRET_KEY' "$config_file")
    export SOURCE_REGION=$(jq -r '.SOURCE_REGION' "$config_file")
    export SOURCE_ENDPOINT=$(jq -r '.SOURCE_ENDPOINT' "$config_file")
    export SOURCE_BUCKET=$(jq -r '.SOURCE_BUCKET' "$config_file")

    export TARGET_ACCESS_KEY=$(jq -r '.TARGET_ACCESS_KEY' "$config_file")
    export TARGET_SECRET_KEY=$(jq -r '.TARGET_SECRET_KEY' "$config_file")
    export TARGET_REGION=$(jq -r '.TARGET_REGION' "$config_file")
    export TARGET_ENDPOINT=$(jq -r '.TARGET_ENDPOINT' "$config_file")
    export TARGET_BUCKET=$(jq -r '.TARGET_BUCKET' "$config_file")
  else
    echo "Configuration file 'config.json' not found. Exiting."
    exit 1
  fi
}

clear_aws_creds() {
  if [[ -f ~/.aws/credentials ]]; then
    rm ~/.aws/credentials
  fi

  if [[ -f ~/.aws/config ]]; then
    rm ~/.aws/config
  fi
}
clear_aws_creds

# Global
export AWS_CONFIG_FILE=~/.aws/config
export AWS_DEFAULT_OUTPUT="json"

# Function to check if a CA certificate exists in the current directory
check_ca_cert() {
  if [[ -f "./ca_cert.pem" ]]; then
    export AWS_CA_BUNDLE="./ca_cert.pem"
    log_action "[INFO]" "CA certificate found. AWS_CA_BUNDLE has been set."
  else
    log_action "[INFO]" "CA certificate not found. AWS_CA_BUNDLE is not set."
  fi
}

# Check if a CA certificate exists and set AWS_CA_BUNDLE if found
# Check_ca_cert

# Set source AWS variables
read_config

set_source() {
  aws configure set region "$SOURCE_REGION"
  aws configure set aws_access_key_id "$SOURCE_ACCESS_KEY"
  aws configure set aws_secret_access_key "$SOURCE_SECRET_KEY"
  aws configure set output json
}

# Set target AWS variables
set_target() {
  aws configure set region "$TARGET_REGION"
  aws configure set aws_access_key_id "$TARGET_ACCESS_KEY"
  aws configure set aws_secret_access_key "$TARGET_SECRET_KEY"
  aws configure set output json
}

# Function to gather object list and metadata in JSON
gather_object_list() {
  log_action "[INFO]" "Gathering object list..."
  aws s3api list-objects --bucket "$SOURCE_BUCKET" --output json
}

# Call the function and redirect the output to a variable
object_list_output=$(gather_object_list)

# Start
# Log the s3api command and its output in the operations log
set_source
log_action "[INFO]" "aws s3api list-objects --bucket $SOURCE_BUCKET --output json"
echo "$object_list_output" >> "$log_dir/$operations_log"

# Check if object_list_output is empty
if [[ -z "$object_list_output" ]]; then
  log_action "[ERROR]" "No objects found in the source bucket. Exiting."
  exit 1
fi

# Store the object list output in a file excluding log messages
echo "$object_list_output" | grep -v "\[INFO\]" > source_object_list.txt

# Swap to target profile
set_target

# Function to gather target object list and metadata in JSON
gather_target_object_list() {
  log_action "[INFO]" "Gathering target object list..."
  aws s3api list-objects --bucket "$TARGET_BUCKET" --output json
}

# Call the function and redirect the output to a variable
target_object_list_output=$(gather_target_object_list)

# Log the s3api command and its output in the operations log
log_action "[INFO]" "aws s3api list-objects --bucket $TARGET_BUCKET --output json"
echo "$target_object_list_output" >> "$log_dir/$operations_log"

# Check if target_object_list_output is empty
if [[ -z "$target_object_list_output" ]]; then
  log_action "[ERROR]" "No objects found in the target bucket. Exiting."
  exit 1
fi

# Store the target object list output in a file excluding log messages
echo "$target_object_list_output" | grep -v "\[INFO\]" > target_object_list.txt

### This is where we want to start the core logic now that the sanity checks are done
### We can start copying to the staging area
