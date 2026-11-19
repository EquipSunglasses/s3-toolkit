#!/bin/env python

import boto3

ENDPOINT_URL = 'https://s3.amazonaws.com'
ACCESS_KEY = 'AKIA2FHDXJDRGSQXM5XP'
SECRET_KEY = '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'
bucket_name = "kalantal001"
bucket_name2 = "kalantal002"

s3 = boto3.client('s3',
                   endpoint_url=ENDPOINT_URL,
                   aws_access_key_id=ACCESS_KEY,
                   aws_secret_access_key=SECRET_KEY)

s3resource = boto3.resource('s3',
                   endpoint_url=ENDPOINT_URL,
                   aws_access_key_id=ACCESS_KEY,
                   aws_secret_access_key=SECRET_KEY)

#create test buckets
s3.create_bucket(Bucket=bucket_name)
s3.create_bucket(Bucket=bucket_name2)

#list buckets
list_buckets_resp = s3.list_buckets()
for bucket in list_buckets_resp['Buckets']:
    if bucket['Name'] == bucket_name:
        print('(Just created) --> {} - there since {}'.format(
            bucket['Name'], bucket['CreationDate']))

#update file
object_key = 'python_sample_key.txt'
print('Uploading some data to {} with key: {}'.format(
    bucket_name, object_key))
s3.put_object(Bucket=bucket_name, Key=object_key, Body=b'Hello World!')

# Create a test file we want to upload
# with open("upload-test.txt", "w") as outfile:
#    outfile.write("Hello S3!")
# Upload the file. "MyDirectory/test.txt" is the name of the object to create
# bucket_name.upload_file("upload-test.txt", "MyDirectory/test.txt")

##api resource now

# Resource set: now, the bucket object
bucket = s3resource.Bucket(bucket_name)
bucket2 = s3resource.Bucket(bucket_name2)
# Then, the object object
obj = bucket.Object(object_key)
print('Bucket name: {}'.format(bucket.name))
print('Object key: {}'.format(obj.key))
print('Object content length: {}'.format(obj.content_length))
print('Object body: {}'.format(obj.get()['Body'].read()))
print('Object last modified: {}'.format(obj.last_modified))

#copy           
s3.copy_object(Bucket=bucket_name2, 
CopySource='/kalantal001/python_sample_key.txt', 
Key='python_sample_key.txt')

obj = bucket2.Object(object_key)
print('Bucket name: {}'.format(bucket.name))
print('Object key: {}'.format(obj.key))
print('Object content length: {}'.format(obj.content_length))
print('Object body: {}'.format(obj.get()['Body'].read()))
print('Object last modified: {}'.format(obj.last_modified))

#response = s3.copy_object(
#    Bucket=bucket_name2,
#    CopySource='/kalantal001/python_sample_key.txt',
#    Key='python_sample_key.txt',
#)
#print(response)

# Buckets cannot be deleted unless they're empty. Let's keep using the
# Resource API to delete everything. Here, we'll utilize the collection
# 'objects' and its batch action 'delete'. Batch actions return a list
# of responses, because boto3 may have to take multiple actions iteratively to
# complete the action.

print('\nDeleting all objects in bucket {}.'.format(bucket_name))
delete_responses = bucket.objects.delete()
for delete_response in delete_responses:
    for deleted in delete_response['Deleted']:
       print('\t Deleted: {}'.format(deleted['Key']))

print('\nDeleting all objects in bucket {}.'.format(bucket_name2))
delete_responses = bucket2.objects.delete()
for delete_response in delete_responses:
    for deleted in delete_response['Deleted']:
       print('\t Deleted: {}'.format(deleted['Key']))

# Now that the bucket is empty, let's delete the bucket.

print('\nDeleting the buckets.')
bucket.delete()

print('\nDeleting the buckets.')
bucket2.delete()

############################

#write obj
#file_path = "D:\Google Drive\Accounts\Citi\s3"
#key_name = "upload.txt"

#s3.put_object(Body=file_path, Bucket=bucket_name, Key=key_name)

#read obj
#key_name = "upload.txt"
#s3.get_object(Bucket=bucket_name, Key=key_name)

#delete obj
#key_name = "upload.txt"
#s3.delete_object(Bucket=bucket_name, Key=key_name)

#delete bucket
#s3.delete_bucket(Bucket=bucket_name)
