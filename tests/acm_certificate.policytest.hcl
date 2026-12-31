policytest {
  targets = ["acm_certificate.policy.hcl"]
}

# What the module builds when only the required input is given: a requested certificate.
resource "aws_acm_certificate" "module_defaults" {
  attrs = {
    certificate_authority_arn = null
    certificate_body          = null
    key_algorithm             = "RSA_2048"
    validation_method         = "DNS"
    options                   = [{ certificate_transparency_logging_preference = "ENABLED", export = "DISABLED" }]
  }
}

# A hand-written certificate that leaves the options and the key to ACM.
resource "aws_acm_certificate" "options_left_out" {
  attrs = {
    certificate_authority_arn = null
    certificate_body          = null
    key_algorithm             = null
    validation_method         = "DNS"
    options                   = []
  }
}

resource "aws_acm_certificate" "validated_by_email" {
  expect_failure = true
  attrs = {
    certificate_authority_arn = null
    certificate_body          = null
    key_algorithm             = "RSA_2048"
    validation_method         = "EMAIL"
    options                   = [{ certificate_transparency_logging_preference = "ENABLED", export = "DISABLED" }]
  }
}

# A certificate that exists has empty text for an argument that was left out.
resource "aws_acm_certificate" "validated_by_email_after_apply" {
  expect_failure = true
  attrs = {
    certificate_authority_arn = ""
    certificate_body          = null
    key_algorithm             = "RSA_2048"
    validation_method         = "EMAIL"
    options                   = [{ certificate_transparency_logging_preference = "ENABLED", export = "DISABLED" }]
  }
}

resource "aws_acm_certificate" "certificate_transparency_off" {
  expect_failure = true
  attrs = {
    certificate_authority_arn = null
    certificate_body          = null
    key_algorithm             = "RSA_2048"
    validation_method         = "DNS"
    options                   = [{ certificate_transparency_logging_preference = "DISABLED", export = "DISABLED" }]
  }
}

# An imported certificate is not validated, and AWS shows the logging option as DISABLED on it.
resource "aws_acm_certificate" "imported" {
  attrs = {
    certificate_authority_arn = ""
    certificate_body          = "-----BEGIN CERTIFICATE-----"
    key_algorithm             = "RSA_4096"
    validation_method         = "NONE"
    options                   = [{ certificate_transparency_logging_preference = "DISABLED", export = "DISABLED" }]
  }
}

resource "aws_acm_certificate" "imported_with_a_short_key" {
  expect_failure = true
  attrs = {
    certificate_authority_arn = ""
    certificate_body          = "-----BEGIN CERTIFICATE-----"
    key_algorithm             = "RSA_1024"
    validation_method         = "NONE"
    options                   = [{ certificate_transparency_logging_preference = "DISABLED", export = "DISABLED" }]
  }
}

# A certificate from a private CA is not validated, and is not a public one.
resource "aws_acm_certificate" "private_ca" {
  attrs = {
    certificate_authority_arn = "arn:aws:acm-pca:eu-west-2:111122223333:certificate-authority/12345678-1234-1234-1234-123456789012"
    certificate_body          = null
    key_algorithm             = "EC_prime256v1"
    validation_method         = "NONE"
    options                   = [{ certificate_transparency_logging_preference = "DISABLED", export = "DISABLED" }]
  }
}
