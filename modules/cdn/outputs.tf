output "domain_name" {
  description = "The distribution's *.cloudfront.net name (Route 53 alias target)."
  value       = aws_cloudfront_distribution.this.domain_name
}

output "hosted_zone_id" {
  description = "CloudFront's fixed hosted zone ID for Route 53 alias records."
  value       = aws_cloudfront_distribution.this.hosted_zone_id
}
