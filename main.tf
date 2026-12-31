# ACM certificates keyed by a name of your own, with secure defaults: a requested certificate is
# validated by DNS, so that AWS can renew it with nobody involved, and the private key of an
# imported one is written through a write-only argument and never reaches Terraform state.
#
# A certificate is one of three kinds: requested (domain_name), issued by a private CA (domain_name
# and certificate_authority_arn) or imported (certificate_body, with its key in private_keys or
# private_keys_in_state).

locals {
  # Only an imported certificate has no domain_name: ACM reads its names from the body. The kind is
  # told from domain_name because the body may come from a resource made in the same apply, and
  # whether an unknown value is null cannot be told at plan.
  imported  = { for name, c in var.certificates : name => c.domain_name == null }
  requested = { for name, c in var.certificates : name => c.domain_name != null && c.certificate_authority_arn == null }

  # Only the keys are secret, so the names are unmarked: left sensitive, they would mark every
  # output that reads them.
  in_state = toset(nonsensitive(keys(var.private_keys_in_state)))

  # Imported certificates whose private key goes through the write-only argument.
  write_only = { for name, c in var.certificates : name => c.domain_name == null && !contains(local.in_state, name) }
}

resource "aws_acm_certificate" "this" {
  for_each = var.certificates

  region = var.region
  tags   = merge(var.tags, { Name = each.key }, each.value.tags)

  # Requested, or issued by a private CA. The provider takes none of these for an imported
  # certificate, so each one is null there.
  domain_name               = each.value.domain_name
  subject_alternative_names = local.imported[each.key] ? null : each.value.subject_alternative_names
  key_algorithm             = local.imported[each.key] ? null : coalesce(each.value.key_algorithm, "RSA_2048")
  validation_method         = local.requested[each.key] ? coalesce(each.value.validation_method, "DNS") : null

  dynamic "validation_option" {
    for_each = each.value.validation_options

    content {
      domain_name       = validation_option.key
      validation_domain = validation_option.value
    }
  }

  # Both options are about public certificates, so the defaults are for a requested one. A private
  # certificate gets the block only when an option is set.
  dynamic "options" {
    for_each = local.requested[each.key] || each.value.options.certificate_transparency_logging_preference != null || each.value.options.export != null ? [each.value.options] : []

    content {
      certificate_transparency_logging_preference = coalesce(options.value.certificate_transparency_logging_preference, "ENABLED")
      export                                      = coalesce(options.value.export, "DISABLED")
    }
  }

  certificate_authority_arn = each.value.certificate_authority_arn
  early_renewal_duration    = each.value.early_renewal_duration

  # Imported. A new body is imported over the old one and keeps the ARN, and the provider sends the
  # key along with it, so the version has to go up only when the key alone is to be sent again.
  certificate_body       = each.value.certificate_body
  certificate_chain      = each.value.certificate_chain
  private_key_wo         = local.write_only[each.key] ? lookup(var.private_keys, each.key, null) : null
  private_key_wo_version = local.write_only[each.key] ? coalesce(each.value.private_key_wo_version, 1) : null
  private_key            = contains(local.in_state, each.key) ? var.private_keys_in_state[each.key] : null

  # AWS does not delete a certificate that a listener or a distribution uses, so a replacement is
  # made first and the old one goes when nothing uses it.
  lifecycle {
    create_before_destroy = true
  }
}

# Creates nothing in AWS: it waits until ACM has issued the certificate, so that whatever takes the
# ARN from validated_arns gets a certificate that works.
resource "aws_acm_certificate_validation" "this" {
  for_each = { for name, c in var.certificates : name => c if c.wait_for_validation }

  region          = var.region
  certificate_arn = aws_acm_certificate.this[each.key].arn

  validation_record_fqdns = lookup(var.validation_record_fqdns, each.key, null)

  timeouts {
    create = each.value.timeouts.create
  }
}
