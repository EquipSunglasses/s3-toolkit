#!/bin/bash

# fix measure speed for s3 to s3
# add dry run to s3 to s3

# Read the configuration file
read_config() {
  local config_file="config.json"

  if [ -f "$config_file" ]; then
  #  echo "$(date +"[%Y-%m-%dT%H:%M:%S%z]")" "[INFO]" "Reading configuration file: $config_file"
    #Input
    export SOURCE_ACCESS_KEY=$(jq -r '.SOURCE_ACCESS_KEY' "$config_file")
    export SOURCE_SECRET_KEY=$(jq -r '.SOURCE_SECRET_KEY' "$config_file")
    export SOURCE_REGION=$(jq -r '.SOURCE_REGION' "$config_file")
    export SOURCE_BUCKET=$(jq -r '.SOURCE_BUCKET' "$config_file")
    export TARGET_ACCESS_KEY=$(jq -r '.TARGET_ACCESS_KEY' "$config_file")
    export TARGET_SECRET_KEY=$(jq -r '.TARGET_SECRET_KEY' "$config_file")
    export TARGET_REGION=$(jq -r '.TARGET_REGION' "$config_file")
    export TARGET_BUCKET=$(jq -r '.TARGET_BUCKET' "$config_file")
    #Logging
    export SOURCE_OBJECT_LOG=$(jq -r '.SOURCE_OBJECT_LOG' "$config_file")
    export TARGET_OBJECT_LOG=$(jq -r '.TARGET_OBJECT_LOG' "$config_file")
    export OPERATIONS_LOG=$(jq -r '.OPERATIONS_LOG' "$config_file")
    export SPEED_LOG=$(jq -r '.SPEED_LOG' "$config_file")
    export DIFF_LOG=$(jq -r '.DIFF_LOG' "$config_file")
    export SOURCE_OBJECT_LIST=$(jq -r '.SOURCE_OBJECT_LIST' "$config_file")
    export TARGET_OBJECT_LIST=$(jq -r '.TARGET_OBJECT_LIST' "$config_file")
    #Staging
    export OBJECTS=$(jq -r '.OBJECTS' "$config_file")
    #Dry Run
    export DRY_RUN=$(jq -r '.DRY_RUN' "$config_file")

    # Validate required fields
    if [ -z "$SOURCE_ACCESS_KEY" ] || [ -z "$SOURCE_SECRET_KEY" ] || [ -z "$SOURCE_REGION" ] || [ -z "$SOURCE_BUCKET" ] || \
       [ -z "$TARGET_ACCESS_KEY" ] || [ -z "$TARGET_SECRET_KEY" ] || [ -z "$TARGET_REGION" ] || [ -z "$TARGET_BUCKET" ] || \
       [ -z "$SOURCE_OBJECT_LOG" ] || [ -z "$TARGET_OBJECT_LOG" ] || [ -z "$OPERATIONS_LOG" ] || [ -z "$OBJECTS" ] || \
       [ -z "$DIFF_LOG" ] || [ -z "$DRY_RUN" ] || [ -z "$SPEED_LOG" ]; then
      echo "$(date +"[%Y-%m-%dT%H:%M:%S%z]")" "[ERROR]" "One or more required fields are missing in the configuration file. Exiting..."
      exit 1
    fi

    # Validate access keys
    if [[ ! $SOURCE_ACCESS_KEY =~ ^[A-Z0-9]+$ ]] || [[ ! $TARGET_ACCESS_KEY =~ ^[A-Z0-9]+$ ]]; then
      echo "$(date +"[%Y-%m-%dT%H:%M:%S%z]")" "[ERROR]" "Invalid access key format in the configuration file. Exiting..."
      exit 1
    fi

  #  echo "$(date +"[%Y-%m-%dT%H:%M:%S%z]")" "[INFO]" "Configuration file read successfully."
  else
    echo "$(date +"[%Y-%m-%dT%H:%M:%S%z]")" "[ERROR]" "Configuration file 'config.json' not found. Exiting..."
    exit 1
  fi
}
read_config

# Function to log actions with timestamps and log levels
log_action() {
  local timestamp=$(date +"[%Y-%m-%dT%H:%M:%S%z]")
  local log_level=$1
  local message=$2
  echo "$timestamp $log_level $message" | tee -a "$OPERATIONS_LOG" >&2
}

setup_env() {
  mkdir -p ./objects/
  mkdir -p ./logs/

  if [ $? -eq 0 ]; then
  # First real logging happens here
    log_action "[INFO]" "Starting migration process"
    log_action "[INFO]" "Configuration Validation is completed"
    log_action "[INFO]" "Directories 'objects' and 'logs' created successfully."
  else
    log_action "[ERROR]" "Failed to create directories 'objects' and 'logs'."
    exit 1
  fi

  rm -rf ./objects/*
  rm -rf ./logs/*

  if [ $? -eq 0 ]; then
    log_action "[INFO]" "Starting migration process"
    log_action "[INFO]" "Configuration Validation is completed"
    log_action "[INFO]" "Cleared previous contents from 'objects' and 'logs' directories."
  else
    log_action "[ERROR]" "Failed to clear previous contents from 'objects' and 'logs' directories."
    exit 1
  fi
}
setup_env

# Function to install dependencies (jq and AWS CLI)
install_dependencies() {
  log_action "[INFO]" "Checking and installing dependencies."

  # Install jq if not already installed
  if ! command -v jq &>/dev/null; then
    log_action "[INFO]" "Installing jq."
    if ! sudo apt-get update || ! sudo apt-get install -y jq; then
      log_action "[ERROR]" "Failed to install jq. Exiting..."
      exit 1
    fi
    log_action "[INFO]" "jq has been installed."
  else
    log_action "[INFO]" "jq is already installed. Skipping installation."
  fi

  # Install bc if not already installed
  if ! command -v bc &>/dev/null; then
    log_action "[INFO]" "Installing bc."
    if ! sudo apt-get update || ! sudo apt-get install -y bc; then
      log_action "[ERROR]" "Failed to install bc. Exiting..."
      exit 1
    fi
    log_action "[INFO]" "bc has been installed."
  else
    log_action "[INFO]" "bc is already installed. Skipping installation."
  fi

  # Install AWS CLI if not already installed
  if ! command -v aws &>/dev/null; then
    log_action "[INFO]" "Installing AWS CLI."
    if ! sudo apt-get update || ! sudo apt-get install -y awscli; then
      log_action "[ERROR]" "Failed to install AWS CLI. Exiting..."
      exit 1
    fi
    log_action "[INFO]" "AWS CLI has been installed."
  else
    log_action "[INFO]" "AWS CLI is already installed. Skipping installation."
  fi

  log_action "[INFO]" "Dependency installation completed."
}
install_dependencies

# Function to check if a CA certificate exists in the current directory
check_ca_cert() {
  if [ -f "./ca_cert.pem" ]; then
    export AWS_CA_BUNDLE="./ca_cert.pem"
    log_action "[INFO]" "CA certificate found. AWS_CA_BUNDLE has been set."
  else
    log_action "[WARNING]" "CA certificate not found. AWS_CA_BUNDLE is not set."
    # This will be critical internally
    # [ERROR]
    # exit 1
  fi
}
check_ca_cert

# Function to set source AWS variables
set_source() {
  aws configure set region "$SOURCE_REGION"
  aws configure set aws_access_key_id "$SOURCE_ACCESS_KEY"
  aws configure set aws_secret_access_key "$SOURCE_SECRET_KEY"
  aws configure set output json
}

# Function to set target AWS variables
set_target() {
  aws configure set region "$TARGET_REGION"
  aws configure set aws_access_key_id "$TARGET_ACCESS_KEY"
  aws configure set aws_secret_access_key "$TARGET_SECRET_KEY"
  aws configure set output json
}

# Function to clear S3 credentials
clear_s3_creds() {
  if [[ -f ~/.aws/credentials ]]; then
    rm ~/.aws/credentials
  fi

  if [[ -f ~/.aws/config ]]; then
    rm ~/.aws/config
  fi
}

# Function to list all object metadata in the source bucket
head_source_object_keys() {
  set_source
  log_action "[INFO]" "Performing head-object operation on every key in $SOURCE_BUCKET."

  # List all the keys in the source bucket
  keys=$(aws s3 ls "s3://$SOURCE_BUCKET" --recursive | awk '{print $4}')
  echo "$keys" > "$SOURCE_OBJECT_LIST"

  # Count the number of keys
  num_objects=$(count_objects "$keys")

  if [ "$num_objects" -eq 0 ]; then
    log_action "[INFO]" "No objects found in the bucket. Skipping head-object operation."
    return
  fi

  log_action "[INFO]" "Number of objects in $SOURCE_BUCKET: $num_objects"

  # Perform head-object operation on each key and skip empty keys
  while IFS= read -r key; do
    # Skip empty keys
    if [ -z "$key" ]; then
      continue
    fi

    #log_action "[INFO]" "Head-object operation on key: $key"
    #echo "{\"key\": \"$key\"}" | tee -a "$SOURCE_OBJECT_LOG"
    if ! aws s3api head-object --bucket "$SOURCE_BUCKET" --key $key | jq --arg key "$key" '{Key: $key} + .' | tee -a "$SOURCE_OBJECT_LOG"; then
      log_action "[ERROR]" "Failed to perform head-object operation on key: $key"
      exit 1
    fi
  done <<< "$keys"

  log_action "[INFO]" "Source head-object operation completed."
}

head_target_object_keys() {
  set_target
  log_action "[INFO]" "Performing head-object operation on every key in $TARGET_BUCKET."

  # List all the keys in the source bucket
  keys=$(aws s3 ls "s3://$TARGET_BUCKET" --recursive | awk '{print $4}')
  echo "$keys" > "$TARGET_OBJECT_LIST"

  # Count the number of keys
  num_objects=$(count_objects "$keys")

  if [ "$num_objects" -eq 0 ]; then
    log_action "[INFO]" "No objects found in the bucket. Skipping head-object operation."
    return
  fi

  log_action "[INFO]" "Number of objects in $TARGET_BUCKET: $num_objects"

  # Perform head-object operation on each key and skip empty keys
  while IFS= read -r key; do
    # Skip empty keys
    if [ -z "$key" ]; then
      continue
    fi

    #log_action "[INFO]" "Head-object operation on key: $key"
    #echo "{\"key\": \"$key\"}" | tee -a "$TARGET_OBJECT_LOG"
    if ! aws s3api head-object --bucket "$TARGET_BUCKET" --key $key | jq --arg key "$key" '{Key: $key} + .' | tee -a "$TARGET_OBJECT_LOG"; then
      log_action "[ERROR]" "Failed to perform head-object operation on key: $key"
      exit 1
    fi
  done <<< "$keys"

  log_action "[INFO]" "Target head-object operation completed."
}

# Function to download files from source S3 bucket to local directory
download_s3_files() {
  set_source
  OBJECTS_SIZE=$num_objects
  log_action "[INFO]" "Downloading files from $SOURCE_BUCKET to $OBJECTS"

  if [ "$OBJECTS_SIZE" -eq 0 ]; then
    log_action "[INFO]" "No objects found in the bucket. Skipping download."
    return
  fi

  if [ "$DRY_RUN" = true ]; then
    if ! aws s3 cp --recursive "s3://$SOURCE_BUCKET" "$OBJECTS" --dryrun; then
      log_action "[ERROR]" "Failed to download files from $SOURCE_BUCKET to $OBJECTS"
      exit 1
    fi
  else
    # Measure download speed
    start_time=$(date +%s.%N)
    #keys are not being stored properly
    if ! aws s3 cp --recursive --metadata "key1=value1" --metadata "key2=value2" "s3://$SOURCE_BUCKET" "$OBJECTS"; then
      log_action "[ERROR]" "Failed to download files from $SOURCE_BUCKET to $OBJECTS"
      exit 1
    fi
    end_time=$(date +%s.%N)

    # Calculate download speed
    duration=$(echo "$end_time - $start_time" | bc)
    speed=$(echo "scale=2; $OBJECTS_SIZE / $duration" | bc)

    # Determine appropriate unit of measurement
    if (( $(echo "$speed < 1024" | bc -l) )); then
      unit="bytes/sec"
    elif (( $(echo "$speed < 1048576" | bc -l) )); then
      speed=$(echo "scale=2; $speed / 1024" | bc)
      unit="KB/sec"
    elif (( $(echo "$speed < 1073741824" | bc -l) )); then
      speed=$(echo "scale=2; $speed / 1048576" | bc)
      unit="MB/sec"
    else
      speed=$(echo "scale=2; $speed / 1073741824" | bc)
      unit="GB/sec"
    fi

    # Output speed and unit to file
    echo '{"download_speed": "'"$speed $unit"'"}' >> "$SPEED_LOG"
    log_action "[INFO]" "File download completed. Speed: $speed $unit"
  fi
}

# Function to upload files from local directory to destination S3 bucket
upload_s3_files() {
  set_target
  OBJECTS_SIZE=$num_objects
  log_action "[INFO]" "Uploading files from $OBJECTS to $TARGET_BUCKET."

  if [ "$OBJECTS_SIZE" -eq 0 ]; then
    log_action "[INFO]" "No objects found to upload. Skipping upload."
    return
  fi

  if [ "$DRY_RUN" = true ]; then
    if ! aws s3 cp --recursive "$OBJECTS" "s3://$TARGET_BUCKET" --dryrun; then
      log_action "[ERROR]" "Failed to upload files from $OBJECTS to $TARGET_BUCKET"
      exit 1
    fi
  else
    # Measure upload speed
    start_time=$(date +%s.%N)
    if ! aws s3 sync "$OBJECTS" "s3://$TARGET_BUCKET" --metadata-directive REPLACE; then
      log_action "[ERROR]" "Failed to upload files from $OBJECTS to $TARGET_BUCKET"
      exit 1
    fi
    end_time=$(date +%s.%N)

    # Calculate upload speed
    duration=$(echo "$end_time - $start_time" | bc)
    speed=$(echo "scale=2; $OBJECTS_SIZE / $duration" | bc)

    # Determine appropriate unit of measurement
    if (( $(echo "$speed < 1024" | bc -l) )); then
      unit="bytes/sec"
    elif (( $(echo "$speed < 1048576" | bc -l) )); then
      speed=$(echo "scale=2; $speed / 1024" | bc)
      unit="KB/sec"
    elif (( $(echo "$speed < 1073741824" | bc -l) )); then
      speed=$(echo "scale=2; $speed / 1048576" | bc)
      unit="MB/sec"
    else
      speed=$(echo "scale=2; $speed / 1073741824" | bc)
      unit="GB/sec"
    fi

    # Output speed and unit to file
    touch "$SPEED_LOG"
    echo '{"upload_speed": "'"$speed $unit"'"}' >> "$SPEED_LOG"
    log_action "[INFO]" "File upload completed. Speed: $speed $unit"
    head_target_object_keys
  fi
}

# Function to count the number of objects
count_objects() {
  local objects="$1"
  local num_objects=$(echo "$objects" | wc -l)
  echo "$num_objects"
}

# Function to compare source and target object logs
compare_logs() {
  log_action "[INFO]" "Comparing source and target object logs."

  if [ -f "$SOURCE_OBJECT_LOG" ] && [ -f "$TARGET_OBJECT_LOG" ]; then
    diff "$SOURCE_OBJECT_LOG" "$TARGET_OBJECT_LOG" > "$DIFF_LOG"
    log_action "[INFO]" "Diff log generated: $DIFF_LOG"
  else
    log_action "[ERROR]" "Object logs not found. Exiting..."
    exit 1
  fi
}

# Function to end the script
end_script() {
  log_action "[INFO]" "Script execution completed."
  clear_s3_creds
  exit 0
}

# Main script

check_endpoints() {
  log_action "[INFO]" "Source and Target endpoint are the same, direct bucket to bucket migration started"
  if [ "$SOURCE_ENDPOINT" = "$TARGET_ENDPOINT" ]; then
    head_source_object_keys
    start_time=$(date +%s.%N)
    aws s3 sync "s3://$SOURCE_BUCKET" "s3://$TARGET_BUCKET"
    end_time=$(date +%s.%N)
    log_action "[INFO]" "Sync completed."
    
    # Calculate upload speed
    duration=$(echo "$end_time - $start_time" | bc)
    speed=$(echo "scale=2; $OBJECTS_SIZE / $duration" | bc)

    # Determine appropriate unit of measurement
    if (( $(echo "$speed < 1024" | bc -l) )); then
      unit="bytes/sec"
    elif (( $(echo "$speed < 1048576" | bc -l) )); then
      speed=$(echo "scale=2; $speed / 1024" | bc)
      unit="KB/sec"
    elif (( $(echo "$speed < 1073741824" | bc -l) )); then
      speed=$(echo "scale=2; $speed / 1048576" | bc)
      unit="MB/sec"
    else
      speed=$(echo "scale=2; $speed / 1073741824" | bc)
      unit="GB/sec"
    fi

    # Output speed and unit to file
    touch "$SPEED_LOG"
    echo '{"upload_speed": "'"$speed $unit"'"}' >> "$SPEED_LOG"
    log_action "[INFO]" "File upload completed. Speed: $speed $unit"
    head_target_object_keys
    end_script
  fi
}
check_endpoints

s3_to_s3() {
  head_source_object_keys
  download_s3_files
  upload_s3_files
  head_target_object_keys
  compare_logs
}
s3_to_s3

# End the script
end_script
