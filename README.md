# S3Curl

## Running Notes
```
This application is a stand-alone way of accessing an S3 environment with only the use of bash & curl.
It is designed to interface with the highest level API calls for list/head/upload/download/delete.
Each function in this application is a single API call.
```

## Configuration
```
Add any customization to profiles and endpoints in s3curl: user_config
sudo mv s3curl /bin/s3curl
export PATH=$PATH:~/bin

s3curl can now be called from anywhere.

Be sure you have any enterprise certificates set up before starting.
export CURL_CA_BUNDLE=your-ca-certificates.crt

Set up credentials with s3curl --configure
```

## Examples
```
List bucket:      ./s3curl.sh --list --bucket=mybucket
Head bucket:      ./s3curl.sh --head --bucket=mybucket
Head object:      ./s3curl.sh --head --bucket=mybucket --object=music.zip
Upload object:    ./s3curl.sh --upload --file=music.zip --bucket=mybucket --object=music.zip
Download object:  ./s3curl.sh --download --bucket=mybucket --object=music.zip --file=music.zip
Delete object:    ./s3curl.sh --delete --bucket=mybucket --object=music.zip
Disable SSL       ./s3curl.sh --ssl=false --head --bucket=mybucket
```

## Standalone Logged Operation
```
command=$(./s3curl.sh \
--id=default \
--endpoint=s3.amazonaws.com \
--head \
--bucket=yourBucket \
--object=objectOne.zip 2>&1 | tee -a headObject.log)

```

## Automate From List
```
objects.txt Example

objectOne.zip
objectTwo.mp3
objectThree.tar

Scripting Example

#!/bin/bash
objectList="./objects.txt"
yourBucket="yourBucket"

while IFS= read -r line; do
    command=$(./s3curl.sh \
    --id=default \
    --endpoint=s3.amazonaws.com \
    --head \
    --bucket="$yourBucket" \
    --object="$i") 2>&1
    
    echo "Object: $line" | tee -a headObject.log
    echo "$command" | tee -a headObject.log
    echo ""

done < "$objectList"
```
## TO-DO
```
Response Code consolidation
if we can't read the .aws/credentials or is mangled, offer a reset / clear the file, re build
--put operations: contentType acl calculateContentMd5 calculateSHA256 | These require copy or upload to work, curl commands cannot change metadata directly.
```
