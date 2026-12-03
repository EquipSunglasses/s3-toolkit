#!/usr/bin/env bash
# s3-api-matrix.sh - which S3 APIs does an endpoint support, block, or reject?
#
# Runs each operation in the S3 API support matrix against one endpoint with
# one set of credentials and records the result:
#
#   Supported      the call worked (or answered "nothing configured")
#   Blocked        403 AccessDenied for these credentials
#   Not supported  501 NotImplemented / 405 / "not supported"
#   Suspect        2xx, but the response is not what that API returns
#                  (the server ignored the subresource and did something else)
#   Error          any other failure; see the detail column and the log
#   Unverified     skipped (no scratch bucket, unsafe on a real bucket, ...)
#
# Results depend on the credentials: run once with an application
# (READ/WRITE) key and once with an owner/admin key, and set LABEL so each
# run names the matrix column it fills.
#
# Safety
#   * Bucket-level write tests run on a scratch bucket the script creates and
#     deletes. Without one they are skipped, unless MUTATE_EXISTING_BUCKET=true,
#     which runs only the ones that can put BUCKET back exactly as found: a
#     setting that can't be read first is skipped; lifecycle, website,
#     replication and encryption are tested only when the bucket has none;
#     Object Lock configuration and DeletePublicAccessBlock never run there.
#   * Object tests write under a unique key prefix in BUCKET and delete what
#     they wrote. In an Object Lock bucket those objects stay until their
#     retention ends; the script lists anything it could not delete.
#
# Needs: AWS CLI (v2 recommended), python3 (raw IBM COS requests, JSON),
# curl (presigned URL test), openssl.

########################## settings ##########################
# Edit these, or override any of them for one run, before or after the command:
#   ./s3-api-matrix.sh BUCKET=other-bucket LABEL="vault mode"
#   BUCKET=other-bucket LABEL="vault mode" ./s3-api-matrix.sh

SETTINGS="ENDPOINT CA_BUNDLE PROFILE REGION LABEL BUCKET LOCK_BUCKET CREATE_SCRATCH_BUCKETS MUTATE_EXISTING_BUCKET TEST_IBM_PROTECTION PREFIX CHECKSUM_MODE OUT_DIR"
for arg in "$@"; do
  name=${arg%%=*}
  case "$arg" in
    -h|--help) sed -n '2,/^#####/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *=*) case " $SETTINGS " in
           *" $name "*) printf -v "$name" '%s' "${arg#*=}"; export "${name?}" ;;
           *) echo "unknown setting: $name (settings: $SETTINGS)" >&2; exit 2 ;;
         esac ;;
    *) echo "unexpected argument: $arg (use NAME=value; settings: $SETTINGS)" >&2; exit 2 ;;
  esac
done

ENDPOINT="${ENDPOINT-https://3site-obj-wip4.nam.nsroot.net}"
CA_BUNDLE="${CA_BUNDLE-$HOME/CitiInternalCAChain_PROD.pem}"  # empty = system CA store
PROFILE="${PROFILE-default}"            # ~/.aws profile; empty = env vars / default chain
REGION="${REGION-us-east-1}"
LABEL="${LABEL-IBM COS container mode}" # matrix column this run fills (used in file names)

BUCKET="${BUCKET-justin-retention-testing}"  # existing bucket for object, multipart and read tests
LOCK_BUCKET="${LOCK_BUCKET-}"           # existing Object Lock bucket, used only if a scratch
                                        # Object Lock bucket can't be created

CREATE_SCRATCH_BUCKETS="${CREATE_SCRATCH_BUCKETS-true}"  # temporary buckets for bucket-level writes
MUTATE_EXISTING_BUCKET="${MUTATE_EXISTING_BUCKET-false}" # no scratch bucket: run the write tests
                                        # that can put BUCKET back exactly as found
TEST_IBM_PROTECTION="${TEST_IBM_PROTECTION-false}"       # PUT ?protection on the scratch bucket
                                        # (IBM COS; protection can't be removed)
PREFIX="${PREFIX-s3matrix}"             # key prefix and scratch bucket name prefix
CHECKSUM_MODE="${CHECKSUM_MODE-}"       # "" = CLI default; "when_required" for stores that
                                        # reject the newer CLI's CRC checksums
OUT_DIR="${OUT_DIR-./s3-matrix-results}"
##############################################################

set -u
export AWS_EC2_METADATA_DISABLED=true AWS_PAGER=""
[ -n "$CHECKSUM_MODE" ] && export AWS_REQUEST_CHECKSUM_CALCULATION="$CHECKSUM_MODE" \
                                 AWS_RESPONSE_CHECKSUM_VALIDATION="$CHECKSUM_MODE"

STAMP=$(date -u +%Y%m%d%H%M%S)
KP="$PREFIX-$STAMP"                       # key prefix for test objects
SLUG=$(printf '%s' "$LABEL" | tr -cs 'A-Za-z0-9' '-' | sed 's/^-//;s/-$//')
TMP=$(mktemp -d)
mkdir -p "$OUT_DIR"
CSV="$OUT_DIR/s3-matrix-${SLUG:-run}-$STAMP.csv"
LOG="$OUT_DIR/s3-matrix-${SLUG:-run}-$STAMP.log"

AWS=(aws --endpoint-url "$ENDPOINT" --region "$REGION" --output json)
[ -n "$PROFILE" ] && AWS+=(--profile "$PROFILE")
[ -n "$CA_BUNDLE" ] && AWS+=(--ca-bundle "$CA_BUNDLE")

if [ -t 1 ]; then C_OK=$'\e[32m'; C_BAD=$'\e[31m'; C_WARN=$'\e[33m'; C_DIM=$'\e[2m'; C_END=$'\e[0m'
else C_OK=""; C_BAD=""; C_WARN=""; C_DIM=""; C_END=""; fi

declare -A COUNT=()
SB=""      # scratch bucket
LB=""      # scratch Object Lock bucket
OUT=""     # stdout of the last aws call
RESULT=""; CODE=""; DETAIL=""; RB_FAILED=""

for tool in aws python3 curl openssl; do
  command -v "$tool" >/dev/null || { echo "missing required tool: $tool" >&2; exit 2; }
done
[ -n "$CA_BUNDLE" ] && [ ! -r "$CA_BUNDLE" ] && { echo "CA_BUNDLE not readable: $CA_BUNDLE" >&2; exit 2; }
if [ -n "$PROFILE" ] && ! aws configure list --profile "$PROFILE" >/dev/null 2>&1; then
  echo "profile '$PROFILE' not found in ~/.aws/credentials or ~/.aws/config" >&2
  echo "profiles: $(aws configure list-profiles 2>/dev/null | tr '\n' ' ')" >&2
  exit 2
fi

# ---------------------------------------------------------------- helpers

csv_row() {
  local out="" f
  for f in "$@"; do f=${f//\"/\"\"}; out+="\"$f\","; done
  printf '%s\n' "${out%,}"
}

matrix_value() {
  case "$1" in
    SUPPORTED|SUPPORTED_EMPTY) echo "Supported" ;;
    BLOCKED) echo "Blocked" ;;
    NOT_SUPPORTED) echo "Not supported" ;;
    SUSPECT) echo "Suspect" ;;
    SKIPPED) echo "Unverified" ;;
    *) echo "Error" ;;
  esac
}

# record ID SCOPE OPERATION API BUCKET RESULT CODE DETAIL
record() {
  local mv color
  mv=$(matrix_value "$6")
  csv_row "$1" "$2" "$3" "$4" "$mv" "$6" "$7" "$8" "$5" >>"$CSV"
  COUNT[$mv]=$(( ${COUNT[$mv]:-0} + 1 ))
  case "$mv" in Supported) color=$C_OK ;; Unverified) color=$C_DIM ;; Blocked|Suspect) color=$C_WARN ;; *) color=$C_BAD ;; esac
  # each line is printed when the next one arrives, so a failed read-back check can still replace it
  flush
  PENDING=$(printf '%-4s %s%-13s%s %-38s %s' "$1" "$color" "$mv" "$C_END" "$4" "${8:0:110}")
}
PENDING=""
flush() { [ -n "$PENDING" ] && printf '%s\n' "$PENDING"; PENDING=""; }

# Every test: ID|scope|operation|S3 API call. Used for skipped tests and --list.
CATALOG='
B01|Bucket|List buckets|ListBuckets
B02|Bucket|Create a new bucket|CreateBucket
B03|Bucket|Check a bucket exists|HeadBucket
B04|Bucket|Retrieve regional cluster data parameters|GetBucketLocation
B05|Bucket|List objects (v1)|ListObjects
B06|Bucket|List objects (v2)|ListObjectsV2
B07|Bucket|List versioned objects in a bucket|ListObjectVersions
B08|Bucket|Check if versioning is enabled on a bucket|GetBucketVersioning
B09|Bucket|Set up a bucket for versioning|PutBucketVersioning
B10|Bucket|Retrieve the access control list for a bucket|GetBucketAcl
B11|Bucket|Create an access control list for a bucket|PutBucketAcl
B12|Bucket|List the CORS configuration for a bucket|GetBucketCors
B13|Bucket|Create a cross-origin resource sharing configuration for a bucket|PutBucketCors
B14|Bucket|Delete any cross-origin resource sharing configuration for a bucket|DeleteBucketCors
B15|Bucket|Retrieve the bucket policy|GetBucketPolicy
B16|Bucket|Set a bucket policy|PutBucketPolicy
B17|Bucket|Delete a bucket policy|DeleteBucketPolicy
B18|Bucket|Retrieve bucket tags|GetBucketTagging
B19|Bucket|Add tags to a bucket|PutBucketTagging
B20|Bucket|Delete tags from a bucket|DeleteBucketTagging
B21|Bucket|Retrieve a bucket lifecycle configuration|GetBucketLifecycleConfiguration
B22|Bucket|Create a bucket lifecycle configuration|PutBucketLifecycleConfiguration
B23|Bucket|Delete a bucket lifecycle configuration|DeleteBucketLifecycle
B24|Bucket|Retrieve a bucket website configuration|GetBucketWebsite
B25|Bucket|Create a bucket website configuration|PutBucketWebsite
B26|Bucket|Delete a bucket website configuration|DeleteBucketWebsite
B27|Bucket|Get public access block bucket|GetPublicAccessBlock
B28|Bucket|Put public access block bucket|PutPublicAccessBlock
B29|Bucket|Delete a public access block bucket|DeletePublicAccessBlock
B30|Bucket|Retrieve a bucket replication configuration|GetBucketReplication
B31|Bucket|Delete a bucket replication configuration|DeleteBucketReplication
B32|Bucket|Retrieve default bucket encryption|GetBucketEncryption
B33|Bucket|Set default bucket encryption|PutBucketEncryption
B34|Bucket|Delete default bucket encryption|DeleteBucketEncryption
B35|Bucket|Retrieve bucket logging|GetBucketLogging
B36|Bucket|Configure standard platform logging pipelines|PutBucketLogging
B37|Bucket|Configure storage group metric rules|PutBucketMetricsConfiguration
B38|Bucket|Retrieve bucket notifications|GetBucketNotificationConfiguration
B39|Bucket|Retrieve object ownership controls|GetBucketOwnershipControls
B41|Bucket|Delete a bucket|DeleteBucket
O01|Object|Add an object to a bucket|PutObject
O02|Object|Retrieve object metadata without the content|HeadObject
O03|Object|Retrieve an object from a bucket|GetObject
O04|Object|Retrieve a byte range of an object|GetObject (Range)
O05|Object|Retrieve a specific object version|GetObject (versionId)
O06|Object|Copy an object to another location|CopyObject
O07|Object|Retrieve the access control list for an object|GetObjectAcl
O08|Object|Set the access control list for an object|PutObjectAcl
O09|Object|Add tags to an object|PutObjectTagging
O10|Object|Retrieve object tags|GetObjectTagging
O11|Object|Delete tags from an object|DeleteObjectTagging
O12|Object|Retrieve object attributes|GetObjectAttributes
O13|Object|Restore an archived object|RestoreObject
O14|Object|Download with a presigned URL|Presigned GET
O15|Object|Remove an object from a bucket|DeleteObject
O16|Object|Delete multiple objects from a bucket|DeleteObjects
O17|Object|Add an object with a CRC32 checksum|PutObject (x-amz-checksum-crc32)
M01|Multipart|Initiate a multipart upload sequence|CreateMultipartUpload
M02|Multipart|Upload a data part within a multipart workflow|UploadPart
M03|Multipart|Copy a part from an existing object|UploadPartCopy
M04|Multipart|List the parts uploaded for a specific active upload|ListParts
M05|Multipart|Finalize and assemble a multipart upload sequence|CompleteMultipartUpload
M06|Multipart|Abort an active multipart upload and clear parts|AbortMultipartUpload
M07|Multipart|List canceled/incomplete multipart uploads for a bucket|ListMultipartUploads
L00|Object Lock|Create a bucket with Object Lock enabled|CreateBucket (Object Lock)
L01|Object Lock|Retrieve the configured Object Lock configuration on a bucket|GetObjectLockConfiguration
L02|Object Lock|Add Object Lock configuration on a bucket|PutObjectLockConfiguration
L03|Object Lock|Add legal hold on new object|PutObject (x-amz-object-lock-legal-hold)
L04|Object Lock|Add legal hold on existing object|PutObjectLegalHold
L05|Object Lock|Get legal hold status on existing object|GetObjectLegalHold
L06|Object Lock|Add an object with retention|PutObject (x-amz-object-lock-mode/retain-until-date)
L07|Object Lock|Retrieve object retention|GetObjectRetention
L08|Object Lock|Extend object retention|PutObjectRetention
L09|Object Lock|Locked version cannot be deleted|DeleteObject (locked version)
L10|Object Lock|Remove legal hold|PutObjectLegalHold (OFF)
L11|Object Lock|Delete the Object Lock bucket|DeleteBucket (Object Lock)
I01|IBM COS|List the protection configuration for a bucket|GetBucketProtectionConfiguration (?protection)
I02|IBM COS|Add protection to a bucket|PutBucketProtectionConfiguration (?protection)
I03|IBM COS|Extend retention on an object (IBM Protect)|POST ?extendRetention
'
cat_field() { # ID FIELD(2=scope 3=operation 4=api)
  awk -F'|' -v id="$1" -v f="$2" '$1==id{print $f; exit}' <<<"$CATALOG"
}
# skip ID REASON [BUCKET] ...  (several IDs: skip_ids REASON BUCKET ID...)
skip() { record "$1" "$(cat_field "$1" 2)" "$(cat_field "$1" 3)" "$(cat_field "$1" 4)" "${3:--}" SKIPPED "" "$2"; }
skip_ids() { local why=$1 b=$2 id; shift 2; for id in "$@"; do skip "$id" "$why" "$b"; done; }

# classify RC ERRFILE OKCODES EXPECT  -> sets RESULT CODE DETAIL
classify() {
  local rc=$1 errf=$2 ok=",$3," expect=$4 msg
  CODE=""; DETAIL=""
  if [ "$rc" -eq 0 ]; then
    if [ -n "$expect" ] && ! grep -q -- "$expect" "$TMP/out"; then
      RESULT=SUSPECT
      DETAIL="succeeded but the response has no $expect; the server may have ignored the subresource"
    else
      RESULT=SUPPORTED
    fi
    return
  fi
  msg=$(grep -m1 -E 'error occurred|Could not connect|SSL|certificate|Unable to locate credentials|timeout|Invalid choice|Unknown options|Parameter validation' "$errf" || tail -n1 "$errf")
  CODE=$(sed -nE 's/.*An error occurred \(([^)]+)\).*/\1/p' <<<"$msg" | head -n1)
  DETAIL=$(sed -E 's/.*when calling the [A-Za-z]+ operation( \(reached max retries: [0-9]+\))?: ?//' <<<"$msg" | tr -d '\r' | cut -c1-200)
  if [ -z "$CODE" ]; then
    case "$msg" in
      *"Could not connect"*|*timeout*) CODE=CONNECT ;;
      *SSL*|*certificate*) CODE=TLS ;;
      *"Unable to locate credentials"*) CODE=NO_CREDENTIALS ;;
      *"Invalid choice"*|*"Unknown options"*) CODE=CLI_TOO_OLD; DETAIL="this AWS CLI lacks the command; use AWS CLI v2" ;;
      *"Parameter validation"*) CODE=CLI_PARAM ;;
      *) CODE=UNKNOWN ;;
    esac
  fi
  if [[ "$ok" == *",$CODE,"* ]]; then
    RESULT=SUPPORTED; DETAIL="answered $CODE, so the API is understood"; return
  fi
  case "$CODE" in
    NoSuchCORSConfiguration|NoSuchLifecycleConfiguration|NoSuchBucketPolicy|NoSuchTagSet|NoSuchTagSetError|\
    ObjectLockConfigurationNotFoundError|ReplicationConfigurationNotFoundError|NoSuchWebsiteConfiguration|\
    NoSuchPublicAccessBlockConfiguration|ServerSideEncryptionConfigurationNotFoundError|\
    OwnershipControlsNotFoundError|NoSuchObjectLockConfiguration|NoSuchBucketLoggingConfiguration)
      RESULT=SUPPORTED_EMPTY; DETAIL="supported, nothing configured ($CODE)" ;;
    AccessDenied|403|Forbidden|AllAccessDisabled)
      RESULT=BLOCKED ;;
    NotImplemented|501|MethodNotAllowed|405|NotSupported|UnsupportedOperation)
      RESULT=NOT_SUPPORTED ;;
    *)
      if grep -qiE 'not (be )?(supported|implemented)|unsupported' <<<"$msg"; then RESULT=NOT_SUPPORTED
      else RESULT=ERROR; fi ;;
  esac
}

# run ID SCOPE OPERATION API BUCKET OKCODES EXPECT -- aws-arguments...
# Returns 0 when the result counts as Supported; the output is left in $OUT.
run() {
  local id=$1 scope=$2 op=$3 api=$4 bkt=$5 ok=$6 expect=$7 rc
  shift 8
  "${AWS[@]}" "$@" >"$TMP/out" 2>"$TMP/err"; rc=$?
  OUT=$(cat "$TMP/out")
  { printf '\n### %s %s  bucket=%s  rc=%s\n+ aws' "$id" "$api" "$bkt" "$rc"; printf ' %q' "$@"; echo
    cat "$TMP/out" "$TMP/err"; } >>"$LOG"
  classify "$rc" "$TMP/err" "$ok" "$expect"
  record "$id" "$scope" "$op" "$api" "$bkt" "$RESULT" "$CODE" "$DETAIL"
  [ "$RESULT" = SUPPORTED ] || [ "$RESULT" = SUPPORTED_EMPTY ]
}

# quiet aws call for setup, verification and cleanup (not recorded)
q() { "${AWS[@]}" "$@" 2>>"$LOG"; }

# readback ARGS...: print the result of a read-back check. It usually runs in a pipe
# (a subshell), so a failed read is recorded in $TMP/rb.failed for verify_fail.
readback() {
  local code
  : >"$TMP/rb.failed"
  if ! "${AWS[@]}" "$@" >"$TMP/rb" 2>"$TMP/rb.err"; then
    code=$(sed -nE 's/.*An error occurred \(([^)]+)\).*/\1/p' "$TMP/rb.err" | head -n1)
    echo "${code:-error}" >"$TMP/rb.failed"
  fi
  cat "$TMP/rb"
}

# downgrade the last recorded test when a read-back check fails
verify_fail() {
  local id=$1 scope=$2 op=$3 api=$4 bkt=$5 why=$6
  sed -i.bak '$d' "$CSV" && rm -f "$CSV.bak"
  COUNT[Supported]=$(( ${COUNT[Supported]:-1} - 1 ))
  PENDING=""
  RB_FAILED=$(cat "$TMP/rb.failed" 2>/dev/null)
  if [ -n "$RB_FAILED" ]; then
    record "$id" "$scope" "$op" "$api" "$bkt" SUPPORTED "" "call succeeded; not verified, the read-back returned $RB_FAILED"
  else
    record "$id" "$scope" "$op" "$api" "$bkt" SUSPECT "" "call succeeded but $why"
  fi
  RB_FAILED=""; : >"$TMP/rb.failed"
}

md5b64() { openssl md5 -binary "$1" | base64; }
utc_plus_days() { python3 -c "import datetime as d,sys;print((d.datetime.now(d.timezone.utc)+d.timedelta(days=float(sys.argv[1]))).strftime('%Y-%m-%dT%H:%M:%SZ'))" "$1"; }
pyjson() { python3 -c "$1" "${@:2}"; }

bucket_exists() { q s3api head-bucket --bucket "$1" >/dev/null 2>&1; }

# config_state BUCKET OUTFILE EXPECT -- aws-args...  -> set | none | unknown
#   set      the setting exists and was saved to OUTFILE
#   none     the server answered "not configured"
#   unknown  blocked, failed, or a response that is not this setting
config_state() {
  local out=$2 expect=$3
  shift 4
  if "${AWS[@]}" "$@" >"$out" 2>"$TMP/cs.err"; then
    if grep -q -- "$expect" "$out"; then echo set; else echo unknown; fi
  else
    cp "$TMP/cs.err" "$TMP/cs.err2"; : >"$TMP/out"
    classify 1 "$TMP/cs.err2" "" ""
    if [ "$RESULT" = SUPPORTED_EMPTY ]; then echo none; else echo unknown; fi
  fi
}

# ------------------------------------------------- raw signed requests (IBM COS)
# Some IBM COS APIs (?protection, ?extendRetention) are not in the AWS CLI,
# so they are sent with a small SigV4 signer using the same credentials.

cat >"$TMP/raw.py" <<'PY'
import datetime, hashlib, hmac, http.client, os, ssl, sys, urllib.parse, re
method, endpoint, bucket, key, query = sys.argv[1:6]
headers = dict(h.split(":", 1) for h in sys.argv[6:])
headers = {k.strip().lower(): v.strip() for k, v in headers.items()}
body = open(os.environ["RAW_BODY"], "rb").read() if os.environ.get("RAW_BODY") else b""
ak, sk = os.environ["RAW_AK"], os.environ["RAW_SK"]
tok, region = os.environ.get("RAW_TOKEN", ""), os.environ.get("RAW_REGION", "us-east-1")
u = urllib.parse.urlsplit(endpoint)
q = lambda s, safe="-_.~": urllib.parse.quote(s, safe=safe)
path = "/" + q(bucket) + ("/" + q(key, safe="-_.~/") if key else "")
pairs = [tuple((p.split("=", 1) + [""])[:2]) for p in query.split("&") if p]
cq = "&".join("%s=%s" % (q(k), q(v)) for k, v in sorted(pairs))
now = datetime.datetime.now(datetime.timezone.utc)
amz, ds = now.strftime("%Y%m%dT%H%M%SZ"), now.strftime("%Y%m%d")
ph = hashlib.sha256(body).hexdigest()
headers.update({"host": u.netloc, "x-amz-date": amz, "x-amz-content-sha256": ph})
if tok:
    headers["x-amz-security-token"] = tok
names = sorted(headers)
ch = "".join("%s:%s\n" % (n, " ".join(headers[n].split())) for n in names)
creq = "\n".join([method, path, cq, ch, ";".join(names), ph])
scope = "%s/%s/s3/aws4_request" % (ds, region)
sts = "\n".join(["AWS4-HMAC-SHA256", amz, scope, hashlib.sha256(creq.encode()).hexdigest()])
h = lambda k, m: hmac.new(k, m.encode(), hashlib.sha256).digest()
k = h(h(h(h(("AWS4" + sk).encode(), ds), region), "s3"), "aws4_request")
headers["authorization"] = "AWS4-HMAC-SHA256 Credential=%s/%s, SignedHeaders=%s, Signature=%s" % (
    ak, scope, ";".join(names), hmac.new(k, sts.encode(), hashlib.sha256).hexdigest())
if u.scheme == "https":
    ca = os.environ.get("RAW_CA") or None
    conn = http.client.HTTPSConnection(u.netloc, context=ssl.create_default_context(cafile=ca), timeout=60)
else:
    conn = http.client.HTTPConnection(u.netloc, timeout=60)
try:
    conn.request(method, path + ("?" + cq if cq else ""), body=body or None, headers=headers)
    r = conn.getresponse()
    data = r.read().decode("utf-8", "replace")
except Exception as e:
    print("An error occurred (CONNECT) when calling the Raw operation: %s" % e, file=sys.stderr)
    sys.exit(1)
sys.stdout.write(data)
if r.status >= 300:
    code = (re.search(r"<Code>([^<]+)</Code>", data) or [None, str(r.status)])[1]
    msg = (re.search(r"<Message>([^<]+)</Message>", data) or [None, r.reason])[1]
    print("An error occurred (%s) when calling the Raw operation: HTTP %d %s" % (code, r.status, msg), file=sys.stderr)
    sys.exit(1)
PY

RAW_READY=""
load_raw_creds() {
  [ -n "$RAW_READY" ] && return 0
  local line k v
  RAW_AK=""; RAW_SK=""; RAW_TOKEN=""
  if aws configure export-credentials ${PROFILE:+--profile "$PROFILE"} --format env-no-export >"$TMP/creds" 2>/dev/null; then
    while IFS= read -r line; do
      k=${line%%=*}; v=${line#*=}
      case "$k" in
        AWS_ACCESS_KEY_ID) RAW_AK=$v ;; AWS_SECRET_ACCESS_KEY) RAW_SK=$v ;; AWS_SESSION_TOKEN) RAW_TOKEN=$v ;;
      esac
    done <"$TMP/creds"
  fi
  if [ -z "$RAW_AK" ]; then
    RAW_AK=$(aws configure get aws_access_key_id ${PROFILE:+--profile "$PROFILE"} 2>/dev/null || true)
    RAW_SK=$(aws configure get aws_secret_access_key ${PROFILE:+--profile "$PROFILE"} 2>/dev/null || true)
    RAW_TOKEN=$(aws configure get aws_session_token ${PROFILE:+--profile "$PROFILE"} 2>/dev/null || true)
  fi
  RAW_AK=${RAW_AK:-${AWS_ACCESS_KEY_ID:-}}; RAW_SK=${RAW_SK:-${AWS_SECRET_ACCESS_KEY:-}}
  [ -n "$RAW_AK" ] && [ -n "$RAW_SK" ] && RAW_READY=1
}

# raw ID SCOPE OPERATION API BUCKET OKCODES EXPECT METHOD KEY QUERY [BODYFILE] [Header:value...]
raw() {
  local id=$1 scope=$2 op=$3 api=$4 bkt=$5 ok=$6 expect=$7 method=$8 key=$9 query=${10} body=${11:-} rc
  shift 11 2>/dev/null || shift $#
  if ! load_raw_creds; then
    skip "$id" "could not read the access keys for a raw request" "$bkt"; return 1
  fi
  RAW_AK=$RAW_AK RAW_SK=$RAW_SK RAW_TOKEN=$RAW_TOKEN RAW_REGION=$REGION RAW_CA=$CA_BUNDLE RAW_BODY=$body \
    python3 "$TMP/raw.py" "$method" "$ENDPOINT" "$bkt" "$key" "$query" "$@" >"$TMP/out" 2>"$TMP/err"; rc=$?
  OUT=$(cat "$TMP/out")
  { printf '\n### %s %s  bucket=%s  rc=%s\n+ %s /%s/%s?%s %s\n' "$id" "$api" "$bkt" "$rc" "$method" "$bkt" "$key" "$query" "$*"
    cat "$TMP/out" "$TMP/err"; } >>"$LOG"
  classify "$rc" "$TMP/err" "$ok" "$expect"
  record "$id" "$scope" "$op" "$api" "$bkt" "$RESULT" "$CODE" "$DETAIL"
  [ "$RESULT" = SUPPORTED ] || [ "$RESULT" = SUPPORTED_EMPTY ]
}

# ---------------------------------------------------------------- cleanup

LEFTOVER=()
empty_bucket_prefix() { # BUCKET PREFIX BYPASS(true/false)
  local b=$1 p=$2 bypass=$3 key ver extra=()
  [ "$bypass" = true ] && extra=(--bypass-governance-retention)
  for kind in Versions DeleteMarkers; do
    q s3api list-object-versions --bucket "$b" ${p:+--prefix "$p"} \
      --query "${kind}[].[Key,VersionId]" --output text 2>/dev/null | while read -r key ver; do
      [ -z "$key" ] || [ "$key" = None ] && continue
      q s3api put-object-legal-hold --bucket "$b" --key "$key" --version-id "$ver" \
        --legal-hold Status=OFF >/dev/null 2>&1
      if [ "$ver" = null ] || [ "$ver" = None ]; then
        q s3api delete-object --bucket "$b" --key "$key" "${extra[@]}" >/dev/null 2>&1
      else
        q s3api delete-object --bucket "$b" --key "$key" --version-id "$ver" "${extra[@]}" >/dev/null 2>&1
      fi
    done
  done
  q s3api list-multipart-uploads --bucket "$b" ${p:+--prefix "$p"} \
    --query 'Uploads[].[Key,UploadId]' --output text 2>/dev/null | while read -r key ver; do
    [ -z "$key" ] || [ "$key" = None ] && continue
    q s3api abort-multipart-upload --bucket "$b" --key "$key" --upload-id "$ver" >/dev/null 2>&1
  done
  # objects of an unversioned bucket that list-object-versions may not show
  q s3api list-objects-v2 --bucket "$b" ${p:+--prefix "$p"} --query 'Contents[].Key' --output text 2>/dev/null \
    | tr '\t' '\n' | while read -r key; do
      [ -z "$key" ] || [ "$key" = None ] && continue
      q s3api delete-object --bucket "$b" --key "$key" >/dev/null 2>&1
    done
}

remaining() { # BUCKET PREFIX -> number of object versions left, or "?" if it can't list them
  local n
  n=$(q s3api list-object-versions --bucket "$1" ${2:+--prefix "$2"} \
      --query 'length(Versions[] || `[]`)' --output text 2>/dev/null) || n="?"
  echo "${n:-?}"
}

CLEANED=""
cleanup() {
  [ -n "$CLEANED" ] && return; CLEANED=1
  flush; echo; echo "Cleaning up..."
  if [ -n "$BUCKET" ] && [ -n "$WROTE_MAIN" ]; then
    empty_bucket_prefix "$BUCKET" "$KP/" false
    local n; n=$(remaining "$BUCKET" "$KP/")
    if [ "$n" = "?" ]; then
      LEFTOVER+=("$BUCKET/$KP/  (could not list the bucket to check; look for test objects there)")
    elif [ "$n" != 0 ] && [ "$n" != None ]; then
      LEFTOVER+=("$BUCKET/$KP/  ($n object versions still locked or not deletable)")
    fi
  fi
  if [ -n "$LOCK_BUCKET" ] && [ "$LT" = "$LOCK_BUCKET" ] && [ "$LOCK_BUCKET" != "$BUCKET" ]; then
    empty_bucket_prefix "$LOCK_BUCKET" "$KP/" false
    local m; m=$(remaining "$LOCK_BUCKET" "$KP/")
    [ "$m" != 0 ] && [ "$m" != None ] && LEFTOVER+=("$LOCK_BUCKET/$KP/  ($m locked object versions; they expire with their retention)")
  fi
  local b id
  for b in "$SB" "$LB"; do
    [ -z "$b" ] && continue
    bucket_exists "$b" || continue
    q s3api put-object-lock-configuration --bucket "$b" \
      --object-lock-configuration '{"ObjectLockEnabled":"Enabled"}' >/dev/null 2>&1
    empty_bucket_prefix "$b" "" true
    id=B41; [ "$b" = "$LB" ] && id=L11
    if run "$id" Bucket "Delete a bucket" DeleteBucket "$b" "" "" -- s3api delete-bucket --bucket "$b"; then :; else
      LEFTOVER+=("bucket $b (could not be deleted: $CODE)")
    fi
  done
  rm -rf "$TMP"
}
LT=""; WROTE_MAIN=""
trap 'cleanup; exit 130' INT TERM

# ================================================================ start

csv_row id scope operation api matrix_value result error_code detail bucket >"$CSV"
{ echo "s3-api-matrix $STAMP"; echo "endpoint=$ENDPOINT profile=$PROFILE label=$LABEL bucket=$BUCKET"; aws --version 2>&1; } >"$LOG"

echo "S3 API matrix: $LABEL"
echo "endpoint $ENDPOINT   profile ${PROFILE:-<default chain>}   bucket ${BUCKET:-<none>}"
echo "$(aws --version 2>&1 | cut -d' ' -f1)   results $CSV"
echo
printf '%-4s %-13s %-38s %s\n' ID Result "S3 API call" Detail

# --------------------------------------------------------- service and scratch buckets

if ! run B01 Bucket "List buckets" ListBuckets "-" "" "Buckets" -- s3api list-buckets; then
  case "$CODE" in CONNECT|TLS|NO_CREDENTIALS|InvalidAccessKeyId|SignatureDoesNotMatch)
    flush; echo; echo "Stopping: cannot talk to $ENDPOINT ($CODE). See $LOG." >&2; rm -rf "$TMP"; exit 1 ;;
  esac
fi

if [ "$CREATE_SCRATCH_BUCKETS" = true ]; then
  if run B02 Bucket "Create a new bucket" CreateBucket "$KP-a" "" "" -- s3api create-bucket --bucket "$KP-a"; then
    SB="$KP-a"
  fi
  if run L00 "Object Lock" "Create a bucket with Object Lock enabled" "CreateBucket (Object Lock)" "$KP-lock" "" "" -- \
       s3api create-bucket --bucket "$KP-lock" --object-lock-enabled-for-bucket; then
    LB="$KP-lock"
  fi
else
  skip B02 "CREATE_SCRATCH_BUCKETS=false"
  skip L00 "CREATE_SCRATCH_BUCKETS=false"
fi
trap 'cleanup' EXIT

MAIN=${BUCKET:-$SB}
WB=""; WB_SCRATCH=false
if [ -n "$SB" ]; then WB=$SB; WB_SCRATCH=true
elif [ "$MUTATE_EXISTING_BUCKET" = true ] && [ -n "$BUCKET" ]; then WB=$BUCKET; fi
LT=${LB:-$LOCK_BUCKET}

# --------------------------------------------------------- bucket reads on MAIN

if [ -z "$MAIN" ]; then
  flush; echo "No BUCKET set and no scratch bucket could be created; bucket and object tests are skipped." >&2
else
  run B03 Bucket "Check a bucket exists" HeadBucket "$MAIN" "" "" -- s3api head-bucket --bucket "$MAIN"
  run B04 Bucket "Retrieve regional cluster data parameters" GetBucketLocation "$MAIN" "" "LocationConstraint" -- \
    s3api get-bucket-location --bucket "$MAIN"
  run B05 Bucket "List objects (v1)" ListObjects "$MAIN" "" "" -- s3api list-objects --bucket "$MAIN" --max-items 5
  run B06 Bucket "List objects (v2)" ListObjectsV2 "$MAIN" "" "" -- s3api list-objects-v2 --bucket "$MAIN" --max-items 5
  run B07 Bucket "List versioned objects in a bucket" ListObjectVersions "$MAIN" "" "" -- \
    s3api list-object-versions --bucket "$MAIN" --max-items 5
  run B08 Bucket "Check if versioning is enabled on a bucket" GetBucketVersioning "$MAIN" "" "" -- \
    s3api get-bucket-versioning --bucket "$MAIN"
  run B10 Bucket "Retrieve the access control list for a bucket" GetBucketAcl "$MAIN" "" "Grants" -- \
    s3api get-bucket-acl --bucket "$MAIN"
  run B12 Bucket "List the CORS configuration for a bucket" GetBucketCors "$MAIN" "" "CORSRules" -- \
    s3api get-bucket-cors --bucket "$MAIN"
  run B15 Bucket "Retrieve the bucket policy" GetBucketPolicy "$MAIN" "" "Policy" -- s3api get-bucket-policy --bucket "$MAIN"
  run B18 Bucket "Retrieve bucket tags" GetBucketTagging "$MAIN" "" "TagSet" -- s3api get-bucket-tagging --bucket "$MAIN"
  run B21 Bucket "Retrieve a bucket lifecycle configuration" GetBucketLifecycleConfiguration "$MAIN" "" "Rules" -- \
    s3api get-bucket-lifecycle-configuration --bucket "$MAIN"
  run B24 Bucket "Retrieve a bucket website configuration" GetBucketWebsite "$MAIN" "" "" -- \
    s3api get-bucket-website --bucket "$MAIN"
  run B27 Bucket "Get public access block bucket" GetPublicAccessBlock "$MAIN" "" "BlockPublicAcls" -- \
    s3api get-public-access-block --bucket "$MAIN"
  run B30 Bucket "Retrieve a bucket replication configuration" GetBucketReplication "$MAIN" "" "Rules" -- \
    s3api get-bucket-replication --bucket "$MAIN"
  run B32 Bucket "Retrieve default bucket encryption" GetBucketEncryption "$MAIN" "" "SSEAlgorithm" -- \
    s3api get-bucket-encryption --bucket "$MAIN"
  run B35 Bucket "Retrieve bucket logging" GetBucketLogging "$MAIN" "" "" -- s3api get-bucket-logging --bucket "$MAIN"
  run B38 Bucket "Retrieve bucket notifications" GetBucketNotificationConfiguration "$MAIN" "" "" -- \
    s3api get-bucket-notification-configuration --bucket "$MAIN"
  run B39 Bucket "Retrieve object ownership controls" GetBucketOwnershipControls "$MAIN" "" "ObjectOwnership" -- \
    s3api get-bucket-ownership-controls --bucket "$MAIN"
  run L01 "Object Lock" "Retrieve the Object Lock configuration on a bucket" GetObjectLockConfiguration "$MAIN" "" \
    "ObjectLockEnabled" -- s3api get-object-lock-configuration --bucket "$MAIN"
  raw I01 "IBM COS" "List the protection configuration for a bucket" "GetBucketProtectionConfiguration (?protection)" \
    "$MAIN" "" "ProtectionConfiguration" GET "" "protection"

  # ------------------------------------------------------- objects on MAIN
  printf 'hello from s3-api-matrix %s\n' "$STAMP" >"$TMP/small"
  OBJ="$KP/object"
  VID=""
  if run O01 Object "Add an object to a bucket" PutObject "$MAIN" "" "" -- \
       s3api put-object --bucket "$MAIN" --key "$OBJ" --body "$TMP/small" --content-md5 "$(md5b64 "$TMP/small")"; then
    VID=$(pyjson 'import json,sys;print(json.loads(sys.argv[1] or "{}").get("VersionId") or "")' "$OUT")
    HAVE_OBJ=1; WROTE_MAIN=1
  else
    HAVE_OBJ=""
  fi
  run O17 Object "Add an object with a CRC32 checksum" "PutObject (x-amz-checksum-crc32)" "$MAIN" "" "" -- \
    s3api put-object --bucket "$MAIN" --key "$KP/object-crc" --body "$TMP/small" --checksum-algorithm CRC32 \
    && WROTE_MAIN=1

  if [ -n "$HAVE_OBJ" ]; then
    run O02 Object "Retrieve object metadata without the content" HeadObject "$MAIN" "" "ContentLength" -- \
      s3api head-object --bucket "$MAIN" --key "$OBJ"
    if run O03 Object "Retrieve an object from a bucket" GetObject "$MAIN" "" "" -- \
         s3api get-object --bucket "$MAIN" --key "$OBJ" "$TMP/got"; then
      cmp -s "$TMP/small" "$TMP/got" || verify_fail O03 Object "Retrieve an object from a bucket" GetObject "$MAIN" "the body differs from what was written"
    fi
    if run O04 Object "Retrieve a byte range of an object" "GetObject (Range)" "$MAIN" "" "" -- \
         s3api get-object --bucket "$MAIN" --key "$OBJ" --range bytes=0-4 "$TMP/range"; then
      [ "$(head -c5 "$TMP/small")" = "$(cat "$TMP/range")" ] || \
        verify_fail O04 Object "Retrieve a byte range of an object" "GetObject (Range)" "$MAIN" "the range returned other bytes"
    fi
    run O05 Object "Retrieve a specific object version" "GetObject (versionId)" "$MAIN" "" "" -- \
      s3api get-object --bucket "$MAIN" --key "$OBJ" --version-id "${VID:-null}" "$TMP/ver"
    run O06 Object "Copy an object to another location" CopyObject "$MAIN" "" "" -- \
      s3api copy-object --bucket "$MAIN" --key "$KP/copy" --copy-source "$MAIN/$OBJ"
    run O07 Object "Retrieve the access control list for an object" GetObjectAcl "$MAIN" "" "Grants" -- \
      s3api get-object-acl --bucket "$MAIN" --key "$OBJ"
    run O08 Object "Set the access control list for an object" PutObjectAcl "$MAIN" "" "" -- \
      s3api put-object-acl --bucket "$MAIN" --key "$OBJ" --acl private
    if run O09 Object "Add tags to an object" PutObjectTagging "$MAIN" "" "" -- \
         s3api put-object-tagging --bucket "$MAIN" --key "$OBJ" --tagging 'TagSet=[{Key=s3matrix,Value=1}]'; then
      if run O10 Object "Retrieve object tags" GetObjectTagging "$MAIN" "" "TagSet" -- \
           s3api get-object-tagging --bucket "$MAIN" --key "$OBJ"; then
        grep -q s3matrix <<<"$OUT" || verify_fail O10 Object "Retrieve object tags" GetObjectTagging "$MAIN" "the tag just written is missing"
      fi
    else
      run O10 Object "Retrieve object tags" GetObjectTagging "$MAIN" "" "TagSet" -- s3api get-object-tagging --bucket "$MAIN" --key "$OBJ"
    fi
    run O11 Object "Delete tags from an object" DeleteObjectTagging "$MAIN" "" "" -- \
      s3api delete-object-tagging --bucket "$MAIN" --key "$OBJ"
    run O12 Object "Retrieve object attributes" GetObjectAttributes "$MAIN" "" "ObjectSize" -- \
      s3api get-object-attributes --bucket "$MAIN" --key "$OBJ" --object-attributes ETag ObjectSize
    run O13 Object "Restore an archived object" RestoreObject "$MAIN" "InvalidObjectState,ObjectAlreadyInActiveTierError" "" -- \
      s3api restore-object --bucket "$MAIN" --key "$OBJ" --restore-request Days=1

    # presigned URL, fetched with curl
    if URL=$("${AWS[@]}" s3 presign "s3://$MAIN/$OBJ" --expires-in 300 2>>"$LOG"); then
      CURL=(curl -sS -o "$TMP/presigned" -w '%{http_code}')
      [ -n "$CA_BUNDLE" ] && CURL+=(--cacert "$CA_BUNDLE")
      HTTP=$("${CURL[@]}" "$URL" 2>>"$LOG")
      if [ "$HTTP" = 200 ] && cmp -s "$TMP/small" "$TMP/presigned"; then
        record O14 Object "Download with a presigned URL" "Presigned GET" "$MAIN" SUPPORTED "" ""
      else
        PC=$(sed -nE 's/.*<Code>([^<]+)<\/Code>.*/\1/p' "$TMP/presigned" | head -n1)
        echo "An error occurred (${PC:-$HTTP}) when calling the Presign operation: HTTP $HTTP" >"$TMP/err"
        classify 1 "$TMP/err" "" ""
        record O14 Object "Download with a presigned URL" "Presigned GET" "$MAIN" "$RESULT" "$CODE" "$DETAIL"
      fi
    else
      skip O14 "aws s3 presign failed" "$MAIN"
    fi

    raw I03 "IBM COS" "Extend retention on an object (IBM Protect)" "POST ?extendRetention" "$MAIN" \
      "InvalidProtectionState,InvalidObjectState" "" POST "$OBJ" "extendRetention" "" "Additional-Retention-Period: 86400"

    # ----------------------------------------------------- multipart on MAIN
    head -c 6291456 /dev/urandom >"$TMP/part1"
    MPK="$KP/multipart"
    if run M01 Multipart "Initiate a multipart upload sequence" CreateMultipartUpload "$MAIN" "" "UploadId" -- \
         s3api create-multipart-upload --bucket "$MAIN" --key "$MPK"; then
      UID1=$(pyjson 'import json,sys;print(json.loads(sys.argv[1])["UploadId"])' "$OUT")
      E1=""; E2=""
      run M02 Multipart "Upload a data part within a multipart workflow" UploadPart "$MAIN" "" "ETag" -- \
        s3api upload-part --bucket "$MAIN" --key "$MPK" --upload-id "$UID1" --part-number 1 --body "$TMP/part1" \
        && E1=$(pyjson 'import json,sys;print(json.loads(sys.argv[1])["ETag"])' "$OUT")
      run M03 Multipart "Copy a part from an existing object" UploadPartCopy "$MAIN" "" "ETag" -- \
        s3api upload-part-copy --bucket "$MAIN" --key "$MPK" --upload-id "$UID1" --part-number 2 --copy-source "$MAIN/$OBJ" \
        && E2=$(pyjson 'import json,sys;print(json.loads(sys.argv[1])["CopyPartResult"]["ETag"])' "$OUT")
      run M04 Multipart "List the parts uploaded for a specific active upload" ListParts "$MAIN" "" "Parts" -- \
        s3api list-parts --bucket "$MAIN" --key "$MPK" --upload-id "$UID1"
      run M07 Multipart "List canceled/incomplete multipart uploads for a bucket" ListMultipartUploads "$MAIN" "" "" -- \
        s3api list-multipart-uploads --bucket "$MAIN" --prefix "$KP/"
      if [ -n "$E1" ]; then
        pyjson 'import json,sys;print(json.dumps({"Parts":[{"ETag":e,"PartNumber":i+1} for i,e in enumerate(sys.argv[1:]) if e]}))' \
          "$E1" "$E2" >"$TMP/parts.json"
        run M05 Multipart "Finalize and assemble a multipart upload sequence" CompleteMultipartUpload "$MAIN" "" "ETag" -- \
          s3api complete-multipart-upload --bucket "$MAIN" --key "$MPK" --upload-id "$UID1" --multipart-upload "file://$TMP/parts.json"
      else
        skip M05 "UploadPart failed" "$MAIN"
      fi
    else
      skip_ids "CreateMultipartUpload failed" "$MAIN" M02 M03 M04 M05
      run M07 Multipart "List canceled/incomplete multipart uploads for a bucket" ListMultipartUploads "$MAIN" "" "" -- \
        s3api list-multipart-uploads --bucket "$MAIN" --prefix "$KP/"
    fi
    if "${AWS[@]}" s3api create-multipart-upload --bucket "$MAIN" --key "$KP/aborted" >"$TMP/mp2" 2>>"$LOG"; then
      UID2=$(pyjson 'import json,sys;print(json.load(open(sys.argv[1]))["UploadId"])' "$TMP/mp2")
      run M06 Multipart "Abort an active multipart upload and clear parts" AbortMultipartUpload "$MAIN" "" "" -- \
        s3api abort-multipart-upload --bucket "$MAIN" --key "$KP/aborted" --upload-id "$UID2"
    else
      skip M06 "CreateMultipartUpload failed" "$MAIN"
    fi

    run O15 Object "Remove an object from a bucket" DeleteObject "$MAIN" "" "" -- \
      s3api delete-object --bucket "$MAIN" --key "$KP/copy"
    run O16 Object "Delete multiple objects from a bucket" DeleteObjects "$MAIN" "" "" -- \
      s3api delete-objects --bucket "$MAIN" --delete "Objects=[{Key=$KP/object-crc}],Quiet=false"
    grep -q '"Errors"' <<<"$OUT" && verify_fail O16 Object "Delete multiple objects from a bucket" DeleteObjects "$MAIN" "the response lists per-key errors"
  else
    skip_ids "PutObject failed, so this test could not run" "$MAIN" O02 O03 O04 O05 O06 O07 O08 O09 O10 O11 O12 O13 O14 I03 M01 M02 M03 M04 M05 M06 M07 O15 O16
  fi
fi

# --------------------------------------------------------- bucket writes on WB

if [ -z "$WB" ]; then
  why="no scratch bucket; set MUTATE_EXISTING_BUCKET=true to run the restore-safe ones on BUCKET"
  skip_ids "$why" "-" B09 B11 B13 B14 B16 B17 B19 B20 B22 B23 B25 B26 B28 B29 B31 B33 B34 B36 B37
else
  note=""; [ "$WB_SCRATCH" = true ] || note=" (existing bucket, restored)"

  # versioning: scratch -> enable; existing -> write back the current state
  vstate=$(q s3api get-bucket-versioning --bucket "$WB" --query Status --output text 2>/dev/null)
  if [ "$WB_SCRATCH" = true ]; then
    run B09 Bucket "Set up a bucket for versioning" PutBucketVersioning "$WB" "" "" -- \
      s3api put-bucket-versioning --bucket "$WB" --versioning-configuration Status=Enabled \
      && { [ "$(readback s3api get-bucket-versioning --bucket "$WB" --query Status --output text)" = Enabled ] || \
           verify_fail B09 Bucket "Set up a bucket for versioning" PutBucketVersioning "$WB" "versioning still reads as not Enabled"; }
  elif [ "$vstate" = Enabled ] || [ "$vstate" = Suspended ]; then
    run B09 Bucket "Set up a bucket for versioning" "PutBucketVersioning$note" "$WB" "" "" -- \
      s3api put-bucket-versioning --bucket "$WB" --versioning-configuration "Status=$vstate"
  else
    skip B09 "versioning was never enabled on $WB; enabling it can't be undone" "$WB"
  fi

  # ACL: write back exactly what GetBucketAcl returned
  if q s3api get-bucket-acl --bucket "$WB" >"$TMP/acl.json" && grep -q Grants "$TMP/acl.json"; then
    run B11 Bucket "Create an access control list for a bucket" "PutBucketAcl$note" "$WB" "" "" -- \
      s3api put-bucket-acl --bucket "$WB" --access-control-policy "file://$TMP/acl.json"
  elif [ "$WB_SCRATCH" = true ]; then
    run B11 Bucket "Create an access control list for a bucket" PutBucketAcl "$WB" "" "" -- \
      s3api put-bucket-acl --bucket "$WB" --acl private
  else
    skip B11 "GetBucketAcl failed, so the ACL could not be restored" "$WB"
  fi

  # On an existing bucket every write below needs the current setting first, so it can
  # be put back. "unknown" (blocked, or a response that isn't that setting) means skip.
  EX=$([ "$WB_SCRATCH" = true ] && echo no || echo yes)
  unread() { echo "could not read the current $1 on $WB, so it could not be restored"; }

  # CORS
  st=$(config_state "$WB" "$TMP/cors0.json" CORSRules -- s3api get-bucket-cors --bucket "$WB")
  if [ "$EX" = yes ] && [ "$st" = unknown ]; then
    skip_ids "$(unread "CORS configuration")" "$WB" B13 B14
  else
    echo '{"CORSRules":[{"AllowedMethods":["GET"],"AllowedOrigins":["https://s3matrix.invalid"],"MaxAgeSeconds":60}]}' >"$TMP/cors.json"
    if run B13 Bucket "Create a cross-origin resource sharing configuration for a bucket" "PutBucketCors$note" "$WB" "" "" -- \
         s3api put-bucket-cors --bucket "$WB" --cors-configuration "file://$TMP/cors.json"; then
      readback s3api get-bucket-cors --bucket "$WB" | grep -q s3matrix.invalid || \
        verify_fail B13 Bucket "Create a cross-origin resource sharing configuration for a bucket" PutBucketCors "$WB" "GetBucketCors does not show the new rule"
    fi
    run B14 Bucket "Delete any cross-origin resource sharing configuration for a bucket" "DeleteBucketCors$note" "$WB" "" "" -- \
      s3api delete-bucket-cors --bucket "$WB"
    [ "$st" = set ] && q s3api put-bucket-cors --bucket "$WB" --cors-configuration "file://$TMP/cors0.json" >/dev/null
  fi

  # policy: a deny on a prefix that does not exist
  st=$(config_state "$WB" "$TMP/policy0.raw" '"Policy"' -- s3api get-bucket-policy --bucket "$WB")
  if [ "$EX" = yes ] && [ "$st" = unknown ]; then
    skip_ids "$(unread "bucket policy")" "$WB" B16 B17
  else
    [ "$st" = set ] && pyjson 'import json,sys;print(json.load(open(sys.argv[1]))["Policy"])' "$TMP/policy0.raw" >"$TMP/policy0.json"
    printf '{"Version":"2012-10-17","Statement":[{"Sid":"s3matrix","Effect":"Deny","Principal":"*","Action":"s3:GetObject","Resource":"arn:aws:s3:::%s/%s-nonexistent/*"}]}' \
      "$WB" "$KP" >"$TMP/policy.json"
    run B16 Bucket "Set a bucket policy" "PutBucketPolicy$note" "$WB" "" "" -- \
      s3api put-bucket-policy --bucket "$WB" --policy "file://$TMP/policy.json"
    if [ "$st" = set ] && [ "$EX" = yes ]; then
      q s3api put-bucket-policy --bucket "$WB" --policy "file://$TMP/policy0.json" >/dev/null
      skip B17 "$WB has a policy of its own; restored instead of deleted" "$WB"
    else
      run B17 Bucket "Delete a bucket policy" "DeleteBucketPolicy$note" "$WB" "" "" -- s3api delete-bucket-policy --bucket "$WB"
    fi
  fi

  # tags: the bucket's own tags plus one, then put back
  st=$(config_state "$WB" "$TMP/tags0.json" TagSet -- s3api get-bucket-tagging --bucket "$WB")
  if [ "$EX" = yes ] && [ "$st" = unknown ]; then
    skip_ids "$(unread "tags")" "$WB" B19 B20
  else
    pyjson 'import json,sys
t=json.load(open(sys.argv[1])).get("TagSet",[]) if sys.argv[2]=="set" else []
print(json.dumps({"TagSet":t+[{"Key":"s3matrix","Value":sys.argv[3]}]}))' "$TMP/tags0.json" "$st" "$STAMP" >"$TMP/tags.json"
    if run B19 Bucket "Add tags to a bucket" "PutBucketTagging$note" "$WB" "" "" -- \
         s3api put-bucket-tagging --bucket "$WB" --tagging "file://$TMP/tags.json"; then
      readback s3api get-bucket-tagging --bucket "$WB" | grep -q "$STAMP" || \
        verify_fail B19 Bucket "Add tags to a bucket" PutBucketTagging "$WB" "GetBucketTagging does not show the new tag"
    fi
    if [ "$st" = set ] && [ "$EX" = yes ]; then
      q s3api put-bucket-tagging --bucket "$WB" --tagging "file://$TMP/tags0.json" >/dev/null
      skip B20 "$WB has tags of its own; restored instead of deleted" "$WB"
    else
      run B20 Bucket "Delete tags from a bucket" "DeleteBucketTagging$note" "$WB" "" "" -- s3api delete-bucket-tagging --bucket "$WB"
    fi
  fi

  # lifecycle: on an existing bucket only when it provably has none (a rule on a prefix that does not exist)
  st=$(config_state "$WB" "$TMP/lc0.json" '"Rules"' -- s3api get-bucket-lifecycle-configuration --bucket "$WB")
  if [ "$EX" = yes ] && [ "$st" != none ]; then
    why="$WB has a lifecycle policy; never changed on a real bucket"; [ "$st" = unknown ] && why=$(unread "lifecycle policy")
    skip_ids "$why" "$WB" B22 B23
  else
    printf '{"Rules":[{"ID":"s3matrix","Status":"Enabled","Filter":{"Prefix":"%s-nonexistent/"},"Expiration":{"Days":36500}}]}' \
      "$KP" >"$TMP/lc.json"
    if run B22 Bucket "Create a bucket lifecycle configuration" "PutBucketLifecycleConfiguration$note" "$WB" "" "" -- \
         s3api put-bucket-lifecycle-configuration --bucket "$WB" --lifecycle-configuration "file://$TMP/lc.json"; then
      readback s3api get-bucket-lifecycle-configuration --bucket "$WB" | grep -q '"s3matrix"' || \
        verify_fail B22 Bucket "Create a bucket lifecycle configuration" PutBucketLifecycleConfiguration "$WB" "GetBucketLifecycleConfiguration does not show the rule"
    fi
    run B23 Bucket "Delete a bucket lifecycle configuration" "DeleteBucketLifecycle$note" "$WB" "" "" -- \
      s3api delete-bucket-lifecycle --bucket "$WB"
  fi

  # website: on an existing bucket only when it provably has none
  st=$(config_state "$WB" "$TMP/web0.json" Document -- s3api get-bucket-website --bucket "$WB")
  if [ "$EX" = yes ] && [ "$st" != none ]; then
    why="$WB has a website configuration; left alone"; [ "$st" = unknown ] && why=$(unread "website configuration")
    skip_ids "$why" "$WB" B25 B26
  else
    run B25 Bucket "Create a bucket website configuration" "PutBucketWebsite$note" "$WB" "" "" -- \
      s3api put-bucket-website --bucket "$WB" --website-configuration 'IndexDocument={Suffix=index.html}'
    run B26 Bucket "Delete a bucket website configuration" "DeleteBucketWebsite$note" "$WB" "" "" -- \
      s3api delete-bucket-website --bucket "$WB"
  fi

  # public access block: DELETE ?publicAccessBlock deletes the bucket on some platforms,
  # so it runs only on the scratch bucket, followed by a check that the bucket survived
  st=$(config_state "$WB" "$TMP/pab0.json" BlockPublicAcls -- s3api get-public-access-block --bucket "$WB")
  if [ "$EX" = no ]; then
    run B28 Bucket "Put public access block bucket" PutPublicAccessBlock "$WB" "" "" -- \
      s3api put-public-access-block --bucket "$WB" --public-access-block-configuration \
      BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
    if run B29 Bucket "Delete a public access block bucket" DeletePublicAccessBlock "$WB" "" "" -- \
         s3api delete-public-access-block --bucket "$WB"; then
      if ! bucket_exists "$WB"; then
        verify_fail B29 Bucket "Delete a public access block bucket" DeletePublicAccessBlock "$WB" "THE BUCKET WAS DELETED (subresource ignored, DeleteBucket ran)"
        SB=""; WB=""
      fi
    fi
  elif [ "$st" = set ]; then
    pyjson 'import json,sys;print(json.dumps(json.load(open(sys.argv[1]))["PublicAccessBlockConfiguration"]))' "$TMP/pab0.json" >"$TMP/pab.json"
    run B28 Bucket "Put public access block bucket" "PutPublicAccessBlock$note" "$WB" "" "" -- \
      s3api put-public-access-block --bucket "$WB" --public-access-block-configuration "file://$TMP/pab.json"
    skip B29 "unsafe on a real bucket (deletes the bucket on some platforms)" "$WB"
  else
    skip B28 "undoing it needs DeletePublicAccessBlock, which is unsafe on a real bucket" "$WB"
    skip B29 "unsafe on a real bucket (deletes the bucket on some platforms)" "$WB"
  fi

  if [ -n "$WB" ]; then
    # replication: on an existing bucket only when it provably has none
    st=$(config_state "$WB" "$TMP/rep0.json" '"Rules"' -- s3api get-bucket-replication --bucket "$WB")
    if [ "$EX" = yes ] && [ "$st" != none ]; then
      why="$WB replicates; never changed on a real bucket"; [ "$st" = unknown ] && why=$(unread "replication configuration")
      skip B31 "$why" "$WB"
    else
      run B31 Bucket "Delete a bucket replication configuration" "DeleteBucketReplication$note" "$WB" "" "" -- \
        s3api delete-bucket-replication --bucket "$WB"
    fi

    # default encryption: on an existing bucket only when it provably has none
    st=$(config_state "$WB" "$TMP/enc0.json" SSEAlgorithm -- s3api get-bucket-encryption --bucket "$WB")
    if [ "$EX" = yes ] && [ "$st" != none ]; then
      why="$WB has default encryption; left alone"; [ "$st" = unknown ] && why=$(unread "default encryption")
      skip_ids "$why" "$WB" B33 B34
    else
      run B33 Bucket "Set default bucket encryption" "PutBucketEncryption$note" "$WB" "" "" -- \
        s3api put-bucket-encryption --bucket "$WB" --server-side-encryption-configuration \
        '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
      run B34 Bucket "Delete default bucket encryption" "DeleteBucketEncryption$note" "$WB" "" "" -- \
        s3api delete-bucket-encryption --bucket "$WB"
    fi

    if [ "$WB_SCRATCH" = true ]; then
      run B36 Bucket "Configure standard platform logging pipelines" PutBucketLogging "$WB" "InvalidTargetBucketForLogging" "" -- \
        s3api put-bucket-logging --bucket "$WB" --bucket-logging-status \
        "{\"LoggingEnabled\":{\"TargetBucket\":\"$WB\",\"TargetPrefix\":\"logs/\"}}"
      run B37 Bucket "Configure storage group metric rules" PutBucketMetricsConfiguration "$WB" "" "" -- \
        s3api put-bucket-metrics-configuration --bucket "$WB" --id s3matrix --metrics-configuration Id=s3matrix
    else
      skip B36 "scratch bucket only" "$WB"
      skip B37 "scratch bucket only" "$WB"
    fi
  else
    skip_ids "the scratch bucket was deleted by DeletePublicAccessBlock" "-" B31 B33 B34 B36 B37
  fi
fi

# --------------------------------------------------------- Object Lock on LT

if [ -z "$LT" ]; then
  skip_ids "no Object Lock bucket (scratch creation failed and LOCK_BUCKET is empty)" "-" L02 L03 L04 L05 L06 L07 L08 L09 L10
else
  if [ -n "$LB" ]; then
    # on the empty scratch bucket, before any object is written; the rule is removed again
    if run L02 "Object Lock" "Add Object Lock configuration on a bucket" PutObjectLockConfiguration "$LB" "" "" -- \
         s3api put-object-lock-configuration --bucket "$LB" --object-lock-configuration \
         '{"ObjectLockEnabled":"Enabled","Rule":{"DefaultRetention":{"Mode":"GOVERNANCE","Days":1}}}'; then
      readback s3api get-object-lock-configuration --bucket "$LB" | grep -q '"Days": *1' || \
        verify_fail L02 "Object Lock" "Add Object Lock configuration on a bucket" PutObjectLockConfiguration "$LB" "GetObjectLockConfiguration does not show the 1-day default"
      q s3api put-object-lock-configuration --bucket "$LB" --object-lock-configuration '{"ObjectLockEnabled":"Enabled"}' >/dev/null
    fi
  else
    skip L02 "scratch Object Lock bucket only; never changed on an existing bucket" "$LT"
  fi
  until1=$(utc_plus_days 1); until2=$(utc_plus_days 2)
  H1="$KP/lock-hold-new"; H2="$KP/lock-hold-existing"; R1="$KP/lock-retention"
  if run L03 "Object Lock" "Add legal hold on new object" "PutObject (x-amz-object-lock-legal-hold)" "$LT" "" "" -- \
       s3api put-object --bucket "$LT" --key "$H1" --body "$TMP/small" --content-md5 "$(md5b64 "$TMP/small")" \
       --object-lock-legal-hold-status ON; then
    if run L05 "Object Lock" "Get legal hold status on existing object" GetObjectLegalHold "$LT" "" "Status" -- \
         s3api get-object-legal-hold --bucket "$LT" --key "$H1"; then
      grep -q '"ON"' <<<"$OUT" || verify_fail L05 "Object Lock" "Get legal hold status on existing object" GetObjectLegalHold "$LT" "the hold set on upload reads as OFF"
    fi
  else
    q s3api put-object --bucket "$LT" --key "$H1" --body "$TMP/small" --content-md5 "$(md5b64 "$TMP/small")" >/dev/null
    run L05 "Object Lock" "Get legal hold status on existing object" GetObjectLegalHold "$LT" "" "Status" -- \
      s3api get-object-legal-hold --bucket "$LT" --key "$H1"
  fi
  if q s3api put-object --bucket "$LT" --key "$H2" --body "$TMP/small" --content-md5 "$(md5b64 "$TMP/small")" >/dev/null; then
    if run L04 "Object Lock" "Add legal hold on existing object" PutObjectLegalHold "$LT" "" "" -- \
         s3api put-object-legal-hold --bucket "$LT" --key "$H2" --legal-hold Status=ON; then
      readback s3api get-object-legal-hold --bucket "$LT" --key "$H2" | grep -q '"ON"' || \
        verify_fail L04 "Object Lock" "Add legal hold on existing object" PutObjectLegalHold "$LT" "GetObjectLegalHold does not show ON"
      run L10 "Object Lock" "Remove legal hold" "PutObjectLegalHold (OFF)" "$LT" "" "" -- \
        s3api put-object-legal-hold --bucket "$LT" --key "$H2" --legal-hold Status=OFF
    else
      skip L10 "PutObjectLegalHold ON failed" "$LT"
    fi
  else
    skip L04 "could not write the test object" "$LT"
    skip L10 "could not write the test object" "$LT"
  fi
  RV=""; L06_OK=""
  if run L06 "Object Lock" "Add an object with retention" "PutObject (x-amz-object-lock-mode/retain-until-date)" "$LT" "" "" -- \
       s3api put-object --bucket "$LT" --key "$R1" --body "$TMP/small" --content-md5 "$(md5b64 "$TMP/small")" \
       --object-lock-mode GOVERNANCE --object-lock-retain-until-date "$until1"; then
    L06_OK=1
    RV=$(pyjson 'import json,sys;print(json.loads(sys.argv[1] or "{}").get("VersionId") or "")' "$OUT")
  else
    q s3api put-object --bucket "$LT" --key "$R1" --body "$TMP/small" --content-md5 "$(md5b64 "$TMP/small")" >"$TMP/r1.json" \
      && RV=$(pyjson 'import json,sys;print(json.load(open(sys.argv[1])).get("VersionId") or "")' "$TMP/r1.json")
  fi
  run L07 "Object Lock" "Retrieve object retention" GetObjectRetention "$LT" "" "RetainUntilDate" -- \
    s3api get-object-retention --bucket "$LT" --key "$R1"
  run L08 "Object Lock" "Extend object retention" PutObjectRetention "$LT" "" "" -- \
    s3api put-object-retention --bucket "$LT" --key "$R1" --retention "Mode=GOVERNANCE,RetainUntilDate=$until2"
  if [ -n "$L06_OK" ] && [ -n "$RV" ]; then
    if "${AWS[@]}" s3api delete-object --bucket "$LT" --key "$R1" --version-id "$RV" >>"$LOG" 2>"$TMP/err"; then
      record L09 "Object Lock" "Locked version cannot be deleted" "DeleteObject (locked version)" "$LT" ERROR "" \
        "NOT ENFORCED: a version under retention was deleted"
    else
      classify 1 "$TMP/err" "" ""
      if [ "$RESULT" = BLOCKED ]; then
        record L09 "Object Lock" "Locked version cannot be deleted" "DeleteObject (locked version)" "$LT" SUPPORTED "$CODE" "lock enforced: delete refused"
      else
        record L09 "Object Lock" "Locked version cannot be deleted" "DeleteObject (locked version)" "$LT" "$RESULT" "$CODE" "$DETAIL"
      fi
    fi
  else
    skip L09 "no object was written with retention (L06), or it has no version id" "$LT"
  fi


fi

# --------------------------------------------------------- IBM COS protection

if [ "$TEST_IBM_PROTECTION" = true ] && [ -n "$SB" ]; then
  cat >"$TMP/protection.xml" <<'XML'
<ProtectionConfiguration><Status>Retention</Status><MinimumRetention><Days>1</Days></MinimumRetention><DefaultRetention><Days>1</Days></DefaultRetention><MaximumRetention><Days>2</Days></MaximumRetention></ProtectionConfiguration>
XML
  raw I02 "IBM COS" "Add protection to a bucket" "PutBucketProtectionConfiguration (?protection)" "$SB" "" "" \
    PUT "" "protection" "$TMP/protection.xml" "Content-MD5: $(md5b64 "$TMP/protection.xml")"
else
  skip I02 "set TEST_IBM_PROTECTION=true (scratch bucket only; protection can't be removed)" "${SB:--}"
fi

# --------------------------------------------------------- summary

cleanup
trap - EXIT

flush
echo
echo "Summary ($LABEL):"
for k in Supported Blocked "Not supported" Suspect Error Unverified; do
  printf '  %-14s %s\n' "$k" "${COUNT[$k]:-0}"
done
if [ "${#LEFTOVER[@]}" -gt 0 ]; then
  echo; echo "Left behind:"; printf '  %s\n' "${LEFTOVER[@]}"
fi
if [ "$WB_SCRATCH" = true ]; then
  echo
  echo "Note: these credentials created a bucket (B02), so the bucket-level write tests (B09-B37) ran on a"
  echo "bucket they own. To see what they can do on a provisioned bucket, run again with"
  echo "CREATE_SCRATCH_BUCKETS=false MUTATE_EXISTING_BUCKET=true."
fi
if [ -z "$LT" ]; then
  echo
  echo "Note: the Object Lock tests (L02-L10) did not run. Set LOCK_BUCKET to an existing Object Lock bucket."
fi
echo
echo "Results: $CSV"
echo "Log:     $LOG"
