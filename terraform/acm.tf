locals {
  certificates = var.route53_zone_id == "" ? {} : {
    apps     = ["*.apps.${var.domain}"]
    teleport = ["teleport.${var.domain}", "*.teleport.${var.domain}"]
  }
}

resource "aws_acm_certificate" "this" {
  for_each = local.certificates

  domain_name               = each.value[0]
  subject_alternative_names = slice(each.value, 1, length(each.value))
  validation_method         = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "validation" {
  for_each = merge([
    for k, c in aws_acm_certificate.this : {
      for o in c.domain_validation_options : o.domain_name => o
    }
  ]...)

  zone_id         = var.route53_zone_id
  name            = each.value.resource_record_name
  type            = each.value.resource_record_type
  records         = [each.value.resource_record_value]
  ttl             = 60
  allow_overwrite = true
}

resource "aws_acm_certificate_validation" "this" {
  for_each = aws_acm_certificate.this

  certificate_arn         = each.value.arn
  validation_record_fqdns = [for o in each.value.domain_validation_options : o.resource_record_name]

  depends_on = [aws_route53_record.validation]
}
