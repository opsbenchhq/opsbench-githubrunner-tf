variable "name" {
  description = "Prefix for every resource name."
  type        = string
  default     = "gh-runners"
}

variable "region" {
  type    = string
  default = "us-east-1"
}

variable "aws_profile" {
  description = "AWS CLI profile Terraform uses."
  type        = string
  default     = "devopslab"
}

variable "github_owner" {
  description = "GitHub user or org that owns the repo."
  type        = string
  default     = "limanalhassan"
}

variable "github_repos" {
  description = "Repos the runners serve (same owner). The first one names the webhook secret parameter."
  type        = list(string)
  default     = ["devops-labs"]
}

variable "github_org" {
  description = "A GitHub organization whose repos (github_org_repos) the same runners also serve."
  type        = string
  default     = "opsbenchhq"
}

variable "github_org_pat_parameter" {
  description = "SSM parameter holding the token for github_org's repos. A fine-grained token reaches one owner only, so the org needs its own. Null: the same token as github_pat_parameter."
  type        = string
  default     = null
}

variable "github_org_repos" {
  description = "Repos under github_org the runners serve (names only). The PAT must reach them."
  type        = list(string)
  default     = []
}

locals {
  # Every repo the runners serve, as owner/name: the scaler watches them and a runner registers to one of them.
  all_repos = concat(
    [for r in var.github_repos : "${var.github_owner}/${r}"],
    [for r in var.github_org_repos : "${var.github_org}/${r}"],
  )
}

variable "github_pat_parameter" {
  description = "SSM Parameter Store name (SecureString, Standard tier) holding the fine-grained PAT. Create it by hand before the first apply."
  type        = string
  default     = "/gh-runners/devops-labs/pat"
}

variable "runner_label" {
  description = "Custom label the runners get. Jobs opt in with `runs-on: <this label>`."
  type        = string
  default     = "aws-m7i"
}

variable "instance_type" {
  type    = string
  default = "m7i-flex.large"
}

variable "max_runners" {
  description = "Hard cap on instances running at once (each uses 2 vCPU of your quota)."
  type        = number
  default     = 3
}

variable "overflow_after" {
  description = "0 for the first account's pool. A second account's pool sets the first pool's max_runners: it starts runners only for the jobs beyond that, so the two pools never both answer the same job."
  type        = number
  default     = 0
}

variable "on_demand_base_capacity" {
  description = "How many of the first instances are On-Demand. The rest follow on_demand_percentage_above_base."
  type        = number
  default     = 1
}

variable "on_demand_percentage_above_base" {
  description = "Percent On-Demand above the base. 0 = every extra runner is Spot. 100 = no Spot at all."
  type        = number
  default     = 0
}

variable "root_volume_size_gb" {
  type    = number
  default = 50
}

variable "idle_timeout_minutes" {
  description = "A runner that has not picked up a job this long after boot deregisters and terminates."
  type        = number
  default     = 15
}

variable "repick_minutes" {
  description = "A registered runner that has not picked up a job after this long deregisters and registers again to the repo whose job waits longest (another runner may have taken the job it came for)."
  type        = number
  default     = 2
}

variable "max_job_minutes" {
  description = "Safety cap: an instance is terminated after this long no matter what."
  type        = number
  default     = 90
}

variable "key_name" {
  description = "Optional EC2 key pair for SSH. Leave null and use SSM Session Manager instead."
  type        = string
  default     = null
}

variable "keep_failed_instances" {
  description = "Debug switch: when true, an instance whose bootstrap fails stays up so you can inspect it. Leave false normally."
  type        = bool
  default     = false
}

variable "reconcile_interval_minutes" {
  description = "How often the scaler re-checks GitHub for queued jobs (backs up the webhook)."
  type        = number
  default     = 2
}

variable "image_builder_github_subjects" {
  description = "OIDC subjects (sub claim, patterns allowed) of the GitHub workflows that may build and clean up the runner image in this account, e.g. repo:<owner>/<repo>:ref:refs/heads/main (use the exact form the repo sends: gh api repos/<owner>/<repo>/actions/oidc/customization/sub). Empty: no image builder role."
  type        = list(string)
  default     = []
}

variable "image_builder_create_oidc_provider" {
  description = "Create GitHub's OIDC provider for the image builder role. An account holds it only once: set false when it already exists."
  type        = bool
  default     = true
}

variable "budget_email" {
  description = "Email for the monthly budget alert. Null skips the budget."
  type        = string
  default     = null
}

variable "budget_monthly_usd" {
  type    = number
  default = 20
}
