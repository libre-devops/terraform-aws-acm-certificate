# The secure defaults of this module's ACM certificates. In an HCP Terraform or Terraform Enterprise policy set they
# check every aws_acm_certificate in a plan, whichever module or resource block it comes from.
policy {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 6.47.0, < 7.0.0"
    }
  }
}

resource_policy "aws_acm_certificate" "validated_by_dns" {
  enforcement_level = "advisory"

  # Only a public certificate requested from ACM is validated: not an imported one, nor one from a private CA.
  filter = core::length(core::compact([attrs.certificate_body, attrs.certificate_authority_arn])) == 0

  enforce {
    condition     = attrs.validation_method == "DNS"
    error_message = "Set validation_method to DNS, so that ACM can renew the certificate without anybody clicking a link in a message. Ignore this for a domain whose DNS zone you cannot add a record to."
  }
}

resource_policy "aws_acm_certificate" "certificate_transparency_on" {
  enforcement_level = "advisory"

  # AWS shows the option as DISABLED on every imported certificate, which it does not log itself.
  filter = core::length(core::compact([attrs.certificate_body, attrs.certificate_authority_arn])) == 0

  enforce {
    # With no options block ACM logs the certificate, and in a block the provider fills in ENABLED.
    condition     = core::alltrue([for option in attrs.options : option.certificate_transparency_logging_preference == "ENABLED"])
    error_message = "Set certificate_transparency_logging_preference to ENABLED, or leave it out. ACM logs every public certificate and no longer offers an opt-out, so the domain names in it are public either way."
  }
}

resource_policy "aws_acm_certificate" "rsa_key_2048_bits_or_more" {
  enforcement_level = "advisory"

  enforce {
    # ACM makes a 2048 bit RSA key when the argument is left out. A 1024 bit key can only be imported.
    condition     = attrs.key_algorithm != "RSA_1024"
    error_message = "Use a certificate with an RSA key of 2048 bits or more, or an elliptic curve key, instead of RSA_1024, because a 1024 bit RSA key is too short to be safe."
  }
}
