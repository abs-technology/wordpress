#!/usr/bin/env bash
# Submit Cloud Build với tag = tên branch hiện tại.
#
# Quy ước tag:
#   - Default: TAG = branch name (sau khi strip prefix `wordpress-core-`)
#       wordpress-core-7-0  → 7-0
#   - --full-branch: TAG = nguyên branch name
#   - --with-timestamp: thêm hậu tố -YYYYMMDD-HHMM
#   - TAG=<custom>: override hoàn toàn
#
# Usage:
#   ./scripts/utils/gcb-submit.sh
#   ./scripts/utils/gcb-submit.sh --full-branch
#   ./scripts/utils/gcb-submit.sh --with-timestamp
#   TAG=v1.0.0 ./scripts/utils/gcb-submit.sh
#   AR_REGION=us-central1 AR_REPO=lms ./scripts/utils/gcb-submit.sh

set -euo pipefail

cd "$(dirname "$0")/../.."

AR_REGION="${AR_REGION:-asia-southeast1}"
AR_REPO="${AR_REPO:-wordpress-marketplace}"
IMAGE="${IMAGE:-wordpress-standard}"

BRANCH=$(git rev-parse --abbrev-ref HEAD)
BRAND="${BRANCH#wordpress-core-}"

case "${1:-}" in
    --full-branch)    TAG="${TAG:-$BRANCH}" ;;
    --with-timestamp) TAG="${TAG:-${BRAND}-$(date +%Y%m%d-%H%M)}" ;;
    *)                TAG="${TAG:-$BRAND}" ;;
esac

PROJECT_ID=$(gcloud config get-value project 2>/dev/null)
if [[ -z "$PROJECT_ID" ]]; then
    echo "ERROR: gcloud project chưa set. Chạy: gcloud config set project <PROJECT_ID>" >&2
    exit 1
fi

PLATFORMS="${PLATFORMS:-linux/amd64,linux/arm64}"
NO_CACHE_FLAG="${NO_CACHE:-}"

FULL_IMAGE="${AR_REGION}-docker.pkg.dev/${PROJECT_ID}/${AR_REPO}/${IMAGE}:${TAG}"

CACHE_INFO="ON (cache=${FULL_IMAGE}-buildcache)"
[[ "$NO_CACHE_FLAG" == "true" ]] && CACHE_INFO="OFF (--no-cache, fresh build)"

cat <<EOF
=====================================================================
Submit Cloud Build (Gen 2, region=${AR_REGION}):
  Project   : $PROJECT_ID
  Branch    : $BRANCH
  Image tag : $FULL_IMAGE
  Platforms : $PLATFORMS
  Cache     : $CACHE_INFO
=====================================================================
EOF

gcloud builds submit \
    --region="${AR_REGION}" \
    --config=cloudbuild.yaml \
    --substitutions="^@^_AR_REGION=${AR_REGION}@_AR_REPO=${AR_REPO}@_IMAGE=${IMAGE}@_BRANCH=${BRANCH}@_TAG=${TAG}@_PLATFORMS=${PLATFORMS}@_NO_CACHE=${NO_CACHE_FLAG}" \
    .
