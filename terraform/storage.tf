data "aws_iam_policy_document" "data_key" {
  # The root principal retains key administration; CloudWatch access is constrained by log-group encryption context.
  #checkov:skip=CKV_AWS_109:KMS key administration is limited to this account root and service use is condition-scoped.
  #checkov:skip=CKV_AWS_111:KMS key administration is limited to this account root and service use is condition-scoped.
  #checkov:skip=CKV_AWS_356:KMS key policies use Resource * because the policy is attached to this single key.
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
  }

  statement {
    sid       = "CloudWatchLogs"
    actions   = ["kms:Encrypt*", "kms:Decrypt*", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]
    resources = ["*"]

    principals {
      type        = "Service"
      identifiers = ["logs.${var.region}.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:logs:arn"
      values   = ["arn:aws:logs:${var.region}:${local.account_id}:log-group:aws-waf-logs-*"]
    }
  }
}

resource "aws_kms_key" "data" {
  description             = "${var.cluster_name} session recordings and WAF logs"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy                  = data.aws_iam_policy_document.data_key.json
}

resource "aws_s3_bucket" "sessions" {
  # Lab session recordings intentionally have no event consumer, replication target, or separate access-log bucket.
  #checkov:skip=CKV2_AWS_62:No event-driven consumer is part of this single-region lab.
  #checkov:skip=CKV_AWS_144:Cross-region replication would require a second region and incur lab costs.
  #checkov:skip=CKV_AWS_18:A separate access-log bucket is outside this cost-conscious lab scope.
  #checkov:skip=CKV2_AWS_61:Session recordings are retained for audit until an operator deletes them.
  bucket = "${var.cluster_name}-sessions-${local.account_id}"
}

resource "aws_s3_bucket_public_access_block" "sessions" {
  bucket                  = aws_s3_bucket.sessions.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "sessions" {
  bucket = aws_s3_bucket.sessions.id

  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "sessions" {
  bucket = aws_s3_bucket.sessions.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.data.arn
    }
    bucket_key_enabled = true
  }
}

data "aws_iam_policy_document" "sessions_tls_only" {
  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.sessions.arn, "${aws_s3_bucket.sessions.arn}/*"]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "sessions" {
  bucket = aws_s3_bucket.sessions.id
  policy = data.aws_iam_policy_document.sessions_tls_only.json
}
