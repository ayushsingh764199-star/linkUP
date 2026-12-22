# LinkUp on AWS (syllabus: Terraform, VPC, EC2, security groups, IAM).
#
#   cd infra/aws
#   terraform init
#   terraform plan      # shows what will be created
#   terraform apply     # creates it (type "yes")
#   terraform destroy   # deletes everything again
#
# What gets created (all in Mumbai, ap-south-1):
#   - a VPC with one public subnet, internet gateway and route table
#   - a security group that allows only web traffic (80/443) in; no SSH port at all
#   - one EC2 server (Amazon Linux 2023) running Docker, with a fixed Elastic IP
#   - two ECR repositories for the backend and web images
#   - an IAM role for the server (pull images, be reachable through SSM)
#   - an IAM role GitHub Actions can assume through OIDC (no AWS keys stored in GitHub)

terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
  default_tags {
    tags = {
      Project   = "linkup"
      ManagedBy = "terraform"
    }
  }
}

data "aws_caller_identity" "me" {}

data "aws_availability_zones" "available" {
  state = "available"
}

# Latest Amazon Linux 2023 image (comes with Docker packages, AWS CLI and the SSM agent).
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

locals {
  registry = "${data.aws_caller_identity.me.account_id}.dkr.ecr.${var.region}.amazonaws.com"
}
