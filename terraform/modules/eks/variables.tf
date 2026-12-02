variable "name" {
  description = "Nom du cluster EKS."
  type        = string
}

variable "region" {
  description = "Region AWS du cluster."
  type        = string
}

variable "cluster_version" {
  description = "Version Kubernetes."
  type        = string
}

variable "vpc_id" {
  description = "VPC du cluster."
  type        = string
}

variable "private_subnet_ids" {
  description = "Sous-reseaux prives pour le plan de controle et les noeuds."
  type        = list(string)
}

variable "node_instance_types" {
  description = "Types d'instances des noeuds."
  type        = list(string)
}

variable "node_desired_size" {
  type = number
}

variable "node_min_size" {
  type = number
}

variable "node_max_size" {
  type = number
}

variable "node_disk_size_gb" {
  type = number
}

variable "eks_public_access_cidrs" {
  description = "CIDR autorises sur l'endpoint public de l'API EKS."
  type        = list(string)
}

variable "dsql_cluster_arns" {
  description = "ARN des clusters DSQL auxquels l'application doit se connecter."
  type        = list(string)
}

variable "app_namespace" {
  type = string
}

variable "app_service_account" {
  type = string
}

variable "admin_principal_arns" {
  description = "Principaux IAM supplementaires a qui donner un acces admin au cluster."
  type        = list(string)
  default     = []
}

variable "log_retention_days" {
  type = number
}

variable "tags" {
  type    = map(string)
  default = {}
}
