# api-support-matrix

`s3-api-matrix.sh` runs every operation in the S3 API support matrix against
one endpoint with one set of credentials, and records whether each one is
supported, blocked or rejected. One run fills one column of the matrix.

It covers 79 tests: the operations in the original matrix, plus object,
multipart, Object Lock, presigned URL and IBM COS protection calls that were
missing from it.

## Requirements

- AWS CLI v2 (v1 works, but lacks some newer commands)
- python3, curl and openssl (all present on RHEL 8 and macOS)

## Running it

Edit the settings at the top of the script, or set them for one run as
`NAME=value`, before or after the command:

```bash
./s3-api-matrix.sh
./s3-api-matrix.sh LABEL="rw key" BUCKET=my-bucket LOCK_BUCKET=my-lock-bucket
./s3-api-matrix.sh --help
```

| Setting | Default | Meaning |
| --- | --- | --- |
| `ENDPOINT` | `https://3site-obj-wip4.nam.nsroot.net` | S3 endpoint |
| `CA_BUNDLE` | `$HOME/CitiInternalCAChain_PROD.pem` | CA file; empty uses the system store |
| `PROFILE` | `default` | `~/.aws` profile; empty uses environment variables |
| `REGION` | `us-east-1` | Signing region |
| `LABEL` | `IBM COS container mode` | A name for the run, used in the file names and the summary; it changes nothing that is tested |
| `BUCKET` | `justin-retention-testing` | Existing bucket for object, multipart and read tests |
| `LOCK_BUCKET` | empty | Existing Object Lock bucket, used only when a scratch one can't be created |
| `CREATE_SCRATCH_BUCKETS` | `true` | Create temporary buckets for the bucket-level write tests |
| `MUTATE_EXISTING_BUCKET` | `false` | Without a scratch bucket, run the write tests that can put `BUCKET` back exactly as found |
| `TEST_IBM_PROTECTION` | `false` | Send `PUT ?protection` to the scratch bucket (can't be undone on that bucket) |
| `CHECKSUM_MODE` | empty | `when_required` for stores that reject the newer CLI's CRC checksums |
| `OUT_DIR` | `./s3-matrix-results` | Where the CSV and log go |

Results depend on the credentials. Run once with an application (READ/WRITE)
key and once with an owner or admin key, with a different `LABEL` each time.

Two things to check in every run:

- **Whose bucket the write tests ran on.** If the credentials can create a
  bucket (B02), the bucket-level write tests (B09 to B37) run on that scratch
  bucket, which the credentials own. That shows what an owner can do. To see
  what they can do on a provisioned bucket, run with
  `CREATE_SCRATCH_BUCKETS=false MUTATE_EXISTING_BUCKET=true`.
- **Whether the Object Lock tests ran.** Where COS won't create an Object Lock
  bucket through the API (L00 "not supported", as in container mode), set
  `LOCK_BUCKET` to an existing Object Lock bucket, or L02 to L10 are skipped.

## Output

Each test prints one line, and the run writes two files to `OUT_DIR`:

- `s3-matrix-<label>-<time>.csv`: one row per test, with `id`, `scope`,
  `operation`, `api`, `matrix_value`, `result`, `error_code`, `detail` and
  `bucket`. Sort it by `id` and paste `matrix_value` into the matrix column.
- `s3-matrix-<label>-<time>.log`: every command, response and error, for
  checking a result.

| Matrix value | Meaning |
| --- | --- |
| Supported | The call worked, or answered "nothing configured" (for example `NoSuchCORSConfiguration`) |
| Blocked | 403 AccessDenied for these credentials |
| Not supported | 501 NotImplemented, 405, or an error saying the feature isn't supported |
| Suspect | The call returned 2xx, but the response wasn't what that API returns, or a read-back didn't show the change. The server probably ignored the subresource and did something else. A write whose read-back is itself denied stays Supported, marked "not verified". |
| Error | Any other failure; see `detail` and the log |
| Unverified | Skipped; `detail` says why |

A few tests count an expected error as Supported, because the error shows the
server understood the request. For example, `RestoreObject` on a STANDARD
object returns `InvalidObjectState`. Test L09 is reversed: a refused delete of
a version under retention means the lock is enforced.

## What it changes

- **Scratch buckets.** `s3matrix-<time>-a` gets the bucket-level write tests,
  and `s3matrix-<time>-lock` (Object Lock enabled) gets the retention and legal
  hold tests. Both are emptied and deleted at the end, and the deletes are
  recorded as B41 and L11.
- **`BUCKET`.** Object tests write under the prefix `s3matrix-<time>/` and
  delete what they wrote. In an Object Lock bucket, those objects stay until
  their retention ends. The summary lists anything left behind.
- **Existing bucket, when `MUTATE_EXISTING_BUCKET=true`.** Each setting is
  read first, and a setting the script can't read is skipped.
  - Versioning, ACL, CORS, policy, tags and public access block are put back
    exactly as found.
  - Lifecycle, website, replication and default encryption are tested only
    when the bucket has none, and removed again afterward.
  - Object Lock configuration is never changed on an existing bucket.
  - `DeletePublicAccessBlock` runs only on the scratch bucket, because on some
    platforms the server ignores the subresource and deletes the bucket
    instead. The script checks the bucket still exists afterward.

## Tests

| IDs | Area |
| --- | --- |
| B01–B41 | Buckets: list, create, head, location, listings, versioning, ACL, CORS, policy, tags, lifecycle, website, public access block, replication, encryption, logging, metrics, notifications, ownership, delete |
| O01–O17 | Objects: put, put with CRC32, head, get, range, by version, copy, object ACL, tags, attributes, restore, presigned GET, delete, multi-delete |
| M01–M07 | Multipart: create, upload part, upload part copy, list parts, complete, abort, list uploads |
| L00–L11 | Object Lock: lock-enabled bucket, lock configuration, legal hold on upload and on existing objects, retention on upload, read, extend, enforcement on delete |
| I01–I03 | IBM COS: read and set `?protection`, `POST ?extendRetention` |
