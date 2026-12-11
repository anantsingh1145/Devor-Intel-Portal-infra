# Internet-facing ALB: the only entry point into the app. It terminates TLS
# with the ACM cert, and its listener rule/default-action combo below is what
# enforces "reachable only via var.domain_name" - not just the security group.
resource "aws_lb" "this" {
  name               = "${var.name_prefix}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [var.security_group_id]
  subnets            = var.subnet_ids

  tags = var.tags
}

resource "aws_lb_target_group" "app" {
  name        = "${var.name_prefix}-tg"
  port        = var.target_port
  protocol    = "HTTP"
  vpc_id      = var.vpc_id
  target_type = "ip"

  # Connections on a stopping task are dropped after 30 s instead of the default 300 s, so a
  # replaced task takes over (and deploys finish) much sooner. Streamlit sessions reconnect.
  deregistration_delay = 30

  # Probe every 10 s (was 30 s) so a replacement task is registered ~20 s after it starts instead of
  # ~60 s. unhealthy_threshold 5 keeps the same ~50 s tolerance for a busy moment before pulling a
  # task out. The path is the static shell, so these probes are cheap.
  health_check {
    path                = var.health_check_path
    matcher             = "200-399"
    interval            = 10
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 5
  }

  tags = var.tags
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      # Hard-coded host, not "#{host}" - so hitting the ALB by its own
      # AWS-generated DNS name on port 80 still redirects to the real domain
      # instead of echoing back whatever Host header the request came in
      # with.
      host        = var.domain_name
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.this.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.certificate_arn

  # Response headers the app cannot set itself (Streamlit has no header hook).
  # CSP is limited to frame-ancestors: the app injects inline CSS/JS, so a full
  # script-src policy would break it. X-Frame-Options covers older browsers.
  routing_http_response_server_enabled                         = false
  routing_http_response_strict_transport_security_header_value = "max-age=31536000; includeSubDomains"
  routing_http_response_x_content_type_options_header_value    = "nosniff"
  routing_http_response_x_frame_options_header_value           = "SAMEORIGIN"
  routing_http_response_content_security_policy_header_value   = "frame-ancestors 'self'"

  # Default action, not the app: anything reaching this listener with a
  # Host header other than var.domain_name (the ALB's own DNS name, a
  # spoofed Host/SNI against the raw IP, etc.) lands here instead of the app.
  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Forbidden"
      status_code  = "403"
    }
  }
}

# Streamlit serves Prometheus-style metrics (live session counts, cache sizes) to anyone.
# Answer 403 at the edge. Must sit BELOW the app rule's number so it is evaluated first.
locals {
  # Streamlit serves the metrics at both /_stcore/metrics and /st-metrics (METRIC_ENDPOINT).
  # Two wildcard patterns cover both, plus trailing-slash forms. Verified locally that percent-encoded
  # and dot-segment variants never reach the handler.
  metrics_paths = ["/_stcore/metrics*", "/st-metrics*"]
  rule_hosts    = [var.domain_name, var.root_domain]
}

resource "aws_lb_listener_rule" "block_metrics" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 1

  action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Forbidden"
      status_code  = "403"
    }
  }

  condition {
    host_header {
      values = local.rule_hosts
    }
  }

  condition {
    path_pattern {
      values = local.metrics_paths
    }
  }

  # An ALB rule accepts at most 5 condition values IN TOTAL (not adjustable), counting every value of
  # every condition. AWS only enforces it at apply time, so check it at plan time.
  lifecycle {
    precondition {
      condition     = length(local.rule_hosts) + length(local.metrics_paths) <= 5
      error_message = "An ALB listener rule can hold at most 5 condition values in total; this rule has ${length(local.rule_hosts) + length(local.metrics_paths)}."
    }
  }

  # The app rule currently holds priority 1; it must move to 10 before this rule can take 1.
  depends_on = [aws_lb_listener_rule.app]
}

resource "aws_lb_listener_rule" "app" {
  listener_arn = aws_lb_listener.https.arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.app.arn
  }

  condition {
    host_header {
      values = [var.domain_name, var.root_domain]
    }
  }

  # Phase 2: only traffic that came through CloudFront (it adds this header) reaches the app.
  dynamic "condition" {
    for_each = var.origin_verify_secret == null ? [] : [1]
    content {
      http_header {
        http_header_name = "X-Origin-Verify"
        values           = [var.origin_verify_secret]
      }
    }
  }
}
