/**
 * S3 migration script
 *
 * Use this script to migrate all buckets and files from one S3 server to another.
 *
 * Author: Lawrence Cherone
 */

// Check if dependencies are installed, and install if necessary
function installDependencies() {
    try {
        require.resolve('aws-sdk')
    } catch (error) {
        console.log('Installing required dependencies...')
        const { spawnSync } = require('child_process')
        spawnSync('npm', ['install', 'aws-sdk'], { stdio: 'inherit' })
        console.log('Dependencies installed.')
    }
}

// Install required dependencies
installDependencies()

const AWS = require('aws-sdk')
const HOSTS = {
    from: {
        ip: 'old-server.example.com',
        port: 443,
        useSSL: true,
        access_key: 'minio-access_key',
        access_secret: 'minio-access_secret',
        region: 'eu-west-2'
    },
    to: {
        ip: 'new-server.example.com',
        port: 443,
        useSSL: true,
        access_key: 'minio-access_key',
        access_secret: 'minio-access_secret',
        region: 'eu-west-2'
    }
}

//
const clients = {
    from: new AWS.S3({
        endpoint: HOSTS.from.ip,
        port: HOSTS.from.port,
        useSSL: HOSTS.from.useSSL,
        accessKeyId: HOSTS.from.access_key,
        secretAccessKey: HOSTS.from.access_secret,
        region: HOSTS.from.region,
        signatureVersion: 'v4'
    }),
    to: new AWS.S3({
        endpoint: HOSTS.to.ip,
        port: HOSTS.to.port,
        useSSL: HOSTS.to.useSSL,
        accessKeyId: HOSTS.to.access_key,
        secretAccessKey: HOSTS.to.access_secret,
        region: HOSTS.to.region,
        signatureVersion: 'v4'
    })
}

//
async function listBuckets(host = '') {
    try {
        const response = await clients[host].listBuckets().promise()
        return response.Buckets ? response.Buckets.map(bucket => bucket.Name) : []
    } catch (error) {
        console.error(error)
        return []
    }
}

//
async function listObjects(host = '', bucket = '', prefix = '', recursive = false, startAfter = '') {
    try {
        const params = {
            Bucket: bucket,
            Prefix: prefix,
            Recursive: recursive,
            StartAfter: startAfter
        }
        const response = await clients[host].listObjectsV2(params).promise()
        return response.Contents ? response.Contents : []
    } catch (error) {
        console.error(error)
        return []
    }
}

// Recursive list to work around <= 1000 file list limit
async function listObjectsAll(host = '', bucket = '', prefix = '', recursive = false, startAfter = '') {
    let files = await listObjects(host, bucket, prefix, recursive, startAfter)
    if (files.length === 1000) {
        let startAfter = files[files.length - 1].Key
        return files.concat(await listObjectsAll(host, bucket, prefix, recursive, startAfter))
    } else {
        return files
    }
}

//
async function stream(bucket = '', prefix = '') {
    try {
        const getObjectParams = {
            Bucket: bucket,
            Key: prefix
        }
        const getObjectResponse = await clients.from.getObject(getObjectParams).promise()
        const putObjectParams = {
            Bucket: bucket,
            Key: prefix,
            Body: getObjectResponse.Body
        }
        await clients.to.putObject(putObjectParams).promise()
        console.log('File copied: [%s]: %s', bucket, prefix)
        return true
    } catch (error) {
        console.log('File not copied: [%s]: %s - %s', bucket, prefix, error)
        return false
    }
}

//
(async function () {
    try {
        // Get buckets
        for (const bucket of await listBuckets('from')) {
            // Create bucket
            try {
                await clients.to.createBucket({ Bucket: bucket }).promise()
                console.log('Bucket created: [%s]', bucket)
            } catch {
                console.log('Bucket exists: [%s]', bucket)
            }

            // Migrate files
            for (const file of await listObjectsAll('from', bucket, '', true))
                await stream(bucket, file.Key)
        }
    } catch (error) {
        console.error(error)
    }
})()
