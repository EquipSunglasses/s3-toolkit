#!/usr/bin/env python3

import os
import boto3
import botocore
import json
import logging
import shutil

# Function to ensure the directory is empty
def ensure_empty_directory(directory):
    if os.path.exists(directory):
        for file_name in os.listdir(directory):
            file_path = os.path.join(directory, file_name)
            if os.path.isfile(file_path):
                os.remove(file_path)
            elif os.path.isdir(file_path):
                shutil.rmtree(file_path)

# Function to set up CA bundle if CA certificate exists in the current directory
def setup_ca_bundle():
    ca_cert_path = './ca_cert.pem'
    if os.path.exists(ca_cert_path):
        os.environ['REQUESTS_CA_BUNDLE'] = ca_cert_path

# Function to add a new metadata field for retention date and time
def add_retention_datetime(metadata_dict, retention_datetime):
    metadata_dict['RetentionDateTime'] = retention_datetime

# Function to change to destination credentials
def change_to_destination_credentials():
    global access_key
    global secret_key
    global custom_endpoint
    global bucket_name
    global region

    access_key = config.get('TARGET_ACCESS_KEY', '')
    secret_key = config.get('TARGET_SECRET_KEY', '')
    custom_endpoint = config.get('TARGET_ENDPOINT', '')
    bucket_name = config.get('TARGET_BUCKET', '')
    region = config.get('TARGET_REGION', '')

# Function to upload the object to the destination bucket
def upload_object(object_key):
    # Specify the source path
    source_path = os.path.join('source_objects', object_key)

    # Upload the object to the destination bucket
    try:
        s3.upload_file(source_path, bucket_name, object_key)
        logger.info(f"Uploaded object: {object_key}")
    except Exception as e:
        logger.error(f"Failed to upload object: {object_key}")
        logger.exception(e)

# Read the config.json file
with open('config.json') as config_file:
    config = json.load(config_file)

# Retrieve the necessary configuration values
ca_bundle = config.get('CA_BUNDLE', '/etc/pki/tls/certs/ca-bundle.crt')
source_access_key = config.get('SOURCE_ACCESS_KEY', '')
source_secret_key = config.get('SOURCE_SECRET_KEY', '')
source_region = config.get('SOURCE_REGION', '')
source_endpoint = config.get('SOURCE_ENDPOINT', '')
source_bucket = config.get('SOURCE_BUCKET', '')

# Ensure the logging directory exists
if not os.path.exists('logging'):
    os.makedirs('logging')

# Set up logging
log_file = os.path.join('logging', 'migration.log')
logging.basicConfig(filename=log_file, level=logging.INFO, format='%(asctime)s [%(levelname)s] %(message)s')
logger = logging.getLogger(__name__)

# Replace the placeholders with your credentials and custom endpoint
access_key = source_access_key
secret_key = source_secret_key
custom_endpoint = source_endpoint
bucket_name = source_bucket
region = source_region

# Create an S3 client with the provided credentials and endpoint, and ensure v4 signatures
s3 = boto3.client(
    's3',
    aws_access_key_id=access_key,
    aws_secret_access_key=secret_key,
    endpoint_url=custom_endpoint,
    region_name=region,
    config=botocore.client.Config(signature_version='s3v4')
)

# Ensure the source_objects directory exists and is empty
source_objects_dir = os.path.join('source_objects')
ensure_empty_directory(source_objects_dir)

# Set up CA bundle if CA certificate exists
setup_ca_bundle()

# Retrieve the list of objects in the bucket
try:
    response = s3.list_objects_v2(Bucket=bucket_name)
    logger.info(f"Retrieved object list from bucket: {bucket_name}")
except Exception as e:
    logger.error(f"Failed to retrieve object list from bucket: {bucket_name}")
    logger.exception(e)

# Create a list to store the object headers
object_headers = []

# Iterate over each object in the bucket
for obj in response['Contents']:
    # Extract the object key
    object_key = obj['Key']

    # Initiate the download request
    try:
        response = s3.get_object(Bucket=bucket_name, Key=object_key)
        logger.info(f"Retrieved metadata for object: {object_key}")
    except Exception as e:
        logger.error(f"Failed to retrieve metadata for object: {object_key}")
        logger.exception(e)
        continue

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

    # Upload the object to the destination bucket
    upload_object(object_key)

# Write the object headers to the source_objects.json file
output_file = os.path.join('logging', 'source_objects.json')
with open(output_file, 'w') as f:
    json.dump(object_headers, f, indent=4)

logger.info(f"Object headers have been written to {output_file}")

# Change to destination credentials
change_to_destination_credentials()

# Iterate over each object in the source_objects directory
for root, dirs, files in os.walk('source_objects'):
    for file_name in files:
        object_key = os.path.relpath(os.path.join(root, file_name), 'source_objects')
        upload_object(object_key)

logger.info("Object transfer completed")
