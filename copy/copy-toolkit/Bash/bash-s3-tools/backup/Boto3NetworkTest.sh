#!/bin/bash

# Define the S3 bucket and object names to test
BUCKET=my-test-bucket
OBJECTS=( object1.txt object2.txt object3.txt )

# Define the number of parallel requests to make
PARALLEL_REQUESTS=( 1 2 4 8 )

# Loop through each object and parallel request count to test
for object in "${OBJECTS[@]}"
do
  for parallel_requests in "${PARALLEL_REQUESTS[@]}"
  do
    echo "Testing object ${object} with ${parallel_requests} parallel requests..."

    # Measure the time it takes to download the object using Boto3
    TIME=$( { time python -c "import boto3; s3 = boto3.client('s3'); s3.download_file('${BUCKET}', '${object}', '/dev/null', ExtraArgs={'RequestPayer': 'requester'}, Config=boto3.s3.transfer.TransferConfig(max_concurrency=${parallel_requests}));" ; } 2>&1 )

    # Extract the real time from the time output and print the result
    REAL_TIME=$(echo ${TIME} | grep real | awk '{print $2}')
    echo "Download time for ${object} with ${parallel_requests} parallel requests: ${REAL_TIME}"
  done
done
done