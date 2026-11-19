# s3-toolkit

Small command-line tools for S3-compatible object storage: clients, copy and
migration scripts, benchmarks and maintenance utilities. Most need only Bash and
curl, s3cmd or the AWS CLI. Each folder is self-contained and has its own README.

## Clients

| Folder | What it does | Was |
| --- | --- | --- |
| [`clients/curl-sigv2/`](clients/curl-sigv2) | Bash and curl client for list, head, upload, download and delete with V2 signatures, one API call per function. | `s3curl` |
| [`clients/curl-sigv2-single-file/`](clients/curl-sigv2-single-file) | The earlier single-file version of that client; only curl is needed. Its `macos` branch is kept as `archive/s3curl.sh/macos`. | `s3curl.sh` |
| [`clients/curl-sigv4/`](clients/curl-sigv4) | Bash and curl client for GET, PUT, DELETE and LIST with V4 signatures. | `s4curl` |

## Copy and migration

| Folder | What it does | Was |
| --- | --- | --- |
| [`copy/s3cmd-bucket-copy/`](copy/s3cmd-bucket-copy) | Copies objects between buckets with s3cmd. | `s3copy` |
| [`copy/copy-toolkit/`](copy/copy-toolkit) | Copy tools in Bash, Java and Python, plus COSBench, s5cmd copies, a retention strategy and s3-drive. | `s3-copy-tools` |
| [`migration/awscli-bucket-migration/`](migration/awscli-bucket-migration) | Bucket-to-bucket migration with the AWS CLI: existence checks, metadata copy and MD5 comparison. | `s3migrationtool` |

## Benchmarks

| Folder | What it does | Was |
| --- | --- | --- |
| [`benchmarks/warp/`](benchmarks/warp) | MinIO warp benchmark setup, packages and results. | `warp` |
| [`benchmarks/warp-runner/`](benchmarks/warp-runner) | Bash script that drives warp for upload, download, delete and list performance tests, configured with `config.json`. | `warp-testing` |

## Utilities

| Folder | What it does | Was |
| --- | --- | --- |
| [`utils/s3cmd-ping-speed-cleanup/`](utils/s3cmd-ping-speed-cleanup) | s3cmd scripts that time each accessor's responses, run speed tests and delete buckets. | `s3-tools` |

## History

This repository was `s3-tools`. The other repositories listed above were merged
in with their full commit history. Each one's commits sit behind its
"Merge <repo> into <folder>/" commit; view them with `git log <that merge commit>^2`.
Related projects kept separate: `s3retention` (bucket migration that preserves
retention metadata) and `s3tests` (conformance test suite).
