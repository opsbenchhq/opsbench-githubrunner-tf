terraform {
  required_version = ">= 1.9"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    github = {
      source  = "integrations/github"
      version = "~> 6.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }
}

provider "aws" {
  region  = var.region
  profile = var.aws_profile

  default_tags {
    tags = {
      Project   = var.name
      ManagedBy = "terraform"
      Owner     = var.github_owner
    }
  }
}

# The GitHub provider uses the same PAT the runners use, read from Parameter Store,
# so the token never sits in a tfvars file.
provider "github" {
  owner = var.github_owner
  token = data.aws_ssm_parameter.github_pat.value
}

# Same PAT, for the webhooks on the organization's repos.
provider "github" {
  alias = "org"
  owner = var.github_org
  token = data.aws_ssm_parameter.github_org_pat.value
}
