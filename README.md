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
## Usage
```
    s3curl --[command] --bucket=[s3_bucket]
    --help       Display this help message and exit.
    --version    Display the Version message and exit.
	--configure  Run the credentials configuration.
    --list       List the objects in the bucket.
    --bucket     The S3 Bucket we are acting on.
    --upload     Upload a file to the bucket with a specified object name.
    --download   Download an object from the bucket.
    --force      If the file is found locally, this is required to force download and overwrite the existing file.
	--object     This is the S3 path where the object exists in the Bucket. If none is supplied, the object name will assume the --file name.
    --file       This is the local path where the object is being uploaded to or downloaded from. If none is supplied, the file name will assume the --object name.
    --delete     Delete an object from the bucket, or a bucket.
    --head       Display metadata and headers for the specified bucket or object.
    --id         Profile from ~/.aws/credentials. If not set, default will be used.
    --no-ssl     SSL is turned on by default but can be turned off with this argument.
    --verbose    Enable enhanced output.
```
## Examples
```
    List bucket:      ./s3curl.sh --list --bucket=my_bucket
    Head object:      ./s3curl.sh --head --bucket=my_bucket --object=myFile.zip
    Upload object:    ./s3curl.sh --upload --file=myFile.zip --bucket=my_bucket --object=myFile.zip
    Download object:  ./s3curl.sh --download --bucket=my_bucket --object=myFile.zip --file=myFile.zip
    Delete object:    ./s3curl.sh --delete --bucket=my_bucket --object=myFile.zip

You can also manually specify the --id= & --endpoint=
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
--put operations: contentType acl calculateContentMd5 calculateSHA256 | These require copy or upload to work, curl commands cannot change metadata directly.
```
```
[rhel-7 s3curl]$ aws s3 ls
2023-07-05 16:24:20 justin-retention-enabled-bucket-1
2023-07-05 16:24:32 justin-retention-enabled-bucket-2
2023-07-28 12:47:59 justin-retention-logging-bucket
```