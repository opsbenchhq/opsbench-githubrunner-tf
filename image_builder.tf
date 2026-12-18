# ---------- Runner image builder (optional) ----------
#
# A GitHub workflow builds the runner image (gh-runner-*) in this account with Packer every week and
# deletes old ones, with GitHub OIDC (no stored keys). Only image_builder_github_subjects may assume the
# role. It can launch and image a build instance in this region only, may tag, stop, terminate or delete
# only what carries the build's tags (Purpose=gh-runner-image-build on the build instance,
# Purpose=gh-runner-image on images and their snapshots), and may write the pool's image parameter
# (asg.tf). Off while image_builder_github_subjects is empty.

locals {
  image_builder = length(var.image_builder_github_subjects) > 0
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = local.image_builder && var.image_builder_create_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = local.image_builder && !var.image_builder_create_oidc_provider ? 1 : 0
  url   = "https://token.actions.githubusercontent.com"
}

locals {
  github_oidc_provider_arn = !local.image_builder ? null : (
    var.image_builder_create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
  )
}

resource "aws_iam_role" "image_builder" {
  count                = local.image_builder ? 1 : 0
  name                 = "${var.name}-image-builder"
  max_session_duration = 3600
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.github_oidc_provider_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = { "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com" }
        StringLike   = { "token.actions.githubusercontent.com:sub" = var.image_builder_github_subjects }
      }
    }]
  })
}

resource "aws_iam_role_policy" "image_builder" {
  count = local.image_builder ? 1 : 0
  name  = "image-builder"
  role  = aws_iam_role.image_builder[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Read"
        Effect = "Allow"
        Action = [
          "ec2:DescribeAvailabilityZones", "ec2:DescribeImageAttribute", "ec2:DescribeImages",
          "ec2:DescribeInstanceStatus", "ec2:DescribeInstanceTypeOfferings", "ec2:DescribeInstances",
          "ec2:DescribeKeyPairs", "ec2:DescribeLaunchTemplateVersions", "ec2:DescribeLaunchTemplates",
          "ec2:DescribeRegions", "ec2:DescribeSecurityGroups", "ec2:DescribeSnapshots", "ec2:DescribeSubnets",
          "ec2:DescribeTags", "ec2:DescribeVolumes", "ec2:DescribeVpcs",
        ]
        Resource = "*"
      },
      {
        Sid    = "BuildInThisRegion"
        Effect = "Allow"
        Action = [
          "ec2:AuthorizeSecurityGroupIngress", "ec2:CreateImage", "ec2:CreateKeyPair", "ec2:CreateSecurityGroup",
          "ec2:DeleteKeyPair", "ec2:DeleteSecurityGroup", "ec2:RunInstances",
        ]
        Resource  = "*"
        Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
      },
      # Tags: on what a build call creates (Packer tags the instance, its disk, key pair, security group,
      # image and snapshot in the creating call), and on what already carries a build tag (Packer then
      # changes the new image's Purpose from gh-runner-image-build to gh-runner-image). Nothing else can
      # be tagged, so the role cannot tag a runner or another image to get to stop or delete it.
      {
        Sid      = "TagWhatTheBuildCreates"
        Effect   = "Allow"
        Action   = "ec2:CreateTags"
        Resource = "*"
        Condition = { StringEquals = {
          "aws:RequestedRegion" = var.region
          "ec2:CreateAction"    = ["RunInstances", "CreateImage", "CreateKeyPair", "CreateSecurityGroup"]
        } }
      },
      {
        Sid      = "RetagOnlyBuildOutput"
        Effect   = "Allow"
        Action   = "ec2:CreateTags"
        Resource = "*"
        Condition = { StringEquals = {
          "aws:RequestedRegion"     = var.region
          "ec2:ResourceTag/Purpose" = ["gh-runner-image-build", "gh-runner-image"]
        } }
      },
      {
        Sid      = "ChangeOnlyTheBuildInstance"
        Effect   = "Allow"
        Action   = ["ec2:DeleteVolume", "ec2:ModifyInstanceAttribute", "ec2:StopInstances", "ec2:TerminateInstances"]
        Resource = "*"
        Condition = { StringEquals = {
          "aws:RequestedRegion"     = var.region
          "ec2:ResourceTag/Purpose" = "gh-runner-image-build"
        } }
      },
      # gh-runner-image-build too: Packer sets the new image's description and IMDSv2 flag before it
      # changes the tag, and a build that fails after the image exists removes its own leftovers.
      {
        Sid      = "ChangeOnlyRunnerImages"
        Effect   = "Allow"
        Action   = ["ec2:DeregisterImage", "ec2:DeleteSnapshot", "ec2:ModifyImageAttribute"]
        Resource = "*"
        Condition = { StringEquals = {
          "aws:RequestedRegion"     = var.region
          "ec2:ResourceTag/Purpose" = ["gh-runner-image", "gh-runner-image-build"]
        } }
      },
      # After a good build the workflow points the runners at the new image, and the clean-up reads which
      # image they use: this one parameter only.
      {
        Sid       = "MoveRunnersToTheNewImage"
        Effect    = "Allow"
        Action    = ["ssm:GetParameter", "ssm:GetParameters", "ssm:PutParameter"]
        Resource  = aws_ssm_parameter.runner_image.arn
        Condition = { StringEquals = { "aws:RequestedRegion" = var.region } }
      },
    ]
  })
}
