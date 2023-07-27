# s3curl.sh
A stand-alone way of accessing an S3 environment with only the use of curl.

# Running Notes
The only dependency is curl
Be sure you have any enterprise certificates set up before starting
export CURL_CA_BUNDLE=your-ca-certificates.crt
Credentials are read in from ~/.aws/credentails and will use the profile specified

# Example
```
List bucket:      ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --list --bucket=justin-retention-enabled-bucket-1
Upload object:    ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --upload --file=music.zip --bucket=justin-retention-enabled-bucket-1 --object=music.zip
Head bucket:      ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --head --bucket=justin-retention-enabled-bucket-1
Head object:      ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --head --bucket=justin-retention-enabled-bucket-1 --object=music.zip
Download object:  ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --download --bucket=justin-retention-enabled-bucket-1 --object=music.zip --file=music.zip
Delete object:    ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --delete --bucket=justin-retention-enabled-bucket-1 --object=music.zip
Display metadata: ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --head --bucket=justin-retention-enabled-bucket-1 --object=bg_75.gif
Disable SSL       ./s3curl.sh --id=default --endpoint=s3.amazonaws.com --ssl=false --head --bucket=justin-retention-enabled-bucket-1
```
# to-do
```
--contentType           Set contentType on --object
--acl                   Set ACL on --object
--calculateContentMd5   Calculate Content-MD5 of --file and add it to --object // Allow for just calc
--calculate-sha256      Calculate SHA256 of --file and add it to --object // Allow for just calc
v4 signing              Test
Error Management        If error is generic, send it to the main checker. if it is specific, check in the function
Everything to functions Everything
Way more comments       Not just the function titles
Add header to script    To replace the to-do, but looks like this
Convert to git          Need to be able to accept pull requests
Move function           look at s3cli commands
```
