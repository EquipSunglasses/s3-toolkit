#!/bin/bash

# Function to log messages to terminal and file
function log() {
  local message="$1"
  local log_file="$LOG_DIR/$(date +"%Y%m%d_%H%M%S").log"
  
  # Create log directory if it doesn't exist
  [ -d "$LOG_DIR" ] || mkdir -p "$LOG_DIR"
  
  # Log to terminal
  echo "$message"
  
  # Log to file
  echo "$(date +"%Y-%m-%d %H:%M:%S") - $message" >> "$log_file"
}

# Check if jq is installed
jq --version >/dev/null 2>&1 || { log "Error: jq is not installed. Please install jq and try again."; exit 1; }

# Check if awscli is installed
aws --version >/dev/null 2>&1 || { log "Error: awscli is not installed. Please install awscli and try again."; exit 1; }

CONFIG_FILE="config.json"
LOG_DIR="logs/$(date +"%Y%m%d")"
LOCAL_DOWNLOAD_DIR="downloaded_data"

# Check if the config file exists
[ -f "$CONFIG_FILE" ] || { log "Error: Configuration file '$CONFIG_FILE' not found."; exit 1; }

# Function to download objects from source to local directory
function download_objects() {
  log "Downloading objects started."

  # Iterate through each JSON object in the array
  jq -c '.[]' "$CONFIG_FILE" | while read -r config; do
    SOURCE_ENDPOINT=$(echo "$config" | jq -r '.SOURCE_ENDPOINT')
    SOURCE_BUCKET=$(echo "$config" | jq -r '.SOURCE_BUCKET')
    SOURCE_ACCESS_KEY=$(echo "$config" | jq -r '.SOURCE_ACCESS_KEY')
    SOURCE_SECRET_KEY=$(echo "$config" | jq -r '.SOURCE_SECRET_KEY')
    
    aws s3 sync "s3://$SOURCE_BUCKET" "$LOCAL_DOWNLOAD_DIR" \
      --endpoint-url="$SOURCE_ENDPOINT" \
      --s3-aws-access-key-id="$SOURCE_ACCESS_KEY" \
      --s3-aws-secret-key="$SOURCE_SECRET_KEY" \
      --no-progress
  done

  log "Downloading objects completed."
}

# Function to upload objects from local directory to the target
function upload_objects() {
  log "Uploading objects started."

  # Iterate through each JSON object in the array
  jq -c '.[]' "$CONFIG_FILE" | while read -r config; do
    TARGET_ENDPOINT=$(echo "$config" | jq -r '.TARGET_ENDPOINT')
    TARGET_BUCKET=$(echo "$config" | jq -r '.TARGET_BUCKET')
    TARGET_ACCESS_KEY=$(echo "$config" | jq -r '.TARGET_ACCESS_KEY')
    TARGET_SECRET_KEY=$(echo "$config" | jq -r '.TARGET_SECRET_KEY')

    aws s3 sync "$LOCAL_DOWNLOAD_DIR" "s3://$TARGET_BUCKET" \
      --endpoint-url="$TARGET_ENDPOINT" \
      --s3-aws-access-key-id="$TARGET_ACCESS_KEY" \
      --s3-aws-secret-key="$TARGET_SECRET_KEY" \
      --no-progress
  done

  log "Uploading objects completed."
}

# Main script
download_objects
upload_objects
