# Canonical publishes the current Ubuntu 24.04 AMI here. 24.04 matches GitHub's
# ubuntu-latest, so actions/setup-python and friends have prebuilt binaries for it.
# The fallback image.
data "aws_ssm_parameter" "ubuntu_ami" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

# Baked runner images in this account (AMI name gh-runner-*, tag Purpose=gh-runner-image, built with
# Packer: every tool and the actions runner already installed), newest first. None yet: the list is
# empty and the runners use plain Ubuntu, installing at boot. Only read to see whether there is one and
# for the image parameter's first value.
data "aws_ami_ids" "runner_image" {
  owners = ["self"]

  filter {
    name   = "name"
    values = ["gh-runner-*"]
  }
  filter {
    name   = "tag:Purpose"
    values = ["gh-runner-image"]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
}

locals {
  has_runner_image = length(data.aws_ami_ids.runner_image.ids) > 0
  # The SSM parameter's value is marked sensitive by the provider; a public AMI id is not a secret.
  ubuntu_ami_id = nonsensitive(data.aws_ssm_parameter.ubuntu_ami.value)
}

# The AMI id new runners start from, once there is a baked image. The launch template names this
# parameter, not an AMI id, and EC2 reads it at every launch: the weekly image build writes the new
# AMI id here after a good build, so runners move to it with no apply. Terraform only gives it its first
# value (the newest baked image, or Ubuntu while there is none) and never changes it again. To go back
# to an older image by hand:
#   aws ssm put-parameter --name /<name>/image-id --type String --data-type aws:ec2:image --overwrite --value ami-...
resource "aws_ssm_parameter" "runner_image" {
  name           = "/${var.name}/image-id"
  description    = "AMI id new GitHub runners start from. Written by the weekly runner image build."
  type           = "String"
  data_type      = "aws:ec2:image"
  insecure_value = local.has_runner_image ? data.aws_ami_ids.runner_image.ids[0] : local.ubuntu_ami_id

  lifecycle {
    ignore_changes = [insecure_value]
  }
}

locals {
  # With a baked image in the account: the parameter above. Without one: Canonical's public parameter,
  # so plain Ubuntu runners always get the current Ubuntu image (a stored id would go stale). The first
  # apply after the first image build moves the pool from the second to the first, once.
  runner_image = local.has_runner_image ? "resolve:ssm:${aws_ssm_parameter.runner_image.name}" : "resolve:ssm:${data.aws_ssm_parameter.ubuntu_ami.name}"
}

resource "aws_launch_template" "runner" {
  name_prefix   = "${var.name}-"
  image_id      = local.runner_image
  instance_type = var.instance_type
  key_name      = var.key_name

  # If the bootstrap ever falls back to `shutdown`, the instance is gone, not just stopped.
  instance_initiated_shutdown_behavior = "terminate"

  iam_instance_profile {
    arn = aws_iam_instance_profile.runner.arn
  }

  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [aws_security_group.runners.id]
    delete_on_termination       = true
  }

  block_device_mappings {
    device_name = "/dev/sda1" # Ubuntu root device
    ebs {
      volume_type           = "gp3"
      volume_size           = var.root_volume_size_gb
      encrypted             = true
      delete_on_termination = true
    }
  }

  # IMDSv2 only, hop limit 1: containers started by lab tests cannot reach the
  # instance role credentials.
  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  user_data = base64encode(templatefile("${path.module}/templates/user_data.sh.tftpl", {
    region                = var.region
    asg_name              = local.asg_name
    pat_parameter         = var.github_pat_parameter
    org_pat_parameter     = local.org_pat_parameter
    github_org            = var.github_org
    repos                 = join(" ", local.all_repos)
    runner_label          = var.runner_label
    idle_timeout_minutes  = var.idle_timeout_minutes
    repick_minutes        = var.repick_minutes
    max_job_minutes       = var.max_job_minutes
    keep_failed_instances = var.keep_failed_instances
  }))

  tag_specifications {
    resource_type = "instance"
    tags          = { Name = "${var.name}-runner" }
  }

  tag_specifications {
    resource_type = "volume"
    tags          = { Name = "${var.name}-runner" }
  }

  update_default_version = true
}

resource "aws_autoscaling_group" "runners" {
  name                = local.asg_name
  min_size            = 0
  max_size            = var.max_runners
  desired_capacity    = 0
  vpc_zone_identifier = data.aws_subnets.runners.ids
  health_check_type   = "EC2"

  # The scaler only ever raises desired capacity. Instances lower it themselves
  # when they finish, so the ASG must never pick a busy runner to kill.
  protect_from_scale_in = true
  suspended_processes   = ["AZRebalance"]
  capacity_rebalance    = false

  mixed_instances_policy {
    instances_distribution {
      on_demand_base_capacity                  = var.on_demand_base_capacity
      on_demand_percentage_above_base_capacity = var.on_demand_percentage_above_base
      spot_allocation_strategy                 = "price-capacity-optimized"
    }

    launch_template {
      launch_template_specification {
        launch_template_id = aws_launch_template.runner.id
        version            = "$Latest"
      }
      override {
        instance_type = var.instance_type
      }
    }
  }

  tag {
    key                 = "Name"
    value               = "${var.name}-runner"
    propagate_at_launch = true
  }

  lifecycle {
    # Owned by the scaler and the instances at runtime.
    ignore_changes = [desired_capacity]
  }
}
