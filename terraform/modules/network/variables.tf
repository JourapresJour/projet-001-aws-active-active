variable "name" {
  description = "Prefixe de nommage."
  type        = string
}

variable "region" {
  description = "Region AWS du VPC."
  type        = string
}

variable "vpc_cidr" {
  description = "CIDR du VPC."
  type        = string
}

variable "az_count" {
  description = "Nombre de zones de disponibilite utilisees."
  type        = number
  default     = 2
}

variable "dsql_vpc_endpoint_service_name" {
  description = "Service name PrivateLink du cluster DSQL regional (com.amazonaws.<region>.dsql-xxxx)."
  type        = string
}

variable "tags" {
  description = "Tags communs."
  type        = map(string)
  default     = {}
}
