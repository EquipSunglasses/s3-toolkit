#!/bin/bash

# Define the S3 bucket and object name to test
BUCKET=my-test-bucket
OBJECT=my-test-object

# Define the number of threads and iterations for each operation
THREADS=10
ITERATIONS=100

# Function to test S3 object uploads using "warp"
test_upload() {
  warp -c ${THREADS} -t ${ITERATIONS} s3 put s3://${BUCKET}/${OBJECT} /path/to/local/file
}

# Function to test S3 object downloads using "warp"
test_download() {
  warp -c ${THREADS} -t ${ITERATIONS} s3 get s3://${BUCKET}/${OBJECT} /path/to/local/file
}

# Function to test S3 object deletes using "warp"
test_delete() {
  warp -c ${THREADS} -t ${ITERATIONS} s3 delete s3://${BUCKET}/${OBJECT}
}

# Function to test S3 object listing using "warp"
test_list() {
  warp -c ${THREADS} -t ${ITERATIONS} s3 ls s3://${BUCKET}/
}

# Run each test and save the output in JSON format using "jq"
echo "Testing S3 object uploads..."
upload_result=$(test_upload)
echo $upload_result | jq '.' > upload_result.json

echo "Testing S3 object downloads..."
download_result=$(test_download)
echo $download_result | jq '.' > download_result.json

echo "Testing S3 object deletes..."
delete_result=$(test_delete)
echo $delete_result | jq '.' > delete_result.json

echo "Testing S3 object listing..."
list_result=$(test_list)
echo $list_result | jq '.' > list_result.json