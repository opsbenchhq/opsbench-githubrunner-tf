# The second runner pool, in the OpsBench dev AWS account (profile opsbench-dev, ca-central-1; 32 vCPU quota approved 2026-12-17).
# Run from this folder:  terragrunt plan  /  terragrunt apply
# It uses the same Terraform code as the repo root, with its own state file here (terraform.tfstate,
# git-ignored), so it can never change the first pool (devopslab), which stays in the repo root.

# The same tool as the first pool (Terragrunt would pick OpenTofu when both are installed).
terraform_binary = "terraform"

terraform {
  source = "${get_repo_root()}//."
  # Never carry the first pool's settings or state into this one.
  exclude_from_copy = ["terraform.tfvars", "*.tfstate", "*.tfstate.*", "accounts/**", ".build/**"]
}

generate "backend" {
  path      = "backend.tf"
  if_exists = "overwrite"
  contents  = <<-HCL
    terraform {
      backend "local" {
        path = "${get_terragrunt_dir()}/terraform.tfstate"
      }
    }
  HCL
}

inputs = {
  region                   = "ca-central-1"
  aws_profile              = "opsbench-dev"
  github_owner             = "limanalhassan"
  github_repos             = ["devops-labs", "automations", "opsbench-infra"]
  github_org_repos         = ["opsbench-installation", "opsbench-download-web"]
  github_org_pat_parameter = "/gh-runners/opsbenchhq/pat" # its own token: a fine-grained token reaches one owner only
  runner_label             = "aws-m7i"

  max_runners                     = 16 # 16 x 2 vCPU = this account's 32 vCPU quota
  overflow_after                  = 16 # the first pool's max_runners: this pool only takes jobs 17 to 32
  on_demand_base_capacity         = 1
  on_demand_percentage_above_base = 100

  budget_monthly_usd = 20
}
