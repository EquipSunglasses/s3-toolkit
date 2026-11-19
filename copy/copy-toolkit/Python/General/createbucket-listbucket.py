#!/bin/env python

import boto3
import botocore

s3 = boto3.resource('s3')
client = boto3.client('s3')

response = client.create_bucket(
    Bucket='kalantal000',
)

print(response)

s3 = boto3.resource('s3')
bucket = s3.Bucket('kalantal000')
for obj in bucket.objects.all():
    print(obj.key)
