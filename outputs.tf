output "webhook_url" {
  value = "${aws_apigatewayv2_stage.default.invoke_url}webhook"
}

output "asg_name" {
  value = aws_autoscaling_group.runners.name
}

output "runner_label" {
  description = "Put this in `runs-on:` for the jobs that should use these runners."
  value       = var.runner_label
}

output "runner_image" {
  description = "What the launch template names as its image: the pool's image parameter once a baked runner image exists, Canonical's Ubuntu 24.04 parameter before that."
  value       = local.runner_image
}

output "runner_image_id" {
  description = "The AMI new runners start from, as of the last plan or apply (the weekly image build moves the parameter between applies)."
  value       = local.has_runner_image ? aws_ssm_parameter.runner_image.insecure_value : local.ubuntu_ami_id
}

output "runner_image_parameter" {
  description = "Parameter Store name the runner image workflow writes the new AMI id to."
  value       = aws_ssm_parameter.runner_image.name
}

output "image_builder_role_arn" {
  description = "Role the runner image workflow assumes in this account (null: no role)."
  value       = length(var.image_builder_github_subjects) > 0 ? aws_iam_role.image_builder[0].arn : null
}

output "subnets" {
  value = data.aws_subnets.runners.ids
}
