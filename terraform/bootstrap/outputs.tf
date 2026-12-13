output "state_bucket_name" {
  description = "Value to put in backend.hcl as bucket."
  value       = aws_s3_bucket.state.bucket
}

output "lock_table_name" {
  description = "Value to put in backend.hcl as dynamodb_table."
  value       = aws_dynamodb_table.locks.name
}
