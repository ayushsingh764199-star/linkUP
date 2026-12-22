output "app_url" {
  description = "Open this in a browser. Put it in deploy/SERVER_URL for the APK."
  value       = "http://${aws_eip.server.public_ip}"
}

output "web_app_url" {
  value = "http://${aws_eip.server.public_ip}/app/"
}

output "github_role_arn" {
  description = "Save as the GitHub repo variable AWS_ROLE_ARN."
  value       = aws_iam_role.github_deploy.arn
}

output "instance_id" {
  value = aws_instance.server.id
}

output "ecr_registry" {
  value = local.registry
}
