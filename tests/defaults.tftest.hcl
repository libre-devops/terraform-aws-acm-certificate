# Tests for the module. aws is mocked (no credentials, no cloud). command = apply is used where a
# certificate is made, so that the write-only argument and the outputs are exercised; the refusals
# are plan-time:
#   terraform init -backend=false && terraform test

# The mock hands out a well formed ARN, and the records ACM gives for a domain and its wildcard,
# which share one name and value.
mock_provider "aws" {
  mock_resource "aws_acm_certificate" {
    defaults = {
      arn       = "arn:aws:acm:eu-west-2:111122223333:certificate/12345678-1234-1234-1234-123456789012"
      status    = "PENDING_VALIDATION"
      type      = "AMAZON_ISSUED"
      not_after = "2027-07-01T23:59:59Z"
      domain_validation_options = [
        {
          domain_name           = "example.com"
          resource_record_name  = "_x1.example.com."
          resource_record_type  = "CNAME"
          resource_record_value = "_x2.acm-validations.aws."
        },
        {
          domain_name           = "*.example.com"
          resource_record_name  = "_x1.example.com."
          resource_record_type  = "CNAME"
          resource_record_value = "_x2.acm-validations.aws."
        },
      ]
    }
  }
}

# Stand-ins: the mocked provider does not read what is inside them.
variables {
  body        = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n"
  private_key = "-----BEGIN PRIVATE KEY-----\nMIIE\n-----END PRIVATE KEY-----\n"
  ca_arn      = "arn:aws:acm-pca:eu-west-2:111122223333:certificate-authority/12345678-1234-1234-1234-123456789012"
}

# What the module builds from the required input of a requested certificate.
run "requested_defaults" {
  command = apply

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "www.example.com" } }
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].domain_name == "www.example.com"
    error_message = "domain_name should pass through."
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].validation_method == "DNS"
    error_message = "A requested certificate should be validated by DNS."
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].key_algorithm == "RSA_2048"
    error_message = "key_algorithm should default to RSA_2048."
  }

  assert {
    condition     = one(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].options).certificate_transparency_logging_preference == "ENABLED"
    error_message = "Certificate transparency logging should be on."
  }

  assert {
    condition     = one(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].options).export == "DISABLED"
    error_message = "The private key should not be exportable."
  }

  assert {
    condition     = length(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].validation_option) == 0
    error_message = "With nothing else set there should be no validation_option block."
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].private_key_wo_version == null && aws_acm_certificate.this["acm-ldo-euw2-tst-001"].certificate_body == null
    error_message = "A requested certificate should take none of the import arguments."
  }

  assert {
    condition     = length(aws_acm_certificate_validation.this) == 0 && length(output.validated_arns) == 0
    error_message = "The module should not wait for validation unless it is asked to."
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].tags == tomap({ Name = "acm-ldo-euw2-tst-001" })
    error_message = "The map key should be the Name tag."
  }
}

run "requested_settings_pass_through" {
  command = apply

  variables {
    region = "us-east-1"
    certificates = {
      "acm-ldo-use1-tst-001" = {
        domain_name               = "example.com"
        subject_alternative_names = ["*.example.com", "example.net"]
        key_algorithm             = "EC_prime256v1"
        validation_method         = "DNS"
        options                   = { certificate_transparency_logging_preference = "ENABLED" }
      }
    }
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-use1-tst-001"].region == "us-east-1"
    error_message = "region should reach the certificate."
  }

  assert {
    condition     = length(setsubtract(["*.example.com", "example.net"], aws_acm_certificate.this["acm-ldo-use1-tst-001"].subject_alternative_names)) == 0
    error_message = "subject_alternative_names should pass through."
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-use1-tst-001"].key_algorithm == "EC_prime256v1"
    error_message = "key_algorithm should pass through."
  }
}

run "domain_validation_records_are_keyed_by_domain" {
  command = apply

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = {
        domain_name               = "example.com"
        subject_alternative_names = ["*.example.com"]
      }
    }
  }

  assert {
    condition     = output.domain_validation_records["acm-ldo-euw2-tst-001"]["example.com"].name == "_x1.example.com." && output.domain_validation_records["acm-ldo-euw2-tst-001"]["example.com"].type == "CNAME" && output.domain_validation_records["acm-ldo-euw2-tst-001"]["example.com"].value == "_x2.acm-validations.aws."
    error_message = "A record should have the name, type and value to create."
  }

  assert {
    condition     = output.domain_validation_records["acm-ldo-euw2-tst-001"]["*.example.com"] == output.domain_validation_records["acm-ldo-euw2-tst-001"]["example.com"]
    error_message = "A domain and its wildcard should each have an entry, with the same record."
  }
}

run "outputs_describe_the_certificate" {
  command = apply

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com" } }
  }

  assert {
    condition     = output.arns["acm-ldo-euw2-tst-001"] == "arn:aws:acm:eu-west-2:111122223333:certificate/12345678-1234-1234-1234-123456789012"
    error_message = "arns should hold the certificate's ARN."
  }

  assert {
    condition     = output.statuses["acm-ldo-euw2-tst-001"] == "PENDING_VALIDATION" && output.types["acm-ldo-euw2-tst-001"] == "AMAZON_ISSUED" && output.not_after["acm-ldo-euw2-tst-001"] == "2027-07-01T23:59:59Z"
    error_message = "statuses, types and not_after should describe the certificate."
  }

  assert {
    condition     = nonsensitive(output.certificates["acm-ldo-euw2-tst-001"].domain_name) == "example.com"
    error_message = "certificates should hold the whole resource."
  }
}

run "validated_by_email" {
  command = apply

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = {
        domain_name        = "www.example.com"
        validation_method  = "EMAIL"
        validation_options = { "www.example.com" = "example.com" }
      }
    }
  }

  expect_failures = [check.certificates_validate_by_dns]

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].validation_method == "EMAIL"
    error_message = "validation_method should pass through."
  }

  assert {
    condition     = one(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].validation_option).domain_name == "www.example.com" && one(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].validation_option).validation_domain == "example.com"
    error_message = "Each entry of validation_options should become a validation_option block."
  }
}

run "exportable" {
  command = apply

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = {
        domain_name = "www.example.com"
        options     = { export = "ENABLED" }
      }
    }
  }

  expect_failures = [check.private_keys_cannot_be_exported]

  assert {
    condition     = one(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].options).export == "ENABLED"
    error_message = "options.export should pass through."
  }

  assert {
    condition     = one(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].options).certificate_transparency_logging_preference == "ENABLED"
    error_message = "One option should not change the default of the other."
  }
}

run "certificate_transparency_off" {
  command = apply

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = {
        domain_name = "www.example.com"
        options     = { certificate_transparency_logging_preference = "DISABLED" }
      }
    }
  }

  expect_failures = [check.certificate_transparency_is_on]

  assert {
    condition     = one(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].options).certificate_transparency_logging_preference == "DISABLED"
    error_message = "options.certificate_transparency_logging_preference should pass through."
  }
}

run "wait_for_validation" {
  command = apply

  variables {
    region = "eu-west-1"
    certificates = {
      "acm-ldo-euw1-tst-001" = {
        domain_name         = "example.com"
        wait_for_validation = true
        timeouts            = { create = "10m" }
      }
      "acm-ldo-euw1-tst-002" = { domain_name = "example.net" }
    }
    validation_record_fqdns = { "acm-ldo-euw1-tst-001" = ["_x1.example.com"] }
  }

  assert {
    condition     = keys(aws_acm_certificate_validation.this) == ["acm-ldo-euw1-tst-001"]
    error_message = "Only a certificate with wait_for_validation = true should be waited for."
  }

  assert {
    condition     = aws_acm_certificate_validation.this["acm-ldo-euw1-tst-001"].certificate_arn == aws_acm_certificate.this["acm-ldo-euw1-tst-001"].arn && aws_acm_certificate_validation.this["acm-ldo-euw1-tst-001"].region == "eu-west-1"
    error_message = "The wait should be on the certificate, in its Region."
  }

  assert {
    condition     = aws_acm_certificate_validation.this["acm-ldo-euw1-tst-001"].validation_record_fqdns == toset(["_x1.example.com"])
    error_message = "validation_record_fqdns should reach the wait."
  }

  assert {
    condition     = aws_acm_certificate_validation.this["acm-ldo-euw1-tst-001"].timeouts.create == "10m"
    error_message = "timeouts.create should reach the wait."
  }

  assert {
    condition     = keys(output.validated_arns) == ["acm-ldo-euw1-tst-001"] && length(output.arns) == 2
    error_message = "validated_arns should hold only the certificates that were waited for."
  }
}

run "wait_without_records" {
  command = apply

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = { domain_name = "example.com", wait_for_validation = true }
    }
  }

  assert {
    condition     = aws_acm_certificate_validation.this["acm-ldo-euw2-tst-001"].validation_record_fqdns == null
    error_message = "With no validation_record_fqdns the wait should look at no records."
  }
}

run "imported" {
  command = apply

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = { certificate_body = var.body, certificate_chain = var.body }
    }
    private_keys = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [check.imported_certificates_are_renewed_by_you]

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].certificate_body == var.body && aws_acm_certificate.this["acm-ldo-euw2-tst-001"].certificate_chain == var.body
    error_message = "certificate_body and certificate_chain should pass through."
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].private_key_wo_version == 1
    error_message = "private_key_wo_version should default to 1."
  }

  assert {
    condition     = nonsensitive(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].private_key == null)
    error_message = "A write-only key should leave private_key unset, so nothing is kept in state."
  }
}

run "imported_key_sent_again" {
  command = apply

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = { certificate_body = var.body, private_key_wo_version = 3 }
    }
    private_keys = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [check.imported_certificates_are_renewed_by_you]

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].private_key_wo_version == 3
    error_message = "private_key_wo_version should pass through, so that raising it sends the key again."
  }
}

run "imported_key_kept_in_state" {
  command = apply

  variables {
    certificates          = { "acm-ldo-euw2-tst-001" = { certificate_body = var.body } }
    private_keys_in_state = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [check.imported_certificates_are_renewed_by_you, check.private_keys_kept_out_of_state]

  assert {
    condition     = nonsensitive(aws_acm_certificate.this["acm-ldo-euw2-tst-001"].private_key) == var.private_key
    error_message = "A key from private_keys_in_state should be written through private_key."
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].private_key_wo_version == null
    error_message = "A key kept in state takes no private_key_wo_version."
  }
}

# A name of its own: runs share state, and a computed value of the certificate before would stay.
run "private_ca" {
  command = apply

  variables {
    certificates = {
      "acm-ldo-euw2-tst-private-001" = {
        domain_name               = "app.example.com"
        certificate_authority_arn = var.ca_arn
        key_algorithm             = "EC_secp384r1"
        early_renewal_duration    = "P90D"
      }
    }
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-private-001"].certificate_authority_arn == var.ca_arn && aws_acm_certificate.this["acm-ldo-euw2-tst-private-001"].early_renewal_duration == "P90D"
    error_message = "certificate_authority_arn and early_renewal_duration should pass through."
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-private-001"].key_algorithm == "EC_secp384r1"
    error_message = "key_algorithm should reach a private certificate."
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-private-001"].validation_method != "DNS"
    error_message = "A private certificate should be given no validation_method."
  }
}

run "tags_are_merged" {
  command = apply

  variables {
    tags = { Environment = "tst", Owner = "platform" }
    certificates = {
      "acm-ldo-euw2-tst-001" = {
        domain_name = "example.com"
        tags        = { Component = "web", Owner = "web" }
      }
    }
  }

  assert {
    condition     = aws_acm_certificate.this["acm-ldo-euw2-tst-001"].tags == tomap({ Name = "acm-ldo-euw2-tst-001", Environment = "tst", Owner = "web", Component = "web" })
    error_message = "A certificate's own tags should be merged over the module's tags and the Name tag."
  }
}

run "nothing_to_create" {
  command = plan

  expect_failures = [check.has_certificates]
}

# What the module refuses.
run "name_over_256_characters" {
  command = plan

  variables {
    certificates = { (join("", [for n in range(257) : "a"])) = { domain_name = "example.com" } }
  }

  expect_failures = [var.certificates]
}

run "no_kind" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = {} }
  }

  expect_failures = [var.certificates]
}

run "two_kinds" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com", certificate_body = var.body } }
  }

  expect_failures = [var.certificates]
}

run "domain_name_is_a_url" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "https://www.example.com" } }
  }

  expect_failures = [var.certificates]
}

run "domain_name_with_an_inner_wildcard" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "www.*.example.com" } }
  }

  expect_failures = [var.certificates]
}

run "domain_name_over_64_characters" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "a-name-that-is-one-character-longer-than-a-common-name.example.com" } }
  }

  expect_failures = [var.certificates]
}

# The same name is fine as a subject alternative name.
run "long_subject_alternative_name" {
  command = plan

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = {
        domain_name               = "example.com"
        subject_alternative_names = ["a-name-that-is-one-character-longer-than-a-common-name.example.com"]
      }
    }
  }

  assert {
    condition     = length(aws_acm_certificate.this) == 1
    error_message = "A subject alternative name should take more than 64 characters."
  }
}

run "subject_alternative_name_ends_with_a_period" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com", subject_alternative_names = ["www.example.com."] } }
  }

  expect_failures = [var.certificates]
}

run "over_100_names" {
  command = plan

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = {
        domain_name               = "example.com"
        subject_alternative_names = [for n in range(100) : "app${n}.example.com"]
      }
    }
  }

  expect_failures = [var.certificates]
}

run "key_algorithm_only_for_imports" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com", key_algorithm = "RSA_4096" } }
  }

  expect_failures = [var.certificates]
}

run "http_validation" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com", validation_method = "HTTP" } }
  }

  expect_failures = [var.certificates]
}

run "validation_options_without_email" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "www.example.com", validation_options = { "www.example.com" = "example.com" } } }
  }

  expect_failures = [var.certificates]
}

run "validation_options_for_another_domain" {
  command = plan

  variables {
    certificates = {
      "acm-ldo-euw2-tst-001" = {
        domain_name        = "www.example.com"
        validation_method  = "EMAIL"
        validation_options = { "www.example.com" = "example.net" }
      }
    }
  }

  expect_failures = [var.certificates]
}

run "option_not_enabled_or_disabled" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com", options = { export = "true" } } }
  }

  expect_failures = [var.certificates]
}

run "imported_with_a_validation_method" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { certificate_body = var.body, validation_method = "DNS" } }
    private_keys = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [var.certificates]
}

run "imported_without_a_key" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { certificate_body = var.body } }
  }

  expect_failures = [var.certificates]
}

run "imported_with_two_keys" {
  command = plan

  variables {
    certificates          = { "acm-ldo-euw2-tst-001" = { certificate_body = var.body } }
    private_keys          = { "acm-ldo-euw2-tst-001" = var.private_key }
    private_keys_in_state = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [var.certificates, check.private_keys_kept_out_of_state]
}

run "key_for_a_requested_certificate" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com" } }
    private_keys = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [var.certificates]
}

run "key_for_no_certificate" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com" } }
    private_keys = { "acm-ldo-euw2-tst-002" = var.private_key }
  }

  expect_failures = [var.certificates]
}

run "version_for_a_key_kept_in_state" {
  command = plan

  variables {
    certificates          = { "acm-ldo-euw2-tst-001" = { certificate_body = var.body, private_key_wo_version = 2 } }
    private_keys_in_state = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [var.certificates, check.private_keys_kept_out_of_state]
}

run "version_below_1" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { certificate_body = var.body, private_key_wo_version = 0 } }
    private_keys = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [var.certificates]
}

run "chain_on_a_requested_certificate" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com", certificate_chain = var.body } }
  }

  expect_failures = [var.certificates]
}

run "body_that_is_not_pem" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { certificate_body = "MIIB" } }
    private_keys = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [var.certificates]
}

run "encrypted_private_key" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { certificate_body = var.body } }
    private_keys = { "acm-ldo-euw2-tst-001" = "-----BEGIN ENCRYPTED PRIVATE KEY-----\nMIIE\n-----END ENCRYPTED PRIVATE KEY-----\n" }
  }

  expect_failures = [var.private_keys]
}

run "encrypted_private_key_in_state" {
  command = plan

  variables {
    certificates          = { "acm-ldo-euw2-tst-001" = { certificate_body = var.body } }
    private_keys_in_state = { "acm-ldo-euw2-tst-001" = "-----BEGIN ENCRYPTED PRIVATE KEY-----\nMIIE\n-----END ENCRYPTED PRIVATE KEY-----\n" }
  }

  expect_failures = [var.private_keys_in_state]
}

run "wait_for_an_imported_certificate" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { certificate_body = var.body, wait_for_validation = true } }
    private_keys = { "acm-ldo-euw2-tst-001" = var.private_key }
  }

  expect_failures = [var.certificates]
}

run "wait_for_a_private_certificate" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com", certificate_authority_arn = var.ca_arn, wait_for_validation = true } }
  }

  expect_failures = [var.certificates]
}

run "validation_method_with_a_private_ca" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com", certificate_authority_arn = var.ca_arn, validation_method = "DNS" } }
  }

  expect_failures = [var.certificates]
}

run "early_renewal_without_a_private_ca" {
  command = plan

  variables {
    certificates = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com", early_renewal_duration = "P90D" } }
  }

  expect_failures = [var.certificates]
}

run "records_for_a_certificate_nobody_waits_for" {
  command = plan

  variables {
    certificates            = { "acm-ldo-euw2-tst-001" = { domain_name = "example.com" } }
    validation_record_fqdns = { "acm-ldo-euw2-tst-001" = ["_x1.example.com"] }
  }

  expect_failures = [var.validation_record_fqdns]
}
