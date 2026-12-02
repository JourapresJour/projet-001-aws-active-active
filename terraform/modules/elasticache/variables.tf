variable "name" {
  description = "Prefixe de nommage."
  type        = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_ids" {
  description = "Sous-reseaux prives du cache."
  type        = list(string)
}

variable "node_security_group_id" {
  description = "SG des noeuds EKS autorise a joindre le cache."
  type        = string
}

variable "max_data_gb" {
  type = number
}

variable "max_ecpu" {
  type = number
}

variable "engine" {
  description = "Moteur serverless : valkey ou redis."
  type        = string
  default     = "valkey"

  validation {
    condition     = contains(["valkey", "redis"], var.engine)
    error_message = "engine doit valoir valkey ou redis."
  }
}

variable "engine_version" {
  description = "Version majeure du moteur."
  type        = string
  default     = "8"
}

variable "tags" {
  type    = map(string)
  default = {}
}
