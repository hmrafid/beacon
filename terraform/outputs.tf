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
