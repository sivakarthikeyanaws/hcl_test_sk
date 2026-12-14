data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  azs = slice(data.aws_availability_zones.available.names, 0, 3)

  tags = {
    Project     = "hcl_test_sk"
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# 3 AZs x (public /24, private /20, intra /24 for EKS control-plane ENIs)
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.16"

  name = "${var.name}-vpc"
  cidr = var.vpc_cidr
  azs  = local.azs

  # private: 10.10.0.0/20, 10.10.16.0/20, 10.10.32.0/20
  # public:  10.10.48.0/24 - 10.10.50.0/24
  # intra:   10.10.52.0/24 - 10.10.54.0/24
  private_subnets = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 4, i)]
  public_subnets  = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 8, i + 48)]
  intra_subnets   = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 8, i + 52)]

  enable_nat_gateway   = true
  single_nat_gateway   = var.single_nat_gateway
  enable_dns_hostnames = true
  enable_dns_support   = true

  # Subnet tags so the AWS load balancer integration finds the right subnets
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
  }

  # Network monitoring: VPC flow logs to CloudWatch
  enable_flow_log                                 = true
  create_flow_log_cloudwatch_log_group            = true
  create_flow_log_cloudwatch_iam_role             = true
  flow_log_cloudwatch_log_group_retention_in_days = 14
  flow_log_max_aggregation_interval               = 60
}
