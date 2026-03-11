output "ec2_public_ip" {
  description = "Public IP address of the AgroStack EC2 instance"
  value       = aws_instance.agrostack_app.public_ip
}

output "instance_id" {
  description = "EC2 Instance ID"
  value       = aws_instance.agrostack_app.id
}

output "s3_bucket_name" {
  description = "Name of the S3 bucket for file uploads"
  value       = aws_s3_bucket.agrostack_uploads.bucket
}

output "s3_bucket_arn" {
  description = "ARN of the S3 bucket"
  value       = aws_s3_bucket.agrostack_uploads.arn
}

output "iam_role_arn" {
  description = "ARN of the IAM role attached to the EC2 instance"
  value       = aws_iam_role.agrostack_ec2_role.arn
}

output "app_url" {
  description = "URL to access the AgroStack API"
  value       = "http://${aws_instance.agrostack_app.public_ip}:8080"
}

output "swagger_url" {
  description = "URL to access the Swagger UI"
  value       = "http://${aws_instance.agrostack_app.public_ip}:8080/swagger-ui.html"
}
