#!/usr/bin/env bash
set -euo pipefail

stage=${1:?expected dev or prod}
case "$stage" in
  dev)  branch=dev; account=811668436784; host=uni-nav.topcoder-dev.com ;;
  prod) branch=master; account=409275337247; host=uni-nav.topcoder.com ;;
  *) exit 2 ;;
esac
[[ "$CIRCLE_BRANCH" == "$branch" ]]
test -s dist/v1/tc-universal-nav.js
test -d dist/v1/assets
# nudge.js and the runtime assets live in one content-hashed directory.
mapfile -t versioned < <(find dist/v1 -mindepth 2 -maxdepth 2 -name nudge.js -printf '%h\n')
[[ ${#versioned[@]} -eq 1 ]]
asset_version=${versioned[0]#dist/v1/}
[[ "$asset_version" =~ ^[0-9a-f]{12}$ ]]
test -d "dist/v1/$asset_version/assets"
grep -qF "./$asset_version/nudge.js" dist/v1/tc-universal-nav.js

# Use the AWS CLI web identity provider. Keep the token outside the workspace.
umask 077
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE AWS_DEFAULT_PROFILE
export AWS_REGION=us-east-1 AWS_DEFAULT_REGION=us-east-1 AWS_EC2_METADATA_DISABLED=true
export AWS_ROLE_ARN="arn:aws:iam::$account:role/universal-navigation-$stage-deploy"
export AWS_ROLE_SESSION_NAME="nav-$CIRCLE_BUILD_NUM"
export AWS_WEB_IDENTITY_TOKEN_FILE="$scratch/token"
printf '%s' "${CIRCLE_OIDC_TOKEN_V3:?missing CircleCI OIDC v3 token}" > "$AWS_WEB_IDENTITY_TOKEN_FILE"
unset CIRCLE_OIDC_TOKEN_V3
identity=$(aws sts get-caller-identity --query Arn --output text)
[[ "$identity" == "arn:aws:sts::$account:assumed-role/universal-navigation-$stage-deploy/$AWS_ROLE_SESSION_NAME" ]]

distribution=$(aws cloudformation describe-stack-resource \
  --stack-name "Universal-Navigation-$stage" --logical-resource-id Cdn \
  --query StackResourceDetail.PhysicalResourceId --output text)
[[ "$distribution" =~ ^E[A-Z0-9]+$ ]]

# Publish dependencies before overwriting the stable entry point.
# Versioned files never change, so browsers may keep them for a year. Old
# versions stay in the bucket for pages that still run an older entry point.
# The entry point keeps a stable URL, so browsers recheck it after 5 minutes.
# /v1/assets keeps the old headers for anything linking to unversioned paths.
target="s3://uni-nav-s3-$stage/v1"
common=(--only-show-errors --no-follow-symlinks)
aws s3 cp "dist/v1/$asset_version/" "$target/$asset_version/" --recursive "${common[@]}" \
  --cache-control 'public,max-age=31536000,immutable'
aws s3 cp dist/v1/assets/ "$target/assets/" --recursive "${common[@]}" \
  --cache-control 'max-age=0,s-maxage=86400'
aws s3 cp dist/v1/tc-universal-nav.js "$target/tc-universal-nav.js" "${common[@]}" \
  --content-type application/javascript --cache-control 'max-age=300,s-maxage=86400'
invalidation=$(aws cloudfront create-invalidation --distribution-id "$distribution" \
  --paths /v1/tc-universal-nav.js '/v1/assets/*' --query Invalidation.Id --output text)
aws cloudfront wait invalidation-completed --distribution-id "$distribution" --id "$invalidation"
for bundle in "$asset_version/nudge.js" tc-universal-nav.js; do
  curl --fail --silent --show-error --retry 3 "https://$host/v1/$bundle" --output "$scratch/bundle.js"
  cmp "dist/v1/$bundle" "$scratch/bundle.js"
done
