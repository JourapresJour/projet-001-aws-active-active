module "network" {
  source = "../network"

  name                           = var.name
  region                         = var.region
  vpc_cidr                       = var.vpc_cidr
  dsql_vpc_endpoint_service_name = var.dsql_vpc_endpoint_service_name
  tags                           = var.tags
}

module "eks" {
  source = "../eks"

  name                    = var.name
  region                  = var.region
  cluster_version         = var.kubernetes_version
  vpc_id                  = module.network.vpc_id
  private_subnet_ids      = module.network.private_subnet_ids
  node_instance_types     = var.node_instance_types
  node_desired_size       = var.node_desired_size
  node_min_size           = var.node_min_size
  node_max_size           = var.node_max_size
  node_disk_size_gb       = var.node_disk_size_gb
  eks_public_access_cidrs = var.eks_public_access_cidrs
  dsql_cluster_arns       = var.dsql_cluster_arns
  app_namespace           = var.app_namespace
  app_service_account     = var.app_service_account
  log_retention_days      = var.log_retention_days
  tags                    = var.tags
}

module "cache" {
  source = "../elasticache"

  name                   = var.name
  vpc_id                 = module.network.vpc_id
  subnet_ids             = module.network.private_subnet_ids
  node_security_group_id = module.eks.security_group_id
  max_data_gb            = var.cache_max_data_gb
  max_ecpu               = var.cache_max_ecpu
  tags                   = var.tags
}

# Le plan de controle et les noeuds peuvent joindre DSQL (port PostgreSQL)
# via l'endpoint d'interface prive du VPC.
resource "aws_vpc_security_group_ingress_rule" "dsql_from_eks" {
  security_group_id            = module.network.dsql_endpoint_security_group_id
  description                  = "PostgreSQL DSQL depuis EKS"
  referenced_security_group_id = module.eks.security_group_id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
}

# ---------------------------------------------------------------------------
# Certificat regional de l'ALB pour api.<domain>
# ---------------------------------------------------------------------------

resource "aws_acm_certificate" "api" {
  count = var.api_domain != "" ? 1 : 0

  domain_name       = var.api_domain
  validation_method = "DNS"

  tags = var.tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "api_cert_validation" {
  count = var.api_domain != "" ? 1 : 0

  allow_overwrite = true
  zone_id         = var.hosted_zone_id
  name            = tolist(aws_acm_certificate.api[0].domain_validation_options)[0].resource_record_name
  type            = tolist(aws_acm_certificate.api[0].domain_validation_options)[0].resource_record_type
  records         = [tolist(aws_acm_certificate.api[0].domain_validation_options)[0].resource_record_value]
  ttl             = 300
}

resource "aws_acm_certificate_validation" "api" {
  count = var.api_domain != "" ? 1 : 0

  certificate_arn         = aws_acm_certificate.api[0].arn
  validation_record_fqdns = [aws_route53_record.api_cert_validation[0].fqdn]
}

module "alb" {
  source = "../alb"

  name                   = var.name
  vpc_id                 = module.network.vpc_id
  public_subnet_ids      = module.network.public_subnet_ids
  node_security_group_id = module.eks.security_group_id
  node_asg_name          = module.eks.node_group_asg_name
  app_node_port          = var.app_node_port
  certificate_arn        = var.api_domain != "" ? aws_acm_certificate_validation.api[0].certificate_arn : ""
  tags                   = var.tags
}
