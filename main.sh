#!/bin/bash

# Define variables
LOG_FILE="logs/$(date +"%Y%m%d_%H%M%S").log"
CONFIG_FILE="config.json"
LOG_DIR="logs"
LOCAL_DOWNLOAD_DIR="downloaded_data"
METADATA_FILE="$LOCAL_DOWNLOAD_DIR/all_metadata.json"
SOURCE_OBJECTS_LOG="$LOCAL_DOWNLOAD_DIR/source_metadata.json"
SOURCE_OBJECTS_JSON="$LOCAL_DOWNLOAD_DIR/source_metadata.json"
RUN_DIR="./"  # Replace this with the actual path

# Function to log messages to a single file
function log() {
  local message="$1"
  echo "$(date +"%Y-%m-%d %H:%M:%S") - $message" >> "$LOG_FILE"
}

# Function to initialize the metadata JSON file
function initialize_metadata_file() {
  echo "[]" > "$METADATA_FILE"
  log "Initialized metadata file: $METADATA_FILE"
}

# Function to write object metadata to a JSON file
function write_metadata() {
  local object_key="$1"
  
  # Use aws s3api head-object to retrieve metadata
  metadata=$(aws s3api head-object --bucket "$SOURCE_BUCKET" --key "$object_key" --endpoint-url="$SOURCE_ENDPOINT" \
    --region="$SOURCE_REGION")

  # Append metadata to the JSON file
  echo "$metadata" | jq --arg object_key "$object_key" '. += [{($object_key): []}]' "$METADATA_FILE" > "$METADATA_FILE.tmp"
  mv "$METADATA_FILE.tmp" "$METADATA_FILE"

  log "Metadata written for object: $object_key"
}

# Check if jq is installed
jq --version >/dev/null 2>&1 || { log "Error: jq is not installed. Please install jq and try again."; exit 1; }

# Check if awscli is installed
aws --version >/dev/null 2>&1 || { log "Error: awscli is not installed. Please install awscli and try again."; exit 1; }

# Check if the config file exists
[ -f "$CONFIG_FILE" ] || { log "Error: Configuration file '$CONFIG_FILE' not found."; exit 1; }

function export_source_metadata() {
  log "Exporting source metadata started."

  aws s3api list-objects --bucket "$SOURCE_BUCKET" --query "Contents[*].[Key, ETag, Size]" --profile SOURCE --output text \
    | awk -F'\t' '{ if ($3 != "0") for (i=1; i<=NF; i++) printf("%s\"%s\"%s", (i==1 ? "" : "\t"), $i, (i==NF ? "\n" : "")) }' > "$SOURCE_OBJECTS_LOG"

  # Remove extra quotations on ETag added by AWS
  sed -i 's/"//3; s/"//5' "$SOURCE_OBJECTS_LOG"

  echo "[" > "$SOURCE_OBJECTS_JSON" # Open the JSON

  aws s3 ls "s3://$SOURCE_BUCKET" --profile SOURCE --recursive \
    | awk '$3 != 0 {print substr($0, index($0,$4))}' \
    | while read -r keyname; do
        echo "  {" > "$RUN_DIR/tmp.json"
        echo "    \"key\": \"$keyname\"," >> "$RUN_DIR/tmp.json"
        echo "    \"headers\": {" >> "$RUN_DIR/tmp.json"

        headers_output=$(aws s3api head-object --bucket "$SOURCE_BUCKET" --key "$keyname" --profile SOURCE --debug 2>&1)
        headers=$(echo "$headers_output" \
          | grep -w "DEBUG - Response headers:" \
          | sed -n "s/.*DEBUG - Response headers: {'\(.*\)'}\$/\1/p" \
          | sed "s/', '/\n/g" \
          | awk -F"': '" '{ print "      \"" $1 "\": \"" $2 "\"," }')

        echo "$headers" | sed '$ s/,$//' >> "$RUN_DIR/tmp.json" # Remove trailing comma from the last line
        echo "    }" >> "$RUN_DIR/tmp.json"
        echo "  }," >> "$RUN_DIR/tmp.json"

        cat "$RUN_DIR/tmp.json" >> "$SOURCE_OBJECTS_JSON"
        rm "$RUN_DIR/tmp.json"
      done

  sed -i '$ s/,$//' "$SOURCE_OBJECTS_JSON" # Remove trailing comma from the last line
  sed -i '/"x-amz-request-id"\|"x-amz-id-2"\|"x-amz-version-id"/d' "$SOURCE_OBJECTS_JSON" # Remove the junk headers
  echo "]" >> "$SOURCE_OBJECTS_JSON" # Close the JSON

  # Fix ETag quotes
  sed -i 's/"ETag": ""\([a-zA-Z0-9-]*\)""/"ETag": "\1"/g' "$SOURCE_OBJECTS_JSON"

  # Fix x-amz-expiration quotes
  sed -i '/"x-amz-expiration":/ s/"//g' "$SOURCE_OBJECTS_JSON"
  sed -i 's/x-amz-expiration/"x-amz-expiration"/' "$SOURCE_OBJECTS_JSON"
  sed -i 's/\("x-amz-expiration":.*\),/\1",/' "$SOURCE_OBJECTS_JSON"
  sed -i 's/"x-amz-expiration": /"x-amz-expiration": "/g' "$SOURCE_OBJECTS_JSON"

  log "Exporting source metadata completed."
}

# Function to download objects from source to local directory
function download_objects() {
  log "Downloading objects started."

  # Initialize metadata file
  initialize_metadata_file

  # Iterate through each JSON object in the array
  jq -c '.[]' "$CONFIG_FILE" | while read -r config; do
    SOURCE_ENDPOINT=$(echo "$config" | jq -r '.SOURCE_ENDPOINT')
    SOURCE_BUCKET=$(echo "$config" | jq -r '.SOURCE_BUCKET')
    SOURCE_ACCESS_KEY=$(echo "$config" | jq -r '.SOURCE_ACCESS_KEY')
    SOURCE_SECRET_KEY=$(echo "$config" | jq -r '.SOURCE_SECRET_KEY')
    SOURCE_REGION=$(echo "$config" | jq -r '.SOURCE_REGION')

    export_source_metadata

    log "Syncing from source environment: $SOURCE_ENDPOINT/$SOURCE_BUCKET"

    # Iterate through each object in the source bucket
    aws s3 ls "s3://$SOURCE_BUCKET" --endpoint-url="$SOURCE_ENDPOINT" \
      --recursive | while read -r object; do
        object_key=$(echo "$object" | awk '{$1=$2=$3=""; print $0}' | sed 's/^[ \t]*//;s/[ \t]*$//')

        # Set temporary environment variables for source
        export AWS_DEFAULT_REGION="your-source-region"  # Replace with your actual source region
        export AWS_ACCESS_KEY_ID="$SOURCE_ACCESS_KEY"
        export AWS_SECRET_ACCESS_KEY="$SOURCE_SECRET_KEY"

        log "Writing metadata for object: $object_key"

        # Write metadata to the JSON file
        write_metadata "$object_key"

        log "Downloading object: $object_key"

        # Download the object
        aws s3 cp "s3://$SOURCE_BUCKET/$object_key" "$LOCAL_DOWNLOAD_DIR/$object_key" \
          --endpoint-url="$SOURCE_ENDPOINT" \
          --no-progress

        # Check if the download was successful
        if [ $? -eq 0 ]; then
            log "Download successful for object: $object_key"
        else
            log "Download failed for object: $object_key"
            continue  # Skip to the next object if download fails
        fi

        # Set temporary environment variables for target
        TARGET_ENDPOINT=$(echo "$config" | jq -r '.TARGET_ENDPOINT')
        TARGET_BUCKET=$(echo "$config" | jq -r '.TARGET_BUCKET')
        TARGET_ACCESS_KEY=$(echo "$config" | jq -r '.TARGET_ACCESS_KEY')
        TARGET_SECRET_KEY=$(echo "$config" | jq -r '.TARGET_SECRET_KEY')
        TARGET_REGION=$(echo "$config" | jq -r '.TARGET_REGION')

        export AWS_DEFAULT_REGION="your-target-region"  # Replace with your actual target region
        export AWS_ACCESS_KEY_ID="$TARGET_ACCESS_KEY"
        export AWS_SECRET_ACCESS_KEY="$TARGET_SECRET_KEY"

        log "Uploading object: $object_key"

        # Upload the object to the target
        aws s3 cp "$LOCAL_DOWNLOAD_DIR/$object_key" "s3://$TARGET_BUCKET/$object_key" \
          --endpoint-url="$TARGET_ENDPOINT" \
          --no-progress

        # Check if the upload was successful
        if [ $? -eq 0 ]; then
            log "Upload successful for object: $object_key"

            # Remove the object from the download folder
            rm -f "$LOCAL_DOWNLOAD_DIR/$object_key"
            log "Removed object from the download folder: $object_key"
        else
            log "Upload failed for object: $object_key"
        fi
    done
  done

  log "Downloading objects completed."
}

# Main script
download_objects
