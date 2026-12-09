#!/bin/bash
set -euo pipefail

store=http://127.0.0.1:9000

until mc alias set store "$store" "$MINIO_ROOT_USER" "$MINIO_ROOT_PASSWORD" >/dev/null 2>&1 && mc ready store >/dev/null 2>&1; do
  sleep 2
done

mc mb --ignore-existing "store/$BUCKET"

versioning=$(mc version info "store/$BUCKET" --json)
case "$versioning" in
  *'"status":"Enabled"'* | *'"status":"Suspended"'*)
    echo "store/$BUCKET has versioning on; deletes must remove files, so it must stay off" >&2
    exit 1
    ;;
esac

cat >/tmp/policy.json <<POLICY
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": ["s3:ListBucket", "s3:ListBucketMultipartUploads"],
      "Resource": ["arn:aws:s3:::$BUCKET"]
    },
    {
      "Effect": "Allow",
      "Action": ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:AbortMultipartUpload"],
      "Resource": ["arn:aws:s3:::$BUCKET/*"]
    }
  ]
}
POLICY
mc admin policy create store "$BUCKET" /tmp/policy.json

mc admin user add store "$API_KEY_ID" "$API_SECRET_KEY"
mc admin policy attach store "$BUCKET" --user "$API_KEY_ID"

cat >/tmp/cors.xml <<CORS
<CORSConfiguration>
  <CORSRule>
    <AllowedOrigin>$CORS_ORIGIN</AllowedOrigin>
    <AllowedMethod>PUT</AllowedMethod>
    <AllowedMethod>GET</AllowedMethod>
    <AllowedMethod>HEAD</AllowedMethod>
    <AllowedHeader>*</AllowedHeader>
    <ExposeHeader>ETag</ExposeHeader>
    <MaxAgeSeconds>3600</MaxAgeSeconds>
  </CORSRule>
</CORSConfiguration>
CORS
mc cors set "store/$BUCKET" /tmp/cors.xml

echo "store/$BUCKET is set up"
trap 'exit 0' TERM
sleep infinity &
wait $!
