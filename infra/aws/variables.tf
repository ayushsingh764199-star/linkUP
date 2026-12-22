variable "region" {
  description = "AWS region. Mumbai is closest to India."
  type        = string
  default     = "ap-south-1"
}

variable "github_repo" {
  description = "GitHub repo (owner/name) allowed to deploy through OIDC."
  type        = string
  default     = "ayushsingh764199-star/linkUP"
}

variable "instance_type" {
  description = "EC2 size. t3.micro = 2 vCPU, 1 GB RAM."
  type        = string
  default     = "t3.micro"
}

variable "vpc_cidr" {
  description = "Address range for the VPC (from the week 1 subnet plan)."
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidr" {
  type    = string
  default = "10.0.1.0/24"
}

variable "create_github_oidc_provider" {
  description = "Set to false if this AWS account already has the GitHub OIDC provider."
  type        = bool
  default     = true
}
