#!/usr/bin/env python3
import boto3

HOSTS = {
    'from': {
        'ip': 's3.amazonaws.com',
        'port': 443,
        'useSSL': True,
        'access_key': '',
        'access_secret': '',
        'region': 'us-east-1'
    },
    'to': {
        'ip': 's3.amazonaws.com',
        'port': 443,
        'useSSL': True,
        'access_key': '',
        'access_secret': '',
        'region': 'us-east-1'
    }
}

# Create S3 clients
clients = {
    'from': boto3.client(
        's3',
        endpoint_url=f"https://{HOSTS['from']['ip']}:{HOSTS['from']['port']}",
        aws_access_key_id=HOSTS['from']['access_key'],
        aws_secret_access_key=HOSTS['from']['access_secret'],
        region_name=HOSTS['from']['region'],
        use_ssl=HOSTS['from']['useSSL']
    ),
    'to': boto3.client(
        's3',
        endpoint_url=f"https://{HOSTS['to']['ip']}:{HOSTS['to']['port']}",
        aws_access_key_id=HOSTS['to']['access_key'],
        aws_secret_access_key=HOSTS['to']['access_secret'],
        region_name=HOSTS['to']['region'],
        use_ssl=HOSTS['to']['useSSL']
    )
}

def list_buckets(host=''):
    try:
        response = clients[host].list_buckets()
        return [bucket['Name'] for bucket in response['Buckets']]
    except Exception as e:
        print(f'Error: {e}')
        return []

def list_objects(host='', bucket='', prefix='', recursive=False, start_after=''):
    try:
        objects = []
        paginator = clients[host].get_paginator('list_objects_v2')
        response_iterator = paginator.paginate(
            Bucket=bucket,
            Prefix=prefix,
            Delimiter='' if recursive else '/',
            StartAfter=start_after
        )
        for response in response_iterator:
            if 'Contents' in response:
                objects.extend(response['Contents'])
        return objects
    except Exception as e:
        print(f'Error: {e}')
        return []

def copy_object(source_bucket='', destination_bucket='', object_key=''):
    try:
        copy_source = {
            'Bucket': source_bucket,
            'Key': object_key
        }
        clients['to'].copy_object(
            CopySource=copy_source,
            Bucket=destination_bucket,
            Key=object_key,
            MetadataDirective='COPY'
        )
        print(f'Object copied: [{source_bucket}]:{object_key} => [{destination_bucket}]:{object_key}')
        return True
    except Exception as e:
        print(f'Object not copied: [{source_bucket}]:{object_key} - {e}')
        return False

def migrate_buckets():
    try:
        # Get buckets
        for source_bucket in list_buckets('from'):
            # Create bucket
            try:
                destination_bucket = f"{source_bucket}"  # Modify the destination bucket name if desired
                clients['to'].create_bucket(Bucket=destination_bucket)
                print(f'Source Bucket: [{source_bucket}]')
                print(f'Destination Bucket: [{destination_bucket}]')
            except clients['to'].exceptions.BucketAlreadyOwnedByYou:
                print(f'Bucket exists: [{destination_bucket}]')
            except Exception as e:
                print(f'Error with bucket: [{destination_bucket}] - {e}')

            # List and print objects
            objects = list_objects('from', source_bucket, recursive=True)
            for obj in objects:
                object_key = obj['Key']
                print(f'Source Object: [{source_bucket}]:{object_key}')

            # Copy objects
            for obj in objects:
                object_key = obj['Key']
                copy_object(source_bucket, destination_bucket, object_key)
    except Exception as e:
        print(f'Error: {e}')

if __name__ == '__main__':
    migrate_buckets()
