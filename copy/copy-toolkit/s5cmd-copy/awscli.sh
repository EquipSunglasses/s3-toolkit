#!/bin/bash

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

# Step 1: Download the object using the AWS CLI
aws s3 cp "s3://${BUCKET_NAME}/${KEY}" ./

# Step 2: Get the object metadata using the AWS CLI
aws s3api head-object --bucket "${BUCKET_NAME}" --key "${KEY}"

# Step 3: Delete the object using the AWS CLI
aws s3api delete-object --bucket "${BUCKET_NAME}" --key "${KEY}"

# Step 4: Upload the object using the AWS CLI
aws s3 cp "./${KEY}" "s3://${BUCKET_NAME}/"

# Step 5: Get the object metadata after uploading using the AWS CLI
aws s3api head-object --bucket "${BUCKET_NAME}" --key "${KEY}"


This adds metadata using stat
#!/bin/sh
file=config.json
meta=$(stat --printf='{"x-change-time":"%z","x-access-time":"%x","x-modify-time":"%y"}' $file)
aws s3 cp "$file" s3://justin-retention-transfer-1/ --metadata "$meta"
aws s3api head-object --bucket "${BUCKET_NAME}" --key "${file}"


This adds self selected data
file=config.json
aws s3 cp "$file" s3://justin-retention-transfer-1/ --metadata "[here]"
aws s3api head-object --bucket "${BUCKET_NAME}" --key "${file}"



----------
file=config.json
metadata=$(cat object.json)
aws s3 cp "$file" s3://justin-retention-transfer-1/ --metadata "$metadata"
aws s3api head-object --bucket "justin-retention-transfer-1" --key "$file"