data "aws_caller_identity" "current" {}

module "region_primary" {
  source = "./modules/region-stack"

  providers = {
    aws = aws
  }

  name                    = "${local.name}-primary"
  region                  = var.primary_region
  vpc_cidr                = var.vpc_cidr_primary
  kubernetes_version      = var.kubernetes_version
  node_instance_types     = var.node_instance_types
  node_desired_size       = var.node_desired_size
  node_min_size           = var.node_min_size
  node_max_size           = var.node_max_size
  node_disk_size_gb       = var.node_disk_size_gb
  eks_public_access_cidrs = var.eks_public_access_cidrs

  dsql_cluster_arns              = [aws_dsql_cluster.primary.arn, aws_dsql_cluster.secondary.arn]
  dsql_vpc_endpoint_service_name = aws_dsql_cluster.primary.vpc_endpoint_service_name
  hosted_zone_id                 = local.zone_id
  api_domain                     = local.api_domain
  app_namespace                  = var.app_namespace
  app_service_account            = var.app_service_account
  app_node_port                  = var.app_node_port
  cache_max_data_gb              = var.cache_max_data_gb
  cache_max_ecpu                 = var.cache_max_ecpu
  log_retention_days             = var.log_retention_days
  tags                           = local.common_tags

  depends_on = [
    aws_dsql_cluster.primary,
    aws_dsql_cluster.secondary,
  ]
}

module "region_secondary" {
  source = "./modules/region-stack"

  providers = {
    aws = aws.secondary
  }

  name                    = "${local.name}-secondary"
  region                  = var.secondary_region
  vpc_cidr                = var.vpc_cidr_secondary
  kubernetes_version      = var.kubernetes_version
  node_instance_types     = var.node_instance_types
  node_desired_size       = var.node_desired_size
  node_min_size           = var.node_min_size
  node_max_size           = var.node_max_size
  node_disk_size_gb       = var.node_disk_size_gb
  eks_public_access_cidrs = var.eks_public_access_cidrs

  dsql_cluster_arns              = [aws_dsql_cluster.primary.arn, aws_dsql_cluster.secondary.arn]
  dsql_vpc_endpoint_service_name = aws_dsql_cluster.secondary.vpc_endpoint_service_name
  hosted_zone_id                 = local.zone_id
  api_domain                     = local.api_domain
  app_namespace                  = var.app_namespace
  app_service_account            = var.app_service_account
  app_node_port                  = var.app_node_port
  cache_max_data_gb              = var.cache_max_data_gb
  cache_max_ecpu                 = var.cache_max_ecpu
  log_retention_days             = var.log_retention_days
  tags                           = local.common_tags

  depends_on = [
    aws_dsql_cluster.primary,
    aws_dsql_cluster.secondary,
  ]
}

# Registre d'images par region : les noeuds EKS tirent l'image localement,
# sans transfert inter-region.
resource "aws_ecr_repository" "app_primary" {
  name                 = "${var.project_name}/ledger-api"
  image_tag_mutability = "MUTABLE"
  force_delete         = var.environment != "prod"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = local.common_tags
}

resource "aws_ecr_repository" "app_secondary" {
  provider = aws.secondary

  name                 = "${var.project_name}/ledger-api"
  image_tag_mutability = "MUTABLE"
  force_delete         = var.environment != "prod"

  image_scanning_configuration {
    scan_on_push = true
  }

  tags = local.common_tags
}

resource "aws_ecr_lifecycle_policy" "app_primary" {
  repository = aws_ecr_repository.app_primary.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Conserver les 10 dernieres images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}

resource "aws_ecr_lifecycle_policy" "app_secondary" {
  provider   = aws.secondary
  repository = aws_ecr_repository.app_secondary.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Conserver les 10 dernieres images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}
