
import boto3

s3 = boto3.resource('s3')
client = boto3.client('s3')

paginator = client.get_paginator('list_objects')
for result in paginator.paginate(Bucket='kalantal-tools', Delimiter='/'):
    for prefix in result.get('CommonPrefixes'):
        print(prefix.get('Prefix'))