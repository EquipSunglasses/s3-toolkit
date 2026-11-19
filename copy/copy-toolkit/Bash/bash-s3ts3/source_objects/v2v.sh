#!/bin/bash
# Vault to Vault Migration

# Absolute path to the configuration file
CONFIG_FILE="./config.json"

# Load configuration from JSON file
if [[ -f "$CONFIG_FILE" ]]; then
  # Read the JSON file contents
  config=$(cat "$CONFIG_FILE")

  # Extract the AWS CLI configuration values from the JSON using jq
  aws_access_key_id=$(echo "$config" | jq -r '.AWS_ACCESS_KEY_ID')
  aws_secret_access_key=$(echo "$config" | jq -r '.AWS_SECRET_ACCESS_KEY')
  source_bucket=$(echo "$config" | jq -r '.SOURCE_BUCKET')
  target_bucket=$(echo "$config" | jq -r '.TARGET_BUCKET')
  source_s3_endpoint=$(echo "$config" | jq -r '.SOURCE_S3_ENDPOINT')
  target_s3_endpoint=$(echo "$config" | jq -r '.TARGET_S3_ENDPOINT')
  dry_run=$(echo "$config" | jq -r '.DRY_RUN')
else
  echo "Configuration file not found: $CONFIG_FILE"
  exit 1
fi

# Function to create the necessary log files
create_log_files() {
  echo "[info] Creating log files..."
  # Create the log directory if it doesn't exist
  log_dir="logs/"
  mkdir -p "$log_dir"

  # Create the log files if they don't exist
  chain_of_custody_log="chain_of_custody.log"

  touch "$log_dir/$chain_of_custody_log"
}
create_log_files

# Function to log actions to the chain of custody log file in JSON format
log_action() {
  local timestamp=$(date "+%Y-%m-%dT%H:%M:%S%z")
  local action="$1"
  local log_entry="{\"timestamp\":\"$timestamp\", \"action\":\"$action\"}"
  echo "$log_entry" >> "$log_dir/$chain_of_custody_log"
}

# Configure AWS CLI with the provided values
configure_keys() {
  echo "[info] Configuring keys..."
  aws configure set aws_access_key_id "$aws_access_key_id"
  aws configure set aws_secret_access_key "$aws_secret_access_key"
  log_action "[info] Configuring keys"
}
configure_keys

# Function to verify and install dependencies
verify_dependencies() {
  local dependencies=("jq" "awscli")
  local package_manager
  local install_command
  local error_message

  if [[ "$OSTYPE" == "darwin"* ]]; then
    package_manager="brew"
    install_command="install"
    error_message="Failed to install \$dependency. Make sure the package is available via Homebrew."
  elif [[ "$OSTYPE" == "linux-gnu" ]]; then
    package_manager="yum"
    install_command="install -y"
    error_message="Failed to install \$dependency. Make sure the package is available in the system's repositories."
  else
    exit_with_error "Unsupported operating system: $OSTYPE"
  fi

  for dependency in "${dependencies[@]}"; do
    if ! "$package_manager" list "$dependency" >/dev/null 2>&1; then
      echo "Installing $dependency..."
      if ! "$package_manager" "$install_command" "$dependency"; then
        exit_with_error "$error_message"
      fi
    else
      echo "$dependency is already installed. Skipping installation."
    fi
  done

  echo "[info] Verifying Dependencies..."
  log_action "[info] Verifying Dependencies"
}
verify_dependencies

# Function to verify log directory permissions
verify_log_directory_permissions() {
  echo "[info] Verifying Directory Permissions..."
  log_action "[info] Verifying Directory Permissions"
  if [[ ! -w "$log_dir" ]]; then
    exit_with_error "Insufficient permissions to write to log directory: $log_dir"
  fi
}
verify_log_directory_permissions

# Function to exit the script with an error message
exit_with_error() {
  local error_message="$1"
  log_action "Error: $error_message"
  echo "{\"error\":\"$error_message\"}"
  exit 1
}

# Check if the source and target buckets exist
check_bucket_exists() {
  local bucket_name="$1"
  local endpoint="$2"

  if ! aws s3api head-bucket --bucket "$bucket_name" --endpoint-url "$endpoint" >/dev/null 2>&1; then
    exit_with_error "Bucket $bucket_name does not exist."
  fi
}

# Log the start of the migration
echo "[info] Migration started"
log_action "[info] Migration started"

# Check if the source bucket exists
check_bucket_exists "$source_bucket" "$source_s3_endpoint"

# Check if the target bucket exists
check_bucket_exists "$target_bucket" "$target_s3_endpoint"

# Function to export object metadata tags for name, creation date, and retention expiration time
source_export_object_metadata() {
  echo "[info] Exporting object metadata from the source bucket..."
  log_action "[info] Exporting object metadata from the source bucket"

  aws s3api list-objects --bucket "$source_bucket" --endpoint-url "$source_s3_endpoint" --output json |
    jq -r '.Contents[] | [.Key, .Metadata.name, .LastModified, .Metadata.retention_expiration_time] | @csv' > "$log_dir/object_metadata_export_source.log"

  echo "[info] Object metadata export from the source bucket completed."
  log_action "[info] Object metadata export from the source bucket completed"
}

# Function to perform the bucket-to-bucket copy
perform_bucket_to_bucket_copy() {
  echo "[info] Performing bucket-to-bucket copy..."
  log_action "[info] Performing bucket-to-bucket copy"

  if [[ "$dry_run" == true ]]; then
    echo "[info] Performing dry run. Gathering object metadata..."
    log_action "[info] Performing dry run"
    source_export_object_metadata
    echo "[info] Dry run completed."
    log_action "[info] Dry run completed"
  else
    # Copy objects using AWS CLI
    aws s3 sync "s3://${source_bucket}" "s3://${target_bucket}" --endpoint-url "$target_s3_endpoint"
    echo "[info] Bucket-to-bucket copy completed."
  fi

  log_action "[info] Bucket-to-bucket copy completed"
}

# Function to export object metadata tags for name, creation date, and retention expiration time in the destination bucket
destination_export_object_metadata() {
  echo "[info] Exporting object metadata from the destination bucket..."
  log_action "[info] Exporting object metadata from the destination bucket"

  aws s3api list-objects --bucket "$target_bucket" --endpoint-url "$target_s3_endpoint" --output json |
    jq -r '.Contents[] | [.Key, .Metadata.name, .LastModified, .Metadata.retention_expiration_time] | @csv' > "$log_dir/object_metadata_export_destination.log"

  echo "[info] Object metadata export from the destination bucket completed."
  log_action "[info] Object metadata export from the destination bucket completed"
}

# Perform the bucket-to-bucket copy
perform_bucket_to_bucket_copy

# Export object metadata from the source bucket
source_export_object_metadata

# Export object metadata from the destination bucket
destination_export_object_metadata

# Function to perform testing and validation
perform_testing_and_validation() {
  echo "[info] Performing testing and validation..."
  log_action "[info] Performing testing and validation"

  # Compare object metadata in source and destination
  diff "$log_dir/object_metadata_export_source.log" "$log_dir/object_metadata_export_destination.log" > "$log_dir/object_metadata_diff.log"

  if [[ -s "$log_dir/object_metadata_diff.log" ]]; then
    echo "[warning] Differences in object metadata detected. Refer to $log_dir/object_metadata_diff.log for details."
    log_action "[warning] Differences in object metadata detected"
  else
    echo "[info] Object metadata validation successful. No differences detected."
    log_action "[info] Object metadata validation successful"
  fi

  echo "[info] Testing and validation completed."
  log_action "[info] Testing and validation completed"
}

# Perform testing and validation
perform_testing_and_validation

# Log the end of the migration
echo "[info] Migration completed"
log_action "[info] Migration completed"

exit 0
