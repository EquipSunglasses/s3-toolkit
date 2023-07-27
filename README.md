# s3curl.sh
A stand-alone way of accessing an S3 environment with only the use of curl.

# Running Notes
The only dependency is curl
Be sure you have any enterprise certificates set up before starting
export CURL_CA_BUNDLE=your-ca-certificates.crt
Credentials are read in from ~/.aws/credentails and will use the profile specified

# Example


# to-do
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
