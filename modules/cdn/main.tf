# CloudFront in front of the ALB. Why: from many networks every NEW connection to a single-region
# origin costs a long round trip (TCP + TLS + WebSocket upgrade each pay it). Viewers connect to a
# nearby edge instead, the edge keeps warm connections to the ALB, and Streamlit's ~70 static
# files (immutable, one-year cache headers) are served from the edge cache.
#
# Cost: CloudFront's always-free tier is 1 TB out + 10M requests a month and traffic from an ALB
# to CloudFront is free, so a site this size adds nothing to the bill.

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_cache_policy" "optimized" {
  name = "Managed-CachingOptimized"
}

# Forwards ALL viewer headers, including Host (the ALB listener rule and the app's WebSocket
# Origin check both depend on it) and the Sec-WebSocket-* / Upgrade headers.
data "aws_cloudfront_origin_request_policy" "all_viewer" {
  name = "Managed-AllViewer"
}

resource "aws_cloudfront_distribution" "this" {
  enabled         = true
  comment         = "${var.name_prefix} app (CloudFront in front of the ALB)"
  aliases         = [var.domain_name, var.root_domain]
  is_ipv6_enabled = false
  http_version    = "http2and3"
  # Includes the Asia/India edge locations; the cheaper classes do not.
  price_class = "PriceClass_200"

  origin {
    domain_name = var.origin_domain_name
    origin_id   = "alb"

    custom_origin_config {
      http_port                = 80
      https_port               = 443
      origin_protocol_policy   = "https-only"
      origin_ssl_protocols     = ["TLSv1.2"]
      origin_read_timeout      = 60
      origin_keepalive_timeout = 60
    }

    custom_header {
      name  = "X-Origin-Verify"
      value = var.origin_verify_secret
    }
  }

  # Everything dynamic (HTML shell, /_stcore/stream WebSocket, health): never cached.
  default_cache_behavior {
    target_origin_id         = "alb"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods           = ["GET", "HEAD"]
    compress                 = true
    cache_policy_id          = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer.id
  }

  # Streamlit's frontend bundle: content-hashed file names, served with
  # "public, immutable, max-age=31536000" by the app, so safe to cache at the edge.
  ordered_cache_behavior {
    path_pattern             = "/static/*"
    target_origin_id         = "alb"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD", "OPTIONS"]
    cached_methods           = ["GET", "HEAD"]
    compress                 = true
    cache_policy_id          = data.aws_cloudfront_cache_policy.optimized.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer.id
  }

  # Self-hosted fonts (app/static/fonts).
  ordered_cache_behavior {
    path_pattern             = "/app/static/*"
    target_origin_id         = "alb"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD", "OPTIONS"]
    cached_methods           = ["GET", "HEAD"]
    compress                 = true
    cache_policy_id          = data.aws_cloudfront_cache_policy.optimized.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer.id
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    acm_certificate_arn      = var.certificate_arn
    ssl_support_method       = "sni-only"
    minimum_protocol_version = "TLSv1.2_2021"
  }

  tags = var.tags
}
