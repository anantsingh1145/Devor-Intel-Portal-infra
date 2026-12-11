variable "name_prefix" {
  description = "Prefix for resource names/comments."
  type        = string
}

variable "domain_name" {
  description = "Primary hostname served (e.g. www.devor.net). Forwarded to the ALB as the Host header."
  type        = string
}

variable "root_domain" {
  description = "Apex hostname also served (e.g. devor.net)."
  type        = string
}

variable "origin_domain_name" {
  description = "The ALB's DNS name (CloudFront connects to this; the Host header it forwards is the viewer's, which matches the ALB certificate)."
  type        = string
}

variable "certificate_arn" {
  description = "ACM certificate ARN in us-east-1 covering domain_name and root_domain."
  type        = string
}

variable "origin_verify_secret" {
  description = "Value of the X-Origin-Verify header CloudFront adds to every origin request. The ALB can require it so the site is only reachable through CloudFront."
  type        = string
  sensitive   = true
}

variable "tags" {
  description = "Tags applied to the distribution."
  type        = map(string)
  default     = {}
}
