variable "subscription_id" {
  type = string
}

variable "location" {
  type    = string
  default = "centralindia"
}

variable "name" {
  description = "Base name for all resources"
  type        = string
  default     = "hcl-sk-aks"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "vnet_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "aks_nodes_subnet_cidr" {
  type    = string
  default = "10.20.0.0/20"
}

variable "private_endpoints_subnet_cidr" {
  type    = string
  default = "10.20.16.0/24"
}

variable "kubernetes_version" {
  description = "null = latest default version offered by AKS in the region"
  type        = string
  default     = null
}

variable "node_vm_size" {
  type    = string
  default = "Standard_D4s_v5"
}

variable "node_min_count" {
  type    = number
  default = 2
}

variable "node_max_count" {
  type    = number
  default = 4
}

variable "alert_email" {
  description = "Email for Azure Monitor alerts (empty = no action group)"
  type        = string
  default     = ""
}
