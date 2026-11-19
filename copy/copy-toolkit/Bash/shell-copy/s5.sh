#!/bin/bash

# Read the configuration file
read_config() {
  local config_file="config.json"

  if [ -f "$config_file" ]; then
    echo "$(date +"[%Y-%m-%dT%H:%M:%S%z]")" "[UNTRACKED]" "Reading configuration file: $config_file"
    # Input
    export SOURCE_ACCESS_KEY=$(jq -r '.SOURCE_ACCESS_KEY' "$config_file")
    export SOURCE_SECRET_KEY=$(jq -r '.SOURCE_SECRET_KEY' "$config_file")
    export SOURCE_REGION=$(jq -r '.SOURCE_REGION' "$config_file")
    export SOURCE_BUCKET=$(jq -r '.SOURCE_BUCKET' "$config_file")
    export TARGET_ACCESS_KEY=$(jq -r '.TARGET_ACCESS_KEY' "$config_file")
    export TARGET_SECRET_KEY=$(jq -r '.TARGET_SECRET_KEY' "$config_file")
    export TARGET_REGION=$(jq -r '.TARGET_REGION' "$config_file")
    export TARGET_BUCKET=$(jq -r '.TARGET_BUCKET' "$config_file")
    # Logging
    export SOURCE_OBJECT_LOG=$(jq -r '.SOURCE_OBJECT_LOG' "$config_file")
    export TARGET_OBJECT_LOG=$(jq -r '.TARGET_OBJECT_LOG' "$config_file")
    export OPERATIONS_LOG=$(jq -r '.OPERATIONS_LOG' "$config_file")
    export SPEED_LOG=$(jq -r '.SPEED_LOG' "$config_file")
    #export DIFF_LOG=$(jq -r '.DIFF_LOG' "$config_file")
    # Staging
    export SOURCE_OBJECTS=$(jq -r '.SOURCE_OBJECTS' "$config_file")
    # Dry Run
    export DRY_RUN=$(jq -r '.DRY_RUN' "$config_file")

    # Validate required fields
    if [ -z "$SOURCE_ACCESS_KEY" ] || [ -z "$SOURCE_SECRET_KEY" ] || [ -z "$SOURCE_REGION" ] || [ -z "$SOURCE_BUCKET" ] || \
       [ -z "$TARGET_ACCESS_KEY" ] || [ -z "$TARGET_SECRET_KEY" ] || [ -z "$TARGET_REGION" ] || [ -z "$TARGET_BUCKET" ] || \
       [ -z "$SOURCE_OBJECT_LOG" ] || [ -z "$TARGET_OBJECT_LOG" ] || [ -z "$OPERATIONS_LOG" ] || [ -z "$SOURCE_OBJECTS" ] || \
       [ -z "$DRY_RUN" ] || [ -z "$SPEED_LOG" ]; then
      echo "$(date +"[%Y-%m-%dT%H:%M:%S%z]")" "[UNTRACKED]" "One or more required fields are missing in the configuration file. Exiting..."
      exit 1
    fi

    # Validate access keys
    if [[ ! $SOURCE_ACCESS_KEY =~ ^[A-Z0-9]+$ ]] || [[ ! $TARGET_ACCESS_KEY =~ ^[A-Z0-9]+$ ]]; then
      echo "$(date +"[%Y-%m-%dT%H:%M:%S%z]")" "[UNTRACKED]" "Invalid access key format in the configuration file. Exiting..."
      exit 1
    fi

  else
    echo "$(date +"[%Y-%m-%dT%H:%M:%S%z]")" "[UNTRACKED]" "Configuration file 'config.json' not found. Exiting..."
    exit 1
  fi
}
read_config

# Function to log actions with timestamps and log levels
log_action() {
  local timestamp=$(date +"[%Y-%m-%dT%H:%M:%S%z]")
  local log_level=$1
  local message=$2
  echo "$timestamp $log_level $message" | tee -a "$OPERATIONS_LOG"
}

setup_env() {
  mkdir -p ./source_objects/
  mkdir -p ./logs/
  rm -rf ./source_objects/*
  rm -rf ./logs/*
  log_action "[INFO]" "Beginning migration" 
  log_action "[INFO]" "Setting up environment" # This has to be below the actual setup because of the purge
}
setup_env

# Function to install dependencies (jq and AWS CLI)
install_dependencies() {
  echo "dep install"
  ## s5cmd
  ## jq
  # aws cli
}
# install_dependencies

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
  log_action "[INFO]" "Setting source credentials"
  aws configure set region "$SOURCE_REGION"
  aws configure set aws_access_key_id "$SOURCE_ACCESS_KEY"
  aws configure set aws_secret_access_key "$SOURCE_SECRET_KEY"
  aws configure set output json
}

# Function to set target AWS variables
set_target() {
  log_action "[INFO]" "Setting target credentials"
  aws configure set region "$TARGET_REGION"
  aws configure set aws_access_key_id "$TARGET_ACCESS_KEY"
  aws configure set aws_secret_access_key "$TARGET_SECRET_KEY"
  aws configure set output json
}

# Function to clear S3 credentials
clear_s3_credentials() {
  log_action "[INFO]" "Clearing S3 credentials"
  if [[ -f ~/.aws/credentials ]]; then
    rm ~/.aws/credentials
  fi

  if [[ -f ~/.aws/config ]]; then
    rm ~/.aws/config
  fi
}

get_source_object_metadata() {
  set_source
  # Fetch the list of objects in the bucket along with their metadata
  log_action "[INFO]" "Fetching source object metadata from bucket: $SOURCE_BUCKET"
  SOURCE_OBJECTS_LIST=$(aws s3api list-objects --bucket "$SOURCE_BUCKET" --output json)
  echo "$SOURCE_OBJECTS_LIST" > "$SOURCE_OBJECT_LOG"
  log_action "[INFO]" "Source object metadata saved to: $SOURCE_OBJECT_LOG"
  clear_s3_credentials
}
get_source_object_metadata

count_objects() {
  local objects="$1"
  local num_objects=$(echo "$objects" | jq -r '.Contents | length')
  echo "$num_objects"
}

download_objects() {
  set_source
  log_action "[INFO]" "Fetching objects from source bucket: $SOURCE_BUCKET"
  SOURCE_OBJECTS_SIZE=$(count_objects "$SOURCE_OBJECTS_LIST")
  if [ "$SOURCE_OBJECTS_SIZE" -eq 0 ]; then
    log_action "[INFO]" "No objects found in the bucket. Skipping download."
    return
  fi

  if [[ "$DRY_RUN" == "true" ]]; then
    log_action "[INFO]" "Performing dry-run: Generating object metadata without downloading"
    s5cmd ls "s3://$SOURCE_BUCKET/*" > "$SOURCE_OBJECT_LOG"
    log_action "[INFO]" "Object metadata saved to: $SOURCE_OBJECT_LOG"
  else
    log_action "[INFO]" "Downloading objects from source bucket: $SOURCE_BUCKET"
    # Download all objects from the source bucket using s5cmd
    start_time=$(date +%s.%N)
    s5cmd cp "s3://$SOURCE_BUCKET/*" "$SOURCE_OBJECTS/"
    end_time=$(date +%s.%N)
    log_action "[INFO]" "Objects downloaded successfully to: $SOURCE_OBJECTS"

    # Calculate download speed
    duration=$(echo "$end_time - $start_time" | bc)
    speed=$(echo "scale=2; $SOURCE_OBJECTS_SIZE / $duration" | bc)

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
    log_action "[INFO]" "Object count: $SOURCE_OBJECTS_SIZE"
    echo '{"Object_Count": "'"$SOURCE_OBJECTS_SIZE"'", "download_speed": "'"$speed $unit"'"}' >> "$SPEED_LOG"
    log_action "[INFO]" "File download completed. Speed: $speed $unit"
  fi
  clear_s3_credentials
}
download_objects

upload_objects() {
  set_target
  log_action "[INFO]" "Fetching objects from $SOURCE_OBJECTS bucket: $TARGET_BUCKET"
  TARGET_OBJECTS_SIZE=$(count_objects "$SOURCE_OBJECTS_LIST")
  if [[ "$DRY_RUN" == "true" ]]; then
    log_action "[INFO]" "Performing dry-run: Generating object metadata without uploading"
    s5cmd ls "$SOURCE_OBJECTS/*" > "$TARGET_OBJECT_LOG"
    log_action "[INFO]" "Object metadata saved to: $TARGET_OBJECT_LOG"
  else
    log_action "[INFO]" "Uploading objects from $SOURCE_OBJECTS bucket: $TARGET_BUCKET"
    # Upload all objects from the source bucket using s5cmd
    start_time=$(date +%s.%N)
    s5cmd cp "$SOURCE_OBJECTS/*" "s3://$TARGET_BUCKET/"
    end_time=$(date +%s.%N)
    log_action "[INFO]" "Objects uploaded successfully to: $TARGET_BUCKET"
    # Calculate download speed
    duration=$(echo "$end_time - $start_time" | bc)
    speed=$(echo "scale=2; $TARGET_OBJECTS_SIZE / $duration" | bc)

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
    log_action "[INFO]" "Object count: $TARGET_OBJECTS_SIZE"
    echo '{"Object_Count": "'"$TARGET_OBJECTS_SIZE"'", "upload_speed": "'"$speed $unit"'"}' >> "$SPEED_LOG"
    log_action "[INFO]" "File Upload completed. Speed: $speed $unit"
  fi
  clear_s3_credentials
}
upload_objects

get_target_object_metadata() {
  set_target
  # Fetch the list of objects in the bucket along with their metadata
  log_action "[INFO]" "Fetching target object metadata from bucket: $TARGET_BUCKET"
  TARGET_OBJECTS_LIST=$(aws s3api list-objects --bucket "$TARGET_BUCKET" --output json)
  echo "$TARGET_OBJECTS_LIST" > "$TARGET_OBJECT_LOG"
  log_action "[INFO]" "Target object metadata saved to: $TARGET_OBJECT_LOG"
  clear_s3_credentials
}
get_target_object_metadata

# Function to compare source_objects_size and target_objects_size
# Function to compare source_objects_size and target_objects_size
compare_object_sizes() {
  if [ "$SOURCE_OBJECTS_SIZE" -eq "$TARGET_OBJECTS_SIZE" ]; then
    log_action "[INFO]" "Source objects count: $SOURCE_OBJECTS_SIZE"
    log_action "[INFO]" "Target objects count: $TARGET_OBJECTS_SIZE"
    log_action "[INFO]" "Migration completed successfully"
  else
    log_action "[INFO]" "Source objects count: $SOURCE_OBJECTS_SIZE"
    log_action "[INFO]" "Target objects count: $TARGET_OBJECTS_SIZE"
    log_action "[ERROR]" "Migration did not complete successfully"
  fi
}
compare_object_sizes

exit 0
