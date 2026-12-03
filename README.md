# s3-toolkit

Small command-line tools for S3-compatible object storage: clients, benchmarks
and maintenance scripts. Most need only Bash and curl or s3cmd. Each folder is
self-contained and has its own README.

## Clients

| Folder | What it does | Was |
| --- | --- | --- |
| [`clients/curl-sigv2/`](clients/curl-sigv2) | Bash and curl client for list, head, upload, download and delete with V2 signatures, one API call per function. | `s3curl` |
| [`clients/curl-sigv2-single-file/`](clients/curl-sigv2-single-file) | The earlier single-file version of that client; only curl is needed. Its `macos` branch is kept as `archive/s3curl.sh/macos`. | `s3curl.sh` |
| [`clients/curl-sigv4/`](clients/curl-sigv4) | Bash and curl client for GET, PUT, DELETE and LIST with V4 signatures. | `s4curl` |

## Compatibility

| Folder | What it does | Was |
| --- | --- | --- |
| [`api-support-matrix/`](api-support-matrix) | Bash script that runs each S3 API in the support matrix against an endpoint and records Supported, Blocked or Not supported for each, as a CSV. | new |

## Benchmarks

| Folder | What it does | Was |
| --- | --- | --- |
| [`benchmarks/warp/`](benchmarks/warp) | MinIO warp benchmark setup, packages and results. | `warp` |
| [`benchmarks/warp-runner/`](benchmarks/warp-runner) | Bash script that drives warp for upload, download, delete and list performance tests, configured with `config.json`. | `warp-testing` |

## Maintenance

| Folder | What it does | Was |
| --- | --- | --- |
| [`s3cmd-ping-speed-cleanup/`](s3cmd-ping-speed-cleanup) | s3cmd scripts that time each accessor's responses, run speed tests and delete buckets. | `s3-tools` |

## History

This repository was `s3-tools`. The other repositories listed above were merged
in with their full commit history. Each one's commits sit behind its
"Merge … into …" commit; view them with `git log <that merge commit>^2`.

Copy and migration tools live in [s3-migration-tools](https://github.com/EquipSunglasses/s3-migration-tools),
and the conformance test suite is [s3tests](https://github.com/EquipSunglasses/s3tests).
