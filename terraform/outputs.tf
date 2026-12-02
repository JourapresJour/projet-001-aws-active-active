output "project" {
  description = "Nom logique du projet."
  value = {
    project     = var.project_name
    environment = var.environment
    name        = local.name
    account_id  = data.aws_caller_identity.current.account_id
  }
}

output "regions" {
  description = "Regions active-active et region temoin."
  value = {
    primary     = var.primary_region
    secondary   = var.secondary_region
    witness     = var.witness_region
    dns_enabled = local.dns_enabled
    app_domain  = local.app_domain
    api_domain  = local.api_domain
  }
}

output "route53" {
  description = "Zone Route 53 et nameservers a deleguer chez le registrar."
  value = {
    zone_id     = local.zone_id
    nameservers = try(aws_route53_zone.this[0].name_servers, [])
  }
}

output "cloudfront" {
  description = "Distribution CloudFront."
  value = {
    distribution_id = aws_cloudfront_distribution.this.id
    domain_name     = aws_cloudfront_distribution.this.domain_name
    app_url         = local.dns_enabled ? "https://${local.app_domain}" : "https://${aws_cloudfront_distribution.this.domain_name}"
  }
}

output "api_url" {
  description = "URL d'API : DNS latence Route 53 si un domaine est configure, sinon URL CloudFront."
  value       = local.dns_enabled ? "https://${local.api_domain}" : "https://${aws_cloudfront_distribution.this.domain_name}"
}

output "dsql" {
  description = "Clusters Aurora DSQL appaires."
  value = {
    witness_region       = var.witness_region
    primary_identifier   = aws_dsql_cluster.primary.identifier
    secondary_identifier = aws_dsql_cluster.secondary.identifier
    primary_endpoint     = local.dsql_endpoints.primary
    secondary_endpoint   = local.dsql_endpoints.secondary
    primary_arn          = aws_dsql_cluster.primary.arn
    secondary_arn        = aws_dsql_cluster.secondary.arn
  }
}

output "regional_config" {
  description = "Configuration par region pour le deploiement de l'application (consommee par scripts/deploy-app.sh)."
  value = {
    primary = {
      region             = var.primary_region
      cluster_name       = module.region_primary.cluster_name
      alb_dns_name       = module.region_primary.alb_dns_name
      alb_zone_id        = module.region_primary.alb_zone_id
      target_group_arn   = module.region_primary.target_group_arn
      dsql_endpoint      = local.dsql_endpoints.primary
      redis_addr         = module.region_primary.redis_endpoint
      pod_identity_role  = module.region_primary.app_role_arn
      ecr_repository_url = aws_ecr_repository.app_primary.repository_url
    }
    secondary = {
      region             = var.secondary_region
      cluster_name       = module.region_secondary.cluster_name
      alb_dns_name       = module.region_secondary.alb_dns_name
      alb_zone_id        = module.region_secondary.alb_zone_id
      target_group_arn   = module.region_secondary.target_group_arn
      dsql_endpoint      = local.dsql_endpoints.secondary
      redis_addr         = module.region_secondary.redis_endpoint
      pod_identity_role  = module.region_secondary.app_role_arn
      ecr_repository_url = aws_ecr_repository.app_secondary.repository_url
    }
  }
}

output "kubectl_commands" {
  description = "Commandes pour configurer kubectl sur les deux clusters."
  value = {
    primary   = "aws eks update-kubeconfig --name ${module.region_primary.cluster_name} --region ${var.primary_region} --alias ${local.name}-primary"
    secondary = "aws eks update-kubeconfig --name ${module.region_secondary.cluster_name} --region ${var.secondary_region} --alias ${local.name}-secondary"
  }
}

output "app" {
  description = "Parametres de deploiement Kubernetes de l'API."
  value = {
    namespace       = var.app_namespace
    service_account = var.app_service_account
    node_port       = var.app_node_port
    replicas        = var.app_replicas
    sessions_ttl    = "30m"
  }
}

output "next_steps" {
  description = "Rappel des etapes de deploiement applicatif."
  value = [
    "1. Verifier le preflight : ./scripts/preflight.sh",
    "2. Provisionner : terraform -chdir=terraform apply",
    "3. Deployer l'application : ./scripts/deploy-app.sh",
    "4. Tester : ./scripts/smoke-test.sh",
    "5. Mesurer la latence : python scripts/load-test.py --url <api_url>",
    "6. Detruire : ./scripts/destroy.sh",
  ]
}
