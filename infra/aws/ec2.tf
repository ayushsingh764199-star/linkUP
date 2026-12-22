# The server (syllabus: EC2, cloud servers).

resource "aws_instance" "server" {
  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = var.instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.web.id]
  iam_instance_profile   = aws_iam_instance_profile.server.name

  root_block_device {
    volume_size = 20
    volume_type = "gp3"
    encrypted   = true # encryption at rest
  }

  metadata_options {
    http_tokens = "required" # IMDSv2 only (blocks a common credential-theft trick)
  }

  user_data = templatefile("${path.module}/user_data.sh.tftpl", {
    region   = var.region
    registry = local.registry
    compose  = file("${path.module}/../../deploy/aws/compose.yml")
  })
  user_data_replace_on_change = false

  tags = { Name = "linkup" } # GitHub Actions finds the server by this tag

  lifecycle {
    ignore_changes = [ami] # don't rebuild the server every time AWS publishes a new image
  }
}

# Fixed public address, so the app's server URL never changes.
resource "aws_eip" "server" {
  instance = aws_instance.server.id
  domain   = "vpc"
  tags     = { Name = "linkup-ip" }
}
