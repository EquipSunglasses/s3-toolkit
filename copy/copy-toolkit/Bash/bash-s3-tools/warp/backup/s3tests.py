#!/bin/env python

import boto3
import time
import os
from botocore.exceptions import ClientError
import logging

########
#config#
########
ENDPOINT_URL  = 'https://s3.amazonaws.com'
ACCESS_KEY = 'AKIA2FHDXJDRGSQXM5XP'
SECRET_KEY = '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'
PREFIX = 's3-tests'

#Boto3 resources
def sys_resource():
    s3 = boto3.resource('s3',
        aws_access_key_id=ACCESS_KEY,
        aws_secret_access_key=SECRET_KEY,
        endpoint_url = ENDPOINT_URL)
    return s3
s3 = sys_resource()

#Client resources
def sys_client():
    s32 = boto3.client('s3',
        aws_access_key_id=ACCESS_KEY,
        aws_secret_access_key=SECRET_KEY,
        endpoint_url = ENDPOINT_URL)
    return s32
s32 = sys_client()

#Generate bucket name
def sys_nameGen():
    epoch_time = int(time.time())
    prefix = PREFIX
    mybucket = (prefix) + (str(epoch_time))
    return mybucket

#Create random bucket
def func_createBucket():
    bucket = sys_nameGen()
    print("Created: " + "s3://" + bucket)
    s3.create_bucket(Bucket=bucket)
    time.sleep(1)
    return bucket

def sys_listBucket():
    for bucket in s3.buckets.all():
        print("{}".format("s3://" + bucket.name))

#Create basic txt object
def sys_createObject():
    #print("pwd: " + os.getcwd())
    f = open("object1.txt", "w")
    f.write("Object Data")
    f.close()
    f = open("object1.txt", "r")
    #print("object1.txt \n    " + f.read())
sys_createObject()

#Delete basic txt object
def sys_osCleanUp():
    #print(os.getcwd())
    os.remove("object1.txt")
    #print("    Removed:\n    " + "object1.txt")

def sys_debugBucket():
    #used for debugging only
    #static name
    s3.create_bucket(Bucket="kalantal0001")
#sys_debugBucket()

def sys_debugBucketDelete():
    #used for debugging only
    #static name
    s3.Bucket("kalantal0001").delete()
#sys_debugBucketDelete

#######
#tests#
#######
def func_create_bucket():
    #Create and delete bucket
    bucket1 = func_createBucket()
    s3.Bucket(bucket1).delete()
func_create_bucket()

def func_create_bucket_and_object():
    #Upload object
    bucket2 = func_createBucket()
    s32.upload_file(
    "object1.txt", bucket2 , "object1.txt")
    s3.Object(bucket2, "object1.txt").delete()
    s3.Bucket(bucket2).delete()
func_create_bucket_and_object()

def func_copy_objects_between_buckets():
    #copy object between two buckets
    bucket3 = func_createBucket()
    bucket4 = func_createBucket()
    s32.upload_file(
    "object1.txt", bucket3 , "object1.txt")
    copy_source = {
    'Bucket': bucket3,
    'Key': 'object1.txt'}
    s3.meta.client.copy(copy_source, bucket4, 'object1.txt')
    s3.Object(bucket3, "object1.txt").delete()
    s3.Object(bucket4, "object1.txt").delete()
    s3.Bucket(bucket3).delete()
    s3.Bucket(bucket4).delete()
func_copy_objects_between_buckets()

def func_move_objects_between_buckets():
    #move object between two buckets
    #this is the same test as above for now
    bucket3 = func_createBucket()
    bucket4 = func_createBucket()
    s32.upload_file(
    "object1.txt", bucket3 , "object1.txt")
    copy_source = {
    'Bucket': bucket3,
    'Key': 'object1.txt'}
    s3.meta.client.copy(copy_source, bucket4, 'object1.txt')
    s3.Object(bucket3, "object1.txt").delete()
    s3.Object(bucket4, "object1.txt").delete()
    s3.Bucket(bucket3).delete()
    s3.Bucket(bucket4).delete()
func_copy_objects_between_buckets()

#bucket acl to-do
#'private'|'public-read-write'|'authenticated-read'|'aws-exec-read'|'bucket-owner-read'|'bucket-owner-full-control'

#check-acl
#result = s3.get_bucket_acl(Bucket='my-bucket')
#print(result)

def func_set_bucket_ACL_pub_read():
    #set ACL public-read  on object
    bucket5 = func_createBucket()
    s32.put_bucket_acl(Bucket=bucket5, ACL='public-read')
    s3.Bucket(bucket5).delete()
func_set_bucket_ACL_pub_read()

def func_set_obj_ACL_pub_read():
    #set ACL public-read  on object
    bucket6 = func_createBucket()
    s32.upload_file(
    "object1.txt", bucket6 , "object1.txt")
    object_acl = s3.ObjectAcl(bucket6,'object1.txt')
    object_acl.put(ACL='public-read')
    s3.Object(bucket6, "object1.txt").delete()
    s3.Bucket(bucket6).delete()
func_set_obj_ACL_pub_read()

def func_set_obj_ACL_pub_read_write():
    #set ACL public-read-write on object
    bucket7 = func_createBucket()
    s32.upload_file(
    "object1.txt", bucket7 , "object1.txt")
    object_acl = s3.ObjectAcl(bucket7,'object1.txt')
    object_acl.put(ACL='public-read-write')
    s3.Object(bucket7, "object1.txt").delete()
    s3.Bucket(bucket7).delete()
func_set_obj_ACL_pub_read_write()

def func_set_obj_ACL_authenticated_read():
    #set ACL authenticated-read on object
    bucket8 = func_createBucket()
    s32.upload_file(
    "object1.txt", bucket8 , "object1.txt")
    object_acl = s3.ObjectAcl(bucket8,'object1.txt')
    object_acl.put(ACL='authenticated-read')
    s3.Object(bucket8, "object1.txt").delete()
    s3.Bucket(bucket8).delete()
func_set_obj_ACL_authenticated_read()

def func_set_obj_ACL_private():
    #set ACL private on object
    bucket9 = func_createBucket()
    s32.upload_file(
    "object1.txt", bucket9 , "object1.txt")
    object_acl = s3.ObjectAcl(bucket9,'object1.txt')
    object_acl.put(ACL='private')
    s3.Object(bucket9, "object1.txt").delete()
    s3.Bucket(bucket9).delete()
func_set_obj_ACL_private()

#debug
#print("Tests complete. Cleaning up.\n Left over buckets:")
#sys_listBucket()
sys_osCleanUp()

#sys_debugBucketDelete()
