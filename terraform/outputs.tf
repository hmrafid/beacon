output "instance_id" {
  description = "EC2 instance ID. Session Manager uses this to connect."
  value       = aws_instance.beacon.id
}

output "public_ip" {
  description = "Public address of the application."
  value       = aws_instance.beacon.public_ip
}

output "log_group_name" {
  description = "CloudWatch log group that receives container logs."
  value       = aws_cloudwatch_log_group.beacon.name
}

output "deploy_role_arn" {
  description = "Role ARN for the GitHub variable AWS_DEPLOY_ROLE_ARN. Null when enable_github_deploy is false."
  value       = try(aws_iam_role.github_deploy[0].arn, null)
}
