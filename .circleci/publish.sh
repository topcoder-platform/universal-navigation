#!/usr/bin/env bash
set -euo pipefail

stage=${1:?expected dev or prod}
case "$stage" in
  dev)  branch=dev; account=811668436784; host=uni-nav.topcoder-dev.com ;;
  prod) branch=master; account=409275337247; host=uni-nav.topcoder.com ;;
  *) exit 2 ;;
esac
[[ "$CIRCLE_BRANCH" == "$branch" ]]
for bundle in tc-universal-nav.js nudge.js; do test -s "dist/v1/$bundle"; done
test -d dist/v1/assets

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

# Publish dependencies before overwriting the stable entry points.
target="s3://uni-nav-s3-$stage/v1"
upload=(--only-show-errors --cache-control 'max-age=0,s-maxage=86400')
aws s3 cp dist/v1/ "$target/" --recursive --no-follow-symlinks \
  --exclude nudge.js --exclude tc-universal-nav.js "${upload[@]}"
for bundle in nudge.js tc-universal-nav.js; do
  aws s3 cp "dist/v1/$bundle" "$target/$bundle" --content-type application/javascript "${upload[@]}"
done
invalidation=$(aws cloudfront create-invalidation --distribution-id "$distribution" \
  --paths '/v1/*' --query Invalidation.Id --output text)
aws cloudfront wait invalidation-completed --distribution-id "$distribution" --id "$invalidation"
for bundle in nudge.js tc-universal-nav.js; do
  curl --fail --silent --show-error --retry 3 "https://$host/v1/$bundle" --output "$scratch/$bundle"
  cmp "dist/v1/$bundle" "$scratch/$bundle"
done
