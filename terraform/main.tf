data "aws_caller_identity" "current" {}

data "aws_availability_zones" "available" {
  # Only the first two available zones are selected below; the subnet count cannot expand.
  #checkov:skip=CKV_AWS_394:AZs are sliced to two for this lab, keeping the subnet count fixed.
  state = "available"
}

locals {
  azs        = slice(data.aws_availability_zones.available.names, 0, 2)
  account_id = data.aws_caller_identity.current.account_id
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  # Registry module is pinned to an exact published version; CKV_TF_1 only recognizes Git commit refs.
  #checkov:skip=CKV_TF_1:Exact Terraform Registry release version is pinned.

  name = var.cluster_name
  cidr = var.vpc_cidr
  azs  = local.azs

  private_subnets = [for i in range(2) : cidrsubnet(var.vpc_cidr, 4, i)]
  public_subnets  = [for i in range(2) : cidrsubnet(var.vpc_cidr, 8, i + 48)]

  # One NAT gateway keeps lab cost down. Use one per AZ in production.
  enable_nat_gateway = true
  single_nat_gateway = true

  enable_flow_log                                 = true
  create_flow_log_cloudwatch_log_group            = true
  create_flow_log_cloudwatch_iam_role             = true
  flow_log_cloudwatch_log_group_retention_in_days = 30

  public_subnet_tags  = { "kubernetes.io/role/elb" = 1 }
  private_subnet_tags = { "kubernetes.io/role/internal-elb" = 1 }
}

# Nodes need outbound access through the private subnets' NAT gateway for bootstrap and image pulls.
#tfsec:ignore:aws-ec2-no-public-egress-sgr
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  # Registry module is pinned to an exact published version; CKV_TF_1 only recognizes Git commit refs.
  #checkov:skip=CKV_TF_1:Exact Terraform Registry release version is pinned.

  name               = var.cluster_name
  kubernetes_version = var.kubernetes_version

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  endpoint_private_access      = true
  endpoint_public_access       = length(var.bootstrap_public_access_cidrs) > 0
  endpoint_public_access_cidrs = var.bootstrap_public_access_cidrs

  # KMS envelope encryption for Kubernetes secrets
  create_kms_key    = true
  encryption_config = { resources = ["secrets"] }

  enabled_log_types                      = ["api", "audit", "authenticator", "controllerManager", "scheduler"]
  cloudwatch_log_group_retention_in_days = 30

  enable_irsa                              = true
  enable_cluster_creator_admin_permissions = true

  addons = {
    coredns    = {}
    kube-proxy = {}
    vpc-cni = {
      before_compute       = true
      configuration_values = jsonencode({ enableNetworkPolicy = "true" })
    }
  }

  eks_managed_node_groups = {
    default = {
      instance_types = var.node_instance_types
      min_size       = 2
      desired_size   = 3
      max_size       = 4
      metadata_options = {
        http_endpoint               = "enabled"
        http_tokens                 = "required"
        http_put_response_hop_limit = 2
      }
    }
  }
}
