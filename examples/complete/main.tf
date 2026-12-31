locals {
  region = lookup(var.regions, var.loc, "eu-west-2")

  requested_name = "acm-${var.short}-${var.loc}-${terraform.workspace}-cmp-001"
  imported_name  = "acm-${var.short}-${var.loc}-${terraform.workspace}-cmp-002"
}

module "tags" {
  source  = "libre-devops/tags/aws"
  version = "~> 6.0"

  environment = "prd"
  cost_centre = "1888/67"
  owner       = "platform@example.com"

  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo

  additional_tags = {
    Application = "terraform-aws-acm-certificate"
    ManagedBy   = "Terraform"
  }
}

# A self-signed certificate that stands in for one from another certificate authority. Its key is
# in this state, because tls_private_key keeps it there.
resource "tls_private_key" "this" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "tls_self_signed_cert" "this" {
  private_key_pem = tls_private_key.this.private_key_pem

  subject {
    common_name = "www.example.com"
  }

  dns_names             = ["www.example.com"]
  validity_period_hours = 720
  allowed_uses          = ["digital_signature", "key_encipherment", "server_auth"]
}

# Complete call: a certificate requested from ACM, and an imported one.
module "acm" {
  source = "../../"

  region = local.region
  tags   = module.tags.tags

  certificates = {
    # Requested, and validated by DNS. It stays PENDING_VALIDATION until the records in the output
    # domain_validation_records exist, so nothing here waits for it.
    (local.requested_name) = {
      domain_name               = var.domain_name
      subject_alternative_names = ["*.${var.domain_name}"]
      key_algorithm             = "RSA_2048"
      validation_method         = "DNS"
      wait_for_validation       = false
      tags                      = { Component = "web" }

      options = {
        certificate_transparency_logging_preference = "ENABLED"
        export                                      = "DISABLED"
      }
    }

    # Imported. A self-signed certificate has no certificate_chain: one from a certificate authority
    # usually has. Raise private_key_wo_version to send the key again on its own.
    (local.imported_name) = {
      certificate_body       = tls_self_signed_cert.this.cert_pem
      private_key_wo_version = 1
    }
  }

  # Write-only, never stored by the module. Keyed by the same name as the entry in certificates.
  private_keys = {
    (local.imported_name) = tls_private_key.this.private_key_pem
  }
}
