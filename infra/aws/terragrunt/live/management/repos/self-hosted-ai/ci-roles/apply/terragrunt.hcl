include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "common" {
  path           = find_in_parent_folders("common.hcl")
  merge_strategy = "deep"
}

# The double slash copies all of modules/, which the role module's read-access module needs.
terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt//modules/github-ci-apply-role"
}

locals {
  # Every self-hosted-ai resource is named self-hosted-ai-*.
  prefix = "self-hosted-ai"
  arn    = "arn:aws:%s:us-east-2:${get_aws_account_id()}:%s"

  # EC2 names its resources by random ID, so they're told apart by this tag.
  repo_tag = "amcaughan-personal/self-hosted-ai"
}

inputs = {
  repo                = "self-hosted-ai"
  oidc_subject_prefix = "repo:amcaughan-personal@271645414/self-hosted-ai@1481286945"

  # One environment, like the cluster it runs on. Applies wait for approval.
  github_environments = ["infra-production"]

  # The repo's own resources: the runner's image registry, a bucket for model weights, and what a
  # rented GPU machine starts from (its launch template, security group and instance profile).
  # Not the machine itself: this role can't start one, so CI can't spend money on GPUs.
  manage_statements = [
    {
      sid       = "ImageRegistries"
      actions   = ["ecr:CreateRepository", "ecr:PutLifecyclePolicy", "ecr:PutImageTagMutability", "ecr:PutImageScanningConfiguration", "ecr:TagResource", "ecr:UntagResource"]
      resources = [format(local.arn, "ecr", "repository/${local.prefix}-*")]
    },
    {
      sid       = "Buckets"
      actions   = ["s3:CreateBucket", "s3:PutBucketPolicy", "s3:PutBucketPublicAccessBlock", "s3:PutBucketTagging", "s3:PutEncryptionConfiguration", "s3:PutLifecycleConfiguration"]
      resources = ["arn:aws:s3:::${local.prefix}-*"]
    },
    {
      sid        = "CreateTaggedGpuMachineParts"
      actions    = ["ec2:CreateSecurityGroup", "ec2:CreateLaunchTemplate"]
      resources  = [format(local.arn, "ec2", "security-group/*"), format(local.arn, "ec2", "launch-template/*")]
      conditions = [{ test = "StringEquals", variable = "aws:RequestTag/Repo", values = [local.repo_tag] }]
    },
    # CreateSecurityGroup also authorizes against the VPC, which carries no request tags. The
    # default VPC, which it uses, has no tags at all.
    {
      sid       = "SecurityGroupsInAnyVpc"
      actions   = ["ec2:CreateSecurityGroup"]
      resources = [format(local.arn, "ec2", "vpc/*")]
    },
    {
      sid        = "TagOnCreate"
      actions    = ["ec2:CreateTags"]
      resources  = [format(local.arn, "ec2", "security-group/*"), format(local.arn, "ec2", "launch-template/*")]
      conditions = [{ test = "StringEquals", variable = "ec2:CreateAction", values = ["CreateSecurityGroup", "CreateLaunchTemplate"] }]
    },
    # No inbound rules: the machine is reached through Session Manager. Terraform revokes the
    # allow-all outbound rule every new group comes with, then adds its own.
    {
      sid = "ChangeTaggedGpuMachineParts"
      actions = [
        "ec2:AuthorizeSecurityGroupEgress", "ec2:RevokeSecurityGroupEgress",
        "ec2:CreateLaunchTemplateVersion", "ec2:ModifyLaunchTemplate",
      ]
      resources  = [format(local.arn, "ec2", "security-group/*"), format(local.arn, "ec2", "launch-template/*")]
      conditions = [{ test = "StringEquals", variable = "aws:ResourceTag/Repo", values = [local.repo_tag] }]
    },
    {
      sid       = "InstanceProfiles"
      actions   = ["iam:CreateInstanceProfile", "iam:AddRoleToInstanceProfile", "iam:TagInstanceProfile", "iam:UntagInstanceProfile"]
      resources = ["arn:aws:iam::${get_aws_account_id()}:instance-profile/${local.prefix}-*"]
    },
  ]

  # The repo's roles: its rented machines' (Session Manager, and its own buckets) and the one AWS's
  # scheduler uses to delete those machines at their deadline.
  boundary_statements = [
    {
      sid       = "ReadOwnBuckets"
      actions   = ["s3:GetObject", "s3:ListBucket", "s3:GetBucketLocation"]
      resources = ["arn:aws:s3:::${local.prefix}-*", "arn:aws:s3:::${local.prefix}-*/*"]
    },
    # For the machine that copies models into their bucket. It can't delete anything.
    {
      sid       = "WriteOwnBuckets"
      actions   = ["s3:PutObject", "s3:AbortMultipartUpload"]
      resources = ["arn:aws:s3:::${local.prefix}-*/*"]
    },
    # What the Session Manager agent needs for a tunnel. None of these can be limited to a resource.
    {
      sid = "SessionManager"
      actions = [
        "ssm:UpdateInstanceInformation",
        "ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel",
        "ssmmessages:OpenControlChannel", "ssmmessages:OpenDataChannel",
      ]
      resources = ["*"]
    },
    {
      sid        = "DeleteOwnMachines"
      actions    = ["ec2:TerminateInstances"]
      resources  = [format(local.arn, "ec2", "instance/*")]
      conditions = [{ test = "StringEquals", variable = "aws:ResourceTag/Repo", values = [local.repo_tag] }]
    },
  ]

  # Putting a role in an instance profile passes it to EC2.
  pass_role_services = ["ec2.amazonaws.com"]
}
