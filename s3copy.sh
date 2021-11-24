#!/bin/env bash

#creds

#list bucket contents + md5 of OLD
s3cmd --host=HOSTNAME ls -r --list-md5 s3://source > inbuck.ls.raw.txt

#s3cmd cp src -> dest + retention
s3cmd --host=HOSTNAME cp --recursive s3://source s3://dest

#list bucket contents + md5 of NEW
s3cmd --host=HOSTNAME ls -r --list-md5 s3://dest > outbuck.ls.raw.txt

s3cmd expire s3://dest/obj --expiry-days 365

#set bucket policy?
#s3cmd setlifecycle FILE s3://BUCKET

File: lifecycle_policy.xml

<LifecycleConfiguration>
    <Rule>
        <ID>delete-all-objects</ID>
        <Prefix></Prefix>
        <Status>Enabled</Status>
        <Expiration>
            <Days>1</Days>
        </Expiration>
    </Rule>
</LifecycleConfiguration>

s3cmd setlifecycle FILE s3://BUCKET
Upload a lifecycle policy for the bucket

s3cmd getlifecycle s3://BUCKET
Get a lifecycle policy for the bucket