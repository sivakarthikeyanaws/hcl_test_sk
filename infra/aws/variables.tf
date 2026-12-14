variable "region" {
  type    = string
  default = "ap-south-1"
}

variable "name" {
  description = "Base name for all resources"
  type        = string
  default     = "hcl-sk-eks"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "vpc_cidr" {
  type    = string
  default = "10.10.0.0/16"
}

variable "kubernetes_version" {
  description = "EKS version - check https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html and use one in standard support"
  type        = string
  default     = "1.34"
}

variable "node_instance_types" {
  type    = list(string)
  default = ["t3.large"]
}

variable "node_min_size" {
  type    = number
  default = 2
}

variable "node_max_size" {
  type    = number
  default = 4
}

variable "node_desired_size" {
  type    = number
  default = 2
}

variable "single_nat_gateway" {
  description = "true = one NAT (cheaper, dev). false = one NAT per AZ (HA, prod)"
  type        = bool
  default     = true
}

variable "admin_principal_arns" {
  description = "Extra IAM users/roles that get cluster-admin (e.g. your own IAM user). The Terraform caller is admin automatically."
  type        = list(string)
  default     = []
}

variable "backup_retention_days" {
  type    = number
  default = 30
}
