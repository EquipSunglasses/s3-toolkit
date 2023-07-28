# s3curl.sh
A stand-alone way of accessing an S3 environment with only the use of curl.

# Running Notes
```
This application is a stand-alone way of accessing an S3 environment with only the use of bash & curl.
It is designed to interface with the highest level API calls for list/head/upload/download/delete.
Each function in this application is a single API call.
```

# Configuration
```
Be sure you have any enterprise certificates set up before starting
export CURL_CA_BUNDLE=your-ca-certificates.crt

Credentials are read in from ~/.aws/credentails and will use the profile specified. If you do not have one, you need to make one.
Here is an example:
[TARGET]
aws_access_key_id = 193821893912830912309
aws_secret_access_key = 19382189391283091230919382189
[default]
aws_access_key_id = 57382345435645912309
aws_secret_access_key = 56382189391456878930919382176
```

# Examples
```
List bucket:      ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --list --bucket=mybucket
Head bucket:      ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --head --bucket=mybucket
Head object:      ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --head --bucket=mybucket --object=music.zip
Upload object:    ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --upload --file=music.zip --bucket=mybucket --object=music.zip
Download object:  ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --download --bucket=mybucket --object=music.zip --file=music.zip
Delete object:    ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --delete --bucket=mybucket --object=music.zip
Display metadata: ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --head --bucket=mybucket --object=bg_75.gif
Disable SSL       ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --ssl=false --head --bucket=mybucket
```

# Standalone Logged Operation
```
headObject=$(./s3curl.sh \
--id=default \
--endpoint=s3.amazonaws.com \
--head \
--bucket=mybucket \
--object=music.zip) 2>&1 | tee headObject.log
```

# Automate From List
```
objects.txt Example

objectOne.zip
objectTwo.mp3
objectThree.tar

Scripting Example

#!/bin/bash
objectList="./objects.txt"
yourBucket="mybucket"

# Create a loop to read each line (object) from objects.txt
while IFS= read -r i; do
  # Execute the command for each object and log both stdout and stderr to headObject.log
  headObject=$(./s3curl.sh \
    --id=default \
    --endpoint=s3.amazonaws.com \
    --head \
    --bucket="$yourBucket" \
    --object="$i" 2>&1)

  echo "Object: $i" >> headObject.log
  echo "$headObject" >> headObject.log
done < "$objectList"
```
# TO-DO
```
--put operations: contentType acl calculateContentMd5 calculateSHA256 | These require copy or upload to work, curl commands cannot change metadata directly.
I would really like to consolidate the response codes, but each function has a level of neuance that would make this logically complex so it has been left alone for readability.
```
