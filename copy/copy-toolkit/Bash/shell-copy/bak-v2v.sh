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
  # Create the log directory if it doesn't exist
  log_dir="./logs"
  mkdir -p "$log_dir"

  # Create the log files if they don't exist
  chain_of_custody_log="chain_of_custody.log"
  touch "$log_dir/$chain_of_custody_log"

  echo "[info] Creating log files..."
}
create_log_files

# Function to log actions to the chain of custody log file in JSON format
log_action() {
  local timestamp=$(date "+%Y-%m-%dT%H:%M:%S%z")
  local action="$1"
  local log_entry='{"timestamp":"'"$timestamp"'", "action":"'"$action"'"}'
  echo "$log_entry" >> "$log_dir/$chain_of_custody_log"
}

# Function to check if the source bucket is empty
check_source_bucket() {
  local object_count=$(aws s3api list-objects --bucket "$source_bucket" --query 'length(Contents)')
  if [[ "$object_count" -eq 0 ]]; then
    echo "[info] Source bucket is empty. Exiting script."
    log_action "[info] Source bucket is empty. Exiting script."
    exit 0
  fi
}
check_source_bucket

# Configure AWS CLI with the provided values
configure_keys() {
  aws configure set aws_access_key_id "$aws_access_key_id"
  aws configure set aws_secret_access_key "$aws_secret_access_key"
  echo "[info] Configuring keys..."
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
    if ! command -v "$dependency" >/dev/null 2>&1; then
      echo "Installing $dependency..."
      if ! "$package_manager" "$install_command" "$dependency"; then
        exit_with_error "$error_message"
      fi
    fi
  done
  echo "[info] Verifying Dependencies..."
  log_action "[info] Verifying Dependencies"
}
verify_dependencies

# Function to verify log directory permissions
verify_log_directory_permissions() {
  if [[ ! -w "$log_dir" ]]; then
    exit_with_error "Insufficient permissions to write to log directory: $log_dir"
  fi
  echo "[info] Verifying Log Directory Permissions..."
  log_action "[info] Verifying Log Directory Permissions"
}
verify_log_directory_permissions

# Function to copy objects from the source bucket to the target bucket with retention data
copy_objects_with_retention() {
  # Retrieve objects from the source bucket
  echo "[info] Retrieving objects from the source bucket: $source_bucket..."
  log_action "[info] Retrieving objects from the source bucket: $source_bucket"

  objects=$(aws s3api list-objects --bucket "$source_bucket" --query 'Contents[].[Key,Metadata]' --output text)

  # Copy objects to the target bucket
  echo "[info] Copying objects to the target bucket: $target_bucket..."
  log_action "[info] Copying objects to the target bucket: $target_bucket"

  for object in $objects; do
    key=$(echo "$object" | awk '{print $1}')
    metadata=$(echo "$object" | awk '{$1=""; print substr($0,2)}')

    echo "Copying object: $key..."
    log_action "Copying object: $key"

    if [[ "$dry_run" == "true" ]]; then
      echo "[dry-run] aws s3 cp s3://$source_bucket/$key s3://$target_bucket/$key --metadata \"$metadata\""
    else
      aws s3 cp "s3://$source_bucket/$key" "s3://$target_bucket/$key"
    fi

    # Set retention data for the copied object in the target bucket
    echo "Setting retention data for object: $key..."
    log_action "Setting retention data for object: $key"

    if [[ "$dry_run" == "true" ]]; then
      echo "[dry-run] aws s3api put-object-retention --bucket $target_bucket --key \"$key\" --retention-period-in-years 1 --metadata \"$metadata\""
    else
      echo 'retention put'
      #aws s3api put-object-retention --bucket "$target_bucket" --key "$key" --retention-period-in-years 1 --metadata "$metadata"
    fi
  done

  echo "[info] Object copying completed."
  log_action "[info] Object copying completed"
}

# Exit the script with an error message
exit_with_error() {
  local error_message="$1"
  echo "[error] $error_message"
  log_action "[error] $error_message"
  exit 1
}

# Copy objects from source to target bucket with retention data
copy_objects_with_retention

exit 0
