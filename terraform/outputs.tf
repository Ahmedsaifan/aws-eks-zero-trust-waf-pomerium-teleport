output "cluster_name" {
  value = module.eks.cluster_name
}

output "cluster_endpoint" {
  value = module.eks.cluster_endpoint
}

output "vpc_id" {
  value = module.vpc.vpc_id
}

output "session_bucket" {
  value = aws_s3_bucket.sessions.bucket
}

output "lb_controller_role_arn" {
  value = module.lb_controller_irsa.arn
}

output "teleport_role_arn" {
  value = module.teleport_irsa.arn
}

output "grafana_role_arn" {
  value = module.grafana_irsa.arn
}

output "waf_apps_acl_arn" {
  value = aws_wafv2_web_acl.this["apps"].arn
}

output "waf_teleport_acl_arn" {
  value = aws_wafv2_web_acl.this["teleport"].arn
}
