#!/bin/sh
set -eu
cd "$(dirname "$0")"
bucket=${CASPER_STATE_BUCKET:?set by op run --env-file=op.env}
region=${AWS_REGION:?set by op run --env-file=op.env}
exec tofu init \
  -backend-config="bucket=$bucket" \
  -backend-config="region=$region" \
  -backend-config="endpoints={ s3 = \"https://s3.$region.backblazeb2.com\" }" \
  "$@"
