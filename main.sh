#!/bin/bash

# Generate date/time
generate_datetime() {
  DATETIME=$(date +'%Y%m%d_%H%M%S')
}

# Log file
generate_datetime
LOG_FILE="s3_performance_test_${DATETIME}.log"

# Result file
RESULTS_FILE="test_results_${DATETIME}.json"

# Log levels
LOG_LEVEL_DEBUG="[DEBUG]"
LOG_LEVEL_INFO="[INFO]"
LOG_LEVEL_WARNING="[WARNING]"
LOG_LEVEL_ERROR="[ERROR]"

# Log message function
log_message() {
  local log_level=$1
  local message=$2
  local timestamp=$(date +"%Y-%m-%d %H:%M:%S")
  echo "$timestamp $log_level $message" >> "$LOG_FILE"
}

# Read and validate the configuration file
read_config() {
  if [ -f "$CONFIG_FILE" ]; then
    BUCKET=$(jq -r '.bucket' "$CONFIG_FILE")
    OBJECT=$(jq -r '.object' "$CONFIG_FILE")
    THREADS=$(jq -r '.threads' "$CONFIG_FILE")
    ITERATIONS=$(jq -r '.iterations' "$CONFIG_FILE")

    # Check if required fields are present
    if [ -z "$BUCKET" ] || [ -z "$OBJECT" ]; then
      log_message "$LOG_LEVEL_ERROR" "Invalid configuration file. Missing 'bucket' or 'object' field."
      exit 1
    fi
  else
    log_message "$LOG_LEVEL_ERROR" "Configuration file not found: $CONFIG_FILE"
    exit 1
  fi
}

# Function to check and install dependencies for RHEL 7
check_dependencies() {
  # Check if "jq" is installed
  if ! command -v jq >/dev/null 2>&1; then
    log_message "$LOG_LEVEL_WARNING" "jq is not installed. Installing..."
    yum install -y jq
  fi

  # Check if "warp" is installed
  if ! command -v warp >/dev/null 2>&1; then
    log_message "$LOG_LEVEL_WARNING" "warp is not installed. Installing..."
    wget https://github.com/daveadams/warp/releases/download/v0.3.0/warp-linux-amd64 -O /usr/local/bin/warp
    chmod +x /usr/local/bin/warp
  fi
}

# Function to generate local files
generate_local_files() {
  for ((i = 0; i < ITERATIONS; i++)); do
    echo "This is a sample file for iteration $i" >"file_$i.txt"
  done
}

# Function to test S3 object uploads using "warp"
test_upload() {
  for ((i = 0; i < ITERATIONS; i++)); do
    warp -c "$THREADS" s3 put "s3://${BUCKET}/${OBJECT}_$i" "file_$i.txt"
  done
}

# Function to test S3 object downloads using "warp"
test_download() {
  for ((i = 0; i < ITERATIONS; i++)); do
    warp -c "$THREADS" s3 get "s3://${BUCKET}/${OBJECT}_$i" "downloaded_file_$i.txt"
  done
}

# Function to test S3 object deletes using "warp"
test_delete() {
  for ((i = 0; i < ITERATIONS; i++)); do
    warp -c "$THREADS" s3 delete "s3://${BUCKET}/${OBJECT}_$i"
  done
}

# Function to test S3 object listing using "warp"
test_list() {
  warp -c "$THREADS" s3 ls "s3://${BUCKET}/"
}

# Function to cleanup local files
cleanup_files() {
  rm -f file_*.txt
}

# Generate date/time identifier for log file and results file
generate_datetime

# Log message with datetime identifier
log_message "$LOG_LEVEL_INFO" "Started S3 performance testing. Date/Time: $DATETIME"

# Read and validate the configuration file
read_config

# Check and install dependencies
check_dependencies

# Generate local files
generate_local_files

# Run each test and save the output in JSON format using "jq"
log_message "$LOG_LEVEL_INFO" "Testing S3 object uploads..."
upload_result=$(test_upload)
echo "$upload_result" > "$RESULTS_FILE"

log_message "$LOG_LEVEL_INFO" "Testing S3 object downloads..."
download_result=$(test_download)
echo "$download_result" >> "$RESULTS_FILE"

log_message "$LOG_LEVEL_INFO" "Testing S3 object deletes..."
delete_result=$(test_delete)
echo "$delete_result" >> "$RESULTS_FILE"

log_message "$LOG_LEVEL_INFO" "Testing S3 object listing..."
list_result=$(test_list)
echo "$list_result" >> "$RESULTS_FILE"

# Cleanup local files
cleanup_files

# Log message with datetime identifier
log_message "$LOG_LEVEL_INFO" "S3 performance testing completed. Date/Time: $DATETIME"

echo "S3 performance testing completed. Results file: $RESULTS_FILE"
exit 0
