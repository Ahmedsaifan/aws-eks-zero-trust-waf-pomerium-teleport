variable "region" {
  description = "AWS region"
  type        = string
  default     = "ap-southeast-1"
}

variable "cluster_name" {
  description = "EKS cluster name, also used as a resource prefix"
  type        = string
  default     = "zero-trust-eks"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version (keep within standard support)"
  type        = string
  default     = "1.36"
}

variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.20.0.0/16"
}

variable "domain" {
  description = "Base domain you control"
  type        = string
  default     = "example.com"
}

variable "route53_zone_id" {
  description = "Route 53 hosted zone ID for the domain. Leave empty to skip ACM certificates."
  type        = string
  default     = ""
}

variable "bootstrap_public_access_cidrs" {
  description = "Temporary IPs (/32) allowed to reach the EKS API during first install. Empty means private only."
  type        = list(string)
  default     = []

  validation {
    condition     = !contains(var.bootstrap_public_access_cidrs, "0.0.0.0/0")
    error_message = "Never open the EKS API to 0.0.0.0/0."
  }
}

variable "node_instance_types" {
  description = "Worker node instance types"
  type        = list(string)
  default     = ["t3.large"]
}
