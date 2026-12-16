module "lb_controller_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts"
  version = "6.12.0"

  # Registry module is pinned to an exact published version; CKV_TF_1 only recognizes Git commit refs.
  #checkov:skip=CKV_TF_1:Exact Terraform Registry release version is pinned.

  name                                   = "${var.cluster_name}-lb-controller"
  attach_load_balancer_controller_policy = true

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-load-balancer-controller"]
    }
  }
}

# S3 object APIs require an object ARN wildcard; access remains scoped to this bucket.
#tfsec:ignore:aws-iam-no-policy-wildcards
data "aws_iam_policy_document" "teleport" {
  # These S3 object permissions need an object-key wildcard and are scoped to this bucket.
  #checkov:skip=CKV_AWS_356:S3 object actions require a wildcard key under the exact session bucket.
  statement {
    sid = "DynamoTables"
    actions = [
      "dynamodb:BatchWriteItem",
      "dynamodb:ConditionCheckItem",
      "dynamodb:CreateTable",
      "dynamodb:DeleteItem",
      "dynamodb:DescribeContinuousBackups",
      "dynamodb:DescribeStream",
      "dynamodb:DescribeTable",
      "dynamodb:DescribeTimeToLive",
      "dynamodb:GetItem",
      "dynamodb:GetRecords",
      "dynamodb:GetShardIterator",
      "dynamodb:PutItem",
      "dynamodb:Query",
      "dynamodb:Scan",
      "dynamodb:UpdateContinuousBackups",
      "dynamodb:UpdateItem",
      "dynamodb:UpdateTable",
      "dynamodb:UpdateTimeToLive",
    ]
    resources = flatten([
      for t in ["${var.cluster_name}-teleport-backend", "${var.cluster_name}-teleport-events"] : [
        "arn:aws:dynamodb:${var.region}:${local.account_id}:table/${t}",
        "arn:aws:dynamodb:${var.region}:${local.account_id}:table/${t}/index/*",
        "arn:aws:dynamodb:${var.region}:${local.account_id}:table/${t}/stream/*",
      ]
    ])
  }

  statement {
    sid = "SessionBucket"
    actions = [
      "s3:GetBucketOwnershipControls",
      "s3:GetBucketVersioning",
      "s3:GetEncryptionConfiguration",
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
      "s3:ListBucketVersions",
    ]
    resources = [aws_s3_bucket.sessions.arn]
  }

  statement {
    sid = "SessionObjects"
    actions = [
      "s3:AbortMultipartUpload",
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:ListMultipartUploadParts",
      "s3:PutObject",
    ]
    resources = ["${aws_s3_bucket.sessions.arn}/*"]
  }

  statement {
    sid       = "SessionKey"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
    resources = [aws_kms_key.data.arn]
  }
}

resource "aws_iam_policy" "teleport" {
  name   = "${var.cluster_name}-teleport"
  policy = data.aws_iam_policy_document.teleport.json
}

module "teleport_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts"
  version = "6.12.0"

  # Registry module is pinned to an exact published version; CKV_TF_1 only recognizes Git commit refs.
  #checkov:skip=CKV_TF_1:Exact Terraform Registry release version is pinned.

  name     = "${var.cluster_name}-teleport"
  policies = { teleport = aws_iam_policy.teleport.arn }

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["teleport-system:teleport"]
    }
  }
}

# Narrower than the CloudWatchReadOnlyAccess managed policy: metrics only.
# CloudWatch metric and alarm read APIs do not support resource-level permissions.
#tfsec:ignore:aws-iam-no-policy-wildcards
data "aws_iam_policy_document" "grafana" {
  # CloudWatch metric and alarm read APIs do not support resource-level permissions.
  #checkov:skip=CKV_AWS_356:CloudWatch read APIs require Resource *.
  statement {
    actions = [
      "cloudwatch:DescribeAlarms",
      "cloudwatch:GetMetricData",
      "cloudwatch:GetMetricStatistics",
      "cloudwatch:ListMetrics",
      "ec2:DescribeRegions",
      "tag:GetResources",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "grafana" {
  name   = "${var.cluster_name}-grafana-cloudwatch"
  policy = data.aws_iam_policy_document.grafana.json
}

module "grafana_irsa" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts"
  version = "6.12.0"

  # Registry module is pinned to an exact published version; CKV_TF_1 only recognizes Git commit refs.
  #checkov:skip=CKV_TF_1:Exact Terraform Registry release version is pinned.

  name     = "${var.cluster_name}-grafana"
  policies = { cloudwatch = aws_iam_policy.grafana.arn }

  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["monitoring:grafana"]
    }
  }
}
