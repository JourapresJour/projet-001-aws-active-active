variable "project_name" {
  description = "Nom court du projet (prefixe de toutes les ressources)."
  type        = string
  default     = "projet001"

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,20}$", var.project_name))
    error_message = "project_name doit etre en minuscules, alphanumerique et tirets (2 a 21 caracteres)."
  }
}

variable "environment" {
  description = "Environnement logique."
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "environment doit valoir dev, staging ou prod."
  }
}

variable "primary_region" {
  description = "Premiere region active (peer DSQL)."
  type        = string
  default     = "us-east-1"
}

variable "secondary_region" {
  description = "Seconde region active (peer DSQL)."
  type        = string
  default     = "us-west-2"
}

variable "witness_region" {
  description = "Region temoin DSQL, distincte des deux regions actives."
  type        = string
  default     = "us-east-2"
}

variable "vpc_cidr_primary" {
  description = "CIDR du VPC de la region primaire."
  type        = string
  default     = "10.0.0.0/16"
}

variable "vpc_cidr_secondary" {
  description = "CIDR du VPC de la region secondaire (ne doit pas chevaucher le primaire)."
  type        = string
  default     = "10.1.0.0/16"
}

variable "domain_name" {
  description = "Nom de domaine public (ex: exemple.com). Laisser vide pour un deploiement sans DNS ni TLS (demo via l'URL CloudFront)."
  type        = string
  default     = ""

  validation {
    condition     = var.domain_name == "" || can(regex("^([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\\.)+[a-z]{2,}$", var.domain_name))
    error_message = "domain_name doit etre un domaine DNS valide en minuscules, ou une chaine vide."
  }
}

variable "route53_zone_id" {
  description = "ID d'une hosted zone Route 53 existante pour domain_name. Laisser vide pour en creer une."
  type        = string
  default     = ""
}

variable "kubernetes_version" {
  description = "Version Kubernetes des clusters EKS (doit etre en support standard)."
  type        = string
  default     = "1.36"

  validation {
    condition     = can(regex("^1\\.(3[4-9]|[4-9][0-9])$", var.kubernetes_version))
    error_message = "kubernetes_version doit etre une version EKS recente (ex: 1.36)."
  }
}

variable "node_instance_types" {
  description = "Types d'instances des noeuds EKS (2 noeuds par region par defaut)."
  type        = list(string)
  default     = ["t3.medium"]
}

variable "node_desired_size" {
  description = "Nombre de noeuds souhaites par region."
  type        = number
  default     = 2
}

variable "node_min_size" {
  description = "Nombre minimal de noeuds par region."
  type        = number
  default     = 2
}

variable "node_max_size" {
  description = "Nombre maximal de noeuds par region."
  type        = number
  default     = 4
}

variable "node_disk_size_gb" {
  description = "Taille du disque racine des noeuds (Go)."
  type        = number
  default     = 30
}

variable "eks_public_access_cidrs" {
  description = "CIDR autorises a joindre l'endpoint public EKS (kubectl). Restreindre en production."
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

variable "dsql_deletion_protection" {
  description = "Active la protection contre la suppression des clusters DSQL. A laisser false pour pouvoir detruire la demo."
  type        = bool
  default     = false
}

variable "cache_max_data_gb" {
  description = "Limite haute de stockage ElastiCache Serverless (Go)."
  type        = number
  default     = 10
}

variable "cache_max_ecpu" {
  description = "Limite haute d'ECPU/s ElastiCache Serverless."
  type        = number
  default     = 5000
}

variable "cloudfront_price_class" {
  description = "Classe de prix CloudFront."
  type        = string
  default     = "PriceClass_100"

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.cloudfront_price_class)
    error_message = "cloudfront_price_class doit valoir PriceClass_100, PriceClass_200 ou PriceClass_All."
  }
}

variable "app_replicas" {
  description = "Nombre de replicas de l'API par region."
  type        = number
  default     = 3
}

variable "app_namespace" {
  description = "Namespace Kubernetes de l'application."
  type        = string
  default     = "ledger"
}

variable "app_service_account" {
  description = "ServiceAccount Kubernetes utilisee par l'API (cible de l'association EKS Pod Identity)."
  type        = string
  default     = "ledger-api"
}

variable "app_node_port" {
  description = "NodePort exposee par le Service Kubernetes et cible par l'ALB."
  type        = number
  default     = 30080
}

variable "log_retention_days" {
  description = "Retention des logs CloudWatch (EKS)."
  type        = number
  default     = 7
}

variable "tags" {
  description = "Tags additionnels appliques a toutes les ressources."
  type        = map(string)
  default     = {}
}
