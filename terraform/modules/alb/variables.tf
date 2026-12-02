variable "name" {
  description = "Prefixe de nommage."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "public_subnet_ids" {
  type = list(string)
}

variable "node_security_group_id" {
  description = "SG des noeuds EKS (cible du target group)."
  type        = string
}

variable "node_asg_name" {
  description = "Auto Scaling Group du node group EKS, pour l'enregistrement automatique des cibles."
  type        = string
}

variable "app_node_port" {
  description = "NodePort du Service Kubernetes."
  type        = number
}

variable "certificate_arn" {
  description = "Certificat ACM regional pour api.<domain>. Vide = HTTP seul (demo sans domaine)."
  type        = string
  default     = ""
}

variable "health_check_path" {
  type    = string
  default = "/healthz"
}

variable "tags" {
  type    = map(string)
  default = {}
}
