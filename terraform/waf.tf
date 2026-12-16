locals {
  # Each plane gets its own WebACL.
  web_acls = {
    apps = [
      "AWSManagedRulesAmazonIpReputationList",
      "AWSManagedRulesCommonRuleSet",
      "AWSManagedRulesKnownBadInputsRuleSet",
      "AWSManagedRulesSQLiRuleSet",
    ]
    # Teleport traffic is long-lived and binary-ish, so content rules are omitted.
    teleport = [
      "AWSManagedRulesAmazonIpReputationList",
    ]
  }
}

resource "aws_wafv2_web_acl" "this" {
  # The app ACL includes KnownBadInputs; Checkov cannot resolve this dynamic rule list.
  # The Teleport ACL deliberately omits body/content rules to preserve its long-lived protocol traffic.
  #checkov:skip=CKV_AWS_192:KnownBadInputs is included for apps; Teleport excludes content inspection by design.
  for_each = local.web_acls

  name  = "${var.cluster_name}-${each.key}"
  scope = "REGIONAL"

  default_action {
    allow {}
  }

  rule {
    name     = "rate-limit"
    priority = 0

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit                 = 2000
        evaluation_window_sec = 300
        aggregate_key_type    = "IP"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "rate-limit"
      sampled_requests_enabled   = true
    }
  }

  dynamic "rule" {
    for_each = { for i, n in each.value : n => i + 1 }

    content {
      name     = rule.key
      priority = rule.value

      override_action {
        none {}
      }

      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = rule.key

          # Grafana dashboard saves exceed the 8 KB body limit: count, do not block.
          dynamic "rule_action_override" {
            for_each = rule.key == "AWSManagedRulesCommonRuleSet" ? ["SizeRestrictions_BODY"] : []

            content {
              name = rule_action_override.value

              action_to_use {
                count {}
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = rule.key
        sampled_requests_enabled   = true
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "${var.cluster_name}-${each.key}"
    sampled_requests_enabled   = true
  }
}

resource "aws_cloudwatch_log_group" "waf" {
  # Thirty-day log retention is the documented cost-conscious lab setting.
  #checkov:skip=CKV_AWS_338:One-year retention is intentionally not enabled for this short-lived lab.
  for_each = local.web_acls

  # WAF requires the aws-waf-logs- prefix.
  name              = "aws-waf-logs-${var.cluster_name}-${each.key}"
  retention_in_days = 30
  kms_key_id        = aws_kms_key.data.arn
}

resource "aws_wafv2_web_acl_logging_configuration" "this" {
  for_each = local.web_acls

  resource_arn            = aws_wafv2_web_acl.this[each.key].arn
  log_destination_configs = [aws_cloudwatch_log_group.waf[each.key].arn]

  redacted_fields {
    single_header {
      name = "authorization"
    }
  }

  redacted_fields {
    single_header {
      name = "cookie"
    }
  }
}
