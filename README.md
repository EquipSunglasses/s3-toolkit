# S4Curl
This application is a stand-alone way of accessing an S3 environment with only the use of bash & curl

It is designed to interface with the highest level API calls for GET/PUT/DELETE/LIST using v4 signatures

Each function in this application is a single API call
## Configuration

- Set up any enterprise certificates
```
export CURL_CA_BUNDLE=your-ca-certificates.crt
```
- vi s4curl & edit your endpoints if not using NAM AWS
```
sudo curl -s https://raw.githubusercontent.com/EquipSunglasses/s4curl/master/s4curl -o /usr/local/bin/s4curl && chmod +x /usr/local/bin/s4curl
or
sudo mv s4curl /usr/local/bin
sudo chmod +x /usr/local/bin/s4curl
```
- Set up credentials with s4curl --configure

Example ~/.aws/credentials:
```
[prod]
aws_access_key_id = 193821893912830912309
aws_secret_access_key = 19382189391283091230919382189
[default]
aws_access_key_id = 57382345435645912309
aws_secret_access_key = 56382189391456878930919382176
```
## Usage:
```
s4curl command --object=myObject.txt --bucket=myBucket

GET          GET an object from an S3 Bucket.
PUT          PUT an object from an S3 Bucket.
DELETE       DELETE an object from an S3 Bucket.
LIST         LIST a bucket. This is a GET v2 request.

--object=     This is the S3 path where the object exists in the Bucket. If none is supplied, the object name will assume the --file name.
--file=       This is the local path where the object is being uploaded to or downloaded from. If none is supplied, the file name will assume the --object name.
--bucket=     The S3 Bucket we are acting on.
--id=         Profile from ~/.aws/credentials. If not set, default will be used.
--endpoint=   S3 connection endpoint.

--configure  Run the credentials configuration.
--help       Display this help message and exit.
--version    Display the Version message and exit.
--no-ssl     SSL is turned on by default but can be turned off with this argument.
--verbose    Enable enhanced output.
--force      If the file is found locally, this is required to force download and overwrite the existing file.
```
## Examples
```
./s4curl GET --object=myObject.txt --file=./local_dir/myObject.txt --bucket=myBucket
./s4curl PUT --file=./local_dir/myObject.txt --object=myObject.txt --bucket=myBucket
./s4curl DELETE --object=myObject.txt --bucket=myBucket
./s4curl LIST --bucket=myBucket
```
## Standalone Logged Operation
```
command=$(s4curl \
--id=default \
--endpoint=s3.amazonaws.com \
--head \
--bucket=myBucket \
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
yourBucket="myBucket"

while IFS= read -r line; do
    command=$(s4curl \
    --id=default \
    --endpoint=s3.amazonaws.com \
    --head \
    --bucket="$myBucket" \
    --object="$i") 2>&1
    
    echo "Object: $line" | tee -a headObject.log
    echo "$command" | tee -a headObject.log
    echo ""

done < "$objectList"
```

## TO-DO
- LIST Object to be a v2 command. Lots of trial and error hasn't resolved this yet and s3 curl documentation is not verbose.
- PUT Operations such as adding metadata
- Argument parsing is a little hack-and-slash
