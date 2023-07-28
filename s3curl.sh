#!/bin/bash

# This application is a stand-alone way of accessing an S3 environment with only the use of bash & curl.
# It is designed to interface with the highest level API calls for list/head/upload/download/delete.
# Each function in this application is a single API call.

# Endpoint can be changed to meet your needs
config_setup() {

    if [ ! -f "$HOME/.aws/credentials" ]; then
        echo "$HOME/.aws/credentials does not exist"
        exit 1
    fi
    
    # If --id argument is not provided, use the default profile
    if [ -z "$profile" ]; then
        profile="default"
    fi
    
    # If --endpoint argument is not provided, use this endpoint:
    if [ -z "$endpoint" ]; then
        endpoint="s3.amazonaws.com"
    fi
    
    # Export ~/.aws/credentials based on the specified profile
    export_aws_credentials "--id=$profile"
}

# Function to display usage/help message
function _usage() {
cat << EOF

s3curl.sh Summary:
    Bash & Curl to interface with an S3 bucket.

Usage:
    ${0##*/} --[command] --bucket=[bucket] --object=[s3_object] --file=[local_filename]
    --help       Display this help message and exit.
    --list       List the objects in the bucket.
    --bucket     The S3 Bucket we are acting on.
    --upload     Upload a file to the bucket with a specified object name.
    --download   Download an object from the bucket.
    --force      If the file is found locally, this is required to force download and overwrite the existing file.
    --delete     Delete an object from the bucket.
    --head       Display metadata and headers for the specified bucket or object.
    --id         Profile from ~/.aws/credentials. If not set, default will be used.
    --object     This is the S3 path where the object exists in the Bucket. If none is supplied, the object name will assume the --file name.
    --file       This is the local path where the object is being uploaded to or downloaded from. If none is supplied, the file name will assume the --object name.
    --no-ssl     SSL is turned on by default but can be turned off with this argument.
    --verbose    Enable enhanced output.

Examples:
    List bucket:      ./s3curl.sh --id=prod --endpoint=s3.amazonaws.com --list --bucket=my_bucket
    Upload object:    ./s3curl.sh --id=prod --endpoint=s3.amazonaws.com --upload --file=myFile.zip --bucket=my_bucket --object=myFile.zip
    Head bucket:      ./s3curl.sh --id=prod --endpoint=s3.amazonaws.com --head --bucket=my_bucket
    Head object:      ./s3curl.sh --id=prod --endpoint=s3.amazonaws.com --head --bucket=my_bucket --object=myFile.zip
    Download object:  ./s3curl.sh --id=prod --endpoint=s3.amazonaws.com --download --bucket=my_bucket --object=myFile.zip --file=myFile.zip
    Delete object:    ./s3curl.sh --id=prod --endpoint=s3.amazonaws.com --delete --bucket=my_bucket --object=myFile.zip
    Display metadata: ./s3curl.sh --id=prod --endpoint=s3.amazonaws.com --head --bucket=my_bucket --object=myFile.zip
    Disable SSL       ./s3curl.sh --id=prod --endpoint=s3.amazonaws.com --no-ssl --head --bucket=my_bucket
EOF
}

# Use ~/.aws/credentials to find the profile to use as the --id
export_aws_credentials() {
    local profile
    for arg in "$@"; do
        if [[ "$arg" == "--id="* ]]; then
            profile="${arg#--id=}"
            break
        fi
    done

    if [ -z "$profile" ]; then
        profile="default" # If --ID is not set, use default
    fi

    local filepath="$HOME/.aws/credentials" # Default aws cli credentials file location

    while IFS= read -r line
    do
        if [[ $line == \[*\] ]]; then
            # Extract profile name, remove brackets
            current_profile="${line//[[:space:]]/}"
            current_profile="${current_profile#[}"
            current_profile="${current_profile%]}"
            
            # Check if the current profile matches the requested profile
            if [[ "$current_profile" == "$profile" ]]; then
                # Read next line for aws_access_key_id
                IFS= read -r line
                access_key_id=$(echo "$line" | grep -oP "(?<=aws_access_key_id = ).*") # Extract the secret key from the associated profile

                # Read another line for aws_secret_access_key
                IFS= read -r line
                secret_access_key=$(echo "$line" | grep -oP "(?<=aws_secret_access_key = ).*") # Extract the secret key from the associated profile

                # Export the credentials as environment variables
                export AWS_PROFILE="$profile"
                export AWS_ACCESS_KEY_ID="$access_key_id"
                export AWS_SECRET_ACCESS_KEY="$secret_access_key"
                return
            fi
        fi
    done < "$filepath"
}

# If a 403 is returned, print a special message because it could be multiple items
function check_credentials() {
    echo "Please check your access key, secret key, or certificate."
    echo "run: export CURL_CA_BUNDLE=your-ca-certificates.crt"
    #echo "export CURL_CA_BUNDLE=/etc/ssl/certs/ca-certificates.crt" # Default certificate chain
}

# Function to check the Response Code is not null or malformed and handle critical error
function check_status_code() {
    local status_code="$1"
    if [ -z "$status_code" ] || ! [[ "$status_code" =~ ^[0-9]+$ ]]; then
        echo "Critical error. Invalid or non-numeric Response Code: $status_code"
        exit 1
    fi
}

# Function to list objects in the specified bucket
function list_objects() {
    local bucket="$1"
    local dateValue
    dateValue=$(date -R)
    local signature_string="GET\n\n\n${dateValue}\n/${bucket}/"

    # Prepare signature hash to be sent in Authorization header
    local signature_hash
    signature_hash=$(echo -en "${signature_string}" | openssl sha1 -hmac "${AWS_SECRET_ACCESS_KEY}" -binary | base64)
    
    # Prepare curl options based on the ssl value
    local curl_options=()
    if [ "$ssl" == "false" ]; then
        curl_options+=("-k")
    fi

    if [ "$verbose" == "true" ]; then
        curl_options+=("-v")
    fi

    response=$(curl -s "${curl_options[@]}" -o - -w "%{http_code}" -X GET \
    -H "Host: ${bucket}.${endpoint}" \
    -H "Date: ${dateValue}" \
    -H "Authorization: AWS ${AWS_ACCESS_KEY_ID}:${signature_hash}" \
    https://"${bucket}"."${endpoint}"/)

    # Extract the HTTP Response Code from the response (last 3 characters)
    local status_code=${response: -3}

    # Check if the Response Code is critical
    check_status_code "$status_code"

    # This has two inputs to check if we are heading a bucket or an object
    if [ -n "$1" ] && [ -z "$2" ]; then
        if [ "$status_code" -eq 200 ] || [ "$status_code" -eq 201 ]; then
            if ! [ "$verbose" == "true" ]; then
                local keys
                keys=$(echo "$response":3 | grep -oE "<Key>[^<]+</Key>" | sed -e 's/<Key>\(.*\)<\/Key>/\1/g')
                echo "$keys"
            elif [ "$verbose" == "true" ]; then
                # Print it all but ignore the HTTP Response Code that came with curl
                echo "${response:3}" | sed -e 's/<\/*[^>]*>/\n/g' | sed '/^$/d'
            fi
        elif [ "$status_code" -eq 204 ]; then
            echo "Response Code: $status_code"
            echo "No Content: Bucket $bucket is empty."
        elif [ "$status_code" -eq 400 ]; then
            echo "Response Code: $status_code"
            echo "Bad Request: The server couldn't understand the request."
        elif [ "$status_code" -eq 401 ]; then
            echo "Response Code: $status_code"
            echo "Unauthorized: Access credentials are missing or incorrect."
            check_credentials
        elif [ "$status_code" -eq 403 ]; then
            echo "Response Code: $status_code"
            echo "Forbidden: The credentials provided do not grant access to the resource."
            check_credentials
        elif [ "$status_code" -eq 404 ]; then
            echo "Response Code: $status_code"
            echo "Not Found: Bucket $bucket not found."
        elif [ "$status_code" -eq 429 ]; then
            echo "Response Code: $status_code"
            echo "Too Many Requests: Please decrease the rate of your requests."
        elif [ "$status_code" -eq 500 ]; then
            echo "Response Code: $status_code"
            echo "Internal Server Error: An unexpected server error occurred."
        elif [ "$status_code" -eq 501 ]; then
            echo "Response Code: $status_code"
            echo "Not Implemented: The server does not support the functionality required to fulfill the request."
        elif [ "$status_code" -eq 502 ]; then
            echo "Response Code: $status_code"
            echo "Bad Gateway: The server was acting as a gateway or proxy and received an invalid response."
        elif [ "$status_code" -eq 503 ]; then
            echo "Response Code: $status_code"
            echo "Service Unavailable: The server cannot handle the request due to being overloaded or under maintenance."
        elif [ "$status_code" -eq 504 ]; then
            echo "Response Code: $status_code"
            echo "Gateway Timeout: The server was acting as a gateway or proxy and did not receive a timely response."
        else
            echo "Unknown error. Response Code: $status_code"
        fi
    elif [ -n "$1" ] && [ -n "$2" ]; then
        return
    fi
}

# Function to display metadata and headers for the specified bucket
function head_bucket() {
    local bucket="$1"
    local dateValue
    dateValue=$(date -R)
    local signature_string="GET\n\n\n${dateValue}\n/${bucket}/"

    # Prepare signature hash to be sent in Authorization header
    local signature_hash
    signature_hash=$(echo -en "${signature_string}" | openssl sha1 -hmac "${AWS_SECRET_ACCESS_KEY}" -binary | base64)
    
    # Prepare curl options based on the ssl value
    local curl_options=()
    if [ "$ssl" == "false" ]; then
        curl_options+=("-k")
    fi

    if [ "$verbose" == "true" ]; then
        curl_options+=("-v")
    fi

    # Actual curl command to do GET operation on s3 and list objects
    local response
    response=$(curl -s "${curl_options[@]}" -o - -w "%{http_code}" -X GET \
    -H "Host: ${bucket}.${endpoint}" \
    -H "Date: ${dateValue}" \
    -H "Authorization: AWS ${AWS_ACCESS_KEY_ID}:${signature_hash}" \
    https://"${bucket}"."${endpoint}"/)

    # Extract the HTTP Response Code from the response (last 3 characters)
    local status_code=${response: -3}

    # Check if the Response Code is critical
    check_status_code "$status_code"
    
    # This has two inputs to check if we are heading a bucket or an object
    if [ -n "$1" ] && [ -z "$2" ]; then
        if [ "$status_code" -eq 200 ] || [ "$status_code" -eq 201 ]; then
            if ! [ "$verbose" == "true" ]; then
                echo "Bucket Exists: $bucket"
                echo "Response Code: $status_code"
            elif [ "$verbose" == "true" ]; then
                    # Print it all but ignore the HTTP Response Code that came with curl
                    echo "${response:3}" | sed '$s/HTTP Response Code:.*//' | sed -e 's/<\/*[^>]*>/\n/g' | sed '/^$/d'
            fi
        elif [ "$status_code" -eq 204 ]; then
            echo "Response Code: $status_code"
            echo "No Content: $bucket has no content."
        elif [ "$status_code" -eq 400 ]; then
            echo "Response Code: $status_code"
            echo "Bad Request: The server couldn't understand the request."
        elif [ "$status_code" -eq 401 ]; then
            echo "Response Code: $status_code"
            echo "Unauthorized: Access credentials are missing or incorrect."
            check_credentials
        elif [ "$status_code" -eq 403 ]; then
            echo "Response Code: $status_code"
            echo "Forbidden: The credentials provided do not grant access to the resource."
            check_credentials
        elif [ "$status_code" -eq 404 ]; then
            echo "Response Code: $status_code"
            echo "Not Found: Bucket:${bucket} not found."
        elif [ "$status_code" -eq 429 ]; then
            echo "Response Code: $status_code"
            echo "Too Many Requests: Please decrease the rate of your requests."
        elif [ "$status_code" -eq 500 ]; then
            echo "Response Code: $status_code"
            echo "Internal Server Error: An unexpected server error occurred."
        elif [ "$status_code" -eq 501 ]; then
            echo "Response Code: $status_code"
            echo "Not Implemented: The server does not support the functionality required to fulfill the request."
        elif [ "$status_code" -eq 502 ]; then
            echo "Response Code: $status_code"
            echo "Bad Gateway: The server was acting as a gateway or proxy and received an invalid response."
        elif [ "$status_code" -eq 503 ]; then
            echo "Response Code: $status_code"
            echo "Service Unavailable: The server cannot handle the request due to being overloaded or under maintenance."
        elif [ "$status_code" -eq 504 ]; then
            echo "Response Code: $status_code"
            echo "Gateway Timeout: The server was acting as a gateway or proxy and did not receive a timely response."
        else
            echo "Unknown error. Response Code: $status_code"
        fi
    elif [ -n "$1" ] && [ -n "$2" ]; then
        return
    fi
}

# Function to display metadata and headers for the specified bucket
function content_type() {
    local bucket="$1"
    local content_type="$2"
    local dateValue
    dateValue=$(date -R)
    local signature_string="GET\n\n\n${dateValue}\n/${bucket}/"

    # Prepare signature hash to be sent in Authorization header
    local signature_hash
    signature_hash=$(echo -en "${signature_string}" | openssl sha1 -hmac "${AWS_SECRET_ACCESS_KEY}" -binary | base64)
    
    # Prepare curl options based on the ssl value
    local curl_options=()
    if [ "$ssl" == "false" ]; then
        curl_options+=("-k")
    fi

    if [ "$verbose" == "true" ]; then
        curl_options+=("-v")
    fi

    # Actual curl command to do GET operation on s3 and list objects
    local response
    response=$(curl -s "${curl_options[@]}" -o - -w "%{http_code}" -X PUT \
    -T "${file_path}" \
    -H "Host: ${bucket}.${endpoint}" \
    -H "Date: ${dateValue}" \
    -H "Content-Type: ${content_type}" \
    -H "Authorization: AWS ${AWS_ACCESS_KEY_ID}:${signature_hash}" \
    https://"${bucket}"."${endpoint}"/"${file_name}")

    # Extract the HTTP Response Code from the response (last 3 characters)
    local status_code=${response: -3}

    # Check if the Response Code is critical
    check_status_code "$status_code"
    
    # This has two inputs to check if we are heading a bucket or an object
    if [ -n "$1" ] && [ -z "$2" ]; then
        if [ "$status_code" -eq 200 ] || [ "$status_code" -eq 201 ]; then
            if ! [ "$verbose" == "true" ]; then
                echo "Response Code: $status_code"
            elif [ "$verbose" == "true" ]; then
                    # Print it all but ignore the HTTP Response Code that came with curl
                    echo "${response:3}" | sed '$s/HTTP Response Code:.*//' | sed -e 's/<\/*[^>]*>/\n/g' | sed '/^$/d'
            fi
        elif [ "$status_code" -eq 204 ]; then
            echo "Response Code: $status_code"
            echo "No Content."
        elif [ "$status_code" -eq 400 ]; then
            echo "Response Code: $status_code"
            echo "Bad Request: The server couldn't understand the request."
        elif [ "$status_code" -eq 401 ]; then
            echo "Response Code: $status_code"
            echo "Unauthorized: Access credentials are missing or incorrect."
            check_credentials
        elif [ "$status_code" -eq 403 ]; then
            echo "Response Code: $status_code"
            echo "Forbidden: The credentials provided do not grant access to the resource."
            check_credentials
        elif [ "$status_code" -eq 404 ]; then
            echo "Response Code: $status_code"
            echo "Not Found: Bucket:${bucket} not found."
        elif [ "$status_code" -eq 429 ]; then
            echo "Response Code: $status_code"
            echo "Too Many Requests: Please decrease the rate of your requests."
        elif [ "$status_code" -eq 500 ]; then
            echo "Response Code: $status_code"
            echo "Internal Server Error: An unexpected server error occurred."
        elif [ "$status_code" -eq 501 ]; then
            echo "Response Code: $status_code"
            echo "Not Implemented: The server does not support the functionality required to fulfill the request."
        elif [ "$status_code" -eq 502 ]; then
            echo "Response Code: $status_code"
            echo "Bad Gateway: The server was acting as a gateway or proxy and received an invalid response."
        elif [ "$status_code" -eq 503 ]; then
            echo "Response Code: $status_code"
            echo "Service Unavailable: The server cannot handle the request due to being overloaded or under maintenance."
        elif [ "$status_code" -eq 504 ]; then
            echo "Response Code: $status_code"
            echo "Gateway Timeout: The server was acting as a gateway or proxy and did not receive a timely response."
        else
            echo "Unknown error. Response Code: $status_code"
        fi
    elif [ -n "$1" ] && [ -n "$2" ]; then
        return
    fi
}

# Function to display metadata and headers for the specified object
function head_object() {
    local bucket="$1"
    local object="$2"
    local dateValue
    dateValue=$(date -R)
    local signature_string="HEAD\n\n\n${dateValue}\n/${bucket}/${object}"

    # Prepare signature hash to be sent in Authorization header
    local signature_hash
    signature_hash=$(echo -en "${signature_string}" | openssl sha1 -hmac "${AWS_SECRET_ACCESS_KEY}" -binary | base64)
    
    # Prepare curl options based on the ssl value
    local curl_options=()
    if [ "$ssl" == "false" ]; then
        curl_options+=("-k")
    fi

    if [ "$verbose" == "true" ]; then
        curl_options+=("-v")
    fi

    # Actual curl command to perform HEAD operation on s3 and get object metadata
    local response
    response=$(curl -sI "${curl_options[@]}" -X HEAD \
    -H "Host: ${bucket}.${endpoint}" \
    -H "Date: ${dateValue}" \
    -H "Authorization: AWS ${AWS_ACCESS_KEY_ID}:${signature_hash}" \
    -w 'HTTP Response Code: %{response_code}' \
    "https://${bucket}.${endpoint}/${object}")

    # Extract the HTTP Response Code from the response (last 3 characters)
    local status_code=${response: -3}
    
    # Check if the Response Code is critical
    check_status_code "$status_code"
    
    if [ "$status_code" -eq 200 ] || [ "$status_code" -eq 201 ]; then
        if ! [ "$verbose" == "true" ]; then
            echo "$response" | head -n -2 # Do not print the empty line + response code
        elif [ "$verbose" == "true" ]; then
            echo "$response"
        fi
    elif [ "$status_code" -eq 204 ]; then
        echo "Response Code: $status_code"
        echo "No Content: Object $object in bucket $bucket has no content."
    elif [ "$status_code" -eq 400 ]; then
        echo "Response Code: $status_code"
        echo "Bad Request: The server couldn't understand the request."
    elif [ "$status_code" -eq 401 ]; then
        echo "Response Code: $status_code"
        echo "Unauthorized: Access credentials are missing or incorrect."
        check_credentials
    elif [ "$status_code" -eq 403 ]; then
        echo "Response Code: $status_code"
        echo "Forbidden: The credentials provided do not grant access to the resource."
        check_credentials
    elif [ "$status_code" -eq 404 ]; then
        echo "Response Code: $status_code"
        echo "Not Found: Bucket:${bucket} or Object: $object not found."
    elif [ "$status_code" -eq 429 ]; then
        echo "Response Code: $status_code"
        echo "Too Many Requests: Please decrease the rate of your requests."
    elif [ "$status_code" -eq 500 ]; then
        echo "Response Code: $status_code"
        echo "Internal Server Error: An unexpected server error occurred."
    elif [ "$status_code" -eq 501 ]; then
        echo "Response Code: $status_code"
        echo "Not Implemented: The server does not support the functionality required to fulfill the request."
    elif [ "$status_code" -eq 502 ]; then
        echo "Response Code: $status_code"
        echo "Bad Gateway: The server was acting as a gateway or proxy and received an invalid response."
    elif [ "$status_code" -eq 503 ]; then
        echo "Response Code: $status_code"
        echo "Service Unavailable: The server cannot handle the request due to being overloaded or under maintenance."
    elif [ "$status_code" -eq 504 ]; then
        echo "Response Code: $status_code"
        echo "Gateway Timeout: The server was acting as a gateway or proxy and did not receive a timely response."
    else
        echo "Unknown error. Response Code: $status_code"
    fi
}

# Function to upload a file to the specified bucket with a specified object name
function upload_file() {
    local file_to_upload="$1"
    local bucket="$2"
    local object_name="$3"

    # Check if the file exists
    if [ ! -f "$file_to_upload" ]; then
        echo "Error: File not found - $file_to_upload"
        exit 1
    fi

    # If the object name is not supplied, assume the name of the file to upload
    if [ -z "$object_name" ]; then
        object_name=$(basename "$file_to_upload")
    fi

    local dateValue
    dateValue=$(date -R)
    local filepath="/${bucket}/${object_name}"  # Use the provided object name in the URL
    local contentType="application/x-compressed-tar"
    local signature_string="PUT\n\n${contentType}\n${dateValue}\n${filepath}"

    # Prepare signature hash to be sent in Authorization header
    local signature_hash
    signature_hash=$(echo -en "${signature_string}" | openssl sha1 -hmac "${AWS_SECRET_ACCESS_KEY}" -binary | base64)
    
    # Prepare curl options based on the ssl value
    local curl_options=()
    if [ "$ssl" == "false" ]; then
        curl_options+=("-k")
    fi

    if [ "$verbose" == "true" ]; then
        curl_options+=("-v")
    fi

    # Actual curl command to do PUT operation on s3 and check Response Code
    local response
       response=$(curl "${curl_options[@]}" -s -o /dev/null -w "%{http_code}" -X PUT -T "${file_to_upload}" \
        -H "Host: ${bucket}.${endpoint}" \
        -H "Date: ${dateValue}" \
        -H "Content-Type: ${contentType}" \
        -H "Authorization: AWS ${AWS_ACCESS_KEY_ID}:${signature_hash}" \
        -w 'HTTP Response Code: %{response_code}' \
        "https://${bucket}.${endpoint}/${object_name}")

    # Extract the HTTP Response Code from the response (last 3 characters)
    local status_code
    local status_code=${response: -3}

    # Check if the Response Code is critical
    check_status_code "$status_code"

    # Check the Response Code and report the result
    if [ "$status_code" -eq 200 ] || [ "$status_code" -eq 201 ]; then
        echo "${file_to_upload} uploaded successfully."
        echo "Response Code: $status_code"
    elif [ "$status_code" -eq 204 ]; then
        echo "Response Code: $status_code"
        echo "The object: $file_to_upload was uploaded successfully."
    elif [ "$status_code" -eq 400 ]; then
        echo "Response Code: $status_code"
        echo "Bad Request: The server could not understand the request due to invalid syntax."
    elif [ "$status_code" -eq 401 ]; then
        echo "Response Code: $status_code"
        echo "Unauthorized: Access credentials are missing or incorrect."
        check_credentials
    elif [ "$status_code" -eq 403 ]; then
        echo "Response Code: $status_code"
        echo "Forbidden: The credentials provided do not grant access to the resource."
        check_credentials
    elif [ "$status_code" -eq 404 ]; then
        echo "Response Code: $status_code"
        echo "Not Found: The requested object: $file_to_upload could not be found on the server."
    elif [ "$status_code" -eq 429 ]; then
        echo "Response Code: $status_code"
        echo "Too Many Requests: The user has sent too many requests in a given amount of time."
    elif [ "$status_code" -eq 500 ]; then
        echo "Response Code: $status_code"
        echo "Internal Server Error: The server encountered an unexpected condition that prevented it from fulfilling the request."
    elif [ "$status_code" -eq 501 ]; then
        echo "Response Code: $status_code"
        echo "Not Implemented: The server does not support the functionality required to fulfill the request."
    elif [ "$status_code" -eq 502 ]; then
        echo "Response Code: $status_code"
        echo "Bad Gateway: The server was acting as a gateway or proxy and received an invalid response."
    elif [ "$status_code" -eq 503 ]; then
        echo "Response Code: $status_code"
        echo "Service Unavailable: The server cannot handle the request due to a temporary overloading or maintenance."
    elif [ "$status_code" -eq 504 ]; then
        echo "Response Code: $status_code"
        echo "Gateway Timeout: The server was acting as a gateway or proxy and did not receive a timely response."
    else
        echo "Unknown error. Response Code: $status_code"
    fi
}

function download_object() {
    local object_to_download="$1"
    local file_to_download="$2"
    local bucket="$3"
    
    # If the file_to_download name is not supplied, assume the name of the object_to_download
    if [ -z "$file_to_download" ]; then
        file_to_download=$(basename "$object_to_download")
    fi

    # Check if the file already exists, and require a -f or --force flag to force download
    if [ -f "$file_to_download" ] && [ -z "$force_download" ]; then
        echo "Error: File already exists - $file_to_download"
        echo "Use --force flag to force download and overwrite the existing file."
        exit 1
    fi

    local dateValue
    dateValue=$(date -R)
    local filepath="/${bucket}/${object_to_download}"
    local signature_string="GET\n\n\n${dateValue}\n/${bucket}/${object_to_download}"

    # Prepare signature hash to be sent in Authorization header
    local signature_hash
    signature_hash=$(echo -en "${signature_string}" | openssl sha1 -hmac "${AWS_SECRET_ACCESS_KEY}" -binary | base64)

    # Prepare curl options based on the ssl value
    local curl_options=()
    if [ "$ssl" == "false" ]; then
        curl_options+=("-k")
    fi

    if [ "$verbose" == "true" ]; then
        curl_options+=("-v")
    fi

    # Actual curl command to do GET operation on s3 and download object
    local response
    response=$(curl -s "${curl_options[@]}" -o "$file_to_download" -w "%{http_code}" -X GET \
    -H "Host: ${bucket}.${endpoint}" \
    -H "Date: ${dateValue}" \
    -H "Authorization: AWS ${AWS_ACCESS_KEY_ID}:${signature_hash}" \
    -w 'HTTP Response Code: %{response_code}' \
    "https://${bucket}.${endpoint}/${object_to_download}")

    # Check if the Response Code is critical
    local status_code
    local status_code=${response: -3}

    # Check if the Response Code is critical
    check_status_code "$status_code"
    
    # Check the Response Code and report the result
    if [ "$status_code" -eq 200 ] || [ "$status_code" -eq 201 ]; then
        echo "${object_to_download} downloaded successfully."
        echo "Response Code: $status_code"
    elif [ "$status_code" -eq 204 ]; then
        echo "Response Code: $status_code"
        echo "No Content: The server successfully processed the request and is not returning any content. The requested object was deleted successfully."
    elif [ "$status_code" -eq 400 ]; then
        echo "Response Code: $status_code"
        echo "Bad Request: The server could not understand the request due to invalid syntax."
    elif [ "$status_code" -eq 401 ]; then
        echo "Response Code: $status_code"
        echo "Unauthorized: Access credentials are missing or incorrect."
        check_credentials
    elif [ "$status_code" -eq 403 ]; then
        echo "Response Code: $status_code"
        echo "Forbidden: The credentials provided do not grant access to the resource."
        check_credentials
    elif [ "$status_code" -eq 404 ]; then
        echo "Response Code: $status_code"
        echo "Not Found: The requested object: $object_to_download could not be found on the server."
    elif [ "$status_code" -eq 429 ]; then
        echo "Response Code: $status_code"
        echo "Too Many Requests: The user has sent too many requests in a given amount of time."
    elif [ "$status_code" -eq 500 ]; then
        echo "Response Code: $status_code"
        echo "Internal Server Error: The server encountered an unexpected condition that prevented it from fulfilling the request."
    elif [ "$status_code" -eq 501 ]; then
        echo "Response Code: $status_code"
        echo "Not Implemented: The server does not support the functionality required to fulfill the request."
    elif [ "$status_code" -eq 502 ]; then
        echo "Response Code: $status_code"
        echo "Bad Gateway: The server was acting as a gateway or proxy and received an invalid response."
    elif [ "$status_code" -eq 503 ]; then
        echo "Response Code: $status_code"
        echo "Service Unavailable: The server cannot handle the request due to a temporary overloading or maintenance."
    elif [ "$status_code" -eq 504 ]; then
        echo "Response Code: $status_code"
        echo "Gateway Timeout: The server was acting as a gateway or proxy and did not receive a timely response."
    else
        echo "Unknown error. Response Code: $status_code"
    fi
}

# Function to delete an object from the specified bucket
function delete_object() {
    local object_to_delete="$1"
    local bucket="$2"
    local dateValue
    dateValue=$(date -R)
    local filepath="/${bucket}/${object_to_delete}"
    local signature_string="DELETE\n\n\n${dateValue}\n/${bucket}/${object_to_delete}"

    # Prepare signature hash to be sent in Authorization header
    local signature_hash
    signature_hash=$(echo -en "${signature_string}" | openssl sha1 -hmac "${AWS_SECRET_ACCESS_KEY}" -binary | base64)
    
    # Prepare curl options based on the ssl value
    local curl_options=()
    if [ "$ssl" == "false" ]; then
        curl_options+=("-k")
    fi

    if [ "$verbose" == "true" ]; then
        curl_options+=("-v")
    fi

    # Actual curl command to do DELETE operation on s3 and delete object
    local response
    response=$(curl -s "${curl_options[@]}" -o /dev/null -w "%{http_code}" -X DELETE \
    -H "Host: ${bucket}.${endpoint}" \
    -H "Date: ${dateValue}" \
    -H "Authorization: AWS ${AWS_ACCESS_KEY_ID}:${signature_hash}" \
    -w 'HTTP Response Code: %{response_code}' \
    "https://${bucket}.${endpoint}/${object_to_delete}")

    # Extract the HTTP Response Code from the response (last 3 characters)
    local status_code
    local status_code=${response: -3}

    # Check if the Response Code is critical
    check_status_code "$status_code"

    # Check the Response Code and report the result
    if [ "$status_code" -eq 200 ] || [ "$status_code" -eq 201 ] || [ "$status_code" -eq 204 ]; then
        echo "${object_to_delete} deleted successfully."
        echo "Response Code: $status_code"
    elif [ "$status_code" -eq 400 ]; then
        echo "Response Code: $status_code"
        echo "Bad Request: The server could not understand the request due to invalid syntax."
    elif [ "$status_code" -eq 401 ]; then
        echo "Response Code: $status_code"
        echo "Unauthorized: Access credentials are missing or incorrect."
        check_credentials
    elif [ "$status_code" -eq 403 ]; then
        echo "Response Code: $status_code"
        echo "Forbidden: The credentials provided do not grant access to the resource."
        check_credentials
    elif [ "$status_code" -eq 404 ]; then
        echo "Response Code: $status_code"
        echo "Not Found: The requested object to delete could not be found on the server."
    elif [ "$status_code" -eq 429 ]; then
        echo "Response Code: $status_code"
        echo "Too Many Requests: The user has sent too many requests in a given amount of time."
    elif [ "$status_code" -eq 500 ]; then
        echo "Response Code: $status_code"
        echo "Internal Server Error: The server encountered an unexpected condition that prevented it from fulfilling the request."
    elif [ "$status_code" -eq 501 ]; then
        echo "Response Code: $status_code"
        echo "Not Implemented: The server does not support the functionality required to fulfill the request."
    elif [ "$status_code" -eq 502 ]; then
        echo "Response Code: $status_code"
        echo "Bad Gateway: The server was acting as a gateway or proxy and received an invalid response."
    elif [ "$status_code" -eq 503 ]; then
        echo "Response Code: $status_code"
        echo "Service Unavailable: The server cannot handle the request due to a temporary overloading or maintenance."
    elif [ "$status_code" -eq 504 ]; then
        echo "Response Code: $status_code"
        echo "Gateway Timeout: The server was acting as a gateway or proxy and did not receive a timely response."
    else
        echo "Unknown error. Response Code: $status_code"
    fi
}

# Function to delete an S3 bucket
function delete_bucket() {
    local bucket="$1"
    local dateValue
    dateValue=$(date -R)
    local signature_string="DELETE\n\n\n${dateValue}\n/${bucket}/"

    # Prepare signature hash to be sent in Authorization header
    local signature_hash
    signature_hash=$(echo -en "${signature_string}" | openssl sha1 -hmac "${AWS_SECRET_ACCESS_KEY}" -binary | base64)

    # Prepare curl options based on the ssl value
    local curl_options=()
    if [ "$ssl" == "false" ]; then
        curl_options+=("-k")
    fi

    if [ "$verbose" == "true" ]; then
        curl_options+=("-v")
    fi

    # Actual curl command to do DELETE operation on s3 and delete bucket
    local response
    response=$(curl -s "${curl_options[@]}" -o /dev/null -w "%{http_code}" -X DELETE \
    -H "Host: ${bucket}.${endpoint}" \
    -H "Date: ${dateValue}" \
    -H "Authorization: AWS ${AWS_ACCESS_KEY_ID}:${signature_hash}" \
    -w 'HTTP Response Code: %{response_code}' \
    "https://${bucket}.${endpoint}/")

    # Extract the HTTP Response Code from the response (last 3 characters)
    local status_code=${response: -3}

    # Check if the Response Code is critical
    check_status_code "$status_code"

    # Check the Response Code and report the result
    if [ "$status_code" -eq 204 ]; then
        echo "The bucket ${bucket} was deleted successfully."
        echo "Response Code: $status_code"
    elif [ "$status_code" -eq 400 ]; then
        echo "Response Code: $status_code"
        echo "Bad Request: The server could not understand the request due to invalid syntax."
    elif [ "$status_code" -eq 401 ]; then
        echo "Response Code: $status_code"
        echo "Unauthorized: Access credentials are missing or incorrect."
        check_credentials
    elif [ "$status_code" -eq 403 ]; then
        echo "Response Code: $status_code"
        echo "Forbidden: The credentials provided do not grant access to the resource."
        check_credentials
    elif [ "$status_code" -eq 404 ]; then
        echo "Response Code: $status_code"
        echo "Not Found: The bucket to delete could not be found on the server."
    elif [ "$status_code" -eq 409 ]; then
        echo "Response Code: $status_code"
        echo "Conflict: The bucket could not be deleted because it is not empty."
    elif [ "$status_code" -eq 429 ]; then
        echo "Response Code: $status_code"
        echo "Too Many Requests: The user has sent too many requests in a given amount of time."
    elif [ "$status_code" -eq 500 ]; then
        echo "Response Code: $status_code"
        echo "Internal Server Error: The server encountered an unexpected condition that prevented it from fulfilling the request."
    elif [ "$status_code" -eq 501 ]; then
        echo "Response Code: $status_code"
        echo "Not Implemented: The server does not support the functionality required to fulfill the request."
    elif [ "$status_code" -eq 502 ]; then
        echo "Response Code: $status_code"
        echo "Bad Gateway: The server was acting as a gateway or proxy and received an invalid response."
    elif [ "$status_code" -eq 503 ]; then
        echo "Response Code: $status_code"
        echo "Service Unavailable: The server cannot handle the request due to a temporary overloading or maintenance."
    elif [ "$status_code" -eq 504 ]; then
        echo "Response Code: $status_code"
        echo "Gateway Timeout: The server was acting as a gateway or proxy and did not receive a timely response."
    else
        echo "Unknown error. Response Code: $status_code"
    fi
}

# Function to parse command-line arguments
parse_arguments() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --list)
                list_flag=true
                shift ;;
            --upload)
                upload_flag=true
                shift ;;
            --download)
                download_flag=true
                shift ;;
            --delete)
                delete_flag=true
                shift ;;
            --bucket=*)
                bucket="${1#*=}"
                shift ;;
            --object=*)
                object_name="${1#*=}"
                shift ;;
            --file=*)
                file_to_upload="${1#*=}"
                shift ;;
            --force)
                force_download=true
                shift ;;
            --head)
                head_flag=true
                shift ;;
            --id=*)
                profile="${1#*=}"
                shift ;;
            --endpoint=*)
                endpoint="${1#*=}"
                shift ;;
            --no-ssl)
                ssl=false
                shift ;;
            --verbose)
                verbose=true
                shift ;;
            --contenttype=*)
                content_type="${1#*=}"
                shift ;;
            --help)
                _usage
                exit 0 ;;
            *)
                echo "Unknown option: $1"
                exit 1 ;;
        esac
    done
}

# Check which operation to perform
s3curl_operation() {

    # Make sure default env is set
    config_setup

    # Operation decisioning
    if [ -n "$head_flag" ]; then
        if [ -z "$bucket" ]; then
            echo "Error"
            echo "Usage: $0 --head --id=prod --endpoint=s3.amazonaws.com --bucket=[bucket_name] or $0 --head --bucket=[bucket_name] --object=[s3_object]"
            exit 1
        elif [ -z "$object_name" ]; then
            head_bucket "$bucket"
        else
            head_object "$bucket" "$object_name"
        fi
    elif [ -n "$list_flag" ]; then
        if [ -z "$bucket" ]; then
            echo "Error"
            echo "Usage: $0 --list --id=prod --endpoint=s3.amazonaws.com --bucket=[bucket_name]"
            exit 1
        fi
        list_objects "$bucket"
    elif [ -n "$upload_flag" ]; then
        if [ -z "$file_to_upload" ] || [ -z "$bucket" ]; then
            echo "Error"
            echo "Upload Usage: $0 --upload --id=prod --endpoint=s3.amazonaws.com --bucket=[bucketname] --file=[local_file] [--object=[s3_object]]"
            exit 1
        fi
        upload_file "$file_to_upload" "$bucket" "$object_name"
    elif [ -n "$download_flag" ]; then
        if [ -z "$object_name" ] || [ -z "$bucket" ]; then
            echo "Error"
            echo "Download Usage: $0 --download --id=prod --endpoint=s3.amazonaws.com --bucket=[bucket_name] --object=[s3_object] [--file=[local_file]]"
            exit 1
        fi
        download_object "$object_name" "$file_to_download" "$bucket"
    elif [ -n "$delete_flag" ]; then
        if [ -n "$bucket" ] && [ -n "$object_name" ]; then
            delete_object "$object_name" "$bucket"
        elif [ -n "$bucket" ] && [ -z "$object_name" ]; then
            delete_bucket "$bucket"
        else
            echo "Error: Insufficient arguments for delete operation."
            _usage
            exit 1
        fi
    else
        _usage
        exit 1
    fi
}

# Parse command-line arguments
parse_arguments "$@"

# Main Operation
s3curl_operation
