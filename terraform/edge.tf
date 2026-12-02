# ---------------------------------------------------------------------------
# Route 53 : zone publique (optionnelle) et enregistrements
# ---------------------------------------------------------------------------

resource "aws_route53_zone" "this" {
  count = local.dns_enabled && var.route53_zone_id == "" ? 1 : 0

  name    = var.domain_name
  comment = "Zone publique ${var.domain_name} - ${local.name}"

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# CloudFront : point d'entree edge pour le trafic web.
# Le certificat viewer doit vivre en us-east-1, d'ou le provider dedie.
# ---------------------------------------------------------------------------

resource "aws_acm_certificate" "cloudfront" {
  count    = local.dns_enabled ? 1 : 0
  provider = aws.us_east_1

  domain_name       = local.app_domain
  validation_method = "DNS"

  tags = local.common_tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "cloudfront_cert_validation" {
  count = local.dns_enabled ? 1 : 0

  allow_overwrite = true
  zone_id         = local.zone_id
  name            = tolist(aws_acm_certificate.cloudfront[0].domain_validation_options)[0].resource_record_name
  type            = tolist(aws_acm_certificate.cloudfront[0].domain_validation_options)[0].resource_record_type
  records         = [tolist(aws_acm_certificate.cloudfront[0].domain_validation_options)[0].resource_record_value]
  ttl             = 300
}

resource "aws_acm_certificate_validation" "cloudfront" {
  count    = local.dns_enabled ? 1 : 0
  provider = aws.us_east_1

  certificate_arn         = aws_acm_certificate.cloudfront[0].arn
  validation_record_fqdns = [aws_route53_record.cloudfront_cert_validation[0].fqdn]
}

data "aws_cloudfront_cache_policy" "disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_origin_request_policy" "all_viewer_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

resource "aws_cloudfront_distribution" "this" {
  enabled         = true
  is_ipv6_enabled = true
  http_version    = "http2"
  comment         = "${local.name} - API edge"
  price_class     = var.cloudfront_price_class
  aliases         = local.dns_enabled ? [local.app_domain] : []

  origin {
    domain_name = module.region_primary.alb_dns_name
    origin_id   = "alb-primary"
    origin_path = ""

    connection_attempts = 3
    connection_timeout  = 10

    custom_origin_config {
      http_port                = 80
      https_port               = 443
      origin_protocol_policy   = "http-only"
      origin_ssl_protocols     = ["TLSv1.2"]
      origin_read_timeout      = 30
      origin_keepalive_timeout = 5
    }
  }

  origin {
    domain_name = module.region_secondary.alb_dns_name
    origin_id   = "alb-secondary"
    origin_path = ""

    connection_attempts = 3
    connection_timeout  = 10

    custom_origin_config {
      http_port                = 80
      https_port               = 443
      origin_protocol_policy   = "http-only"
      origin_ssl_protocols     = ["TLSv1.2"]
      origin_read_timeout      = 30
      origin_keepalive_timeout = 5
    }
  }

  origin_group {
    origin_id = "alb-group"

    failover_criteria {
      status_codes = [500, 502, 503, 504]
    }

    member {
      origin_id = "alb-primary"
    }

    member {
      origin_id = "alb-secondary"
    }
  }

  default_cache_behavior {
    target_origin_id         = "alb-group"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["DELETE", "GET", "HEAD", "OPTIONS", "PATCH", "POST", "PUT"]
    cached_methods           = ["GET", "HEAD"]
    cache_policy_id          = data.aws_cloudfront_cache_policy.disabled.id
    origin_request_policy_id = data.aws_cloudfront_origin_request_policy.all_viewer_except_host.id
    compress                 = true
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = !local.dns_enabled
    acm_certificate_arn            = local.dns_enabled ? aws_acm_certificate_validation.cloudfront[0].certificate_arn : null
    ssl_support_method             = local.dns_enabled ? "sni-only" : null
    minimum_protocol_version       = local.dns_enabled ? "TLSv1.2_2021" : null
  }

  tags = local.common_tags
}

# ---------------------------------------------------------------------------
# DNS applicatif
#   app.<domain> -> CloudFront (web edge, cache, bascule d'origine)
#   api.<domain> -> ALB regionaux via routage latence (active-active)
# ---------------------------------------------------------------------------

resource "aws_route53_record" "app_a" {
  count = local.dns_enabled ? 1 : 0

  zone_id = local.zone_id
  name    = local.app_domain
  type    = "A"

  alias {
    name                   = aws_cloudfront_distribution.this.domain_name
    zone_id                = aws_cloudfront_distribution.this.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "app_aaaa" {
  count = local.dns_enabled ? 1 : 0

  zone_id = local.zone_id
  name    = local.app_domain
  type    = "AAAA"

  alias {
    name                   = aws_cloudfront_distribution.this.domain_name
    zone_id                = aws_cloudfront_distribution.this.hosted_zone_id
    evaluate_target_health = false
  }
}

resource "aws_route53_record" "api_primary" {
  count = local.dns_enabled ? 1 : 0

  zone_id        = local.zone_id
  name           = local.api_domain
  type           = "A"
  set_identifier = "primary-${var.primary_region}"

  latency_routing_policy {
    region = var.primary_region
  }

  alias {
    name                   = module.region_primary.alb_dns_name
    zone_id                = module.region_primary.alb_zone_id
    evaluate_target_health = true
  }
}

resource "aws_route53_record" "api_secondary" {
  count = local.dns_enabled ? 1 : 0

  zone_id        = local.zone_id
  name           = local.api_domain
  type           = "A"
  set_identifier = "secondary-${var.secondary_region}"

  latency_routing_policy {
    region = var.secondary_region
  }

  alias {
    name                   = module.region_secondary.alb_dns_name
    zone_id                = module.region_secondary.alb_zone_id
    evaluate_target_health = true
  }
}
