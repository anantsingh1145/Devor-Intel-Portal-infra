variable "domain_name" {
  description = "Primary domain the certificate is issued for, e.g. \"www.devor.net\"."
  type        = string
}

variable "root_domain" {
  description = "Apex domain added as a SAN, e.g. \"devor.net\"."
  type        = string
}

variable "zone_id" {
  description = "Route 53 hosted zone ID where the DNS validation records are created."
  type        = string
}

variable "tags" {
  description = "Tags applied to the certificate."
  type        = map(string)
  default     = {}
}

variable "create_validation_records" {
  description = "Create the Route 53 DNS validation records. Set false for a second certificate for the same names in the same account (e.g. the us-east-1 CloudFront cert): ACM validation CNAMEs are identical across Regions, so the records created for the first certificate already validate it, and a second resource managing the same record would delete it on destroy."
  type        = bool
  default     = true
}
