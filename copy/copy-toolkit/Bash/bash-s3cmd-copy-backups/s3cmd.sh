#!/bin/bash

# Function to check if a command is available
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Function to install required packages
install_packages() {
    if ! command_exists jq; then
        echo "jq is not installed. Installing..."
        sudo apt-get update
        sudo apt-get install -y jq
    fi

    if ! command_exists s3cmd; then
        echo "s3cmd is not installed. Installing..."
        sudo apt-get update
        sudo apt-get install -y s3cmd
    fi
}

# Function for logging messages to the log file
log_message() {
    local log_level=$1
    local message=$2
    echo "$(date +"%Y-%m-%d %H:%M:%S") - [$log_level] $message" >> operations.log
}

# Function to check if files exist in the S3 bucket
check_files_exist() {
    # Loop through the list of files
    while IFS= read -r file; do
        # Check if the file exists in the S3 bucket
        s3cmd --access_key="$AWS_ACCESS_KEY" --secret_key="$AWS_SECRET_KEY" info "$BUCKET_NAME/$file" >/dev/null 2>&1

        # Check the exit code
        if [ $? -eq 0 ]; then
            log_message "[INFO]" "File exists: $file"
        else
            log_message "[WARNING]" "File does not exist or access denied: $file"
        fi
    done
}

# Function to download files from S3 bucket
download_files() {
    # Create objects.json to store object metadata
    echo "[" > objects.json

    # Loop through the list of files in the S3 bucket
    while IFS= read -r file; do
        # Download the file using s3cmd
        s3cmd --access_key="$AWS_ACCESS_KEY" --secret_key="$AWS_SECRET_KEY" --ca-certs=./ca.crt get "$BUCKET_NAME/$file" "$DEST_DIR/$file" >> operations.log 2>&1

        # Check if the download was successful
        if [ $? -eq 0 ]; then
            log_message "[INFO]" "Downloaded: $file"
        else
            log_message "[ERROR]" "Failed to download: $file"
        fi

        # Get object metadata using s3cmd and append to objects.json
        metadata=$(s3cmd --access_key="$AWS_ACCESS_KEY" --secret_key="$AWS_SECRET_KEY" info "$BUCKET_NAME/$file" | jq -c .)
        echo "$metadata," >> objects.json
    done

    # Remove the trailing comma and close the objects.json file
    sed -i '$ s/,$//' objects.json
    echo "]" >> objects.json
}

# Main execution
if [ -f "config.json" ]; then
    install_packages
    if [ -f "operations.log" ]; then
        rm operations.log
    fi
    touch operations.log

    # Load AWS credentials and bucket name from config.json
    AWS_ACCESS_KEY=$(jq -r '.access_key' config.json)
    AWS_SECRET_KEY=$(jq -r '.secret_key' config.json)
    BUCKET_NAME=$(jq -r '.bucket_name' config.json)

    # Set the destination directory
    DEST_DIR="/path/to/destination/directory"

    # Check if a CA cert is present
    if [ -f "./ca.crt" ]; then
        log_message "[INFO]" "Using CA cert: ./ca.crt"
    fi

    # Call the check_files_exist function
    check_files_exist

    # Call the download_files function
    download_files
else
    echo "config.json file not found. Please make sure to create the file with the required AWS credentials."
fi
