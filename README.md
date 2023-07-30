# S3Curl

## Running Notes
```
This application is a stand-alone way of accessing an S3 environment with only the use of bash & curl.
It is designed to interface with the highest level API calls for list/head/upload/download/delete using v2 signatures.
Each function in this application is a single API call.
```

## Configuration
```
Be sure you have any enterprise certificates set up before starting
export CURL_CA_BUNDLE=your-ca-certificates.crt

Set up credentials with s3curl --configure

Credentials are read in from ~/.aws/credentails and will use the profile specified. If you do not have one, you need to make one.
Here is an example:
[prod]
aws_access_key_id = 193821893912830912309
aws_secret_access_key = 19382189391283091230919382189
[default]
aws_access_key_id = 57382345435645912309
aws_secret_access_key = 56382189391456878930919382176

vi s3curl & edit your endpoints if not using NAM AWS.

sudo mv s3curl /usr/local/bin
If your distribution does not have it in PATH, add /usr/local/bin to your ~/.bashrc
PATH=$PATH:/usr/local/bin

```
## Usage
```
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
    List bucket:      s3curl list --bucket=my_bucket
    Head object:      s3curl head --bucket=my_bucket --object=myFile.zip
    Upload object:    s3curl upload --file=myFile.zip --bucket=my_bucket --object=myFile.zip
    Download object:  s3curl download --bucket=my_bucket --object=myFile.zip --file=myFile.zip
    Delete object:    s3curl delete --bucket=my_bucket --object=myFile.zip
	You can also manually specify the --id= & --endpoint=
```
## Standalone Logged Operation
```
command=$(./s3curl.sh \
--id=default \
--endpoint=s3.amazonaws.com \
--head \
--bucket=my_bucket \
--object=myFile.zip 2>&1 | tee -a headObject.log)

```

## Automate From List
objects.txt Example
```
objectOne.zip
objectTwo.mp3
objectThree.tar
```
Scripting Example
```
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
- AWS V4 Signatures & Put Operations