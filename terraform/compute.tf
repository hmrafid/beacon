data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name = "name"
    # The broader al2023-ami-*-x86_64 pattern also matches the minimal AMI, which has no SSM agent.
    values = ["al2023-ami-2023.*-kernel-6.12-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

locals {
  subnet_id = sort(data.aws_subnets.public.ids)[0]
}

resource "aws_instance" "beacon" {
  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = var.instance_type
  subnet_id                   = local.subnet_id
  vpc_security_group_ids      = [aws_security_group.beacon.id]
  iam_instance_profile        = aws_iam_instance_profile.beacon.name
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/templates/user-data.sh.tftpl", {
    aws_region      = var.aws_region
    log_group       = aws_cloudwatch_log_group.beacon.name
    container_image = var.container_image
  })
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 8
    encrypted             = true
    delete_on_termination = true
  }

  tags = {
    Name = "beacon-${var.environment}"
  }
}
