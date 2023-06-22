#!/bin/bash

file=config.json

get_metadata_value() {
    local json_file=$1
    local metadata_key=$2
    local metadata_value

    metadata_value=$(python -c "import json; data = json.load(open('$json_file')); print(data.get('$metadata_key', ''))")
    echo "$metadata_value"
}

metadata_file="objects.json"
sha256=$(get_metadata_value "$metadata_file" "sha256")
last_modified=$(get_metadata_value "$metadata_file" "s3b-last-modified")

aws s3 cp "$file" s3://justin-retention-transfer-1/ --metadata "sha256=$sha256" --metadata "s3b-last-modified=$last_modified"
aws s3api head-object --bucket "justin-retention-transfer-1" --key "$file"
