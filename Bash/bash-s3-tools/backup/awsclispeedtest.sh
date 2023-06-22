#! /bin/bash
#Author : Kiran Murugulla
#Description : Script to create an asset and upload binary from local machine into an S3 bucket

usage="Usage: s3-cp-speed-test.sh bucketname filepath \n"
BUCKET=$1
FILE=$2
if [ ! $# -eq 2 ] ; then
echo -e "$usage"
exit 2
fi

echo -e "Starting Copy $FILE into s3 bucket $BUCKET"
FILESIZE=$(stat -c%s "$FILE")
#echo "Size of $FILENAME = $FILESIZE bytes."
START_TIME=$SECONDS
aws s3 cp $FILE s3://$BUCKET
ELAPSED_TIME=$(($SECONDS - $START_TIME))
echo -e "Completed uploading binaries ."
echo -e " File $FILE of size $FILESIZE bytes copied to s3 Bucket $BUCKET in : $(($ELAPSED_TIME/60)) min $(($ELAPSED_TIME%60)) sec \n"
echo ""
#Verify the file uploaded
echo -e "Verifying the File Copied over correctlly - S3 Listing "
echo ""
aws s3 ls s3://$BUCKET/$FILE
echo ""