locals {
  name = "${var.project_name}-${var.environment}"

  dns_enabled = var.domain_name != ""
  app_domain  = local.dns_enabled ? "app.${var.domain_name}" : ""
  api_domain  = local.dns_enabled ? "api.${var.domain_name}" : ""

  zone_id = var.route53_zone_id != "" ? var.route53_zone_id : try(aws_route53_zone.this[0].zone_id, "")

  common_tags = merge(
    {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
      Workload    = "global-active-active-ledger"
    },
    var.tags,
  )

  # Endpoint de connexion PrivateLink, specifique au cluster.
  # Service name exemple : com.amazonaws.us-east-1.dsql-fnh4
  # Hostname exemple     : <cluster-id>.dsql-fnh4.us-east-1.on.aws
  dsql_service_ids = {
    primary = replace(
      aws_dsql_cluster.primary.vpc_endpoint_service_name,
      "com.amazonaws.${var.primary_region}.",
      "",
    )
    secondary = replace(
      aws_dsql_cluster.secondary.vpc_endpoint_service_name,
      "com.amazonaws.${var.secondary_region}.",
      "",
    )
  }

  # Hostnames utilises par l'application dans chaque VPC (DNS prive).
  dsql_endpoints = {
    primary   = "${aws_dsql_cluster.primary.identifier}.${local.dsql_service_ids.primary}.${var.primary_region}.on.aws"
    secondary = "${aws_dsql_cluster.secondary.identifier}.${local.dsql_service_ids.secondary}.${var.secondary_region}.on.aws"
  }
}
