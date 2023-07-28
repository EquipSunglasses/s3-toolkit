#!/bin/bash

# This application calculates SHA-256 Hashes or ETag Hashes for objects that are standard MD5 or have been uploaded with Multi-Part-Upload (MPU)
# Requires xxd md5sum sha256sum
# If using ETag, only 2 arguments are needed, but it accepts 3
# If only the file is provided, it assumes no parts and defaults to an MD5 Hash

set -euo pipefail

# Check if minimum number of arguments is provided
if [ $# -lt 2 ]; then
    echo "Error: Missing arguments"
    echo "Usage: $0 etag file [partSizeInMb]"
    echo "Usage: $0 sha256 file"
    exit 1
fi

# Check if the specified file exists
if [ ! -f "$2" ]; then
    echo "Error: File '$2' not found."
    exit 1
fi

# Calculate ETags for standard MD5 or hexdigest MD5
etag() {
        file=$1
        partSizeInMb=${2:-1}  # if $2 is unbound or null, default to 1

        # Validate if the partSizeInMb is an integer 
        if [[ ! "$partSizeInMb" =~ ^[0-9]+$ ]]; then
            echo "Error: partSizeInMb must be an integer."
            exit 1
        fi

        # Check if partSizeInMb is 0 and set it to 1 if true
        if [ "$partSizeInMb" -eq 0 ]; then
            partSizeInMb=1
        fi

        partSizeInB=$((partSizeInMb * 1024 * 1024))
        fileSizeInB=$(du -b "$file" | cut -f 1)
        parts=$((fileSizeInB / partSizeInB))

        if [[ $((fileSizeInB % partSizeInB)) -gt 0 ]]; then 
            parts=$((parts + 1))
        fi

        checksumfile=$(mktemp -t s3md5.XXXXXXXXXXXXX) || { echo "Error: Failed to create temp file."; exit 1; }

        dd bs=1M count="$partSizeInMb" if="$file" 2> /dev/null | md5sum >> "$checksumfile"
        
        # If only 0/1 part is present, do not include it as it is just the MD5
        if [ "$parts" -eq 1 ] || [ "$parts" -eq 0 ]; then
            etag=$(md5sum "$file" | awk '{print $1}')
        else
            etag=$(echo "$(xxd -r -p "$checksumfile" | md5sum | awk '{print $1}')-$parts" | sed 's/ --/-/')
        fi
        
         # Print the ETag checksum to the terminal
        echo -e "${etag}"

        # Clean up
        rm -f "$checksumfile"
}

# Calculate the SHA256 checksum of the file
sha256() {
        file=$1
        # Only print SHA-256 Hash
        sha256=$(sha256sum "$file" | awk '{print $1}')

        # Print the SHA256 checksum to the terminal
        echo -e "$sha256"
}

# Switch based on the operation
case $1 in
    etag)
        etag "$2" "${3:-1}"
        ;;
    sha256)
        sha256 "$2"
        ;;
    *)
        echo "Error: Unknown operation '$1'."
        echo "Usage: $0 etag file [partSizeInMb]"
        echo "Usage: $0 sha256 file"
        exit 1
        ;;
esac
