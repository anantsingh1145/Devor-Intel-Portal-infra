output "dns_name" {
  description = "ALB's AWS-generated DNS name. Not a working app URL (the listener rule rejects any Host header other than var.domain_name) - only needed as the CNAME target when pointing var.domain_name at this ALB."
  value       = aws_lb.this.dns_name
}

output "zone_id" {
  description = "ALB's canonical hosted zone ID, needed for Route 53 alias records."
  value       = aws_lb.this.zone_id
}

output "target_group_arn" {
  description = "Target group ARN the ECS service registers tasks with. Depends on the listener rules so ECS cannot register targets before they exist (ordering lives on this one value, not on the whole module, so unrelated ALB changes do not defer lookups in the fargate module)."
  value       = aws_lb_target_group.app.arn

  depends_on = [
    aws_lb_listener_rule.app,
    aws_lb_listener_rule.block_metrics,
  ]
}

output "https_listener_arn" {
  description = "HTTPS listener ARN, used to sequence the ECS service after the listener/rule exist."
  value       = aws_lb_listener.https.arn
}
