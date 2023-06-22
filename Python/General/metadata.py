#!/usr/bin/env python3

import boto3
import json

# Create an S3 client
s3 = boto3.client('s3')

# Specify the bucket name
bucket_name = 'justin-retention-transfer-1'

# Function to add a new metadata field for retention date and time
def add_retention_datetime(metadata_dict, retention_datetime):
    metadata_dict['RetentionDateTime'] = retention_datetime

# Retrieve the list of objects in the bucket
response = s3.list_objects_v2(Bucket=bucket_name)

# Create a list to store the object headers
object_headers = []

# Iterate over each object in the bucket
for obj in response['Contents']:
    # Extract the object key
    object_key = obj['Key']

    # Initiate the download request
    response = s3.get_object(Bucket=bucket_name, Key=object_key)

    # Extract the response headers
    headers = response['ResponseMetadata']['HTTPHeaders']

    # Include additional metadata fields specific to IBM COS
    additional_metadata = {
        'ibm-cos-crc32c': headers.get('ibm-cos-crc32c', ''),
        'ibm-cos-object-acl': headers.get('ibm-cos-object-acl', ''),
        'ibm-cos-encryption-algorithm': headers.get('ibm-cos-encryption-algorithm', ''),
        'ibm-cos-object-location': headers.get('ibm-cos-object-location', '')
    }

    # Merge the additional metadata with the existing headers
    headers.update(additional_metadata)

    # Assume the retention date and time variable
    retention_datetime = '2023-12-31T23:59:59Z'

    # Add a new metadata field for retention date and time
    add_retention_datetime(headers, retention_datetime)

    # Create a dictionary to store the object header
    object_header = {'ObjectKey': object_key, 'Metadata': headers}

    # Add the object header to the list
    object_headers.append(object_header)

# Write the object headers to the JSON file
with open('objects.json', 'w') as file:
    json.dump(object_headers, file, indent=4)

print("Object headers have been written to objects.json file.")
