#!/bin/bash

# ask the user for the stage if it wasn't passed in
stage=$1
if [[ -z $stage ]]
    then
        echo "Enter name of stage:"
        read STAGE
        stage=$STAGE
fi

# if we didn't get a stage, we can't deploy
if [[ -z $stage ]]
    then
        echo "Stage is required. Cancelling deployment."
        exit 2
fi

if [[ $stage != "dev" && $stage != "prod" ]]
    then
        echo "Stage must be 'dev' or 'prod'. Cancelling deployment."
        exit 2
fi

if [ $stage == "dev" ]
    then
        export DOMAIN=topcoder-dev.com
fi

if [ $stage == "prod" ]
    then
        export DOMAIN=topcoder.com
fi

# get the stack and queue names
stackName=Universal-Navigation-$stage
template=uni-nav.deploy.yml
echo "Template: $template"
echo "Stage: $stage"
echo "Stack name: $stackName"
echo "Domain: $DOMAIN"
echo "AWS Profile: $AWS_PROFILE"

# approve the deployment
silent=$2
if [[ -z $silent ]]
    then
        echo "Are you sure you want to deploy? Y/n"
        read SILENT
        silent=$SILENT
fi

if [[ $silent != "Y" ]]
    then
        echo "Deployment cancelled"
        exit 3
fi

# Keep the WAF web ACL that is attached to the live distribution. A stack
# update that leaves WebACLId out detaches it from CloudFront.
webAclArn=""
distribution=$(aws cloudformation describe-stack-resource \
    --stack-name $stackName --logical-resource-id Cdn \
    --query StackResourceDetail.PhysicalResourceId --output text \
    --profile $AWS_PROFILE 2>/dev/null || true)
if [[ -n $distribution ]]
    then
        webAclArn=$(aws cloudfront get-distribution-config --id "$distribution" \
            --query DistributionConfig.WebACLId --output text --profile $AWS_PROFILE)
fi
echo "Web ACL: ${webAclArn:-none}"

echo "Deploy (i.e. create or update) the stack w/the params"

aws cloudformation deploy \
    --stack-name $stackName \
    --template-file $template \
    --profile $AWS_PROFILE \
    --parameter-overrides \
        Stage=$stage \
        Domain=$DOMAIN \
        WebAclArn=$webAclArn
