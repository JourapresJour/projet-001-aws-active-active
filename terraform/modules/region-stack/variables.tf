variable "name" {
  description = "Prefixe de nommage propre a la region."
  type        = string
}

variable "region" {
  type = string
}

variable "vpc_cidr" {
  type = string
}

variable "kubernetes_version" {
  type = string
}

variable "node_instance_types" {
  type = list(string)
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
  type = list(string)
}

variable "dsql_cluster_arns" {
  type = list(string)
}

variable "dsql_vpc_endpoint_service_name" {
  description = "Service name PrivateLink specifique au cluster DSQL de cette region."
  type        = string
}

variable "hosted_zone_id" {
  description = "Zone Route 53 pour la validation ACM (vide si DNS desactive)."
  type        = string
  default     = ""
}

variable "api_domain" {
  description = "FQDN de l'API (api.<domain>), vide si DNS desactive."
  type        = string
  default     = ""
}

variable "app_namespace" {
  type = string
}

variable "app_service_account" {
  type = string
}

variable "app_node_port" {
  type = number
}

variable "cache_max_data_gb" {
  type = number
}

variable "cache_max_ecpu" {
  type = number
}

variable "log_retention_days" {
  type = number
}

variable "tags" {
  type    = map(string)
  default = {}
}
