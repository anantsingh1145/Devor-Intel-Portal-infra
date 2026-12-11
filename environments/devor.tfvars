aws_region   = "ap-south-1"
project_name = "devor"
environment  = "prod"

# --- Networking ---
vpc_cidr            = "10.0.0.0/16"
azs                 = ["ap-south-1a", "ap-south-1b"]
public_subnet_cidrs = ["10.0.1.0/24", "10.0.2.0/24"]

# --- App / container ---
app_port          = 8501
health_check_path = "/"
image_tag         = "latest"

# 1 vCPU / 2 GB. Mumbai on-demand list price for this size is about $38/month; at AWS's "up to 70%"
# Spot discount it is about $11/month versus $19 for the old 0.5 vCPU / 1 GB on regular Fargate. It
# BREAKS EVEN at a 50% discount, and the real Mumbai Spot price is not published in the pricing API,
# so check Cost Explorer (ECS, daily) a few days after applying. For a saving that holds at any
# discount, use task_cpu = 512 / task_memory = 1024 (about $6/month at 70%).
# The extra CPU matters because a page render peaked at 82% of the old 0.5 vCPU (measured over 14 days);
# memory peaked at 56% of 1 GB, so 2 GB (the minimum for 1 vCPU) is ample.
task_cpu      = 1024
task_memory   = 2048
desired_count = 1

container_mount_path = "/data"

app_environment = {
  # chronicle@devor.net is GoDaddy Workspace Email — smtpout.secureserver.net
  # authenticates with that mailbox's regular password (no separate app
  # password for this product, unlike Gmail/Microsoft 365).
  SMTP_HOST        = "smtpout.secureserver.net"
  SMTP_PORT        = "587"
  SMTP_USER        = "chronicle@devor.net"
  EMAIL_RECIPIENTS = "you@example.com"
  # Points the app's SQLite file at the EFS mount (container_mount_path
  # above) so chronicle.db survives task restarts/redeploys.
  CHRONICLE_DB_PATH = "/data/chronicle.db"
  # Google sign-in (st.login) returns here; must match the OAuth client exactly.
  AUTH_REDIRECT_URI = "https://www.devor.net/oauth2callback"
}
# BEDROCK_MODEL_ID and AWS_REGION are merged into the container's environment
# in main.tf (from bedrock_inference_profile_id/aws_region below) — not
# listed here, to keep the model ID in one place.

# secret_names uses its default (SERPER_API_KEY, SMTP_PASSWORD, WEBHOOK_URL, GEMINI_API_KEY,
# GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET, AUTH_COOKIE_SECRET) —
# no code-supplied values anywhere. Set each one manually after apply:
#   aws secretsmanager put-secret-value --secret-id devor/prod/SERPER_API_KEY --secret-string '<value>'
# (repeat per secret). The ECS task will fail to start until all 7 have values.

# --- Bedrock (Claude via AWS Bedrock, no Anthropic API key needed) ---
# PLACEHOLDERS — verify before applying:
#   aws bedrock list-inference-profiles --region ap-south-1
#   aws bedrock list-foundation-models --region ap-south-1
# ap-south-1 may not host Claude directly; a cross-region profile (e.g. an
# "apac." prefix) may be required, and its primary invocation region may
# differ from ap-south-1 — confirm both before relying on this.
bedrock_inference_profile_id = "global.anthropic.claude-haiku-4-5-20251001-v1:0"
bedrock_foundation_model_id  = "anthropic.claude-haiku-4-5-20251001-v1:0"

# --- Autoscaling ---
enable_autoscaling       = true
autoscaling_min_capacity = 1
# One task only: the container runs the scheduler (daily/weekly emails) and a SQLite file on EFS,
# neither of which tolerates two copies. Autoscaling never triggered in 14 days of metrics.
autoscaling_max_capacity = 1
autoscaling_cpu_target   = 65

# Run on Fargate Spot (about 70% cheaper than regular Fargate). AWS can reclaim a Spot task with a
# 2-minute warning; ECS then starts a replacement, which means roughly a minute of downtime now and
# then. There is no automatic fallback to regular Fargate if Spot capacity is unavailable, so if
# the site ever fails to come back, set fargate_weight = 100 / fargate_base = 1 / fargate_spot_weight = 0
# and apply (about 5 minutes).
fargate_weight      = 0
fargate_base        = 0
fargate_spot_weight = 1

# --- Observability ---
container_insights_enabled = false
log_retention_in_days      = 30

# --- ECR ---
ecr_image_retention_count = 10
ecr_force_delete          = false

# --- EFS ---
efs_posix_uid = 1000
efs_posix_gid = 1000

# --- Custom domain: app is reachable ONLY via this domain over HTTPS ---
# DNS is hosted in Route 53 (see dns.tf for the nameserver-switch bootstrap).
# Apex and www both serve the app.
domain_name = "www.devor.net"
root_domain = "devor.net"

# CloudFront in front of the ALB (lower latency from far-away networks; free tier covers the traffic).
# Rollback: set cdn_enabled = false and apply; DNS points back at the ALB within about a minute.
cdn_enabled = true
# Phase 2 (a follow-up apply, after verifying the site through CloudFront): make the ALB refuse
# non-CloudFront traffic. This also switches the app to trust CloudFront's X-Forwarded-For hop
# (CHRONICLE_PROXY_HOPS=2), which is only safe once direct access to the ALB is closed.
cdn_enforce = false

# Recreate GoDaddy Workspace email records here - they vanish on NS switch.
# Verify against GoDaddy's DNS page before switching nameservers.
extra_dns_records = {
  mx    = { name = "devor.net", type = "MX", records = ["10 mailstore1.secureserver.net.", "0 smtp.secureserver.net."] }
  spf   = { name = "devor.net", type = "TXT", records = ["v=spf1 include:secureserver.net -all"] }
  dmarc = { name = "_dmarc.devor.net", type = "TXT", records = ["v=DMARC1; p=quarantine; adkim=r; aspf=r; rua=mailto:dmarc_rua@onsecureserver.net;"] }
  email = { name = "email.devor.net", type = "CNAME", records = ["email.secureserver.net."] }
}

# --- Budget alert: the ALB adds a fixed hourly cost on top of everything
# else here — raise this once you see the real number, don't leave it at 20.
monthly_budget_usd         = "20"
budget_notification_emails = ["chronicle@devor.net"]

tags = {
  Owner = "anantsingh1145"
}
